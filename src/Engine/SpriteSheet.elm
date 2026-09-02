module Engine.SpriteSheet exposing
    ( SpriteSheet
    , codec
    , frame
    )

{-| A packed texture atlas — `SpriteSheets/<Name>.json`, paired with
`SpriteSheets/<Name>.png` — decoded from the real, standard TexturePacker
JSON-_hash_ format (confirmed against real assets, `SpriteSheets/Bank.json`/
`Delores.json`, and against `design/DeloresDev Engine Overview.md`'s own
documented convention, lines 170-188/372-373: `frames{name:{frame:{x,y,w,h},
sourceSize}}` plus a `meta` block naming the paired `.png`). This is the
"frame name → pixel rect" half of DeloresDev's own art pipeline only —
_not_ the separate, layered "Actor animation rig" format
(`Animation/<Name>Animation.json`, itself custom Wimpy/Dinky-ish text, not
real JSON), which composites multiple named frames from a sheet like this
one across layers (body/head-variants/blink) — that's a different,
not-yet-tackled piece, and no asset for it exists in this repo yet.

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
