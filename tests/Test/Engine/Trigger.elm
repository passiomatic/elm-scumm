module Test.Engine.Trigger exposing (suite)

{-| Triggers (`design/Triggers.md`): arming and crossing detection
(`Engine.Trigger`), the `Scene.enable_trigger` native, and the Zak-side
dispatch (`_on_trigger`, `Game/SystemHelpers.zak`).

The scene is a small stand-in for MainStreet, with the object ids
`DefineHelpersFixture.seedScenes` gives it:
  - `fireHydrantTrigger` (3200): a trigger with `trigger_enter` and `once`;
  - `gasOffTrigger` (3201): a trigger with `trigger_leave`;
  - `cricketsArea1` (3202): a trigger with no code;
  - `fireHydrant` (3203): an ordinary object that happens to have a
    `trigger_enter`.

Each zone is 20 x 20 px around its object's position.
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (ActorId, WorldChange(..))
import Engine.Actor as Actor exposing (Actor)
import Engine.Script.System as ScriptSystem
import Engine.Rect exposing (Rect)
import Engine.Scene as Scene exposing (ObjectEntry, ObjectKind(..), Scene)
import Engine.Trigger as Trigger exposing (Crossing(..), Triggers)
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (HostEffect, hostEffects)
import Zak exposing (Effect(..), Problem, Value(..), World)
import Engine.Script exposing (Game)
import Engine.Script.Actor as ScriptActor


setupSource : String
setupSource =
    """
let setup = function():
    define_actor("Delores", {})
    define_scene("MainStreet", {
        fireHydrantTrigger = define_object("fireHydrantTrigger", {
            once = true,
            trigger_enter = function(self, actor):
                Actor.say_line(actor, self._key)
                return nil
            end
        }),
        gasOffTrigger = define_object("gasOffTrigger", {
            trigger_leave = function(self, actor):
                Thread.wait_for(1)
                Actor.say_line(actor, "Gas off.")
                return nil
            end
        }),
        fireHydrant = define_object("fireHydrant", {
            trigger_enter = function(self, actor):
                return nil
            end
        })
    })
    return nil
end
setup()
"""


{-| Runs `setupSource`, then `source`, with the helpers loaded and the
`Actor.*`/`Scene.*` natives.
-}
run : String -> Result Problem ( Value, World Game )
run source =
    let
        loaded =
            Zak.init DefineHelpersFixture.emptyGame (ScriptSystem.natives ++ ScriptActor.natives ++ Scene.natives)
                |> DefineHelpersFixture.seedScenes
                |> DefineHelpersFixture.loadHelpers
    in
    Zak.run (setupSource ++ "\n" ++ source) loaded
        |> Result.mapError Zak.errorProblem


{-| The effects `source` queued, leaving out the ones the setup queues.
-}
effectsOf : String -> Result Problem (List HostEffect)
effectsOf source =
    run source
        |> Result.map (Tuple.second >> hostEffects >> List.filter (\effect -> List.member effect.name [ "say_line", "disable_trigger" ]))


world : World Game
world =
    case run "return nil" of
        Ok ( _, loaded ) ->
            loaded

        Err problem ->
            Debug.todo ("setup failed: " ++ Debug.toString problem)


mainStreetId : Int
mainStreetId =
    4


zone : Rect
zone =
    Rect -10 -10 20 20


entry : String -> ObjectKind -> Vec2 -> ObjectEntry
entry name kind position =
    ObjectEntry name kind position Nothing (Just zone) Nothing Nothing [] Nothing Nothing Nothing


mainStreet : Scene
mainStreet =
    let
        scene =
            Scene.make "MainStreet"
    in
    { scene
        | id = mainStreetId
        , objects =
            [ entry "fireHydrantTrigger" Trigger (vec2 100 100)
            , entry "gasOffTrigger" Trigger (vec2 200 100)
            , entry "cricketsArea1" Trigger (vec2 300 100)
            , entry "fireHydrant" Default (vec2 400 100)
            ]
    }


{-| The scene's objects as actors, each with its Zak table, as
`Engine.Boot` attaches them.
-}
actors : Dict ActorId Actor
actors =
    let
        table name =
            Zak.getGlobal "MainStreet" world
                |> Maybe.andThen (\scene -> Zak.getField name scene world)
    in
    Actor.objectActors 3200 mainStreet
        |> Tuple.first
        |> Dict.map (\_ actor -> { actor | zakBehavior = table actor.name })


{-| What `update` reports at each point of the actor's `path`.
-}
walk : List Vec2 -> Triggers -> List (List Crossing)
walk path triggers =
    List.foldl
        (\feet ( reports, current ) ->
            let
                ( crossings, next ) =
                    Trigger.update feet actors current
            in
            ( reports ++ [ crossings ], next )
        )
        ( [], triggers )
        path
        |> Tuple.first


armed : Triggers
armed =
    Trigger.arm world mainStreet actors


suite : Test
suite =
    describe "Triggers"
        [ describe "Trigger.arm"
            [ test "arms the triggers that have trigger_enter or trigger_leave" <|
                \_ ->
                    walk [ vec2 100 100, vec2 200 100 ] armed
                        |> Expect.equal [ [ Entered 3200 ], [ Left 3200, Entered 3201 ] ]
            , test "leaves out a trigger with no code, and an ordinary object with a trigger_enter" <|
                \_ ->
                    walk [ vec2 300 100, vec2 400 100 ] armed
                        |> Expect.equal [ [], [] ]
            ]
        , describe "Trigger.update"
            [ test "an actor already inside enters on the first update" <|
                \_ ->
                    walk [ vec2 100 100 ] armed
                        |> Expect.equal [ [ Entered 3200 ] ]
            , test "enter is reported once, however long the actor stays inside" <|
                \_ ->
                    walk [ vec2 0 0, vec2 95 95, vec2 100 100, vec2 105 105 ] armed
                        |> Expect.equal [ [], [ Entered 3200 ], [], [] ]
            , test "leave is reported once, on the way out" <|
                \_ ->
                    walk [ vec2 100 100, vec2 0 0, vec2 50 50 ] armed
                        |> Expect.equal [ [ Entered 3200 ], [ Left 3200 ], [] ]
            , test "a disabled trigger reports nothing" <|
                \_ ->
                    walk [ vec2 100 100, vec2 0 0 ] (Trigger.disable 3200 armed)
                        |> Expect.equal [ [], [] ]
            , test "a scene with no armed triggers reports nothing" <|
                \_ ->
                    walk [ vec2 100 100 ] Trigger.none
                        |> Expect.equal [ [] ]
            ]
        , describe "Scene.enable_trigger(trigger, on)"
            [ test "false queues disable_trigger, which becomes TriggerDisabled" <|
                \_ ->
                    effectsOf "Scene.enable_trigger(MainStreet.gasOffTrigger, false)"
                        |> Expect.equal (Ok [ { name = "disable_trigger", args = [ Number 3201 ] } ])
            , test "disable_trigger becomes TriggerDisabled" <|
                \_ ->
                    Engine.toWorldChange (Effect "disable_trigger" [ Number 3201 ])
                        |> Expect.equal (Just (TriggerDisabled 3201))
            , test "true is an error: re-enabling isn't decided yet" <|
                \_ ->
                    run "Scene.enable_trigger(MainStreet.gasOffTrigger, true)"
                        |> Expect.err
            , test "something that isn't an object is an error" <|
                \_ ->
                    run "Scene.enable_trigger(42, false)"
                        |> Expect.err
            ]
        , describe "_on_trigger(trigger, actor, entered)"
            [ test "entering runs trigger_enter with the trigger as self; a once trigger is disabled first" <|
                \_ ->
                    effectsOf "_on_trigger(MainStreet.fireHydrantTrigger, Delores, true)"
                        |> Expect.equal
                            (Ok
                                [ { name = "disable_trigger", args = [ Number 3200 ] }
                                , { name = "say_line", args = [ Number 1000, String "fireHydrantTrigger" ] }
                                ]
                            )
            , test "a missing callback does nothing" <|
                \_ ->
                    effectsOf "_on_trigger(MainStreet.gasOffTrigger, Delores, true)"
                        |> Expect.equal (Ok [])
            , test "run as a thread, as the engine does, trigger_leave can wait: nothing is said until the wait ends" <|
                \_ ->
                    let
                        isSay change =
                            case change of
                                ActorSay _ _ _ ->
                                    True

                                _ ->
                                    False

                        trigger =
                            Zak.getGlobal "MainStreet" world |> Maybe.andThen (\scene -> Zak.getField "gasOffTrigger" scene world)
                    in
                    case ( trigger, Zak.getGlobal "Delores" world ) of
                        ( Just triggerValue, Just delores ) ->
                            let
                                ( changes, started ) =
                                    Engine.startGlobalThread (Engine.sceneThreadsOwner mainStreetId) "_on_trigger" [ triggerValue, delores, Bool False ] world
                            in
                            ( List.filter isSay changes
                            , Zak.tick 1 started |> Tuple.second |> hostEffects |> List.filter (\effect -> effect.name == "say_line")
                            )
                                |> Expect.equal ( [], [ { name = "say_line", args = [ Number 1000, String "Gas off." ] } ] )

                        _ ->
                            Expect.fail "setup failed"
            ]
        ]
