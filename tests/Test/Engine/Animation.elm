module Test.Engine.Animation exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Engine.Animation as Animation exposing (Animation, Content(..), Layer)
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.AnimationFixture as AnimationFixture


decode : String -> Result String (List Animation)
decode input =
    Codec.decodeString Animation.codec input
        |> Result.mapError Json.Decode.errorToString


findAnimation : String -> List Animation -> Maybe Animation
findAnimation name animations =
    animations |> List.filter (\a -> a.name == name) |> List.head


layersOf : Animation -> List Layer
layersOf animation =
    case animation.content of
        Layers layers ->
            layers

        Frames _ ->
            []


findLayer : String -> Animation -> Maybe Layer
findLayer name animation =
    layersOf animation |> List.filter (\l -> l.name == name) |> List.head


{-| One `animations[]` entry, wrapped in a minimal file.
-}
decodeEntry : String -> Result String (List Animation)
decodeEntry entry =
    decode ("{ \"sheet\": \"Test\", \"animations\": [ " ++ entry ++ " ] }")


suite : Test
suite =
    describe "Engine.Animation"
        [ describe "codec: a small, hand-written sample" <|
            let
                sample =
                    """
                    {
                        "sheet": "Delores",
                        "animations": [
                            {
                                "name": "walk_back",
                                "fps": 6,
                                "loop": 1,
                                "layers": [
                                    {
                                        "name": "body",
                                        "frames": ["bwalk_body1", "bwalk_body2"],
                                        "offsets": [{"x": 0, "y": -1}, {"x": 0, "y": 0}],
                                        "triggers": [null, "step"]
                                    },
                                    {
                                        "flags": 1,
                                        "name": "head1",
                                        "frames": ["bstand_head1"]
                                    }
                                ]
                            },
                            {
                                "flags": 1,
                                "name": "stand_front",
                                "layers": []
                            }
                        ]
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample |> Expect.ok
            , test "sheet is denormalized onto every animation, not held once at a file level" <|
                \_ ->
                    decode sample
                        |> Result.map (List.map .sheet)
                        |> Expect.equal (Ok [ "Delores", "Delores" ])
            , test "animation name/fps and layer count" <|
                \_ ->
                    decode sample
                        |> Result.andThen (findAnimation "walk_back" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.fps, List.length (layersOf a) ))
                        |> Expect.equal (Ok ( Just 6, 2 ))
            , test "a top-level animation can carry flags; an empty layers list, with no frames, is Frames []" <|
                \_ ->
                    decode sample
                        |> Result.andThen (findAnimation "stand_front" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.flags, a.content ))
                        |> Expect.equal (Ok ( Just 1, Frames [] ))
            , test "a layer's frames, offsets, and triggers (null and string entries both)" <|
                \_ ->
                    decode sample
                        |> Result.andThen (findAnimation "walk_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (findLayer "body" >> Result.fromMaybe "missing layer")
                        |> Result.map (\l -> ( l.frames, l.offsets, l.triggers ))
                        |> Expect.equal
                            (Ok
                                ( [ "bwalk_body1", "bwalk_body2" ]
                                , [ Vec2 0 -1, Vec2 0 0 ]
                                , [ Nothing, Just "step" ]
                                )
                            )
            , test "a layer with no offsets/triggers/fps decodes those as empty lists / Nothing, not an error" <|
                \_ ->
                    decode sample
                        |> Result.andThen (findAnimation "walk_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (findLayer "head1" >> Result.fromMaybe "missing layer")
                        |> Result.map (\l -> { flags = l.flags, fps = l.fps, offsets = l.offsets, triggers = l.triggers })
                        |> Expect.equal (Ok { flags = Just 1, fps = Nothing, offsets = [], triggers = [] })
            , test "loop: 1 decodes to True; an animation with no loop key at all decodes to False, not an error" <|
                \_ ->
                    decode sample
                        |> Result.map (List.map (\a -> ( a.name, a.loop )))
                        |> Expect.equal (Ok [ ( "walk_back", True ), ( "stand_front", False ) ])
            ]
        , describe "codec: decodes the real, converted Animation/DeloresAnimation.json" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode AnimationFixture.json |> Expect.ok
            , test "sheet is Delores on every one of the 101 real animations" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.map (List.map .sheet >> List.all ((==) "Delores"))
                        |> Expect.equal (Ok True)
            , test "all 101 real animations are present" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.map List.length
                        |> Expect.equal (Ok 101)
            , test "loop is False for every real animation -- confirmed absent from real rig data, unlike flat per-object entries (Engine.Animation's own doc)" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.map (List.map .loop >> List.all not)
                        |> Expect.equal (Ok True)
            , test "the first animation's real 10 layers, in file order" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (findAnimation "accusatory_point_end_right" >> Result.fromMaybe "missing")
                        |> Result.map (layersOf >> List.map .name)
                        |> Expect.equal
                            (Ok [ "body", "head1", "head2", "head3", "head4", "head5", "head6", "blink", "pirate_hat", "foil_hat" ])
            , test "climb_stand_back's head1 layer -- real flags and offsets" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (findAnimation "climb_stand_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (findLayer "head1" >> Result.fromMaybe "missing layer")
                        |> Result.map (\l -> ( l.flags, l.offsets ))
                        |> Expect.equal (Ok ( Just 1, [ Vec2 0 -5 ] ))
            , test "kick_back's real fps and body triggers (null and a real trigger name)" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (findAnimation "kick_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (\a -> findLayer "body" a |> Maybe.map (\l -> ( a.fps, l.triggers )) |> Result.fromMaybe "missing layer")
                        |> Expect.equal (Ok ( Just 6, [ Nothing, Just "kick_can" ] ))
            , test "stand_front's real top-level flags, with no frames field of its own" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (findAnimation "stand_front" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.flags, List.length (layersOf a) ))
                        |> Expect.equal (Ok ( Just 1, 12 ))
            ]
        , describe "codec: an animation is either frames or layers (Content)"
            [ test "an entry with layers decodes to Layers" <|
                \_ ->
                    decodeEntry """{ "name": "stand", "layers": [ { "name": "body", "frames": [ "a", "b" ] } ] }"""
                        |> Result.map (List.map (.content >> layersOrFrames))
                        |> Expect.equal (Ok [ "layers: body" ])
            , test "an entry with frames decodes to Frames, and one with neither to Frames []" <|
                \_ ->
                    decodeEntry """{ "name": "open", "frames": [ "a", "b" ] }, { "name": "off", "frames": [] }, { "name": "gone" }"""
                        |> Result.map (List.map .content)
                        |> Expect.equal (Ok [ Frames [ "a", "b" ], Frames [], Frames [] ])
            , test "an entry with both frames and layers fails to decode, rather than picking one" <|
                \_ ->
                    decodeEntry """{ "name": "both", "frames": [ "a" ], "layers": [ { "name": "body", "frames": [ "b" ] } ] }"""
                        |> Expect.err
            , test "encoding and decoding again keeps the content" <|
                \_ ->
                    decodeEntry """{ "name": "open", "frames": [ "a" ] }, { "name": "stand", "layers": [ { "name": "body", "frames": [ "b" ] } ] }"""
                        |> Result.andThen (\animations -> decode (Codec.encodeToString 0 Animation.codec animations))
                        |> Result.map (List.map (.content >> layersOrFrames))
                        |> Expect.equal (Ok [ "frames: a", "layers: body" ])
            ]
        ]


layersOrFrames : Content -> String
layersOrFrames content =
    case content of
        Frames frames ->
            "frames: " ++ String.join "," frames

        Layers layers ->
            "layers: " ++ String.join "," (List.map .name layers)
