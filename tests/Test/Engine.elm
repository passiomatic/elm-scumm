module Test.Engine exposing (suite)

import AltMath.Vector2 as Vector2
import Color
import Engine exposing (WorldChange(..))
import Engine.Actor as Actor
import Engine.Curve as Curve
import Engine.Direction exposing (Direction(..))
import Engine.Script.System as ScriptSystem
import Engine.SceneFx as SceneFx
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak exposing (Effect(..), LogLevel(..), Value(..), World)
import Engine.Script exposing (Game)
import Engine.Script.Actor as ScriptActor


{-| A fresh world seeded with `Engine.Script.System.natives` (`_create_actor`/
`_register_global`) and `Engine.Actor.natives` (`define_actor`'s own Zak
source calls `Actor.set_hotspot` -- even a bare `define_actor(...)` call
needs the `Actor` namespace in scope), with `define_actor`/`define_scene`/
`define_object` themselves imported from `DefineHelpersFixture`'s
hand-synced mirror of `Game/ActorHelpers.zak`/`SystemHelpers.zak`
(real Zak source now, not natives -- `elm-test` can't fetch the real
files the way `Main.elm` does).
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    let
        state0 =
            (Zak.init DefineHelpersFixture.testGame (ScriptSystem.natives ++ ScriptActor.natives) |> DefineHelpersFixture.seedScenes)
    in
    DefineHelpersFixture.loadHelpers state0


{-| Runs `source` against `worldWithDefineHelpers`, returning its value
and the world. `Debug.todo` on a parse/runtime failure is fine here: every
case below is a fixed, known-good script, so a failure would be a bug in
the test itself.
-}
runWorld : String -> ( Value, World Game )
runWorld source =
    let
        state1 =
            worldWithDefineHelpers
    in
    case Zak.run source state1 of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| Same as `runWorld` -- kept as its own name since the `toWorldChange`
end-to-end tests below (which call `Actor.say_line`/`walk_to`/`shut_up`,
and, to build a fake actor argument for them, `define_actor`) already
referenced it under this name.
-}
runWorldWithActor : String -> ( Value, World Game )
runWorldWithActor source =
    runWorld source


suite : Test
suite =
    describe "Engine (ids in Zak, toWorldChange)"
        [ describe "startThread / startGlobalThread" <|
            let
                world =
                    Zak.init DefineHelpersFixture.testGame (ScriptSystem.natives ++ ScriptActor.natives)
                        |> DefineHelpersFixture.seedScenes
                        |> DefineHelpersFixture.loadHelpers
                        |> (\loaded ->
                                Zak.run
                                    """
                                    let waits = function():
                                        Debug.log("before")
                                        Thread.wait_for(1)
                                        Debug.log("after")
                                        return nil
                                    end
                                    let fails = function():
                                        return missing
                                    end
                                    """
                                    loaded
                                    |> Result.map Tuple.second
                                    |> Result.withDefault loaded
                           )
                        |> Zak.takeEffects
                        |> Tuple.second

                logs changes =
                    List.filterMap
                        (\change ->
                            case change of
                                ScriptLog _ message ->
                                    Just message

                                _ ->
                                    Nothing
                        )
                        changes
            in
            [ test "what the function queues before its first wait comes back as changes, and it waits as a thread of its owner" <|
                \_ ->
                    let
                        ( changes, started ) =
                            Engine.startGlobalThread "scene:3" "waits" [] world
                    in
                    ( logs changes, Zak.hasThreads "scene:3" started, Zak.hasThreads "game" started )
                        |> Expect.equal ( [ "before" ], True, False )
            , test "an error becomes a ScriptError, and a missing global too" <|
                \_ ->
                    let
                        isError change =
                            case change of
                                ScriptError _ ->
                                    True

                                _ ->
                                    False
                    in
                    [ Engine.startGlobalThread "game" "fails" [] world, Engine.startGlobalThread "game" "nowhere" [] world ]
                        |> List.map (Tuple.first >> List.map isError)
                        |> Expect.equal [ [ True ], [ True ] ]
            , test "the owners the engine names are distinct per scene and per actor" <|
                \_ ->
                    [ Engine.gameThreadsOwner, Engine.sceneThreadsOwner 3, Engine.sceneThreadsOwner 4, Engine.actionThreadsOwner 1000, Engine.inputOffThreadsOwner ]
                        |> Expect.equal [ "game", "scene:3", "scene:4", "action:1000", "input_off" ]
            ]
        , describe "queryField" <|
            let
                worldWith source =
                    Zak.run source (Zak.init () [])
                        |> Result.map Tuple.second
                        |> Result.withDefault (Zak.init () [])

                query world =
                    Engine.queryField "Inventory" "view" [ Number 2 ] world
                        |> Maybe.map (Result.map Tuple.first)
            in
            [ test "calls the function in the global table's field, and gives back its value" <|
                \_ ->
                    worldWith "const Inventory = { view = function(n): return n * 10 end }"
                        |> query
                        |> Expect.equal (Just (Ok (Number 20)))
            , test "without the global table, it's Nothing: the game doesn't have that part" <|
                \_ ->
                    worldWith "const Items = {}"
                        |> query
                        |> Expect.equal Nothing
            , test "a table without the field, or a field that isn't a function, is an error" <|
                \_ ->
                    [ worldWith "const Inventory = {}", worldWith "const Inventory = { view = 3 }" ]
                        |> List.map (query >> Maybe.map (Result.toMaybe >> (==) Nothing))
                        |> Expect.equal [ Just True, Just True ]
            ]
        , describe "actorId" <|
            [ test "reads back the id define_actor stamped on" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return define_actor(\"Taylor\", { health = 100 })"
                    in
                    Engine.actorId state value |> Expect.equal (Just 1000)
            , test "Nothing for a table with no id field at all -- not every table is an actor definition" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return { health = 100 }"
                    in
                    Engine.actorId state value |> Expect.equal Nothing
            , test "Nothing for a value that isn't a table at all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return 1"
                    in
                    Engine.actorId state value |> Expect.equal Nothing
            ]
        , describe "toWorldChange (pure -- a hand-built Effect, no script needed)" <|
            [ test "walk_to_position" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_position" [ Number 1000, Number 10, Number 20 ])
                        |> Expect.equal (Just (ActorWalkToPosition 1000 (Vector2.vec2 10 20) Nothing))
            , test "walk_to_position with a direction" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_position" [ Number 1000, Number 10, Number 20, String "Back" ])
                        |> Expect.equal (Just (ActorWalkToPosition 1000 (Vector2.vec2 10 20) (Just Back)))
            , test "walk_to_object" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_object" [ Number 1000, Number 3001 ])
                        |> Expect.equal (Just (ActorWalkToObject 1000 3001))
            , test "flash" <|
                \_ ->
                    Engine.toWorldChange (Effect "flash" [ String "#ffffffff", Number 0.25 ])
                        |> Expect.equal (Just (StartFx (SceneFx.flash Color.white 0.25)))
            , test "flash with a bad color" <|
                \_ ->
                    Engine.toWorldChange (Effect "flash" [ String "white", Number 0.25 ])
                        |> Expect.equal Nothing
            , test "set_ambient_light" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_ambient_light" [ Number 3, String "#97b3a5" ])
                        |> Expect.equal (Just (SceneSetAmbientLight 3 (Color.rgb255 0x97 0xB3 0xA5)))
            , test "set_ambient_light with a bad color" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_ambient_light" [ Number 3, String "green" ])
                        |> Expect.equal Nothing
            , test "enable_light" <|
                \_ ->
                    Engine.toWorldChange (Effect "enable_light" [ Number 3, Number 1, Bool False ])
                        |> Expect.equal (Just (SceneEnableLight 3 1 False))
            , test "set_scene_layer_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_scene_layer_visible" [ Number 4, Number -1, Bool True ])
                        |> Expect.equal (Just (SceneSetLayerVisible 4 -1 True))
            , test "set_scene_walkbox_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_scene_walkbox_visible" [ Number 6, String "jail_door", Bool False ])
                        |> Expect.equal (Just (SceneSetWalkboxVisible 6 "jail_door" False))
            , test "enter_scene" <|
                \_ ->
                    Engine.toWorldChange (Effect "enter_scene" [ Number 1000, Number 3000 ])
                        |> Expect.equal (Just (SceneEnterFrom 1000 3000))
            , test "place_at_position" <|
                \_ ->
                    Engine.toWorldChange (Effect "place_at_position" [ Number 1000, Number 3, Number 10, Number 20 ])
                        |> Expect.equal (Just (ActorPlaceAtPosition 1000 3 (Vector2.vec2 10 20) Nothing))
            , test "place_at_object" <|
                \_ ->
                    Engine.toWorldChange (Effect "place_at_object" [ Number 1000, Number 3, Number 3002 ])
                        |> Expect.equal (Just (ActorPlaceAtObject 1000 3 3002))
            , test "stop_walking" <|
                \_ ->
                    Engine.toWorldChange (Effect "stop_walking" [ Number 1000 ])
                        |> Expect.equal (Just (ActorStopWalking 1000))
            , test "walk_forward" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_forward" [ Number 1000, Number 50 ])
                        |> Expect.equal (Just (ActorWalkForward 1000 50))
            , test "an unrecognized name is Nothing, not an error -- nothing left running to raise one against" <|
                \_ ->
                    Engine.toWorldChange (Effect "fly_to_the_moon" [])
                        |> Expect.equal Nothing
            , test "a recognized name with the wrong argument shape is also Nothing, not a crash" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_position" [ Number 1000 ])
                        |> Expect.equal Nothing
            , test "a script's log line becomes a ScriptLog, keeping its level" <|
                \_ ->
                    Engine.toWorldChange (Log LogWarning "careful")
                        |> Expect.equal (Just (ScriptLog LogWarning "careful"))
            ]
        , describe "toWorldChange, end to end -- the one test that proves the whole bridge, not just its two halves in isolation" <|
            [ test "Actor.walk_to drains into an ActorWalkToPosition WorldChange, on its own: define_actor queues nothing" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.walk_to(taylor, { x = 10, y = 20 })
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal ([ ActorWalkToPosition 1000 (Vector2.vec2 10 20) Nothing ])
            , test "Actor.stop_walking drains into an ActorStopWalking WorldChange, on its own: define_actor queues nothing" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.stop_walking(taylor)
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal ([ ActorStopWalking 1000 ])
            , test "Actor.walk_forward drains into an ActorWalkForward WorldChange, on its own: define_actor queues nothing" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.walk_forward(taylor, 50)
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal ([ ActorWalkForward 1000 50 ])
            , test "define_actor queues nothing: the character, its layers and its hotspot are in the game at once" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor "let taylor = define_actor(\"Taylor\", { health = 100 })\nreturn taylor"

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal []
            , test "Actor.place_at drains into an ActorPlaceAtPosition WorldChange, on its own: define_actor queues nothing" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                let diner = define_scene("Diner", {})
                                Actor.place_at(taylor, diner, { x = 10, y = 20 })
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal [ ActorPlaceAtPosition 1000 3 (Vector2.vec2 10 20) Nothing ]
            ]
        ]
