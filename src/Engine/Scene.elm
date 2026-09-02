module Engine.Scene exposing (Scene, Layer, Bounds, Walkbox, ObjectKind(..), codec)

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
`ObjectKind` (below) is sketched — type only, not wired into `Scene`/
`codec` yet — so the vocabulary for that follow-up is settled and
grounded in real sources before anyone has to rediscover it.

**Field-mapping issues found, reported rather than silently smoothed
over:**

  - `ambientLight` (and, once `lights` is tackled, `color1`/`color2`)
    is a string like `"{0.631373,0.537255,0.576471,1}"` — DeloresDev's own
    color encoding, not a standard CSS/hex form `avh4/elm-color`'s `Color`
    understands directly. Kept as a plain `String` here; parsing it into
    a real `Color` is a separate, not-yet-written step (split on `,`
    inside the braces, parse four floats, `Color.fromRgba`).
  - `roomBounds` is a corner pair (`{ min : Vec2, max : Vec2 }`, JSON
    `{"min": {...}, "max": {...}}`). This does **not** match
    `Geometry.Rect` (`{ position : Vec2, width : Float, height : Float }`)
    — different shape *and* different semantics, not just a naming
    difference: turning one into the other needs a computed subtraction
    (`width = maxX - minX`, etc.), not a straight field-for-field decode.
    Introduced `Bounds` here instead of forcing a lossy/computed fit into
    `Rect` — worth a deliberate decision later on whether `Scene` should
    convert to `Rect` at some point, or whether `Rect` itself should grow
    a corner-pair constructor. It's also genuinely not redundant with
    `roomSize` — confirmed via `design/DeloresDev Engine Overview.md:99-100`,
    whose transcribed example has `roomBounds` extent `320×240` against
    `roomSize` `320×180` — so neither field can be derived from the other
    and dropped.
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
  - **Resolved:** `roomSize`, and `roomBounds`' two corners, decode via
    the same `AltMath.Vector2.Extra.codec` `SaveGame.elm`/`Geometry.elm`
    already use for every other `Vec2` in this codebase — a JSON *object*
    (`{"x": ..., "y": ...}`), not a `[x, y]` array. `Bank.json` was
    changed to match (originally ported from `.wimpy`'s own `(x,y)`
    tuple syntax as a 2-element array, per the earlier, now-superseded
    conversion) specifically so no second, bespoke `Vec2` codec is
    needed here — `Bounds` itself is now an ordinary `Codec.object`
    composition too, not a hand-rolled one, for the same reason.
    **`objects`/`lights` haven't been converted** (`pos`/`hotspot`/
    `usepos`/`usepos2`/`clipping` there are still `.wimpy`-style
    `[x, y]`/`[[x,y],[x,y]]` arrays) — they're not decoded by this module
    at all yet, so it didn't seem right to convert data nothing reads;
    whoever tackles `objects`/`lights` next will need to either convert
    those too (for the same one-`Vec2`-codec benefit) or give them their
    own array-based codec.

`layers[].zOrder` (renamed here from `zsort`, matching both the JSON's
own field name and `Engine.elm`'s existing `Actor.zOrder : Float`) is the
one place a JSON key and an Elm field name were still deliberately kept
in sync by renaming the *Elm* side, not just decoding under a different
name — every other field above already had a matching camelCase JSON key
to decode from directly.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)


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


{-| What kind of thing one `objects[]` entry is — **sketched for future
reference only**, not yet wired into `Scene`/`codec` (`objects` itself is
still deliberately undecoded, see this module's own doc). Grounded in
`.wimpy`'s own real classification, not invented: `design/DeloresDev
Engine Overview.md`'s synthesized data-model table names this exact set
— *"Room object (hotspot/prop/spot/trigger)"* (`Overview.md:369`) — and
`src/Game/Bank.wimpy`/`Bank.json` has real, concrete examples of each
(`bankTellerSpot`/`jumpSpot` are `spot: 1`; `bankTeller`/`bankDesk`/
`leatherChair` are `prop: 1`; most others are the default `Hotspot` case).

**Confirmed exactly, not just plausible, against the real, related
ScummVM `engines/twp` engine** (a modern, open-source reimplementation of
the actual Thimbleweed Park engine — same lineage as DeloresDev, per the
user, using Squirrel directly rather than Dinky): `engines/twp/object.h`
has `enum ObjectType { otNone, otProp, otSpot, otTrigger };`, populated by
`engines/twp/room.cpp`'s `toObjectType`, which reads the identical
`prop`/`spot`/`trigger` wimpy JSON keys used here. Byte-for-byte the same
four-way split, from the actual engine source, not a documentation
paraphrase — see `design/Engine Implementation.md`'s "Cross-checking
against a real, related engine" section for the full citation and the
important caveat that engine uses a different verb-selection UI than
DeloresDev's.

This is **not** a capability/flag system — an object is one of these four
kinds, not some combination of them, matching how `Overview.md` itself
describes each as mutually exclusive rather than combinable:

  - `Hotspot` — the default: has a real `hotspot` (clickable area) and is
    fully interactive (verbs, animations). DeloresDev's own table names
    this case "hotspot," not "interactive" — kept that name rather than
    inventing a different one, per this session's own "verify, don't
    assume" rule.
  - `Prop` (`prop: 1`) — *"purely decorative (non-interactive) layered
    art, no hotspot"* (`Overview.md:86`).
  - `Trigger` (`trigger: 1`) — *"invisible zone objects used for
    camera/logic triggers"* (`Overview.md:87-89`).
  - `Spot` (`spot: 1`) — *"named walk-to positions actors are moved to
    programmatically"* (`Overview.md:90-92`), no rendering at all.

**Which position-ish fields each kind actually carries, verified by
cross-tabulating all 44 objects in `src/Game/Bank.json` against their
real fields** (not assumed from the prose above alone):

```
Kind      position  usePosition  hotspot  useDirection
Hotspot      x           x          x           x
Trigger      x           x          x           x
Prop         x           -          -           -
Spot         x           -          -           x
```

Two things worth knowing before ever writing the decoder for this:

  - **`Spot` is not position-only** — every one of the 15 `spot: 1`
    objects also has `useDirection` (a spot is somewhere an actor gets
    walked to and must face a particular way once there — the same
    reason `Hotspot`/`Trigger` need a direction; `Prop`, which nothing
    ever interacts with, needs none at all).
  - **`Hotspot` and `Trigger` are field-shape-identical.** The *only*
    thing distinguishing them in the JSON is the explicit `trigger: 1`
    key itself — `ObjectKind` can't be inferred from which fields are
    present for this one pair, only from checking that key directly.
    (`Bank.json` has exactly one `trigger: 1` object, `triggerTest` — this
    is a single data point, not a confirmed rule, if another room file
    ever gets ported.)

Explicitly **not** modeling a `door_verbs`-style capability flag here (see
`design/Engine Implementation.md`'s "Verbs" section) — that turned out to
be a one-time, construction-time convenience that pre-populates ordinary
`verb_*` fields, not a persistent trait an object carries, so it doesn't
belong in a *kind* classification like this one at all.
-}
type ObjectKind
    = Hotspot
    | Prop
    | Trigger
    | Spot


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
        |> Codec.field "roomSize" .roomSize Vector2.codec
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
    Codec.object Bounds
        |> Codec.field "min" .min Vector2.codec
        |> Codec.field "max" .max Vector2.codec
        |> Codec.buildObject


walkboxCodec : Codec Walkbox
walkboxCodec =
    Codec.object Walkbox
        |> Codec.field "polygon" .polygon Codec.string
        |> Codec.buildObject
