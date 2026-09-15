module Test.Engine.Direction exposing (suite)

import Engine.Direction as Direction exposing (Direction(..))
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Direction"
        [ describe "fromString / name -- the real, reusable Zak-facing encoding bridge (Engine.Actor.faceNative/usePositionNative's own doc)" <|
            [ test "fromString (name d) == Just d for every real direction" <|
                \_ ->
                    Direction.directions
                        |> List.map (\d -> Direction.fromString (Direction.name d))
                        |> Expect.equal (List.map Just Direction.directions)
            , test "fromString on garbage input is Nothing, not a crash" <|
                \_ ->
                    Direction.fromString "Sideways"
                        |> Expect.equal Nothing
            , test "fromString is case-sensitive -- lowercase isn't accepted, matching name's own capitalized vocabulary exactly" <|
                \_ ->
                    Direction.fromString "front"
                        |> Expect.equal Nothing
            ]
        ]
