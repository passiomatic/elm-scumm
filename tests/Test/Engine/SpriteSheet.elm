module Test.Engine.SpriteSheet exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Dict
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Expect
import Engine.Geometry as Geometry exposing (Rect)
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.DeloresSpriteSheetFixture as DeloresSpriteSheetFixture
import Test.Engine.SpriteSheetFixture as SpriteSheetFixture


decode : String -> Result String SpriteSheet
decode input =
    Codec.decodeString SpriteSheet.codec input
        |> Result.mapError Json.Decode.errorToString


suite : Test
suite =
    describe "Engine.SpriteSheet"
        [ describe "codec: a small, hand-written sample" <|
            let
                sample =
                    """
                    {
                        "frames": {
                            "door_closed": {
                                "frame": {"x": 3, "y": 1475, "w": 40, "h": 82},
                                "rotated": false,
                                "trimmed": false,
                                "spriteSourceSize": {"x": 0, "y": 0, "w": 40, "h": 82},
                                "sourceSize": {"w": 40, "h": 82}
                            },
                            "door_open": {
                                "frame": {"x": 44, "y": 1475, "w": 40, "h": 82},
                                "rotated": false,
                                "trimmed": true,
                                "spriteSourceSize": {"x": 2, "y": 1, "w": 40, "h": 82},
                                "sourceSize": {"w": 44, "h": 84}
                            }
                        },
                        "meta": {
                            "app": "https://www.codeandweb.com/texturepacker",
                            "version": "1.0",
                            "image": "Bathroom.png",
                            "format": "RGBA8888",
                            "size": {"w": 100, "h": 2000},
                            "scale": "1"
                        }
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample |> Expect.ok
            , test "image comes from meta.image, not a top-level field" <|
                \_ ->
                    decode sample
                        |> Result.map .image
                        |> Expect.equal (Ok "Bathroom.png")
            , test "each frame's nested \"frame\" rect decodes into Geometry.Rect, w/h renamed to width/height, for an untrimmed frame" <|
                \_ ->
                    decode sample
                        |> Result.andThen (\sheet -> SpriteSheet.frame "door_closed" sheet |> Result.fromMaybe "missing")
                        |> Expect.equal (Ok (FrameGeometry (Rect 3 1475 40 82) (Vec2 0 0) (Vec2 40 82)))
            , test "a trimmed frame's offset/sourceSize decode too, not just its packed rect" <|
                \_ ->
                    decode sample
                        |> Result.andThen (\sheet -> SpriteSheet.frame "door_open" sheet |> Result.fromMaybe "missing")
                        |> Expect.equal (Ok (FrameGeometry (Rect 44 1475 40 82) (Vec2 2 1) (Vec2 44 84)))
            , test "an unknown frame name isn't present" <|
                \_ ->
                    decode sample
                        |> Result.map (SpriteSheet.frame "does_not_exist")
                        |> Expect.equal (Ok Nothing)
            ]
        , describe "codec: decodes the real SpriteSheets/Bank.json atlas" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode SpriteSheetFixture.json |> Expect.ok
            , test "image is Bank.png" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map .image
                        |> Expect.equal (Ok "Bank.png")
            , test "all 37 real frames are present" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map (.frames >> Dict.size)
                        |> Expect.equal (Ok 37)
            , test "bank_clock1's real, trimmed frame -- packed rect, offset, and untrimmed sourceSize all decode" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.andThen (\sheet -> SpriteSheet.frame "bank_clock1" sheet |> Result.fromMaybe "missing")
                        |> Expect.equal (Ok (FrameGeometry (Rect 1492 209 28 29) (Vec2 3 1) (Vec2 32 32)))
            , test "the frame name Bank.json's wallClock animations actually reference is present" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map (SpriteSheet.frame "bank_clock3" >> (/=) Nothing)
                        |> Expect.equal (Ok True)
            , test "resolveFrames: all 28 real frame names Bank.json's own object animations reference resolve cleanly, none missing" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map (\sheet -> SpriteSheet.resolveFrames sheet bankAnimationFrameNames |> List.all ((/=) Nothing))
                        |> Expect.equal (Ok True)
            ]
        , describe "resolveFrames" <|
            [ test "order and length are preserved, one Maybe per name, unknown names in the middle don't break the rest" <|
                \_ ->
                    decode """{"frames": {"a": {"frame": {"x":0,"y":0,"w":1,"h":1}, "spriteSourceSize": {"x":0,"y":0,"w":1,"h":1}, "sourceSize": {"w":1,"h":1}}, "c": {"frame": {"x":2,"y":2,"w":1,"h":1}, "spriteSourceSize": {"x":0,"y":0,"w":1,"h":1}, "sourceSize": {"w":1,"h":1}}}, "meta": {"image": "x.png"}}"""
                        |> Result.map (\sheet -> SpriteSheet.resolveFrames sheet [ "a", "b", "c" ])
                        |> Expect.equal
                            (Ok
                                [ Just (FrameGeometry (Rect 0 0 1 1) (Vec2 0 0) (Vec2 1 1))
                                , Nothing
                                , Just (FrameGeometry (Rect 2 2 1 1) (Vec2 0 0) (Vec2 1 1))
                                ]
                            )
            , test "regression check: reproduces the same 6 real gaps once confirmed by cross-checking the full Animation/DeloresAnimation.json against the full SpriteSheets/Delores.json (DeloresSpriteSheetFixture is now a trimmed slice, not the full 414-frame file -- see its own doc)" <|
                \_ ->
                    decode DeloresSpriteSheetFixture.json
                        |> Result.map
                            (\sheet ->
                                SpriteSheet.resolveFrames sheet deloresAnimationFrameNames
                                    |> List.map2 Tuple.pair deloresAnimationFrameNames
                                    |> List.filter (\( _, resolved ) -> resolved == Nothing)
                                    |> List.map Tuple.first
                            )
                        |> Expect.equal
                            (Ok
                                [ "null"
                                , "photo_rdout_body7"
                                , "photo_rdout_body8"
                                , "photo_rdin_body20"
                                , "photo_rdin_body21"
                                , "photo_rdin_body22"
                                ]
                            )
            , test "\"null\" (a deliberate DeloresDev placeholder for \"no frame here\") resolves to Nothing, same as a real typo would -- no special-casing needed" <|
                \_ ->
                    decode DeloresSpriteSheetFixture.json
                        |> Result.map (\sheet -> SpriteSheet.resolveFrames sheet [ "null" ])
                        |> Expect.equal (Ok [ Nothing ])
            , test "a real, present Delores frame name still resolves fine alongside the gaps" <|
                \_ ->
                    decode DeloresSpriteSheetFixture.json
                        |> Result.map (\sheet -> SpriteSheet.resolveFrames sheet [ "bstand_head1" ] |> List.map ((/=) Nothing))
                        |> Expect.equal (Ok [ True ])
            ]
        ]


{-| The 28 real, unique frame names `Game/Bank.json`'s own
`objects[].animations[].frames[]` reference (extracted via a script, not
hand-typed) -- confirmed to cross-reference cleanly against
`Game/SpriteSheets/Bank.json` before `resolveFrames` was even written.
-}
bankAnimationFrameNames : List String
bankAnimationFrameNames =
    [ "animal_figurine", "astar_blue", "astar_cross1", "astar_white", "bank_clock1", "bank_clock2", "bank_clock3", "bank_rope", "chair", "desk", "desk_chair", "door_closed", "door_open", "door_opening1", "door_opening2", "fire_1", "fire_2", "fire_3", "fire_4", "flyer_holder_full", "guest_chair", "key", "phone_receiver_off", "phone_receiver_on", "strange_device", "teller", "trash_can_off", "trash_can_on" ]


{-| The 6 real frame names confirmed missing from the *real, complete*
`Game/SpriteSheets/Delores.json` when this was first checked (via a script,
not hand-typed), followed by one real, present name -- `DeloresSpriteSheet
Fixture` is now a trimmed slice of that file (see its own doc), so this
list is a fixed regression fixture at this point, not a live check
against the full 419 real names `Game/Animation/DeloresAnimation.json`
references.
-}
deloresAnimationFrameNames : List String
deloresAnimationFrameNames =
    [ "null", "photo_rdout_body7", "photo_rdout_body8", "photo_rdin_body20", "photo_rdin_body21", "photo_rdin_body22", "bstand_head1" ]
