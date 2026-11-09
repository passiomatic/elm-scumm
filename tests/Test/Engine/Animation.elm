module Test.Engine.Animation exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Codec
import Engine.Animation as Animation exposing (Animation, Content(..), Costume, Layer, Playback(..))
import Engine.Direction exposing (Direction(..))
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.AnimationFixture as AnimationFixture
import Time


decodeCostume : String -> Result String Costume
decodeCostume input =
    Codec.decodeString Animation.costumeCodec input
        |> Result.mapError Json.Decode.errorToString


decode : String -> Result String (List Animation)
decode input =
    decodeCostume input |> Result.map .animations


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
        [ describe "costumeCodec: a small, hand-written sample" <|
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
            , test "the sheet is the costume's" <|
                \_ ->
                    decodeCostume sample
                        |> Result.map .sheet
                        |> Expect.equal (Ok "Delores")
            , test "animation name/fps and layer count" <|
                \_ ->
                    decode sample
                        |> Result.andThen (Animation.find "walk_back" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.fps, List.length (layersOf a) ))
                        |> Expect.equal (Ok ( Just 6, 2 ))
            , test "a top-level animation can carry flags; an empty layers list, with no frames, is Frames []" <|
                \_ ->
                    decode sample
                        |> Result.andThen (Animation.find "stand_front" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.flags, a.content ))
                        |> Expect.equal (Ok ( Just 1, Frames [] ))
            , test "a layer's frames, offsets, and triggers (null and string entries both)" <|
                \_ ->
                    decode sample
                        |> Result.andThen (Animation.find "walk_back" >> Result.fromMaybe "missing animation")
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
                        |> Result.andThen (Animation.find "walk_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (findLayer "head1" >> Result.fromMaybe "missing layer")
                        |> Result.map (\l -> { flags = l.flags, fps = l.fps, offsets = l.offsets, triggers = l.triggers })
                        |> Expect.equal (Ok { flags = Just 1, fps = Nothing, offsets = [], triggers = [] })
            , test "loop: 1 decodes to True; an animation with no loop key at all decodes to False, not an error" <|
                \_ ->
                    decode sample
                        |> Result.map (List.map (\a -> ( a.name, a.loop )))
                        |> Expect.equal (Ok [ ( "walk_back", True ), ( "stand_front", False ) ])
            ]
        , describe "costumeCodec: decodes the real, converted Costumes/Delores.json" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode AnimationFixture.json |> Expect.ok
            , test "its sheet is Delores" <|
                \_ ->
                    decodeCostume AnimationFixture.json
                        |> Result.map .sheet
                        |> Expect.equal (Ok "Delores")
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
                        |> Result.andThen (Animation.find "accusatory_point_end_right" >> Result.fromMaybe "missing")
                        |> Result.map (layersOf >> List.map .name)
                        |> Expect.equal
                            (Ok [ "body", "head1", "head2", "head3", "head4", "head5", "head6", "blink", "pirate_hat", "foil_hat" ])
            , test "climb_stand_back's head1 layer -- real flags and offsets" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (Animation.find "climb_stand_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (findLayer "head1" >> Result.fromMaybe "missing layer")
                        |> Result.map (\l -> ( l.flags, l.offsets ))
                        |> Expect.equal (Ok ( Just 1, [ Vec2 0 -5 ] ))
            , test "kick_back's real fps and body triggers (null and a real trigger name)" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (Animation.find "kick_back" >> Result.fromMaybe "missing animation")
                        |> Result.andThen (\a -> findLayer "body" a |> Maybe.map (\l -> ( a.fps, l.triggers )) |> Result.fromMaybe "missing layer")
                        |> Expect.equal (Ok ( Just 6, [ Nothing, Just "kick_can" ] ))
            , test "stand_front's real top-level flags, with no frames field of its own" <|
                \_ ->
                    decode AnimationFixture.json
                        |> Result.andThen (Animation.find "stand_front" >> Result.fromMaybe "missing")
                        |> Result.map (\a -> ( a.flags, List.length (layersOf a) ))
                        |> Expect.equal (Ok ( Just 1, 12 ))
            ]
        , describe "costumeCodec: an animation is either frames or layers (Content)"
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
                        |> Result.andThen (\animations -> decode (Codec.encodeToString 0 Animation.costumeCodec { sheet = "Test", animations = animations, size = Vector2.zero }))
                        |> Result.map (List.map (.content >> layersOrFrames))
                        |> Expect.equal (Ok [ "frames: a", "layers: body" ])
            , test "a flat animation's own triggers decode, null included, and encode back" <|
                \_ ->
                    decodeEntry """{ "name": "vomit", "frames": [ "a", "b" ], "triggers": [ null, "liquid_spill" ] }"""
                        |> Result.andThen (\animations -> decode (Codec.encodeToString 0 Animation.costumeCodec { sheet = "Test", animations = animations, size = Vector2.zero }))
                        |> Result.map (List.map .triggers)
                        |> Expect.equal (Ok [ [ Nothing, Just "liquid_spill" ] ])
            ]
        , restingSuite
        , resolveSuite
        , playingSuite
        , triggersSuite
        ]


at : Int -> Time.Posix
at =
    Time.millisToPosix


{-| A frames-only animation with no art, for tests that only need a name.
-}
flat : String -> Bool -> Animation
flat name loop =
    Animation name Nothing Nothing loop (Frames []) Nothing []


restingSuite : Test
restingSuite =
    describe "resting (an animation as an object shows it before anything plays on it)"
        [ test "an object with no animations shows nothing" <|
            \_ ->
                Animation.resting "default" []
                    |> Expect.equal Nothing
        , test "it rests settled on the named animation's last frame" <|
            \_ ->
                Animation.resting "default" [ flat "closed" False, flat "default" False ]
                    |> Expect.equal (Just { name = "default", playback = Settled })
        , test "no falling back to the first animation: art never asked for shows nothing" <|
            \_ ->
                Animation.resting "default" [ flat "state0" False, flat "state1" False ]
                    |> Expect.equal Nothing
        , test "an authored-looping animation keeps looping" <|
            \_ ->
                Animation.resting "state0" [ flat "state0" True ]
                    |> Maybe.map .playback
                    |> Expect.equal (Just Animation.looping)
        ]


resolveSuite : Test
resolveSuite =
    let
        animations =
            [ flat "kick_back" False, flat "kick_right" False, flat "stand_front" False ]

        resolve direction name =
            Animation.resolve direction name animations |> Maybe.map .name
    in
    describe "resolve (exact name, else with the facing suffix: TWP's Object::play/suffix())"
        [ test "an exact match is used as is" <|
            \_ ->
                resolve Front "kick_back"
                    |> Expect.equal (Just "kick_back")
        , test "a bare name gets the facing's suffix" <|
            \_ ->
                resolve Back "kick"
                    |> Expect.equal (Just "kick_back")
        , test "facing left uses the right animation (there's no left art)" <|
            \_ ->
                resolve Left "kick"
                    |> Expect.equal (Just "kick_right")
        , test "nothing when neither exists" <|
            \_ ->
                resolve Front "kick"
                    |> Expect.equal Nothing
        ]


playingSuite : Test
playingSuite =
    let
        -- 3 frames at the 10 fps default: 100 ms a frame, 300 ms to play through.
        flare loop =
            Animation "flare" Nothing Nothing loop (Frames [ "a", "b", "c" ]) Nothing []

        playing loop =
            Playing { startTime = at 1000, loop = loop }

        frame time playback animation =
            Animation.layers animation
                |> List.head
                |> Maybe.andThen (Animation.frameAt time playback animation)

        layer fps frames =
            Layer "layer" Nothing fps frames [] []

        -- `reach_low_right`'s head, as converted: y already points down,
        -- so 14 is down.
        head =
            { name = "head1", flags = Nothing, fps = Nothing, frames = [ "a", "b" ], offsets = [ vec2 7 14 ], triggers = [] }
    in
    describe "playing (TWP's Anim)"
        [ describe "layers"
            [ test "a Layers animation draws its own layers" <|
                \_ ->
                    Animation "stand" Nothing Nothing False (Layers [ layer Nothing [ "a" ], layer (Just 4) [ "b" ] ]) Nothing []
                        |> Animation.layers
                        |> List.map .fps
                        |> Expect.equal [ Nothing, Just 4 ]
            , test "a Frames animation is one layer, named after it, at its fps" <|
                \_ ->
                    Animation "open" (Just 12) Nothing False (Frames [ "a", "b" ]) Nothing []
                        |> Animation.layers
                        |> Expect.equal [ Layer "open" Nothing (Just 12) [ "a", "b" ] [] [] ]
            ]
        , describe "frameAt"
            [ test "Settled shows the last frame" <|
                \_ ->
                    frame (at 1000) Settled (flare False)
                        |> Expect.equal (Just { index = 2, name = "c" })
            , test "Playing counts frames from its start time" <|
                \_ ->
                    frame (at 1130) (playing False) (flare False)
                        |> Expect.equal (Just { index = 1, name = "b" })
            , test "a non-looping playback holds its last frame once played through" <|
                \_ ->
                    frame (at 9000) (playing False) (flare False)
                        |> Maybe.map .name
                        |> Expect.equal (Just "c")
            , test "a looping playback wraps" <|
                \_ ->
                    frame (at 1380) (playing True) (flare False)
                        |> Maybe.map .name
                        |> Expect.equal (Just "a")
            , test "an authored loop wraps even when the playback doesn't ask for it" <|
                \_ ->
                    frame (at 1380) (playing False) (flare True)
                        |> Maybe.map .name
                        |> Expect.equal (Just "a")
            , test "each layer counts at its own fps, else the 10 fps default" <|
                \_ ->
                    let
                        animation =
                            Animation "stand" Nothing Nothing False (Layers [ layer Nothing [ "a", "b", "c" ], layer (Just 4) [ "d", "e" ] ]) Nothing []
                    in
                    Animation.layers animation
                        |> List.filterMap (Animation.frameAt (at 1260) (playing False) animation)
                        |> List.map .name
                        |> Expect.equal [ "c", "e" ]
            , test "a layer with no frames has none, looping or not" <|
                \_ ->
                    ( frame (at 1500) (playing True) (flat "off" False), frame (at 1000) Settled (flat "off" False) )
                        |> Expect.equal ( Nothing, Nothing )
            ]
        , describe "offsetAt (a layer frame's offset, TWP's Anim::update)"
            [ test "the frame's offset, as is" <|
                \_ ->
                    Animation.offsetAt False 0 head
                        |> Expect.equal (vec2 7 14)
            , test "mirrored on x when the actor is drawn flipped, like the sprite" <|
                \_ ->
                    Animation.offsetAt True 0 head
                        |> Expect.equal (vec2 -7 14)
            , test "no offset for a frame past the end of the list, or a layer without offsets" <|
                \_ ->
                    ( Animation.offsetAt False 1 head, Animation.offsetAt False 0 (layer Nothing [ "a" ]) )
                        |> Expect.equal ( vec2 0 0, vec2 0 0 )
            ]
        , describe "isFinished (TWP's Anim::disable)"
            [ test "a non-looping animation is finished once played through" <|
                \_ ->
                    ( Animation.isFinished (at 1299) (playing False) (flare False), Animation.isFinished (at 1300) (playing False) (flare False) )
                        |> Expect.equal ( False, True )
            , test "a looping one never is, asked to loop or authored to" <|
                \_ ->
                    ( Animation.isFinished (at 9000) (playing True) (flare False), Animation.isFinished (at 9000) (playing False) (flare True) )
                        |> Expect.equal ( False, False )
            , test "a settled one is" <|
                \_ ->
                    Animation.isFinished (at 0) Settled (flare True)
                        |> Expect.equal True
            ]
        ]


layersOrFrames : Content -> String
layersOrFrames content =
    case content of
        Frames frames ->
            "frames: " ++ String.join "," frames

        Layers layers ->
            "layers: " ++ String.join "," (List.map .name layers)


triggersSuite : Test
triggersSuite =
    let
        -- 3 frames at the 10 fps default, 100 ms each, from 1000 ms on.
        flare loop =
            Animation "flare" Nothing Nothing loop (Frames [ "a", "b", "c" ]) Nothing [ Just "start", Nothing, Just "end" ]

        playing loop =
            Playing { startTime = at 1000, loop = loop }

        reached before now loop =
            Animation.triggersReached (at before) (at now) (playing loop) (flare False)

        layer name =
            Layer "layer" Nothing Nothing [ "a", "b" ] [] [ Nothing, Just name ]
    in
    describe "triggersReached (TWP's Anim::trigSound)"
        [ test "moving on to a frame fires its trigger" <|
            \_ ->
                reached 1150 1210 False
                    |> Expect.equal [ "end" ]
        , test "a frame without a trigger, or staying on a frame, fires nothing" <|
            \_ ->
                ( reached 1050 1110 False, reached 1210 1290 False )
                    |> Expect.equal ( [], [] )
        , test "a fresh start doesn't fire its first frame, even counted from before it" <|
            \_ ->
                ( reached 1000 1050 False, reached 900 1050 False )
                    |> Expect.equal ( [], [] )
        , test "a loop wrapping back fires its first frame" <|
            \_ ->
                reached 1290 1310 True
                    |> Expect.equal [ "start" ]
        , test "a non-looping one holding its last frame doesn't fire it again" <|
            \_ ->
                reached 1300 1900 False
                    |> Expect.equal []
        , test "a layer fires at most once per call, its frame at now" <|
            \_ ->
                reached 1000 1520 True
                    |> Expect.equal [ "end" ]
        , test "a settled animation fires nothing" <|
            \_ ->
                Animation.triggersReached (at 1150) (at 1210) Settled (flare False)
                    |> Expect.equal []
        , test "each layer fires its own, in order" <|
            \_ ->
                Animation.triggersReached (at 1050) (at 1110) (playing False) (Animation "stand" Nothing Nothing False (Layers [ layer "body", layer "head" ]) Nothing [])
                    |> Expect.equal [ "body", "head" ]
        ]
