module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Dict
import Engine exposing (WorldChange(..))
import List.Zipper as Zipper
import Engine.Actor as EngineActor
import Engine.Animation exposing (Animation, Content(..))
import Engine.Direction exposing (Direction(..))
import Engine.Helpers
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene)
import Engine.Walkbox exposing (Walkbox)
import Engine.Geometry as Geometry exposing (Rect)
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (hostEffects)
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime as Runtime exposing (RuntimeError(..), State, Value(..))


decode : String -> Result String Scene
decode input =
    Codec.decodeString Scene.codec input
        |> Result.mapError Json.Decode.errorToString


{-| A fresh world seeded with `Engine.Natives.natives` (`_create_actor`/
`_register_global`, needed by `define_scene`'s own Zak body),
`Engine.Actor.natives` (`say_line`, so an `enter`/`exit` body can actually
queue an effect), and `Engine.Scene.natives` (`Scene.enter_from`/
`Scene.current`/`Scene.transition`, the natives actually under test
below) -- used by the `runEnter`/`runExit` tests below, moved here from
the now-deleted `Test.Room`. `define_scene`/`define_object` themselves
are real Zak source now (`Game/SystemHelpers.zak`), imported here via
`DefineHelpersFixture`'s hand-synced mirror (`elm-test` can't fetch the
real file the way `Main.elm` does).
-}
runWithState : String -> ( Value, State )
runWithState source =
    case runWithStateResult source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| Same seeded world as `runWithState`, but surfaces a failing script's
own `Error` instead of crashing the test suite via `Debug.todo` -- needed
by the `Scene.enter_from`/`Scene.transition` tests below, which assert
on real `RuntimeError` cases (`UndefinedName`/`TypeError`/`DomainError`/
`WrongArgCount`), not just the happy path `runWithState` itself covers.
-}
runWithStateResult : String -> Result Error ( Value, State )
runWithStateResult source =
    let
        ( env, state0 ) =
            (I.initialWorld (Dict.union Natives.natives (Dict.union EngineActor.natives Scene.natives)) |> Tuple.mapSecond DefineHelpersFixture.seedRooms)

        state1 =
            case
                I.importSource "Helpers.zak" DefineHelpersFixture.helpersSource state0
                    |> Result.andThen (\( _, s ) -> I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource s)
                    |> Result.andThen (\( _, s ) -> I.importSource "SystemHelpers.zak" DefineHelpersFixture.systemHelpersSource s)
                    |> Result.andThen (\( _, s ) -> I.importSource "InventoryHelpers.zak" DefineHelpersFixture.inventoryHelpersSource s)
            of
                Ok ( _, s ) ->
                    s

                Err err ->
                    Debug.todo ("DefineHelpersFixture failed to import: " ++ Debug.toString err)
    in
    I.runIncremental env state1 source |> Result.mapError dropRuntimePosition


{-| Strips the `AtPosition` wrapper a real runtime error carries (row/col
of the failing call) -- irrelevant to what these tests assert on, same
convention `Test.Engine.Actor`'s own `runWithState` already establishes.
-}
dropRuntimePosition : Error -> Error
dropRuntimePosition error =
    case error of
        RuntimeError e ->
            RuntimeError (Runtime.dropPosition e)

        SyntaxError _ ->
            error


suite : Test
suite =
    describe "Engine.Scene"
        [ describe "engine ids (numbers; characters from 1000, room objects from 3000, rooms in their own namespace)" <|
            [ test "the id ranges tell a character from a room object" <|
                \_ ->
                    ( ( Engine.isCharacter 1000, Engine.isCharacter 2999, Engine.isCharacter 3000 )
                    , ( Engine.isObject 3000, Engine.isObject 1000 )
                    )
                        |> Expect.equal ( ( True, True, False ), ( True, False ) )
            , test "a room's objects are numbered from the given id, in file order, in that room, keeping their names" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    ( actors, nextId ) =
                                        EngineActor.objectActors 3000 { bank | id = 2 }

                                    first =
                                        List.head bank.objects |> Maybe.map .name
                                in
                                ( nextId - 3000 == List.length bank.objects
                                , Dict.get 3000 actors |> Maybe.map .name
                                , List.all (\actor -> actor.roomId == Just 2) (Dict.values actors)
                                )
                                    |> Expect.equal ( True, first, True )
                            )
                        |> Result.withDefault (Expect.fail "BankFixture failed to decode")
            , test "the same names in two rooms get distinct ids" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    ( first, next ) =
                                        EngineActor.objectActors 3000 { bank | id = 1 }

                                    ( second, _ ) =
                                        EngineActor.objectActors next { bank | id = 2 }
                                in
                                Dict.size (Dict.union first second) |> Expect.equal (2 * List.length bank.objects)
                            )
                        |> Result.withDefault (Expect.fail "BankFixture failed to decode")
            , test "Scene.find finds a room by its id, not its name" <|
                \_ ->
                    let
                        diner =
                            Scene.make "Diner"

                        bank =
                            Scene.make "Bank"
                    in
                    Zipper.fromCons { diner | id = 3 } [ { bank | id = 2 } ]
                        |> Scene.find 2
                        |> Maybe.map (Zipper.current >> .name)
                        |> Expect.equal (Just "Bank")
            ]
        , describe "codec: a small, hand-written sample covering every field" <|
            let
                sample =
                    """
                    {
                        "name": "Bank",
                        "background": ["background"],
                        "sheet": "Bank",
                        "roomScale": 4,
                        "ambientLight": "#a18993ff",
                        "layers": [
                            { "name": ["near_foreground"], "parallax": 1.35, "zOrder": -2 }
                        ],
                        "objects": [
                            { "name": "wallClock", "kind": "Default", "hotspot": {"x": -14, "y": -12, "width": 27, "height": 25}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back", "zOrder": 142, "animations": [{"name": "closed", "frames": ["bank_clock3", "bank_clock2", "bank_clock1"]}, {"name": "open", "frames": ["bank_clock1", "bank_clock2", "bank_clock3"]}] },
                            { "name": "bankRope", "kind": "Prop", "position": {"x": 271, "y": 120}, "zOrder": 62 },
                            { "name": "triggerTest", "kind": "Trigger", "hotspot": {"x": 127, "y": -33, "width": 107, "height": 18}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front", "zOrder": 90 },
                            { "name": "bankTellerSpot", "kind": "Spot", "position": {"x": 306, "y": 84}, "useDirection": "Front" }
                        ],
                        "size": {"x": 624, "y": 180},
                        "scaling": ["1.2@0", "1.0@58", ".85@78"],
                        "walkboxes": [
                            { "polygon": [{"x": 266, "y": 75}, {"x": 363, "y": 75}] }
                        ]
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample
                        |> Expect.ok
            , test "name/background/sheet/roomScale/ambientLight" <|
                \_ ->
                    decode sample
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, roomScale = s.roomScale, ambientLight = s.ambientLight })
                        |> Expect.equal
                            (Ok
                                { name = "Bank"
                                , background = [ "background" ]
                                , sheet = "Bank"
                                , roomScale = 4
                                , ambientLight = Engine.Helpers.stringToColor "#a18993ff"
                                }
                            )
            , test "layers" <|
                \_ ->
                    decode sample
                        |> Result.map .layers
                        |> Expect.equal (Ok [ LayerEntry [ "near_foreground" ] 1.35 -2 ])
            , test "objects: kind is derived from prop/trigger/spot presence, not decoded from one JSON key" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.map .kind)
                        |> Expect.equal (Ok [ Default, Prop, Trigger, Spot ])
            , test "objects: a Default entry carries every geometry field" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.head)
                        |> Expect.equal
                            (Ok
                                (Just
                                    (ObjectEntry "wallClock"
                                        Default
                                        (Vec2 218 149)
                                        (Just (Vec2 -4 -79))
                                        (Just (Rect -14 -12 27 25))
                                        (Just Back)
                                        (Just 142)
                                        [ Animation "Bank" "closed" Nothing Nothing False (Frames [ "bank_clock3", "bank_clock2", "bank_clock1" ])
                                        , Animation "Bank" "open" Nothing Nothing False (Frames [ "bank_clock1", "bank_clock2", "bank_clock3" ])
                                        ]
                                    )
                                )
                            )
            , test "objects: a Prop entry has no usePosition/hotspot/useDirection at all, matching the verified field-shape table" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 1 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing (Just 62) [])))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\", and no zOrder either, matching Spot's own \"no rendering at all\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front) Nothing [])))
            , test "size decodes via the same AltMath.Vector2.Extra.codec used everywhere else, no bespoke Vec2 codec needed" <|
                \_ ->
                    decode sample
                        |> Result.map .size
                        |> Expect.equal (Ok (Vec2 624 180))
            , test "scaling stays a raw, unparsed list of \"scale@y\" strings" <|
                \_ ->
                    decode sample
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.2@0", "1.0@58", ".85@78" ])
            , test "walkboxes' polygon decodes as a list of points" <|
                \_ ->
                    decode sample
                        |> Result.map .walkboxes
                        |> Expect.equal (Ok [ Walkbox Nothing [ Vec2 266 75, Vec2 363 75 ] ])
            ]
        , describe "codec: scaling tolerates MainStreet.json's own richer, per-trigger-region shape (a list of objects, not strings) -- decode-compatibility only, not the trigger-swapping feature itself" <|
            let
                minimalSceneWith scalingJson =
                    """
                    {
                        "name": "MainStreet",
                        "background": [],
                        "sheet": "MainStreet",
                        "roomScale": 4,
                        "ambientLight": "#00000000",
                        "layers": [],
                        "objects": [],
                        "size": {"x": 3050, "y": 240},
                        "scaling": """ ++ scalingJson ++ """,
                        "walkboxes": []
                    }
                    """
            in
            [ test "the existing flat shape still decodes exactly as before (no regression)" <|
                \_ ->
                    decode (minimalSceneWith """["1.0@151", "0.83@139"]""")
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.0@151", "0.83@139" ])
            , test "a real MainStreet-shaped list of objects falls back to the first entry's own nested scaling list" <|
                \_ ->
                    decode
                        (minimalSceneWith
                            """
                            [
                                {"scaling": ["1.0@89", "0.8@100", "0.60@110"]},
                                {"trigger": "scalingParkLeft", "scaling": ["1.0@89", "0.7@100", "0.60@110"]},
                                {"trigger": "scalingBank", "scaling": ["1.0@89", ".80@118"]}
                            ]
                            """
                        )
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.0@89", "0.8@100", "0.60@110" ])
            ]
        , describe "codec: extra top-level fields the codec doesn't know about are simply ignored" <|
            [ test "an unknown field alongside the known ones doesn't break decoding" <|
                \_ ->
                    decode """
                        {
                            "name": "Bank",
                            "background": ["background"],
                            "sheet": "Bank",
                            "roomScale": 4,
                            "ambientLight": "#00000000",
                            "layers": [],
                            "objects": [],
                            "size": {"x": 1, "y": 1},
                            "scaling": [],
                            "walkboxes": [],
                            "some_field_this_codec_has_never_heard_of": { "nested": true }
                        }
                        """
                        |> Result.map .name
                        |> Expect.equal (Ok "Bank")
            ]
        , describe "codec: lights (real converted values -- Diner 2 has clipping, AStreet 0 is a trashcan fire with flicker; plus an innerRadius-0 light, which 3 real DeloresDev lights have but none of our 4 rooms)" <|
            let
                withLights lightsJson =
                    """
                    { "name": "Test", "background": [], "sheet": "Test", "roomScale": 1,
                      "ambientLight": "#ffffffff", "layers": [], "objects": [],
                      "size": {"x": 320, "y": 180}, "scaling": [], "walkboxes": []
                    """
                        ++ lightsJson
                        ++ "}"

                sample =
                    withLights
                        """
                        , "lights": [
                            { "id": 2, "position": {"x": 268, "y": 88}, "color": "#94f4d8", "innerRadius": 42, "outerRadius": 44,
                              "clipping": {"x": -34, "y": -15, "width": 77, "height": 32} },
                            { "id": 0, "position": {"x": 1599, "y": 104}, "color": "#fff5a8", "innerRadius": 81, "outerRadius": 151,
                              "flicker": {"color": "#ffab32", "rate": 0.0105} },
                            { "id": 1, "position": {"x": 10, "y": 20}, "color": "#ffffff", "innerRadius": 0, "outerRadius": 50 }
                        ]
                        """

                lightAt index =
                    decode sample |> Result.map (.lights >> List.drop index >> List.head)
            in
            [ test "a clipped light decodes its pos-relative rect, and no flicker" <|
                \_ ->
                    lightAt 0
                        |> Expect.equal
                            (Ok
                                (Just
                                    { id = 2
                                    , position = Vec2 268 88
                                    , color = Engine.Helpers.stringToColor "#94f4d8"
                                    , innerRadius = 42
                                    , outerRadius = 44
                                    , flicker = Nothing
                                    , clipping = Just (Rect -34 -15 77 32)
                                    }
                                )
                            )
            , test "a flickering light decodes its second color and rate, and no clipping" <|
                \_ ->
                    lightAt 1
                        |> Result.map (Maybe.map (\light -> ( light.flicker, light.clipping )))
                        |> Expect.equal
                            (Ok (Just ( Just { color = Engine.Helpers.stringToColor "#ffab32", rate = 0.0105 }, Nothing )))
            , test "innerRadius 0 is accepted" <|
                \_ ->
                    lightAt 2
                        |> Result.map (Maybe.map .innerRadius)
                        |> Expect.equal (Ok (Just 0))
            , test "a scene with no lights key decodes to no lights, not a failure" <|
                \_ ->
                    decode (withLights "")
                        |> Result.map .lights
                        |> Expect.equal (Ok [])
            , test "a malformed light fails the whole decode rather than being silently dropped" <|
                \_ ->
                    decode (withLights """, "lights": [ { "id": 0 } ]""")
                        |> Expect.err
            ]
        , describe "codec: decodes a real, trimmed slice of Game/Bank.json (BankFixture -- see its own doc), lights and all" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode BankFixture.json
                        |> Expect.ok
            , test "its one real light: converted position, rgb color, radii, no flicker or clipping" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .lights
                        |> Expect.equal
                            (Ok
                                [ { id = 0
                                  , position = Vec2 64 67
                                  , color = Engine.Helpers.stringToColor "#fffc91"
                                  , innerRadius = 41
                                  , outerRadius = 60
                                  , flicker = Nothing
                                  , clipping = Nothing
                                  }
                                ]
                            )
            , test "name/background/sheet/roomScale" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, roomScale = s.roomScale })
                        |> Expect.equal (Ok { name = "Bank", background = [ "background" ], sheet = "Bank", roomScale = 4 })
            , test "ambientLight decodes the real file's #rrggbbaa hex into a real Color" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .ambientLight
                        |> Expect.equal (Ok (Engine.Helpers.stringToColor "#a18993ff"))
            , test "all four layers, in file order" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .layers
                        |> Expect.equal
                            (Ok
                                [ LayerEntry [ "near_foreground" ] 1.35 -2
                                , LayerEntry [ "foreground" ] 1.2 -1
                                , LayerEntry [ "sky" ] 0.25 2
                                , LayerEntry [ "hills" ] 0.75 1
                                ]
                            )
            , test "the trimmed fixture's 5 real objects, by kind -- one of each ObjectKind, plus a second Default" <|
                \_ ->
                    let
                        countByKind kind objects =
                            objects |> List.filter (\o -> o.kind == kind) |> List.length
                    in
                    decode BankFixture.json
                        |> Result.map
                            (\s ->
                                { total = List.length s.objects
                                , default = countByKind Default s.objects
                                , prop = countByKind Prop s.objects
                                , trigger = countByKind Trigger s.objects
                                , spot = countByKind Spot s.objects
                                }
                            )
                        |> Expect.equal (Ok { total = 5, default = 2, prop = 1, trigger = 1, spot = 1 })
            , test "wallClock's real geometry, end to end from the actual demo file" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.objects >> List.filter (\o -> o.name == "wallClock"))
                        |> Expect.equal
                            (Ok
                                [ ObjectEntry "wallClock"
                                    Default
                                    (Vec2 218 149)
                                    (Just (Vec2 -4 -79))
                                    (Just (Rect -14 -12 27 25))
                                    (Just Back)
                                    (Just 142)
                                    [ Animation "Bank" "closed" Nothing Nothing False (Frames [ "bank_clock3", "bank_clock2", "bank_clock1" ])
                                    , Animation "Bank" "open" Nothing Nothing False (Frames [ "bank_clock1", "bank_clock2", "bank_clock3" ])
                                    ]
                                ]
                            )
            , test "3 of the trimmed fixture's 5 objects have real animations, 5 animation entries total" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\s ->
                                { objectsWithAnimations = s.objects |> List.filter (\o -> not (List.isEmpty o.animations)) |> List.length
                                , totalAnimationEntries = s.objects |> List.concatMap .animations |> List.length
                                }
                            )
                        |> Expect.equal (Ok { objectsWithAnimations = 3, totalAnimationEntries = 5 })
            , test "flyerHolder's \"gone\" animation has an explicit empty frame list, not dropped" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (.objects
                                >> List.filter (\o -> o.name == "flyerHolder")
                                >> List.concatMap .animations
                                >> List.map .name
                            )
                        |> Expect.equal (Ok [ "full", "gone" ])
            , test "size" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .size
                        |> Expect.equal (Ok (Vec2 624 180))
            , test "scaling: all three real breakpoints, none dropped" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.2@0", "1.0@58", ".85@78" ])
            , test "all three walkboxes" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.walkboxes >> List.length)
                        |> Expect.equal (Ok 3)
            ]
        , describe "make / parseScaling (Engine.Room and Engine.Scene have converged onto this one type -- see Scene.elm's own doc)" <|
            [ test "make defaults enter/exit to no-op closures and zakBehavior to Nothing -- real behavior is attached later, by id" <|
                \_ ->
                    let
                        scene =
                            Scene.make "Diner"
                    in
                    Expect.all
                        [ \_ -> scene.enter 1000 |> Expect.equal []
                        , \_ -> scene.exit 1000 |> Expect.equal []
                        , \_ -> scene.zakBehavior |> Expect.equal Nothing
                        ]
                        ()
            , test "decoding a real scene defaults enter/exit/zakBehavior the same way make does -- they aren't in the JSON at all" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\scene -> ( scene.enter 1000, scene.zakBehavior ))
                        |> Expect.equal (Ok ( [], Nothing ))
            , test "parseScaling keeps every point, sorted by y whatever the source order -- the JSON is already top-down (scripts/convert_wimpy.py)" <|
                \_ ->
                    Scene.parseScaling [ "1.2@180", "1.0@122", ".85@102" ]
                        |> Expect.equal [ { y = 102, scale = 0.85 }, { y = 122, scale = 1.0 }, { y = 180, scale = 1.2 } ]
            , test "parseScaling skips unparsable entries; no data at all is an empty curve" <|
                \_ ->
                    Expect.all
                        [ \_ -> Scene.parseScaling [ "oops", ".80@98" ] |> Expect.equal [ { y = 98, scale = 0.8 } ]
                        , \_ -> Scene.parseScaling [] |> Expect.equal []
                        ]
                        ()
            , test "scaleAt: an empty curve is a flat 1.0" <|
                \_ ->
                    Scene.scaleAt [] 42
                        |> Expect.within (Expect.Absolute 0.0001) 1
            , test "scaleAt: a single point is that point's scale everywhere" <|
                \_ ->
                    Scene.scaleAt [ { y = 50, scale = 0.7 } ] 200
                        |> Expect.within (Expect.Absolute 0.0001) 0.7
            , test "scaleAt on Diner's two-point curve: exact at both points, linear between, clamped outside" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.304@166", ".80@98" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 166 |> Expect.within (Expect.Absolute 0.0001) 1.304
                        , \_ -> Scene.scaleAt curve 98 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 132 |> Expect.within (Expect.Absolute 0.0001) ((1.304 + 0.8) / 2)
                        , \_ -> Scene.scaleAt curve 0 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 240 |> Expect.within (Expect.Absolute 0.0001) 1.304
                        ]
                        ()
            , test "scaleAt on Bank's three-point curve interpolates within each segment, not straight from the first point to the last" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.2@180", "1.0@122", ".85@102" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 122 |> Expect.within (Expect.Absolute 0.0001) 1.0
                        , \_ -> Scene.scaleAt curve 112 |> Expect.within (Expect.Absolute 0.0001) 0.925
                        , \_ -> Scene.scaleAt curve 151 |> Expect.within (Expect.Absolute 0.0001) 1.1
                        ]
                        ()
            , test "scaleAt on MainStreet's base curve: the sidewalk (feet at y 154, below the last point) is full size" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.0@151", "0.8@140", "0.60@130" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 154 |> Expect.within (Expect.Absolute 0.0001) 1.0
                        , \_ -> Scene.scaleAt curve 140 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 135 |> Expect.within (Expect.Absolute 0.0001) 0.7
                        ]
                        ()
            ]
        , describe "runEnter / runExit (Zak-first, Elm-closure fallback -- moved here from the now-deleted Test.Room)" <|
            [ test "no zakBehavior at all -- falls back to the room's own Elm enter closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" [] ])

                        ( changes, _ ) =
                            Scene.runEnter room 1000 state
                    in
                    changes |> Expect.equal [ ActorSay 1000 "elm enter" [] ]
            , test "no zakBehavior at all -- falls back to the room's own Elm exit closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" [] ])

                        ( changes, _ ) =
                            Scene.runExit room 1000 state
                    in
                    changes |> Expect.equal [ ActorSay 1000 "elm exit" [] ]
            , test "a zakBehavior with an enter field runs it instead of the Elm closure" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Actor.say_line(self, "Something smells delicious.")
                                        return nil
                                    end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" [] ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runEnter room 1000 state
                    in
                    -- The first three are define_scene's own, for the seeded Diner
                    -- objects the script left out.
                    changes
                        |> Expect.equal
                            [ ActorSetInteractive 3002 False
                            , ActorSetInteractive 3000 False
                            , ActorSetInteractive 3001 False
                            , ActorSay 3 "Something smells delicious." []
                            ]
            , test "a zakBehavior that doesn't define exit falls back to the Elm closure too, not an error" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return nil end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" [] ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runExit room 1000 state
                    in
                    changes |> Expect.equal [ ActorSay 1000 "elm exit" [] ]
            , test "an enter body raising a RuntimeError becomes a ScriptError, and state is left as it was before the call" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return this_name_is_undefined end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, newState ) =
                            Scene.runEnter room 1000 state
                    in
                    Expect.all
                        [ \_ ->
                            case changes of
                                [ ScriptError message ] ->
                                    String.contains "UndefinedName" message |> Expect.equal True

                                other ->
                                    Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                        , \_ -> newState |> Expect.equal state
                        ]
                        ()
            ]
        , test "Scene.current() returns whatever stampCurrentScene last stamped into _current_scene" <|
            \_ ->
                let
                    ( env, state1 ) =
                        (I.initialWorld (Dict.union Natives.natives (Dict.union EngineActor.natives Scene.natives)) |> Tuple.mapSecond DefineHelpersFixture.seedRooms)

                    room =
                        Scene.make "Diner" |> Scene.setZakBehavior (VTable 999)

                    stampedState =
                        EngineActor.stampCurrentScene room state1
                in
                case I.runIncremental env stampedState "return Scene.current()" of
                    Ok ( VTable id, _ ) ->
                        VTable id |> Expect.equal (VTable 999)

                    other ->
                        Expect.fail ("expected Ok (VTable 999, _), got: " ++ Debug.toString other)
        , describe "Scene.enter_from(door) -- queues an enter_scene effect naming the live Actor.select-ed actor and the door's own id, bridged into Engine.WorldChange.ChangeRoom by Main.elm's own handler (out of reach at this native-dispatch layer -- see that handler's own tests/doc)" <|
            [ test "queues an enter_scene effect naming the live selected actor and the door's own id" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            let door = define_actor("MainStreetDoor", {})
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            Scene.enter_from(door)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible" && e.name /= "select_actor") (hostEffects state.pendingEffects)
                                |> Expect.equal [ { name = "enter_scene", args = [ VNumber 1001, VNumber 1000, VNumber 0 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "the effect carries a thread mark, and leaving the room stops only the local threads started before it" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            let door = define_actor("MainStreetDoor", {})
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            Thread.start(function():
                                Thread.wait_for(10)
                                return nil
                            end)
                            Thread.start_global(function():
                                Thread.wait_for(10)
                                return nil
                            end)
                            Scene.enter_from(door)
                            Thread.start(function():
                                Thread.wait_for(10)
                                return nil
                            end)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            let
                                mark =
                                    (hostEffects state.pendingEffects)
                                        |> List.filter (\e -> e.name == "enter_scene")
                                        |> List.concatMap .args
                                        |> List.drop 2
                            in
                            ( mark, Scene.stopLocalThreads 2 state |> .threads |> Dict.keys )
                                -- threads 0 (local, before) and 1 (global) were started
                                -- before the mark (2); 2 (local, after) was started after it.
                                |> Expect.equal ( [ VNumber 2 ], [ 1, 2 ] )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "fails loudly if no actor has been selected yet -- a real RuntimeError, not a silent no-op" <|
                \_ ->
                    runWithStateResult
                        """
                        let door = define_actor("MainStreetDoor", {})
                        return Scene.enter_from(door)
                        """
                        |> Expect.equal (Err (RuntimeError (UndefinedName "_current_actor")))
            , test "a door argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            return Scene.enter_from({ name = "nope" })
                            """
                    of
                        Err (RuntimeError (TypeError { expected })) ->
                            Expect.equal "a door table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.enter_from()"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 0 })))
            ]
        , describe "Scene.transition(name, time) -- queues a start_fx effect naming a whole-screen scene effect and its duration, bridged into Engine.WorldChange.StartFx by Main.elm's own handler; fire-and-continue, a script waits out the duration itself via Thread.wait_for" <|
            [ test "queues a start_fx effect for each real effect name" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            Scene.transition("blinds_down", 0.4)
                            Scene.transition("blinds_up", 0.4)
                            Scene.transition("fade_out", 1.0)
                            Scene.transition("fade_in", 1.0)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            (hostEffects state.pendingEffects)
                                |> Expect.equal
                                    [ { name = "start_fx", args = [ VString "blinds_down", VNumber 0.4 ] }
                                    , { name = "start_fx", args = [ VString "blinds_up", VNumber 0.4 ] }
                                    , { name = "start_fx", args = [ VString "fade_out", VNumber 1.0 ] }
                                    , { name = "start_fx", args = [ VString "fade_in", VNumber 1.0 ] }
                                    ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an unknown effect name is a DomainError, not a crash" <|
                \_ ->
                    case runWithStateResult "return Scene.transition(\"sparkle\", 0.4)" of
                        Err (RuntimeError (DomainError message)) ->
                            String.contains "sparkle" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected DomainError, got: " ++ Debug.toString other)
            , test "a non-number time argument is a TypeError, not a crash" <|
                \_ ->
                    case runWithStateResult "return Scene.transition(\"blinds_down\", \"fast\")" of
                        Err (RuntimeError (TypeError { expected })) ->
                            Expect.equal "a number (duration in seconds)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.transition(\"blinds_down\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        ]
