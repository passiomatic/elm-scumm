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
    describe "Engine (ids in Zak)"
        [ test "the thread owners, each named in the module that uses it, are all different, per scene and per actor too" <|
            \_ ->
                [ Boot.gameThreadsOwner, Scene.sceneThreadsOwner 3, Scene.sceneThreadsOwner 4, Actor.actionThreadsOwner 1000, Game.inputOffThreadsOwner, Cutscene.cutsceneThreadsOwner, Conversation.yackThreadsOwner ]
                    |> Expect.equal [ "game", "scene:3", "scene:4", "action:1000", "input_off", "cutscene", "yack" ]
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
