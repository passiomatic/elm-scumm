module Test.SaveGame exposing (suite)

import Actor
import AltMath.Vector2 exposing (vec2)
import Color
import Dict
import Direction exposing (Direction(..))
import Engine exposing (Verb(..))
import Expect
import Geometry
import List.Zipper as Zipper
import Room
import SaveGame
import Test exposing (Test, describe, test)
import Zak.Runtime exposing (Value(..))


{-| An `ActorState`-shaped record literal. `SaveGame` doesn't expose the
`ActorState` type itself, but it's a plain type alias for a record, so a
structurally matching literal is accepted anywhere `SaveGame.applyState`
expects one -- no need to import the alias name.
-}
sampleState id =
    { id = id
    , name = "Renamed"
    , position = vec2 5 5
    , zOrder = 1
    , pivot = vec2 0 0
    , allowsScaling = False
    , direction = North
    , description = ""
    , hitBox = Geometry.rectZero
    , usePosition = vec2 0 0
    , useDirection = East
    , visible = True
    , interactive = True
    , defaultVerb = Look
    , roomId = Just "TestRoom"
    , textColor = Color.white
    }


emptySaveGame =
    { schemaVersion = 0, actors = Dict.empty, currentRoomId = "TestRoom", thumbnailUrl = "" }


emptyModel =
    { rooms = Zipper.singleton (Room.make "TestRoom"), actors = Dict.empty }


suite : Test
suite =
    describe "SaveGame"
        [ describe "applyState"
            [ test "overlays every ActorState field, leaving the template's atlas/icon/zakBehavior/motors untouched" <|
                \_ ->
                    let
                        template =
                            Actor.make "Bear" "Bear"
                                |> Actor.setZakBehavior VNil
                                |> Actor.walkTo (vec2 1 1)

                        state =
                            sampleState "Bear"

                        result =
                            SaveGame.applyState state template
                    in
                    Expect.all
                        [ \_ -> result.name |> Expect.equal "Renamed"
                        , \_ -> result.position |> Expect.equal (vec2 5 5)
                        , \_ -> result.direction |> Expect.equal North
                        , \_ -> result.roomId |> Expect.equal (Just "TestRoom")
                        , \_ -> result.textColor |> Expect.equal Color.white
                        , \_ -> result.atlas |> Expect.equal template.atlas
                        , \_ -> result.icon |> Expect.equal template.icon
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
                            Actor.make "Bear" "Bear"

                        saveGame =
                            { emptySaveGame | actors = Dict.singleton "Bear" (sampleState "Bear") }

                        result =
                            SaveGame.restore (Dict.singleton "Bear" template) saveGame emptyModel
                    in
                    case Dict.get "Bear" result.actors of
                        Just actor ->
                            actor.position |> Expect.equal (vec2 5 5)

                        Nothing ->
                            Expect.fail "expected the Bear actor to survive restore"
            , test "an id only in templates (no save entry) is used as-is, unchanged" <|
                \_ ->
                    let
                        template =
                            Actor.make "Note" "Note" |> Actor.setPosition (vec2 9 9)

                        result =
                            SaveGame.restore (Dict.singleton "Note" template) emptySaveGame emptyModel
                    in
                    case Dict.get "Note" result.actors of
                        Just actor ->
                            Expect.all
                                [ \_ -> actor.position |> Expect.equal (vec2 9 9)
                                , \_ -> actor.atlas |> Expect.equal template.atlas
                                ]
                                ()

                        Nothing ->
                            Expect.fail "expected the template-only Note actor to survive restore untouched"
            , test "an id only in the save (no matching template) is dropped" <|
                \_ ->
                    let
                        saveGame =
                            { emptySaveGame | actors = Dict.singleton "Ghost" (sampleState "Ghost") }

                        result =
                            SaveGame.restore Dict.empty saveGame emptyModel
                    in
                    Dict.get "Ghost" result.actors |> Expect.equal Nothing
            ]
        ]
