module Test.Engine.Game exposing (suite)

{-| The frame (`Game.step`): how long it lasts, and the order its parts
run in where the scripts can tell.
-}

import AltMath.Vector2 exposing (vec2)
import Engine.Actor as Actor
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Thread as ThreadNatives
import Expect
import List.Zipper as Zipper
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines)
import Time
import Zak exposing (World)


{-| Hero, the first character (id 1000), standing at (100, 100) in the
scene on screen, saying "Here." on every arrival
(`Game.on_actor_arrived`), and sent walking `distance` pixels to the
right.
-}
walking : Float -> World Game
walking distance =
    let
        source =
            """
Actor.define("Hero", {})
Game.on_actor_arrived = fn(actor):
    Actor.say_line(actor, "Here.")
end
"""

        walk =
            "Actor.walk_to(Hero, { x = " ++ String.fromFloat (100 + distance) ++ ", y = 100 })"

        run script world =
            case Zak.run script world of
                Ok ( _, ran ) ->
                    ran

                Err error ->
                    Debug.todo (Zak.errorToString script error)

        defined =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ ThreadNatives.natives)
                |> run source

        sceneId =
            (Zipper.current (Zak.game defined).scenes).id
    in
    defined
        |> Zak.updateGame (Game.updateActor 1000 (Actor.setScene sceneId >> Actor.setPosition (vec2 100 100)))
        |> run walk


{-| One frame starting `millis` after the game's clock started (its
`lastFrameTime` is 0).
-}
stepAt : Int -> World Game -> World Game
stepAt millis world =
    Game.step (Time.millisToPosix millis) world |> Tuple.second


isWalking : World Game -> Bool
isWalking world =
    Game.findActor 1000 (Zak.game world) |> Maybe.map Actor.isWalking |> Maybe.withDefault False


suite : Test
suite =
    describe "Game.step"
        [ test "a frame lasts at most 1/15 s, however long the game was away" <|
            \_ ->
                walking 0
                    |> stepAt 10000
                    |> Zak.game
                    |> .gameTime
                    |> Expect.within (Expect.Absolute 1.0e-9) (1 / 15)
        , test "a walk that ends runs Game.on_actor_arrived on that same frame" <|
            \_ ->
                walking 3
                    |> stepAt 50
                    |> (\world -> ( isWalking world, lines world ))
                    |> Expect.equal ( False, [ ( 1000, "Here." ) ] )
        , test "a walk still under way hasn't arrived" <|
            \_ ->
                walking 20
                    |> stepAt 50
                    |> (\world -> ( isWalking world, lines world ))
                    |> Expect.equal ( True, [] )
        ]
