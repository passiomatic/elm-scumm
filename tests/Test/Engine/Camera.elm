module Test.Engine.Camera exposing (suite)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Dict
import Engine.Actor as Actor exposing (Actor)
import Engine.Camera as Camera exposing (Camera)
import Expect
import Settings
import Test exposing (Test, describe, test)


{-| A 320x180 camera over a long scene, 3000x180: a street like MainStreet,
with round numbers.
-}
wideScene : Camera
wideScene =
    Camera.init { pixelScale = 4, size = vec2 3000 180 }


{-| With no costume, an actor's feet are its position.
-}
noSize : Actor -> Vec2
noSize _ =
    vec2 0 0


{-| One camera `update` of `dt` seconds, with a single actor (id 1000)
standing at `position`.
-}
updateFor : Float -> Vec2 -> Camera -> Camera
updateFor dt position camera =
    let
        actor =
            Actor.character 1000 "Delores" |> Actor.setPosition position
    in
    Camera.update dt noSize { actors = Dict.singleton 1000 actor, camera = camera }
        |> .camera


{-| One 60 fps frame.
-}
updateWith : Vec2 -> Camera -> Camera
updateWith =
    updateFor (1 / 60)


suite : Test
suite =
    describe "Engine.Camera"
        [ describe "at (cameraAt): parks the camera at a point, clamped to the scene"
            [ test "a point in the middle of the scene is the camera's center" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "a point near the left edge keeps the window inside the scene" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 20 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            , test "a point near the right edge keeps the window inside the scene" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 2990 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 2680 0)
            , test "a parked camera stays put while an actor moves" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> updateWith (vec2 2500 150)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "a scene no bigger than the camera never pans" <|
                \_ ->
                    Camera.init { pixelScale = 4, size = vec2 320 180 }
                        |> Camera.at (vec2 300 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            ]
        , describe "Follow: the actor may move within 1/6 of the camera around its center, which eases toward her"
            [ test "inside the margin, the center moves by her distance times the follow rate (3.85 per second) times dt" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.follow 1000
                        |> updateFor 0.1 (vec2 1540 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 (1340 + 40 * 3.85 * 0.1) 0)
            , test "at 60 fps, a 40 px gap is down to about a third after 0.26 s, as in DeloresDev" <|
                \_ ->
                    let
                        after =
                            List.foldl (\_ camera -> updateWith (vec2 1540 90) camera)
                                (wideScene |> Camera.at (vec2 1500 90) |> Camera.follow 1000)
                                (List.range 1 16)

                        gap =
                            1540 - ((Camera.translation after).x + 160)
                    in
                    ( gap > 13, gap < 16 )
                        |> Expect.equal ( True, True )
            , test "it never passes her, however long the frame" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.follow 1000
                        |> updateFor 1 (vec2 1540 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 1380 0)
            , test "once she stops, it settles within a pixel of her feet, vertically too, and stops there" <|
                \_ ->
                    let
                        tall =
                            Camera.init { pixelScale = 4, size = vec2 3000 300 }
                                |> Camera.at (vec2 1500 150)
                                |> Camera.follow 1000

                        settled =
                            List.foldl (\_ camera -> updateWith (vec2 1540 120) camera) tall (List.range 1 600)

                        -- Half the view: the game's screen at pixelScale 4.
                        center =
                            Vector2.add (Camera.translation settled) (vec2 (Settings.screenWidth / 8) (Settings.screenHeight / 8))
                    in
                    ( ( abs (center.x - 1540) < 1, abs (center.y - 120) < 1 )
                    , Camera.translation (updateWith (vec2 1540 120) settled) == Camera.translation settled
                    )
                        |> Expect.equal ( ( True, True ), True )
            , test "closer than a pixel, it doesn't move at all" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.follow 1000
                        |> updateFor 0.5 (vec2 1500.8 90.9)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "past the margin, the center sits exactly one margin behind her" <|
                \_ ->
                    -- margin: 320 / 6
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.follow 1000
                        |> updateWith (vec2 1700 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 (1700 - 320 / 6 - 160) 0)
            , test "the same on the left" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 1500 90)
                        |> Camera.follow 1000
                        |> updateWith (vec2 1200 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 (1200 + 320 / 6 - 160) 0)
            , test "following an actor near the scene's edge stays clamped" <|
                \_ ->
                    wideScene
                        |> Camera.at (vec2 200 90)
                        |> Camera.follow 1000
                        |> updateWith (vec2 5 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            ]
        ]
