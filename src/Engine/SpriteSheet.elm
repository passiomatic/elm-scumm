module Engine.SpriteSheet exposing
    ( FrameGeometry
    , SpriteSheet
    , codec
    , frame
    , resolveFrames
    , sourceSize
    )

{-| A packed texture atlas — `SpriteSheets/<Name>.json`, paired with
`SpriteSheets/<Name>.png` — decoded from the real, standard TexturePacker
JSON-_hash_ format (confirmed against real assets, `SpriteSheets/Bank.json`/
`Delores.json`, and against `design/DeloresDev Engine Overview.md`'s own
documented convention, lines 170-188/372-373: `frames{name:{frame:{x,y,w,h},
sourceSize}}` plus a `meta` block naming the paired `.png`). This is the
"frame name → pixel rect" half of DeloresDev's own art pipeline only —
_not_ the separate, layered "Actor animation rig" format
(`Engine.Animation`'s own `Animation/<Name>.json`), which composites
multiple named frames from a sheet like this one across layers
(body/head-variants/blink) — resolving one of *those* animations' frame
names against a sheet like this one is exactly what `resolveFrames`,
below, is for.

**Resolved: `spriteSourceSize`/`sourceSize` decode too, not just `frame`
— needed once a real viewer actually has to render trimmed art
pixel-accurately** (`Tools/AnimationStudio`). See `FrameGeometry`'s own doc
for the shape and why no branching on `trimmed` is needed at all.

**Still deliberately not decoded:**

  - `rotated` — real in the TexturePacker format (a 90°-rotated pack), but
    `false` for every frame in both real files checked (`Bank.json`: 0/37,
    `Delores.json`: 0/414) — no evidence yet that anything in this
    pipeline actually produces a rotated frame, so left unhandled rather
    than guessed at.
  - `trimmed` itself — the boolean flag is redundant once `offset`/
    `sourceSize` are decoded uniformly (see `FrameGeometry`'s own doc): an
    untrimmed frame is just the degenerate case (`offset = (0,0)`,
    `sourceSize` equal to `frame`'s own width/height), confirmed for
    every untrimmed frame in both real files (checked, 0 exceptions).
  - `spriteSourceSize.w`/`.h` — always exactly equal to `frame`'s own
    `w`/`h` in both real files checked (451/451 frames, 0 exceptions),
    so storing them again would be pure duplication; only `.x`/`.y`
    (the trim offset) are kept.
  - `meta.version`/`app`/`format`/`scale`/`smartupdate` — TexturePacker's
    own bookkeeping, no use for any of it here; only `meta.image` (which
    `.png` this atlas pairs with) is kept.

-}

import AltMath.Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Dict exposing (Dict)
import Engine.Geometry as Geometry exposing (Rect)


type alias SpriteSheet =
    { image : String
    , frames : Dict String FrameGeometry
    }


{-| One atlas frame's full geometry — `frame` is the packed rect to crop
from the atlas image (`Geometry.Rect`, reused verbatim rather than a
bespoke type: TexturePacker's own `{x,y,w,h}` shape is already exactly
`Rect`'s `{x,y,width,height}` once `w`/`h` are renamed, same as this
codebase's own hotspot rects); `offset` (TexturePacker's own
`spriteSourceSize.x`/`.y`) is where that trimmed content sits within the
sprite's original, untrimmed `sourceSize` canvas. To render a frame
positioned correctly relative to its siblings — so a heavily-trimmed
frame doesn't visually jump relative to a less-trimmed one — draw `frame`
at `offset` inside a canvas sized to `sourceSize`, not at `(0,0)` inside a
canvas sized to `frame`'s own width/height.

This formula needs no special-casing for whether TexturePacker actually
trimmed a given frame: checked every untrimmed frame in both real files
(`Bank.json`/`Delores.json`, 0 exceptions) and `offset` is always `(0,0)`
with `sourceSize` exactly equal to `frame`'s own width/height there too —
the same "draw `frame` at `offset` inside `sourceSize`" recipe already
gives the right (identity) answer, which is why `trimmed` itself doesn't
need decoding at all.
-}
type alias FrameGeometry =
    { frame : Rect
    , offset : Vec2
    , sourceSize : Vec2
    }


{-| The full geometry for a named frame, if this sheet has one — e.g.
`frame "bank_clock1" sheet`, matching a `Bank.json` object's own
`animations[].frames[]` string entries.
-}
frame : String -> SpriteSheet -> Maybe FrameGeometry
frame name sheet =
    Dict.get name sheet.frames


{-| Any one frame's `sourceSize` -- every frame in a real costume sheet
shares the exact same one (confirmed against `SpriteSheets/Delores.json`:
414 frames, a single distinct `sourceSize`), so there's no "which frame"
to choose between; `Nothing` only for a literally-empty sheet. Exists so
callers that just need "this costume's own pixel canvas size" (e.g.
`Main.elm`'s `actorSize`, for `Engine.Actor`'s anchor math) don't have to
resolve a specific animation/layer/frame first just to read a value
that's the same for all of them.
-}
sourceSize : SpriteSheet -> Maybe Vec2
sourceSize sheet =
    sheet.frames |> Dict.values |> List.head |> Maybe.map .sourceSize


{-| `frame` for a whole `Engine.Animation.Animation`/`Layer`'s `frames`
list at once — same order, same length, one `Maybe FrameGeometry` per name.
Deliberately lenient, not a `Result` that fails on the first miss:
cross-checking every real frame name both real animation assets
reference against their real sheets showed this genuinely needs to
tolerate gaps, not just handle them in theory —
`SpriteSheets/Bank.json` resolves all 28 of `Bank.json`'s own object
animation frame names cleanly, but `SpriteSheets/Delores.json` is
missing 6 of the 419 names `Animation/DeloresAnimation.json` references:
one is `"null"` itself, used as a deliberate placeholder for "no frame
here" on several `walk_*` animations' `"splash"` layer (most of a walk
cycle has no splash effect); the other 5 (`photo_rdin_body20`/`21`/`22`,
`photo_rdout_body7`/`8`) are genuinely missing art, not something this
codebase caused. No special-casing needed for `"null"` either — it's
simply not a key in any real sheet, so it naturally resolves to
`Nothing` via the same ordinary lookup a real typo would hit, same as
any other gap; a caller decides how to render (or skip) a `Nothing`
frame, rather than one bad name failing an entire animation.
-}
resolveFrames : SpriteSheet -> List String -> List (Maybe FrameGeometry)
resolveFrames sheet names =
    List.map (\name -> frame name sheet) names


codec : Codec SpriteSheet
codec =
    Codec.object (\meta frames -> SpriteSheet meta.image frames)
        |> Codec.field "meta" (\sheet -> { image = sheet.image }) metaCodec
        |> Codec.field "frames" .frames (Codec.dict frameGeometryCodec)
        |> Codec.buildObject


type alias Meta =
    { image : String }


metaCodec : Codec Meta
metaCodec =
    Codec.object Meta
        |> Codec.field "image" .image Codec.string
        |> Codec.buildObject


{-| `spriteSourceSize` decodes via the same `{"x":..,"y":..}`-shaped
`AltMath.Vector2.Extra.codec` used everywhere else in this codebase —
its own `w`/`h` keys are simply never asked for (see this module's own
doc for why they'd be redundant anyway), which is enough for an ordinary
codec to ignore them, the same as any other unrecognized JSON key.
-}
frameGeometryCodec : Codec FrameGeometry
frameGeometryCodec =
    Codec.object FrameGeometry
        |> Codec.field "frame" .frame frameRectCodec
        |> Codec.field "spriteSourceSize" .offset Vector2.codec
        |> Codec.field "sourceSize" .sourceSize sourceSizeCodec
        |> Codec.buildObject


{-| `w`/`h` in the JSON, matching `Geometry.Rect`'s existing `width`/
`height` field names -- the same kind of JSON-key-to-Elm-field rename
`Engine.Scene`'s `layers[].zOrder` already does.
-}
frameRectCodec : Codec Rect
frameRectCodec =
    Codec.object Rect
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.field "w" .width Codec.float
        |> Codec.field "h" .height Codec.float
        |> Codec.buildObject


{-| `sourceSize` is `{"w": ..., "h": ...}`, no `x`/`y` at all — a plain
`w`/`h`-to-`Vec2` rename, the same shape `frameRectCodec` already needs
for `Frame`'s own `width`/`height`.
-}
sourceSizeCodec : Codec Vec2
sourceSizeCodec =
    Codec.object Vec2
        |> Codec.field "w" .x Codec.float
        |> Codec.field "h" .y Codec.float
        |> Codec.buildObject
