module Engine.Scene exposing (Scene, LayerEntry, Bounds, Walkbox, ObjectKind(..), ObjectEntry, codec)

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

**Deliberately omitted for now: `lights`, and most of `objects`.** `lights`
is a real, substantial piece better tackled as its own follow-up. `objects`
is now decoded (`ObjectEntry`, below) for its *geometry* only — position,
hotspot, use-position/direction, kind — matching exactly what a scene-
assembly step (merging this with a Zak-defined scene's own behavior
records) needs. Per-object `animations`/frame lists and the handful of
other object-level fields not listed in `ObjectEntry` are not decoded —
narrower in scope than "everything `objects[]` has," on purpose.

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
    `objects[].position`/`usePosition`/`hotspot` were converted the same
    way, for the same benefit, once `ObjectEntry` (below) needed them.
    `objects[].usePosition2`/`useDirection2` (the small number of objects
    with a second interaction angle, e.g. `wallClock`) and `lights`' own
    `pos`/`clipping` are still `.wimpy`-style arrays, left unconverted —
    nothing decodes them yet, so there was nothing to gain by converting
    them ahead of need.
  - `objects[].kind` (`ObjectEntry`, below) isn't decoded from one JSON
    key — it's derived from *presence* of `prop`/`spot`/`trigger`
    (`Bank.json` encodes these as `1`, not a real JSON boolean, matching
    `.wimpy`'s own `prop: 1`), so `objectEntryCodec` is a hand-built
    `Codec.build`, not an ordinary `Codec.object` field-for-field
    composition — the one field here that doesn't fit that shape.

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
import Engine.Direction as Direction exposing (Direction)
import Json.Decode as Decode
import Json.Encode as Encode


type alias Scene =
    { name : String
    , background : String
    , sheet : String
    , roomScale : Int
    , ambientLight : String
    , layers : List LayerEntry
    , objects : List ObjectEntry
    , roomBounds : Bounds
    , roomSize : Vec2
    , scaling : List String
    , walkboxes : List Walkbox
    }


type alias LayerEntry =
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


{-| What kind of thing one `objects[]` entry is — one field of
`ObjectEntry`, below. Grounded in
`.wimpy`'s own real classification, not invented: `design/DeloresDev
Engine Overview.md`'s synthesized data-model table names this exact set
— *"Room object (hotspot/prop/spot/trigger)"* (`Overview.md:369`) — and
`src/Game/Bank.wimpy`/`Bank.json` has real, concrete examples of each
(`bankTellerSpot`/`jumpSpot` are `spot: 1`; `bankTeller`/`bankDesk`/
`leatherChair` are `prop: 1`; most others are the default `Default` case).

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

  - `Default` — the default: has a real `hotspot` (clickable area) and is
    fully interactive (verbs, animations). DeloresDev's own table names
    this case "hotspot," but that name is misleading here: `Trigger`
    carries a `hotspot` field too (see the table below), so `hotspot` isn't
    a distinguishing feature of this one variant — named for what it
    structurally is (the fallback case when no `prop`/`spot`/`trigger` key
    is present), not for the field it happens to share with `Trigger`.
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
Default      x           x          x           x
Trigger      x           x          x           x
Prop         x           -          -           -
Spot         x           -          -           x
```

Two things worth knowing before ever writing the decoder for this:

  - **`Spot` is not position-only** — every one of the 15 `spot: 1`
    objects also has `useDirection` (a spot is somewhere an actor gets
    walked to and must face a particular way once there — the same
    reason `Default`/`Trigger` need a direction; `Prop`, which nothing
    ever interacts with, needs none at all).
  - **`Default` and `Trigger` are field-shape-identical.** The *only*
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
    = Default
    | Prop
    | Trigger
    | Spot


{-| One `objects[]` entry's *geometry* — everything a scene-assembly step
(merging this against a Zak-defined scene's own behavior records by name)
needs: `kind`, position, and the use-position/direction pair, when the
`kind` has them (see `ObjectKind`'s own doc for exactly which kinds carry
which of these, verified against real data). Deliberately not the *whole*
`objects[]` entry — `animations`/frame lists and everything else aren't
decoded, on purpose (see this module's own doc).
-}
type alias ObjectEntry =
    { name : String
    , kind : ObjectKind
    , position : Vec2
    , usePosition : Maybe Vec2
    , hotspot : Maybe Bounds
    , useDirection : Maybe Direction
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
        |> Codec.field "objects" .objects (Codec.list objectEntryCodec)
        |> Codec.field "roomBounds" .roomBounds boundsCodec
        |> Codec.field "roomSize" .roomSize Vector2.codec
        |> Codec.field "scaling" .scaling (Codec.list Codec.string)
        |> Codec.field "walkboxes" .walkboxes (Codec.list walkboxCodec)
        |> Codec.buildObject


layerCodec : Codec LayerEntry
layerCodec =
    Codec.object LayerEntry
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


{-| Not an ordinary `Codec.object` composition — `kind` doesn't correspond
to one JSON key, it's derived from *presence* of `prop`/`spot`/`trigger`
(see this module's own doc) — so this is a hand-built `Codec.build`
instead, reusing `Codec.decoder`/`Codec.encoder` on the sub-codecs
(`Vector2.codec`, `boundsCodec`, `Direction.codec`) that do fit that shape.
-}
objectEntryCodec : Codec ObjectEntry
objectEntryCodec =
    Codec.build encodeObjectEntry decodeObjectEntry


encodeObjectEntry : ObjectEntry -> Encode.Value
encodeObjectEntry entry =
    Encode.object
        (List.filterMap identity
            [ Just ( "name", Encode.string entry.name )
            , case entry.kind of
                Default ->
                    Nothing

                Prop ->
                    Just ( "prop", Encode.int 1 )

                Trigger ->
                    Just ( "trigger", Encode.int 1 )

                Spot ->
                    Just ( "spot", Encode.int 1 )
            , Just ( "position", Codec.encoder Vector2.codec entry.position )
            , Maybe.map (\v -> ( "usePosition", Codec.encoder Vector2.codec v )) entry.usePosition
            , Maybe.map (\b -> ( "hotspot", Codec.encoder boundsCodec b )) entry.hotspot
            , Maybe.map (\d -> ( "useDirection", Codec.encoder Direction.codec d )) entry.useDirection
            ]
        )


decodeObjectEntry : Decode.Decoder ObjectEntry
decodeObjectEntry =
    Decode.map6 ObjectEntry
        (Decode.field "name" Decode.string)
        objectKindDecoder
        (Decode.field "position" (Codec.decoder Vector2.codec))
        (Decode.maybe (Decode.field "usePosition" (Codec.decoder Vector2.codec)))
        (Decode.maybe (Decode.field "hotspot" (Codec.decoder boundsCodec)))
        (Decode.maybe (Decode.field "useDirection" (Codec.decoder Direction.codec)))


{-| `prop`/`spot`/`trigger` are presence-based, matching `.wimpy`'s own
`prop: 1` encoding (a `1`, not a real JSON boolean) — checked in the same
priority order the real `engines/twp/room.cpp`'s `toObjectType` uses.
-}
objectKindDecoder : Decode.Decoder ObjectKind
objectKindDecoder =
    Decode.map3
        (\isProp isSpot isTrigger ->
            if isProp then
                Prop

            else if isSpot then
                Spot

            else if isTrigger then
                Trigger

            else
                Default
        )
        (keyPresentDecoder "prop")
        (keyPresentDecoder "spot")
        (keyPresentDecoder "trigger")


{-| True if `key` exists on the object at all, regardless of its value.
-}
keyPresentDecoder : String -> Decode.Decoder Bool
keyPresentDecoder key =
    Decode.oneOf
        [ Decode.field key (Decode.succeed True)
        , Decode.succeed False
        ]
