module Engine.SpriteSheet exposing
    ( SpriteSheet
    , codec
    , frame
    , resolveFrames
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

**Deliberately not decoded, reported rather than silently smoothed over:**

  - `rotated` — real in the TexturePacker format (a 90°-rotated pack), but
    `false` for every frame in both real files checked (`Bank.json`: 0/37,
    `Delores.json`: 0/414) — no evidence yet that anything in this
    pipeline actually produces a rotated frame, so left unhandled rather
    than guessed at.
  - `trimmed`/`spriteSourceSize`/`sourceSize` — **not** a rare case:
    `trimmed` is `true` for the large majority of real frames (20/37 in
    `Bank.json`, 408/414 in `Delores.json`) — TexturePacker crops
    transparent padding by default, and a trimmed frame's packed rect is
    smaller than, and offset within, its original `sourceSize`. Ignoring
    this will shift where a sprite visually sits relative to its
    intended pivot once real trimmed art is actually rendered. Left
    undecoded here anyway, on purpose: `Sprite.render`'s own
    `renderHelp` doesn't account for a trim offset either today, so
    decoding these fields now would have nothing to consume them yet —
    revisit both together when sprite rendering actually needs to be
    pixel-accurate against real (trimmed) art.
  - `meta.version`/`app`/`format`/`scale`/`smartupdate` — TexturePacker's
    own bookkeeping, no use for any of it here; only `meta.image` (which
    `.png` this atlas pairs with) is kept.

-}

import Codec exposing (Codec)
import Dict exposing (Dict)
import Sprite exposing (Frame)


type alias SpriteSheet =
    { image : String
    , frames : Dict String Frame
    }


{-| The pixel rect for a named frame, if this sheet has one — e.g.
`frame "bank_clock1" sheet`, matching a `Bank.json` object's own
`animations[].frames[]` string entries (once those are decoded).
-}
frame : String -> SpriteSheet -> Maybe Frame
frame name sheet =
    Dict.get name sheet.frames


{-| `frame` for a whole `Engine.Animation.Animation`/`Layer`'s `frames`
list at once — same order, same length, one `Maybe Frame` per name.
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
resolveFrames : SpriteSheet -> List String -> List (Maybe Frame)
resolveFrames sheet names =
    List.map (\name -> frame name sheet) names


codec : Codec SpriteSheet
codec =
    Codec.object (\meta frames -> SpriteSheet meta.image frames)
        |> Codec.field "meta" (\sheet -> { image = sheet.image }) metaCodec
        |> Codec.field "frames" .frames (Codec.dict frameEntryCodec)
        |> Codec.buildObject


type alias Meta =
    { image : String }


metaCodec : Codec Meta
metaCodec =
    Codec.object Meta
        |> Codec.field "image" .image Codec.string
        |> Codec.buildObject


{-| One `frames{}` entry is `{"frame": {x,y,w,h}, "rotated": ..., ...}` —
only the nested `"frame"` rect is kept (see this module's own doc for
what's dropped and why), so the outer object collapses straight down to
`Frame` itself rather than a wrapper record.
-}
frameEntryCodec : Codec Frame
frameEntryCodec =
    Codec.object identity
        |> Codec.field "frame" identity frameRectCodec
        |> Codec.buildObject


{-| `w`/`h` in the JSON, matching `Sprite.Frame`'s existing `width`/
`height` field names -- the same kind of JSON-key-to-Elm-field rename
`Engine.Scene`'s `layers[].zOrder` already does.
-}
frameRectCodec : Codec Frame
frameRectCodec =
    Codec.object Frame
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.field "w" .width Codec.float
        |> Codec.field "h" .height Codec.float
        |> Codec.buildObject
