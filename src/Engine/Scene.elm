module Engine.Scene exposing (Scene, Layer, Bounds, Walkbox, codec)

{-| A scene's *geometry* — background, layers, room bounds, walkboxes —
decoded from a `.wimpy`-derived JSON asset (see `design/Engine
Implementation.md`'s "Geometry vs. behavior" split, and `src/Game/Bank.json`
for a real, complete example ported from DeloresDev's own `Bank.wimpy`).
"Scene" rather than "Room": the same generalization `design/Overview.md`
already uses elsewhere, not tied to indoor/room-shaped spaces specifically.

Uses `miniBill/elm-codec` (`Codec.object`/`Codec.field`/`Codec.buildObject`),
matching this codebase's own established convention — see `SaveGame.elm`
and `Geometry.rectCodec`/`AltMath.Vector2.Extra.codec` — rather than
introducing a second, parallel `Json.Decode`-based style.

**Deliberately omitted for now: `lights` and `objects`.** Both are real,
substantial pieces (objects especially — animations, hotspots, per-object
metadata) better tackled as their own follow-up than folded into this
first pass. Everything else in `src/Game/Bank.json` is decoded here.

**Field-mapping issues found, reported rather than silently smoothed
over:**

  - `ambientLight` (and, once `lights` is tackled, `color1`/`color2`)
    is a string like `"{0.631373,0.537255,0.576471,1}"` — DeloresDev's own
    color encoding, not a standard CSS/hex form `avh4/elm-color`'s `Color`
    understands directly. Kept as a plain `String` here; parsing it into
    a real `Color` is a separate, not-yet-written step (split on `,`
    inside the braces, parse four floats, `Color.fromRgba`).
  - `roomBounds` is a JSON `[[minX, minY], [maxX, maxY]]` pair of
    corners. This does **not** match `Geometry.Rect`
    (`{ position : Vec2, width : Float, height : Float }`) — different
    shape *and* different semantics, not just a naming difference:
    turning one into the other needs a computed subtraction
    (`width = maxX - minX`, etc.), not a straight field-for-field decode.
    Introduced `Bounds` (`{ min : Vec2, max : Vec2 }`) here instead of
    forcing a lossy/computed fit into `Rect` — worth a deliberate decision
    later on whether `Scene` should convert to `Rect` at some point, or
    whether `Rect` itself should grow a corner-pair constructor. It's
    also genuinely not redundant with `roomSize` — confirmed via
    `design/DeloresDev Engine Overview.md:99-100`, whose transcribed
    example has `roomBounds` extent `320×240` against `roomSize`
    `320×180` — so neither field can be derived from the other and
    dropped.
  - `scaling` is a JSON array of `"scale@y"` strings (e.g. `"1.2@0"`,
    three breakpoints in `Bank.json`). `Engine.Scale` — already used by
    the existing `Room` type — is `{ minScale, minY, maxScale, maxY }`,
    exactly **two** named breakpoints, not a list. `Bank.json`'s real
    data has three, so `Engine.Scale` can't represent it faithfully
    without dropping a point. Kept as a plain `List String` here,
    unparsed, rather than silently picking two of the three and calling
    it done — whether `Engine.Scale` should grow to hold an arbitrary
    number of breakpoints (and every other place it's used adjusted
    accordingly) is a real, separate decision.
  - `walkboxes[].polygon` is a single string of semicolon-separated
    `(x,y)` pairs (`"(266,75);(363,75);..."`), DeloresDev's own encoding
    for a polygon — not JSON structure at all, just a string blob at this
    level. Kept as a plain `String` (`Walkbox`); parsing it into real
    points is a separate, not-yet-written step, the same as `polygon`'s
    sibling issues above.
  - `pos`/`roomSize` and every other 2-element numeric array in the JSON
    decode into `AltMath.Vector2.Vec2` (the same type `Engine.elm`'s
    `Actor`/`Room` already use for positions) — but **not** via
    `AltMath.Vector2.Extra.codec`, which encodes/decodes a `Vec2` as a
    JSON *object* (`{"x": ..., "y": ...}`, matching `SaveGame.elm`'s own
    persisted-save-file shape). `Bank.json`'s arrays need a different,
    custom codec (`vec2Codec` below) built directly via `Codec.build`,
    reading/writing a 2-element JSON array instead.

`layers[].zOrder` (renamed here from `zsort`, matching both the JSON's
own field name and `Engine.elm`'s existing `Actor.zOrder : Float`) is the
one place a JSON key and an Elm field name were still deliberately kept
in sync by renaming the *Elm* side, not just decoding under a different
name — every other field above already had a matching camelCase JSON key
to decode from directly.
-}

import AltMath.Vector2 exposing (Vec2)
import Codec exposing (Codec)
import Json.Decode as Decode
import Json.Encode as Encode


type alias Scene =
    { name : String
    , background : String
    , sheet : String
    , roomScale : Int
    , ambientLight : String
    , layers : List Layer
    , roomBounds : Bounds
    , roomSize : Vec2
    , scaling : List String
    , walkboxes : List Walkbox
    }


type alias Layer =
    { name : String
    , parallax : Float
    , zOrder : Int
    }


{-| A room/scene's bounding corners — see this module's own doc for why
this isn't `Geometry.Rect`.
-}
type alias Bounds =
    { min : Vec2
    , max : Vec2
    }


{-| `polygon` stays a raw, unparsed string — see this module's own doc.
-}
type alias Walkbox =
    { polygon : String
    }


codec : Codec Scene
codec =
    Codec.object Scene
        |> Codec.field "name" .name Codec.string
        |> Codec.field "background" .background Codec.string
        |> Codec.field "sheet" .sheet Codec.string
        |> Codec.field "roomScale" .roomScale Codec.int
        |> Codec.field "ambientLight" .ambientLight Codec.string
        |> Codec.field "layers" .layers (Codec.list layerCodec)
        |> Codec.field "roomBounds" .roomBounds boundsCodec
        |> Codec.field "roomSize" .roomSize vec2Codec
        |> Codec.field "scaling" .scaling (Codec.list Codec.string)
        |> Codec.field "walkboxes" .walkboxes (Codec.list walkboxCodec)
        |> Codec.buildObject


layerCodec : Codec Layer
layerCodec =
    Codec.object Layer
        |> Codec.field "name" .name Codec.string
        |> Codec.field "parallax" .parallax Codec.float
        |> Codec.field "zOrder" .zOrder Codec.int
        |> Codec.buildObject


boundsCodec : Codec Bounds
boundsCodec =
    Codec.build
        (\{ min, max } -> Encode.list (Codec.encoder vec2Codec) [ min, max ])
        (Decode.map2 Bounds
            (Decode.index 0 (Codec.decoder vec2Codec))
            (Decode.index 1 (Codec.decoder vec2Codec))
        )


walkboxCodec : Codec Walkbox
walkboxCodec =
    Codec.object Walkbox
        |> Codec.field "polygon" .polygon Codec.string
        |> Codec.buildObject


{-| A 2-element JSON array (`[x, y]`), unlike
`AltMath.Vector2.Extra.codec` — see this module's own doc for why a
second, distinct `Vec2` codec is needed here rather than reusing it.
-}
vec2Codec : Codec Vec2
vec2Codec =
    Codec.build
        (\{ x, y } -> Encode.list Encode.float [ x, y ])
        (Decode.map2 Vec2
            (Decode.index 0 Decode.float)
            (Decode.index 1 Decode.float)
        )
