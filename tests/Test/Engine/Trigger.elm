module Test.Engine.Trigger exposing (suite)

{-| Triggers (`design/Triggers.md`): arming and crossing detection
(`Engine.Trigger`), the `Scene.disable_trigger`/`Scene.enable_trigger`
natives, and running a
trigger's `trigger_enter`/`trigger_leave` (`Trigger.runCrossing`).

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
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Rect exposing (Rect)
import Engine.Scene as Scene exposing (ObjectEntry, ObjectKind(..), Scene)
import Engine.Sound as Sound
import Engine.Trigger as Trigger exposing (Crossing(..), Triggers)
import Expect
import List.Zipper as Zipper
import Set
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
`Actor.*`/`Scene.*` natives, and the player in MainStreet with its
triggers armed in the game, as entering it arms them.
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
            Zak.updateGame (\g -> { g | triggers = Trigger.arm setUp mainStreet (actorsIn setUp) }) setUp

        Err problem ->
            Debug.todo ("setup failed: " ++ Debug.toString problem)


{-| `world` with MainStreet in the game as it's loaded, its trigger
objects included, which enabling a trigger looks up.
-}
withSceneData : World Game
withSceneData =
    let
        withObjects scene =
            if scene.id == mainStreetId then
                { mainStreet | zakBehavior = scene.zakBehavior }

            else
                scene
    in
    world
        |> Zak.updateGame (\g -> { g | scenes = Zipper.map withObjects g.scenes })
        |> DefineHelpersFixture.inScene mainStreetId


{-| `withSceneData` with the player in the Diner and nothing armed.
-}
inDiner : World Game
inDiner =
    withSceneData
        |> DefineHelpersFixture.inScene 3
        |> Zak.updateGame (\g -> { g | triggers = Trigger.none })


{-| `state` with the player gone to the Diner, and MainStreet's triggers
dropped, as leaving it drops them.
-}
toDiner : World Game -> World Game
toDiner state =
    state
        |> DefineHelpersFixture.inScene 3
        |> Zak.updateGame (\g -> { g | triggers = Trigger.none })


{-| Delores walks into MainStreet, which arms its triggers.
-}
backToMainStreet : String
backToMainStreet =
    "Actor.select(Delores)\nScene.enter_from(MainStreet.fireHydrant)"


{-| The triggers MainStreet has disabled in `state`.
-}
disabledIn : World Game -> List String
disabledIn state =
    (Zak.game state).scenes
        |> Zipper.toList
        |> List.filter (\scene -> scene.id == mainStreetId)
        |> List.concatMap (.disabledTriggers >> Set.toList)


{-| Runs `source` in `world`.
-}
run : String -> Result Problem ( Value, World Game )
run source =
    Zak.run source world
        |> Result.mapError Zak.errorProblem


{-| The triggers still armed in the game after `source` runs in
`withSceneData`
(those an actor walking into each zone in turn enters), and who says what
in it.
-}
afterRun : String -> Result Problem ( List ActorId, List ( Int, String ) )
afterRun source =
    Zak.run source withSceneData
        |> Result.mapError Zak.errorProblem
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
    mainStreet.objects
        |> List.indexedMap (\index object -> Actor.sceneObject (3200 + index) mainStreet object)
        |> List.map (\actor -> ( actor.id, { actor | zakBehavior = table actor.name } ))
        |> Dict.fromList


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


{-| `Trigger.enable` on the object with this id.
-}
enable : ActorId -> Triggers -> Triggers
enable id triggers =
    case Dict.get id actors of
        Just trigger ->
            Trigger.enable world mainStreet trigger triggers

        Nothing ->
            Debug.todo ("no actor " ++ String.fromInt id)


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
            , test "leaves out a trigger its scene has disabled" <|
                \_ ->
                    walk [ vec2 100 100, vec2 200 100 ] (Trigger.arm world { mainStreet | disabledTriggers = Set.singleton "gasOffTrigger" } actors)
                        |> Expect.equal [ [ Entered 3200 ], [ Left 3200 ] ]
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
        , describe "Trigger.enable"
            [ test "arms a disabled trigger again, with the actor outside: one standing in it enters it" <|
                \_ ->
                    walk [ vec2 100 100 ] (armed |> Trigger.disable 3200 |> enable 3200)
                        |> Expect.equal [ [ Entered 3200 ] ]
            , test "an armed trigger keeps its state: enabling it again doesn't enter it twice" <|
                \_ ->
                    let
                        ( _, inside ) =
                            Trigger.update (vec2 100 100) actors armed
                    in
                    walk [ vec2 100 100, vec2 0 0 ] (enable 3200 inside)
                        |> Expect.equal [ [], [ Left 3200 ] ]
            , test "one arm leaves out stays out: a trigger with no code, an ordinary object" <|
                \_ ->
                    walk [ vec2 300 100, vec2 400 100 ] (armed |> enable 3202 |> enable 3203)
                        |> Expect.equal [ [], [] ]
            ]
        , describe "Scene.enable_trigger(trigger) / Scene.set_trigger_enabled(trigger, enabled)"
            [ test "enable_trigger arms a disabled trigger again" <|
                \_ ->
                    afterRun "Scene.disable_trigger(MainStreet.gasOffTrigger)\nScene.enable_trigger(MainStreet.gasOffTrigger)"
                        |> Expect.equal (Ok ( [ 3200, 3201 ], [] ))
            , test "set_trigger_enabled switches it both ways" <|
                \_ ->
                    ( afterRun "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, false)"
                    , afterRun "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, false)\nScene.set_trigger_enabled(MainStreet.gasOffTrigger, true)"
                    )
                        |> Expect.equal ( Ok ( [ 3200 ], [] ), Ok ( [ 3200, 3201 ], [] ) )
            , test "a trigger of another scene isn't armed" <|
                \_ ->
                    Zak.run "Scene.enable_trigger(MainStreet.gasOffTrigger)" inDiner
                        |> Result.map (\( _, state ) -> stillArmed (Zak.game state).triggers)
                        |> Expect.equal (Ok [])
            , test "a trigger enabled from another scene is armed when its scene is entered" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.gasOffTrigger)" withSceneData
                        |> Result.andThen (\( _, state ) -> Zak.run ("Scene.enable_trigger(MainStreet.gasOffTrigger)\n" ++ backToMainStreet) (toDiner state))
                        |> Result.map (\( _, state ) -> ( stillArmed (Zak.game state).triggers, disabledIn state ))
                        |> Expect.equal (Ok ( [ 3200, 3201 ], [] ))
            , test "enabled has to be a boolean" <|
                \_ ->
                    run "Scene.set_trigger_enabled(MainStreet.gasOffTrigger, 1)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (TypeError { expected = "a boolean", got = Number 1 }))
            ]
        , describe "Scene.disable_trigger(trigger)"
            [ test "disables it in the game at once" <|
                \_ ->
                    afterRun "Scene.disable_trigger(MainStreet.gasOffTrigger)"
                        |> Expect.equal (Ok ( [ 3200 ], [] ))
            , test "it stays disabled when its scene is entered again" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.gasOffTrigger)" withSceneData
                        |> Result.andThen (\( _, state ) -> Zak.run backToMainStreet (toDiner state))
                        |> Result.map (\( _, state ) -> ( stillArmed (Zak.game state).triggers, disabledIn state ))
                        |> Expect.equal (Ok ( [ 3200 ], [ "gasOffTrigger" ] ))
            , test "one disabled from another scene isn't armed when its scene is entered" <|
                \_ ->
                    Zak.run ("Scene.disable_trigger(MainStreet.gasOffTrigger)\n" ++ backToMainStreet) inDiner
                        |> Result.map (\( _, state ) -> stillArmed (Zak.game state).triggers)
                        |> Expect.equal (Ok [ 3200 ])
            , test "an object that isn't one of its scene's triggers is a warning, and changes nothing" <|
                \_ ->
                    Zak.run "Scene.disable_trigger(MainStreet.fireHydrant)" withSceneData
                        |> Result.map (\( _, state ) -> ( logged LogWarning state, disabledIn state ))
                        |> Expect.equal (Ok ( [ "Scene.disable_trigger: MainStreet has no trigger named \"fireHydrant\"" ], [] ))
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
        , describe "Trigger.runCrossing: the trigger's own trigger_enter / trigger_leave" <|
            let
                cross crossing =
                    case Dict.get 1000 (Zak.game world).actors of
                        Just delores ->
                            Trigger.runCrossing mainStreetId (Dict.union actors (Zak.game world).actors) delores crossing world

                        Nothing ->
                            Debug.todo "no Delores"
            in
            [ test "walking in runs trigger_enter, with the trigger as self and the actor as its argument" <|
                \_ ->
                    lines (cross (Entered 3200))
                        |> Expect.equal [ ( 1000, "fireHydrantTrigger" ) ]
            , test "a trigger without the hook does nothing" <|
                \_ ->
                    ( cross (Entered 3201) == world, cross (Left 3200) == world )
                        |> Expect.equal ( True, True )
            , test "it runs as a thread the scene owns: trigger_leave can wait, and nothing is said until the wait ends" <|
                \_ ->
                    let
                        started =
                            cross (Left 3201)
                    in
                    ( ( lines started, Zak.hasThreads (Scene.sceneThreadsOwner mainStreetId) started )
                    , Zak.tick 1 started |> Tuple.second |> lines
                    )
                        |> Expect.equal ( ( [], True ), [ ( 1000, "Gas off." ) ] )
            ]
        ]
