module Test.Engine.Trigger exposing (suite)

{-| Triggers (`design/Triggers.md`): a trigger's own state and the
crossings the selected actor makes (`Engine.Actor`'s triggers), the
`Scene.disable_trigger`/`Scene.enable_trigger` natives, running a
trigger's `trigger_enter`/`trigger_leave` (`Actor.runCrossing`), and the
frame step that ties them together (`Game.runTriggers`).

The scene is a small stand-in for MainStreet, with the object ids
`DefineHelpersFixture.testGame` gives it, and the player in it:

  - `fireHydrantTrigger` (3200): a trigger with `trigger_enter`;
  - `gasOffTrigger` (3201): a trigger with `trigger_leave`;
  - `cricketsArea1` (3202): a trigger with no code;
  - `fireHydrant` (3203): an ordinary object that happens to have a
    `trigger_enter`.

Each zone is 20 x 20 px around its object's position.

-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId, Crossing(..))
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Rect exposing (Rect)
import Engine.Scene as Scene exposing (ObjectEntry, Scene)
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines, logged)
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


setupSource : String
setupSource =
    """
let setup = function():
    define_actor("Delores", {})
    define_scene("MainStreet", {
        fireHydrantTrigger = define_object("fireHydrantTrigger", {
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
`Actor.*`/`Scene.*` natives, and the player in MainStreet.
-}
world : World Game
world =
    let
        loaded =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives)
                |> DefineHelpersFixture.loadHelpers
                |> DefineHelpersFixture.inScene mainStreetId
    in
    case Zak.run setupSource loaded of
        Ok ( _, setUp ) ->
            setUp

        Err problem ->
            Debug.todo ("setup failed: " ++ Debug.toString problem)


{-| `world` with the player in the Diner.
-}
inDiner : World Game
inDiner =
    DefineHelpersFixture.inScene 3 world


{-| Delores walks into MainStreet.
-}
backToMainStreet : String
backToMainStreet =
    "Actor.select(Delores)\nScene.enter_from(MainStreet.fireHydrant)"


{-| MainStreet's enabled triggers in `state`, by id.
-}
enabledIn : World Game -> List ActorId
enabledIn state =
    (Zak.game state).actors
        |> Dict.values
        |> List.filter (\actor -> actor.sceneId == Just mainStreetId)
        |> List.filterMap
            (\actor ->
                case actor.kind of
                    Actor.Trigger trigger ->
                        if trigger.enabled then
                            Just actor.id

                        else
                            Nothing

                    _ ->
                        Nothing
            )


{-| Runs `source` in `world`.
-}
run : String -> Result Problem ( Value, World Game )
run source =
    Zak.run source world
        |> Result.mapError Zak.errorProblem


{-| MainStreet's enabled triggers after `source` runs in `world`, and who
says what in it.
-}
afterRun : String -> Result Problem ( List ActorId, List ( Int, String ) )
afterRun source =
    run source
        |> Result.map (\( _, state ) -> ( enabledIn state, lines state ))


mainStreetId : Int
mainStreetId =
    4


zone : Rect
zone =
    Rect -10 -10 20 20


entry : String -> Scene.ObjectKind -> Vec2 -> ObjectEntry
entry name kind position =
    ObjectEntry name kind position Nothing (Just zone) Nothing Nothing [] Nothing


mainStreet : Scene
mainStreet =
    let
        scene =
            Scene.make "MainStreet"
    in
    { scene
        | id = mainStreetId
        , objects =
            [ entry "fireHydrantTrigger" Scene.Trigger (vec2 100 100)
            , entry "gasOffTrigger" Scene.Trigger (vec2 200 100)
            , entry "cricketsArea1" Scene.Trigger (vec2 300 100)
            , entry "fireHydrant" Scene.Default (vec2 400 100)
            ]
    }


{-| The scene's objects as actors, each with its Zak table, as
`define_scene` attaches them, and its zone.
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
    mainStreet.objects
        |> List.indexedMap (\index object -> Actor.sceneObject (3200 + index) mainStreet object)
        |> List.map (\actor -> ( actor.id, { actor | zakBehavior = table actor.name } ))
        |> Dict.fromList


{-| What `Actor.crossTriggers` reports at each point of the actor's
`path`, starting from `start`.
-}
walk : List Vec2 -> Dict ActorId Actor -> List (List Crossing)
walk path start =
    List.foldl
        (\feet ( reports, current ) ->
            let
                ( crossings, next ) =
                    Actor.crossTriggers world feet mainStreetId current
            in
            ( reports ++ [ crossings ], next )
        )
        ( [], start )
        path
        |> Tuple.first


{-| The actors once the actor has stood at `feet`.
-}
after : Vec2 -> Dict ActorId Actor -> Dict ActorId Actor
after feet current =
    Actor.crossTriggers world feet mainStreetId current |> Tuple.second


{-| The actors with the one numbered `id` enabled or disabled
(`Actor.setTriggerEnabled`).
-}
switch : ActorId -> Bool -> Dict ActorId Actor -> Dict ActorId Actor
switch id enabled =
    Dict.update id (Maybe.map (Actor.setTriggerEnabled enabled))


suite : Test
suite =
    describe "Triggers"
        [ describe "Actor.crossTriggers"
            [ test "reports the triggers that have trigger_enter or trigger_leave" <|
                \_ ->
                    walk [ vec2 100 100, vec2 200 100 ] actors
                        |> Expect.equal [ [ Entered 3200 ], [ Exited 3200, Entered 3201 ] ]
            , test "leaves out a trigger with no code, and an ordinary object with a trigger_enter" <|
                \_ ->
                    walk [ vec2 300 100, vec2 400 100 ] actors
                        |> Expect.equal [ [], [] ]
            , test "an actor already inside enters on the first test" <|
                \_ ->
                    walk [ vec2 100 100 ] actors
                        |> Expect.equal [ [ Entered 3200 ] ]
            , test "enter is reported once, however long the actor stays inside" <|
                \_ ->
                    walk [ vec2 0 0, vec2 95 95, vec2 100 100, vec2 105 105 ] actors
                        |> Expect.equal [ [], [ Entered 3200 ], [], [] ]
            , test "leave is reported once, on the way out" <|
                \_ ->
                    walk [ vec2 100 100, vec2 0 0, vec2 50 50 ] actors
                        |> Expect.equal [ [ Entered 3200 ], [ Exited 3200 ], [] ]
            , test "a disabled trigger reports nothing" <|
                \_ ->
                    walk [ vec2 100 100, vec2 200 100, vec2 0 0 ] (switch 3200 False actors)
                        |> Expect.equal [ [], [ Entered 3201 ], [ Exited 3201 ] ]
            , test "only the given scene's triggers count" <|
                \_ ->
                    Actor.crossTriggers world (vec2 100 100) 3 actors
                        |> Tuple.first
                        |> Expect.equal []
            ]
        , describe "Actor.setTriggerEnabled"
            [ test "enabled again, a trigger starts with the actor outside: one standing in it enters it" <|
                \_ ->
                    walk [ vec2 100 100 ] (actors |> after (vec2 100 100) |> switch 3200 False |> switch 3200 True)
                        |> Expect.equal [ [ Entered 3200 ] ]
            , test "an enabled trigger keeps its state: enabling it again doesn't enter it twice" <|
                \_ ->
                    walk [ vec2 100 100, vec2 0 0 ] (actors |> after (vec2 100 100) |> switch 3200 True)
                        |> Expect.equal [ [], [ Exited 3200 ] ]
            , test "anything but a trigger stays as it is" <|
                \_ ->
                    Dict.get 3203 (switch 3203 False actors)
                        |> Expect.equal (Dict.get 3203 actors)
            ]
        , describe "Actor.resetTriggers"
            [ test "the scene's triggers start with the actor outside again" <|
                \_ ->
                    walk [ vec2 100 100 ] (actors |> after (vec2 100 100) |> Actor.resetTriggers mainStreetId)
                        |> Expect.equal [ [ Entered 3200 ] ]
            , test "a disabled one stays disabled" <|
                \_ ->
                    walk [ vec2 200 100 ] (actors |> switch 3201 False |> Actor.resetTriggers mainStreetId)
                        |> Expect.equal [ [] ]
            ]
        , describe "Scene.enable_trigger(trigger) / Scene.set_trigger_enabled(trigger, enabled)"
            [ test "enable_trigger enables a disabled trigger again" <|
                \_ ->
                    afterRun "Scene.disable_trigger(MainStreet.gasOffTrigger)\nScene.enable_trigger(MainStreet.gasOffTrigger)"
                        |> Expect.equal (Ok ( [ 3200, 3201, 3202 ], [] ))
            , test "set_trigger_enabled switches it both ways" <|
                \_ ->
                    ( afterRun "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, false)"
                    , afterRun "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, false)\nScene.set_trigger_enabled(MainStreet.gasOffTrigger, true)"
                    )
                        |> Expect.equal ( Ok ( [ 3200, 3202 ], [] ), Ok ( [ 3200, 3201, 3202 ], [] ) )
            , test "a trigger of another scene is switched all the same" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.gasOffTrigger)" inDiner
                        |> Result.map (Tuple.second >> enabledIn)
                        |> Expect.equal (Ok [ 3200, 3202 ])
            , test "enabled has to be a boolean" <|
                \_ ->
                    run "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, 1)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (TypeError { expected = "a boolean", got = Number 1 }))
            ]
        , describe "Scene.disable_trigger(trigger)"
            [ test "disables it at once" <|
                \_ ->
                    afterRun "Scene.disable_trigger(MainStreet.gasOffTrigger)"
                        |> Expect.equal (Ok ( [ 3200, 3202 ], [] ))
            , test "it stays disabled when its scene is entered again" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.gasOffTrigger)" inDiner
                        |> Result.andThen (\( _, state ) -> Zak.run backToMainStreet state)
                        |> Result.map (Tuple.second >> enabledIn)
                        |> Expect.equal (Ok [ 3200, 3202 ])
            , test "an object that isn't a trigger is a warning, and changes nothing" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.fireHydrant)" world
                        |> Result.map (\( _, state ) -> ( logged LogWarning state, enabledIn state ))
                        |> Expect.equal (Ok ( [ "Scene.disable_trigger: fireHydrant isn't a trigger" ], [ 3200, 3201, 3202 ] ))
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
            [ test "its enter can disable a trigger, which stays disabled" <|
                \_ ->
                    Zak.run ("MainStreet.enter = function(self, from_door):\n    Scene.disable_trigger(MainStreet.gasOffTrigger)\n    return nil\nend\n" ++ backToMainStreet) inDiner
                        |> Result.map (Tuple.second >> enabledIn)
                        |> Expect.equal (Ok [ 3200, 3202 ])
            , test "the actor starts outside its triggers: one she was in, she enters again" <|
                \_ ->
                    inDiner
                        |> Zak.updateGame (Game.updateActor 3200 (\trigger -> { trigger | kind = Actor.Trigger { enabled = True, inside = True } }))
                        |> Zak.run backToMainStreet
                        |> Result.map (\( _, state ) -> Game.findActor 3200 (Zak.game state) |> Maybe.map .kind)
                        |> Expect.equal (Ok (Just (Actor.Trigger { enabled = True, inside = False })))
            ]
        , describe "Game.runTriggers: each frame, the selected actor's crossings run" <|
            let
                -- Delores selected and standing at `feet` in the scene
                -- `sceneId`, MainStreet's objects with their zones.
                standingAt feet sceneId state =
                    state
                        |> Zak.updateGame (\g -> { g | actors = Dict.union (actorsIn state) g.actors, currentActorId = Just 1000 })
                        |> Zak.updateGame (Game.updateActor 1000 (Actor.setPosition feet >> Actor.setScene sceneId))
            in
            [ test "walking into a trigger runs its trigger_enter, once" <|
                \_ ->
                    world
                        |> standingAt (vec2 100 100) mainStreetId
                        |> Game.runTriggers
                        |> Game.runTriggers
                        |> lines
                        |> Expect.equal [ ( 1000, "fireHydrantTrigger" ) ]
            , test "not in the scene on screen, she crosses nothing" <|
                \_ ->
                    world
                        |> standingAt (vec2 100 100) 3
                        |> Game.runTriggers
                        |> lines
                        |> Expect.equal []
            ]
        , describe "Actor.runCrossing: the trigger's own trigger_enter / trigger_leave" <|
            let
                cross crossing =
                    case Dict.get 1000 (Zak.game world).actors of
                        Just delores ->
                            Actor.runCrossing mainStreetId (Dict.union actors (Zak.game world).actors) delores crossing world

                        Nothing ->
                            Debug.todo "no Delores"
            in
            [ test "walking in runs trigger_enter, with the trigger as self and the actor as its argument" <|
                \_ ->
                    lines (cross (Entered 3200))
                        |> Expect.equal [ ( 1000, "fireHydrantTrigger" ) ]
            , test "a trigger without the hook does nothing" <|
                \_ ->
                    ( cross (Entered 3201) == world, cross (Exited 3200) == world )
                        |> Expect.equal ( True, True )
            , test "it runs as a thread the scene owns: trigger_leave can wait, and nothing is said until the wait ends" <|
                \_ ->
                    let
                        started =
                            cross (Exited 3201)
                    in
                    ( ( lines started, Zak.hasThreads (Scene.sceneThreadsOwner mainStreetId) started )
                    , Zak.tick 1 started |> Tuple.second |> lines
                    )
                        |> Expect.equal ( ( [], True ), [ ( 1000, "Gas off." ) ] )
            ]
        ]
