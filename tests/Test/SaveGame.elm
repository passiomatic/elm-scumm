module Test.SaveGame exposing (suite)

import Engine.Actor as Actor
import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.Direction exposing (Direction(..))
import Engine.Scene as Scene
import Expect
import Engine.Geometry as Geometry
import List.Zipper as Zipper
import SaveGame
import Test exposing (Test, describe, test)
import Zak.Internal.Runtime exposing (Value(..))


{-| An `ActorState`-shaped record literal. `SaveGame` doesn't expose the
`ActorState` type itself, but it's a plain type alias for a record, so a
structurally matching literal is accepted anywhere `SaveGame.applyState`
expects one -- no need to import the alias name.
-}
sampleState id =
    { id = id
    , name = "Renamed"
    , position = vec2 5 5
    , anchor = vec2 0 0
    , direction = Back
    , hotspot = Geometry.rectZero
    , usePosition = vec2 0 0
    , useDirection = Right
    , interactive = True
    , roomId = Just 5
    }


emptySaveGame =
    { schemaVersion = 0, actors = Dict.empty, currentRoomId = "TestRoom", thumbnailUrl = "" }


emptyModel =
    { rooms = Zipper.singleton (Scene.make "TestRoom"), actors = Dict.empty }


suite : Test
suite =
    describe "SaveGame"
        [ describe "applyState"
            [ test "overlays every ActorState field, leaving the template's zakBehavior/motors untouched" <|
                \_ ->
                    let
                        template =
                            Actor.make 1003 "Bear"
                                |> Actor.setZakBehavior VNil
                                |> Actor.walkTo (vec2 0 0) [] (vec2 1 1) Nothing

                        state =
                            sampleState 1003

                        result =
                            SaveGame.applyState state template
                    in
                    Expect.all
                        [ \_ -> result.name |> Expect.equal "Renamed"
                        , \_ -> result.position |> Expect.equal (vec2 5 5)
                        , \_ -> result.direction |> Expect.equal Back
                        , \_ -> result.roomId |> Expect.equal (Just 5)
                        , \_ -> result.zakBehavior |> Expect.equal template.zakBehavior
                        , \_ -> result.motors |> Expect.equal template.motors
                        ]
                        ()
            ]
        , describe "restore"
            [ test "an id present in both templates and the save is overlaid with the saved state" <|
                \_ ->
                    let
                        template =
                            Actor.make 1003 "Bear"

                        saveGame =
                            { emptySaveGame | actors = Dict.singleton 1003 (sampleState 1003) }

                        result =
                            SaveGame.restore (Dict.singleton 1003 template) saveGame emptyModel
                    in
                    case Dict.get 1003 result.actors of
                        Just actor ->
                            actor.position |> Expect.equal (vec2 5 5)

                        Nothing ->
                            Expect.fail "expected the Bear actor to survive restore"
            , test "an id only in templates (no save entry) is used as-is, unchanged" <|
                \_ ->
                    let
                        template =
                            Actor.make 1004 "Note" |> Actor.setPosition (vec2 9 9)

                        result =
                            SaveGame.restore (Dict.singleton 1004 template) emptySaveGame emptyModel
                    in
                    case Dict.get 1004 result.actors of
                        Just actor ->
                            actor.position |> Expect.equal (vec2 9 9)

                        Nothing ->
                            Expect.fail "expected the template-only Note actor to survive restore untouched"
            , test "an id only in the save (no matching template) is dropped" <|
                \_ ->
                    let
                        saveGame =
                            { emptySaveGame | actors = Dict.singleton 1005 (sampleState 1005) }

                        result =
                            SaveGame.restore Dict.empty saveGame emptyModel
                    in
                    Dict.get 1005 result.actors |> Expect.equal Nothing
            ]
        ]
