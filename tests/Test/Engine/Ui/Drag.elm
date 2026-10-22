module Test.Engine.Ui.Drag exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import Engine.Ui.Drag as Drag exposing (Release(..))
import Expect
import Test exposing (Test, describe, test)


{-| Presses `"camera"` at (100, 100), moves through `path`, and lets go.
-}
pressMoveRelease : List Vec2 -> Release String
pressMoveRelease path =
    List.foldl Drag.move (Drag.press "camera" (vec2 100 100)) path
        |> Drag.release


suite : Test
suite =
    describe "Engine.Ui.Drag"
        [ test "a press let go where it started is a click" <|
            \_ ->
                pressMoveRelease []
                    |> Expect.equal (Clicked "camera")
        , test "moving no further than the threshold is still a click" <|
            \_ ->
                pressMoveRelease [ vec2 103 102, vec2 100 (100 + Drag.threshold) ]
                    |> Expect.equal (Clicked "camera")
        , test "moving further than the threshold makes it a drag, dropped where the mouse last was" <|
            \_ ->
                pressMoveRelease [ vec2 110 100, vec2 300 250 ]
                    |> Expect.equal (Dropped "camera" (vec2 300 250))
        , test "a drag stays a drag even when it comes back to where it started" <|
            \_ ->
                pressMoveRelease [ vec2 110 100, vec2 100 100 ]
                    |> Expect.equal (Dropped "camera" (vec2 100 100))
        , test "dragged: nothing while pressed, then the item and the mouse while dragging" <|
            \_ ->
                let
                    pressed =
                        Drag.press "camera" (vec2 100 100)
                in
                ( Drag.dragged pressed, Drag.dragged (Drag.move (vec2 150 120) pressed) )
                    |> Expect.equal ( Nothing, Just ( "camera", vec2 150 120 ) )
        , test "with no press, moving does nothing and letting go is no release" <|
            \_ ->
                Drag.none
                    |> Drag.move (vec2 300 300)
                    |> (\drag -> ( Drag.dragged drag, Drag.release drag ))
                    |> Expect.equal ( Nothing, NoRelease )
        ]
