module Test.Engine.Camera exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict
import Engine exposing (Actor)
import Engine.Actor as Actor
import Engine.Camera as Camera exposing (Camera)
import Expect
import Test exposing (Test, describe, test)


{-| A 320x180 camera over a long room, 3000x180: a street like MainStreet,
with round numbers.
-}
wideRoom : Camera
wideRoom =
    Camera.init 320 180 3000 180


{-| With no costume, an actor's feet are its position.
-}
noSize : Actor -> Vec2
noSize _ =
    vec2 0 0


{-| One camera `update` with a single actor (id 1000) standing at
`position`.
-}
updateWith : Vec2 -> Camera -> Camera
updateWith position camera =
    let
        actor =
            Actor.make 1000 "Delores" |> Actor.setPosition position
    in
    Camera.update noSize { actors = Dict.singleton 1000 actor, camera = camera }
        |> .camera


suite : Test
suite =
    describe "Engine.Camera"
        [ describe "at (cameraAt): parks the camera at a point, clamped to the room"
            [ test "a point in the middle of the room is the camera's centre" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 1500 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "a point near the left edge keeps the window inside the room" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 20 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            , test "a point near the right edge keeps the window inside the room" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 2990 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 2680 0)
            , test "a parked camera stays put while an actor moves" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 1500 90)
                        |> updateWith (vec2 2500 150)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "a room no bigger than the camera never pans" <|
                \_ ->
                    Camera.init 320 180 320 180
                        |> Camera.at (vec2 300 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            ]
        , describe "Follow: the actor may move within 1/6 of the camera around its centre"
            [ test "inside the margin, the camera doesn't move" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 1500 90)
                        |> Camera.setFollowMode 1000
                        |> updateWith (vec2 1540 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 1340 0)
            , test "past the margin, the centre sits exactly one margin behind her" <|
                \_ ->
                    -- margin: 320 / 6
                    wideRoom
                        |> Camera.at (vec2 1500 90)
                        |> Camera.setFollowMode 1000
                        |> updateWith (vec2 1700 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 (1700 - 320 / 6 - 160) 0)
            , test "the same on the left, and it's stable: another frame at the same spot doesn't move it" <|
                \_ ->
                    let
                        once =
                            wideRoom
                                |> Camera.at (vec2 1500 90)
                                |> Camera.setFollowMode 1000
                                |> updateWith (vec2 1200 90)
                    in
                    ( Camera.translation once, Camera.translation (updateWith (vec2 1200 90) once) )
                        |> Expect.equal ( vec2 (1200 + 320 / 6 - 160) 0, vec2 (1200 + 320 / 6 - 160) 0 )
            , test "following an actor near the room's edge stays clamped" <|
                \_ ->
                    wideRoom
                        |> Camera.at (vec2 200 90)
                        |> Camera.setFollowMode 1000
                        |> updateWith (vec2 5 90)
                        |> Camera.translation
                        |> Expect.equal (vec2 0 0)
            ]
        ]
