module Test.Engine.Shaders exposing (suite)

import Color
import Engine.Helpers exposing (stringToColor)
import Engine.Shaders exposing (ambientVec3)
import Expect
import Math.Vector3 as V3
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Shaders.ambientVec3" <|
        [ test "pure white -- Scene.make's own default -- converts to (1,1,1), a no-op tint" <|
            \_ ->
                ambientVec3 Color.white
                    |> V3.toRecord
                    |> Expect.equal { x = 1, y = 1, z = 1 }
        , test "Diner's own real, authored ambientLight (#cc9c7eff) converts each channel to byte/255, alpha dropped" <|
            \_ ->
                ambientVec3 (stringToColor "#cc9c7eff")
                    |> V3.toRecord
                    |> Expect.equal { x = 204 / 255, y = 156 / 255, z = 126 / 255 }
        ]
