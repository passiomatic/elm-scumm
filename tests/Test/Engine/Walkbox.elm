module Test.Engine.Walkbox exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Engine.Walkbox as Walkbox exposing (Walkbox)
import Expect
import Set
import Test exposing (Test, describe, test)


{-| A plain 10x10 square, corners `(0,0)`-`(10,10)` -- used across
`contains`/`clampToWalkable`/`visible` so expected values stay easy to
hand-verify without going through `codec`'s own string-parsing at all
(that's covered separately, below).
-}
square : Walkbox
square =
    { name = Nothing
    , polygon =
        [ Vec2 0 0
        , Vec2 10 0
        , Vec2 10 10
        , Vec2 0 10
        ]
    }


{-| A second, disjoint square, corners `(100,0)`-`(110,10)` -- for
`containsAny`/`clampToWalkable` cases spanning more than one walkbox.
-}
farSquare : Walkbox
farSquare =
    { name = Just "far"
    , polygon =
        [ Vec2 100 0
        , Vec2 110 0
        , Vec2 110 10
        , Vec2 100 10
        ]
    }


{-| A U: a bar along the top, `y` 0-10, and two arms hanging from it,
`x` 0-10 and 20-30, down to `y` 30, with a notch between them.
-}
uShape : Walkbox
uShape =
    { name = Nothing
    , polygon =
        [ Vec2 0 0
        , Vec2 30 0
        , Vec2 30 30
        , Vec2 20 30
        , Vec2 20 10
        , Vec2 10 10
        , Vec2 10 30
        , Vec2 0 30
        ]
    }


{-| A diamond whose top and bottom vertices, `(10, 0)` and `(10, 20)`,
line up vertically.
-}
diamond : Walkbox
diamond =
    { name = Nothing
    , polygon =
        [ Vec2 10 0
        , Vec2 20 10
        , Vec2 10 20
        , Vec2 0 10
        ]
    }


suite : Test
suite =
    describe "Engine.Walkbox"
        [ describe "codec" <|
            [ test "decodes the polygon's points as they are, no flip -- the JSON is already top-down from conversion (scripts/convert_wimpy.py), keeps name" <|
                \_ ->
                    Codec.decodeString Walkbox.codec """{"name":"foo","polygon":[{"x":0,"y":0},{"x":10,"y":0},{"x":10,"y":10},{"x":0,"y":10}]}"""
                        |> Expect.equal
                            (Ok
                                { name = Just "foo"
                                , polygon = [ Vec2 0 0, Vec2 10 0, Vec2 10 10, Vec2 0 10 ]
                                }
                            )
            , test "a malformed point fails to decode, instead of being silently dropped" <|
                \_ ->
                    Codec.decodeString Walkbox.codec """{"polygon":[{"x":0,"y":0},"garbage",{"x":10,"y":10}]}"""
                        |> Expect.err
            , test "fed one of Diner's own real, already-normalized walkboxes" <|
                \_ ->
                    Codec.decodeString Walkbox.codec """{"polygon":[{"x":3,"y":127},{"x":466,"y":127},{"x":469,"y":166},{"x":15,"y":166}]}"""
                        |> Result.map .polygon
                        |> Expect.equal (Ok [ Vec2 3 127, Vec2 466 127, Vec2 469 166, Vec2 15 166 ])
            , test "a walkbox with no name decodes name as Nothing" <|
                \_ ->
                    Codec.decodeString Walkbox.codec """{"polygon":[{"x":0,"y":0},{"x":10,"y":0},{"x":10,"y":10}]}"""
                        |> Result.map .name
                        |> Expect.equal (Ok Nothing)
            , test "round-trips through encode/decode unchanged -- a real, working encoder, even though nothing in this codebase currently calls Engine.Scene.codec's own encode side in practice" <|
                \_ ->
                    Codec.encoder Walkbox.codec farSquare
                        |> Codec.decodeValue Walkbox.codec
                        |> Expect.equal (Ok farSquare)
            ]
        , describe "contains / containsAny" <|
            [ test "a point well inside the polygon is contained" <|
                \_ ->
                    Walkbox.contains (Vec2 5 5) square
                        |> Expect.equal True
            , test "a point well outside the polygon is not contained" <|
                \_ ->
                    Walkbox.contains (Vec2 50 50) square
                        |> Expect.equal False
            , test "a point on an edge, or within TWP's tolerance of it, is contained" <|
                \_ ->
                    [ Vec2 5 0, Vec2 5 -0.5, Vec2 10.3 5 ]
                        |> List.map (\point -> Walkbox.contains point square)
                        |> Expect.equal [ True, True, True ]
            , test "a point just past that tolerance is not" <|
                \_ ->
                    [ Vec2 5 -1, Vec2 11 5 ]
                        |> List.map (\point -> Walkbox.contains point square)
                        |> Expect.equal [ False, False ]
            , test "containsAnyStrictly has no tolerance outside the boundary" <|
                \_ ->
                    ( Walkbox.containsAnyStrictly (Vec2 5 -0.5) [ square ], Walkbox.containsAnyStrictly (Vec2 5 5) [ square ] )
                        |> Expect.equal ( False, True )
            , test "a concave walkbox contains its arms and its bar, not the notch between them" <|
                \_ ->
                    [ Vec2 5 20, Vec2 25 25, Vec2 15 5, Vec2 15 20 ]
                        |> List.map (\point -> Walkbox.containsAnyStrictly point [ uShape ])
                        |> Expect.equal [ True, True, True, False ]
            , test "a point straight above or below a vertex counts that vertex once" <|
                \_ ->
                    -- The ray from (10, 5) passes through (10, 20) only; the
                    -- one from (10, -5) through both (10, 0) and (10, 20).
                    ( Walkbox.containsAnyStrictly (Vec2 10 5) [ diamond ], Walkbox.containsAnyStrictly (Vec2 10 -5) [ diamond ] )
                        |> Expect.equal ( True, False )
            , test "a degenerate polygon (fewer than 3 points) contains nothing" <|
                \_ ->
                    Walkbox.contains (Vec2 0 0) { name = Nothing, polygon = [ Vec2 0 0, Vec2 1 1 ] }
                        |> Expect.equal False
            , test "containsAny is true if the point is inside any one of several walkboxes" <|
                \_ ->
                    Walkbox.containsAny (Vec2 105 5) [ square, farSquare ]
                        |> Expect.equal True
            , test "containsAny is false if the point is outside every walkbox" <|
                \_ ->
                    Walkbox.containsAny (Vec2 50 5) [ square, farSquare ]
                        |> Expect.equal False
            , test "containsAny against an empty walkbox list is false, not a crash" <|
                \_ ->
                    Walkbox.containsAny (Vec2 5 5) []
                        |> Expect.equal False
            ]
        , describe "enabled" <|
            [ test "a disabled named walkbox is filtered out" <|
                \_ ->
                    Walkbox.enabled (Set.fromList [ "far" ]) [ square, farSquare ]
                        |> Expect.equal [ square ]
            , test "a nameless walkbox is never filtered, regardless of the disabled set" <|
                \_ ->
                    Walkbox.enabled (Set.fromList [ "anything", "everything" ]) [ square ]
                        |> Expect.equal [ square ]
            , test "an empty disabled set filters nothing out" <|
                \_ ->
                    Walkbox.enabled Set.empty [ square, farSquare ]
                        |> Expect.equal [ square, farSquare ]
            ]
        , describe "clampToWalkable" <|
            [ test "a point already inside a walkbox is returned unchanged" <|
                \_ ->
                    Walkbox.clampToWalkable (Vec2 5 5) [ square ]
                        |> Expect.equal (Vec2 5 5)
            , test "a point outside every walkbox clamps to the nearest edge point" <|
                \_ ->
                    -- Straight right of the square, midway up its right edge (10,5) -- the
                    -- nearest point on its boundary.
                    Walkbox.clampToWalkable (Vec2 50 5) [ square ]
                        |> Expect.equal (Vec2 10 5)
            , test "clamps to whichever of several walkboxes is actually nearest" <|
                \_ ->
                    -- Closer to farSquare's left edge (100,5) than to square's right edge (10,5).
                    Walkbox.clampToWalkable (Vec2 90 5) [ square, farSquare ]
                        |> Expect.equal (Vec2 100 5)
            , test "no walkboxes at all returns the point unchanged, not a crash" <|
                \_ ->
                    Walkbox.clampToWalkable (Vec2 5 5) []
                        |> Expect.equal (Vec2 5 5)
            ]
        ]
