module Test.Engine exposing (suite)

import AltMath.Vector2 as Vector2
import Engine
import Engine.Actor as Actor
import Engine.Boot as Boot
import Engine.Conversation as Conversation
import Engine.Cutscene as Cutscene
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Scene as Scene
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (logged)
import Zak exposing (Effect(..), LogLevel(..), Value(..), World)


{-| A fresh world seeded with `Engine.Natives.Game.natives` (`_create_actor`/
`_register_global`) and `Engine.Actor.natives` (`define_actor`'s own Zak
source calls `Actor.set_hotspot` -- even a bare `define_actor(...)` call
needs the `Actor` namespace in scope), with `define_actor`/`define_scene`/
`define_object` themselves imported from `DefineHelpersFixture`'s
hand-synced mirror of `Shared/ActorHelpers.zak`/`SystemHelpers.zak`
(real Zak source now, not natives -- `elm-test` can't fetch the real
files the way `Main.elm` does).
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    let
        state0 =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives)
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


{-| Same as `runWorld`, for the tests below that define an actor.
-}
runWorldWithActor : String -> ( Value, World Game )
runWorldWithActor source =
    runWorld source


suite : Test
suite =
    describe "Engine (ids in Zak, calling Zak)"
        [ describe "startThread / startGlobalThread / startHandler" <|
            let
                world =
                    Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives)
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
                                    Game.on_waiting = waits
                                    """
                                    loaded
                                    |> Result.map Tuple.second
                                    |> Result.withDefault loaded
                           )
                        |> Zak.takeEffects
                        |> Tuple.second
            in
            [ test "what the function logs before its first wait is in the world, and it waits as a thread of its owner" <|
                \_ ->
                    let
                        started =
                            Engine.startGlobalThread "scene:3" "waits" [] world
                    in
                    ( logged LogPrint started, Zak.hasThreads "scene:3" started, Zak.hasThreads "game" started )
                        |> Expect.equal ( [ "before" ], True, False )
            , test "an error is logged as one, and a missing global too" <|
                \_ ->
                    [ Engine.startGlobalThread "game" "fails" [] world, Engine.startGlobalThread "game" "nowhere" [] world ]
                        |> List.map (logged LogError >> List.length)
                        |> Expect.equal [ 1, 1 ]
            , test "startHandler starts the game's handler as a thread of its owner, and one the game didn't set changes nothing" <|
                \_ ->
                    let
                        started =
                            Engine.startHandler "scene:3" "Game" "on_waiting" [] world
                    in
                    ( ( logged LogPrint started, Zak.hasThreads "scene:3" started )
                    , Engine.startHandler "scene:3" "Game" "on_nothing" [] world == world
                    )
                        |> Expect.equal ( ( [ "before" ], True ), True )
            , test "the thread owners, each named in the module that uses it, are all different, per scene and per actor too" <|
                \_ ->
                    [ Boot.gameThreadsOwner, Scene.sceneThreadsOwner 3, Scene.sceneThreadsOwner 4, Actor.actionThreadsOwner 1000, Game.inputOffThreadsOwner, Cutscene.cutsceneThreadsOwner, Conversation.yackThreadsOwner ]
                        |> Expect.equal [ "game", "scene:3", "scene:4", "action:1000", "input_off", "cutscene", "yack" ]
            ]
        , describe "queryField" <|
            let
                worldWith source =
                    Zak.run source (Zak.init () [])
                        |> Result.map Tuple.second
                        |> Result.withDefault (Zak.init () [])

                query world =
                    Engine.queryField "Inventory" "items" [ Number 2 ] world
                        |> Maybe.map (Result.map Tuple.first)
            in
            [ test "calls the function in the global table's field, and gives back its value" <|
                \_ ->
                    worldWith "const Inventory = { items = function(n): return n * 10 end }"
                        |> query
                        |> Expect.equal (Just (Ok (Number 20)))
            , test "without the table or the field, it's Nothing: the game doesn't have that part" <|
                \_ ->
                    [ worldWith "const Items = {}", worldWith "const Inventory = {}" ]
                        |> List.map query
                        |> Expect.equal [ Nothing, Nothing ]
            , test "a field that isn't a function is an error" <|
                \_ ->
                    worldWith "const Inventory = { items = 3 }"
                        |> query
                        |> Maybe.map (Result.toMaybe >> (==) Nothing)
                        |> Expect.equal (Just True)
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
        , describe "natives act on the game: nothing queued" <|
            [ test "define_actor queues nothing: the character, its layers and its hotspot are in the game at once" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor "let taylor = define_actor(\"Taylor\", { health = 100 })\nreturn taylor"

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    effects
                        |> Expect.equal []
            ]
        ]
