module Test.Engine.Trigger exposing (suite)

{-| Triggers (`design/Triggers.md`): arming and crossing detection
(`Engine.Trigger`), the `Scene.disable_trigger` native, and the Zak-side
dispatch (`_on_trigger`, `Delores/SystemHelpers.zak`).

The scene is a small stand-in for MainStreet, with the object ids
`DefineHelpersFixture.seedScenes` gives it, and the player in it:
  - `fireHydrantTrigger` (3200): a trigger with `trigger_enter` and `once`;
  - `gasOffTrigger` (3201): a trigger with `trigger_leave`;
  - `cricketsArea1` (3202): a trigger with no code;
  - `fireHydrant` (3203): an ordinary object that happens to have a
    `trigger_enter`.

Each zone is 20 x 20 px around its object's position.
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (ActorId)
import Engine.Actor as Actor exposing (Actor)
import Engine.Game exposing (Game)
import Engine.Natives.System as SystemNatives
import Engine.Rect exposing (Rect)
import Engine.Scene as Scene exposing (ObjectEntry, ObjectKind(..), Scene)
import Engine.Trigger as Trigger exposing (Crossing(..), Triggers)
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines)
import Zak exposing (Problem(..), Value(..), World)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Sound as Sound
import List.Zipper as Zipper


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


{-| The world after `setupSource`, with the helpers loaded and the
`Actor.*`/`Scene.*` natives, and the player in MainStreet with its
triggers armed in the game, as entering it arms them.
-}
world : World Game
world =
    let
        loaded =
            Zak.init DefineHelpersFixture.testGame (SystemNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives)
                |> DefineHelpersFixture.seedScenes
                |> DefineHelpersFixture.loadHelpers
                |> DefineHelpersFixture.inScene mainStreetId
    in
    case Zak.run setupSource loaded of
        Ok ( _, setUp ) ->
            Zak.updateGame (\g -> { g | triggers = Trigger.arm setUp mainStreet (actorsIn setUp) }) setUp

        Err problem ->
            Debug.todo ("setup failed: " ++ Debug.toString problem)


{-| `world` with the player in the Diner and nothing armed, MainStreet in
the game as it's loaded, its trigger objects included.
-}
inDiner : World Game
inDiner =
    let
        loaded scene =
            if scene.id == mainStreetId then
                { mainStreet | zakBehavior = scene.zakBehavior }

            else
                scene
    in
    world
        |> DefineHelpersFixture.inScene 3
        |> Zak.updateGame (\g -> { g | triggers = Trigger.none, scenes = Zipper.map loaded g.scenes })


{-| Runs `source` in `world`.
-}
run : String -> Result Problem ( Value, World Game )
run source =
    Zak.run source world
        |> Result.mapError Zak.errorProblem


{-| The triggers still armed in the game after `source` (those an actor
walking into each zone in turn enters), and who says what in it.
-}
afterRun : String -> Result Problem ( List ActorId, List ( Int, String ) )
afterRun source =
    run source
        |> Result.map (\( _, state ) -> ( stillArmed (Zak.game state).triggers, lines state ))


stillArmed : Triggers -> List ActorId
stillArmed triggers =
    walk [ vec2 0 0, vec2 100 100, vec2 0 0, vec2 200 100, vec2 0 0, vec2 300 100, vec2 0 0, vec2 400 100 ] triggers
        |> List.concat
        |> List.filterMap
            (\crossing ->
                case crossing of
                    Entered id ->
                        Just id

                    Left _ ->
                        Nothing
            )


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
`define_scene` attaches them (`_attach_scene`), and its zone.
-}
actors : Dict ActorId Actor
actors =
    actorsIn world


actorsIn : World Game -> Dict ActorId Actor
actorsIn state =
    let
        table name =
            Zak.getGlobal "MainStreet" state
                |> Maybe.andThen (\scene -> Zak.getField name scene state)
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
        , describe "Scene.disable_trigger(trigger)"
            [ test "disables it in the game at once" <|
                \_ ->
                    afterRun "Scene.disable_trigger(MainStreet.gasOffTrigger)"
                        |> Expect.equal (Ok ( [ 3200 ], [] ))
            , test "it takes the trigger only" <|
                \_ ->
                    run "Scene.disable_trigger(MainStreet.gasOffTrigger, false)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 2 }))
            , test "something that isn't an object is an error" <|
                \_ ->
                    run "Scene.disable_trigger(42)"
                        |> Expect.err
            , test "an object the game doesn't have is an error" <|
                \_ ->
                    run "Scene.disable_trigger({ _id = 3999 })"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (Problem "the game has no actor with id 3999"))
            ]
        , describe "Entering a scene (Scene.enter_from)"
            [ test "arms its triggers before its enter: one enter disables stays disabled" <|
                \_ ->
                    Zak.run "MainStreet.enter = function(self, from_door):\n    Scene.disable_trigger(MainStreet.gasOffTrigger)\n    return nil\nend\nActor.select(Delores)\nScene.enter_from(MainStreet.fireHydrant)" inDiner
                        |> Result.map (\( _, state ) -> stillArmed (Zak.game state).triggers)
                        |> Expect.equal (Ok [ 3200 ])
            ]
        , describe "_on_trigger(trigger, actor, entered)"
            [ test "entering runs trigger_enter with the trigger as self; a once trigger is disabled first" <|
                \_ ->
                    afterRun "_on_trigger(MainStreet.fireHydrantTrigger, Delores, true)"
                        |> Expect.equal (Ok ( [ 3201 ], [ ( 1000, "fireHydrantTrigger" ) ] ))
            , test "a missing callback does nothing" <|
                \_ ->
                    afterRun "_on_trigger(MainStreet.gasOffTrigger, Delores, true)"
                        |> Expect.equal (Ok ( [ 3200, 3201 ], [] ))
            , test "run as a thread, as the engine does, trigger_leave can wait: nothing is said until the wait ends" <|
                \_ ->
                    let
                        trigger =
                            Zak.getGlobal "MainStreet" world |> Maybe.andThen (\scene -> Zak.getField "gasOffTrigger" scene world)
                    in
                    case ( trigger, Zak.getGlobal "Delores" world ) of
                        ( Just triggerValue, Just delores ) ->
                            let
                                started =
                                    Engine.startGlobalThread (Engine.sceneThreadsOwner mainStreetId) "_on_trigger" [ triggerValue, delores, Bool False ] world
                            in
                            ( lines started, Zak.tick 1 started |> Tuple.second |> lines )
                                |> Expect.equal ( [], [ ( 1000, "Gas off." ) ] )

                        _ ->
                            Expect.fail "setup failed"
            ]
        ]
