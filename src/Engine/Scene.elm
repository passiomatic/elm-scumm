module Engine.Scene exposing
    ( BoundObject
    , LayerEntry
    , ObjectEntry
    , ObjectKind(..)
    , Scene
    , Walkbox
    , bind
    , codec
    , toRoom
    )

{-| A scene's _geometry_ — background, layers, room bounds, walkboxes —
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
is now decoded (`ObjectEntry`, below) for its _geometry_ and its
`animations`, matching exactly what a scene-assembly step (merging this
with a Zak-defined scene's own behavior tables) needs. A handful of
other object-level fields not listed in `ObjectEntry` still aren't
decoded — narrower in scope than "everything `objects[]` has," on
purpose.

**`objects[].animations` reuses `Engine.Animation.Animation`/`animationCodec`
directly, rather than a smaller, bespoke type just for this.** Bank.json's
own per-object animations are always flat (`{"name": "closed", "frames":
[...]}`, no `"layers"` key in any of the 28 real entries checked), which
fits `Animation`'s own `frames`-without-`layers` shape exactly — the same
real `engines/twp` struct evidence (`Animation`'s own doc) that a flat
animation and a layered rig animation are the same underlying shape,
just with `layers` left empty. `Scene.sheet` is denormalized onto each
one, the same way `Animation`'s own file-level `sheet` already gets
denormalized onto its entries — which is why `codec`, below, has to read
`sheet` before it can decode `objects` at all, rather than being one flat
`Codec.object` pipeline.

**A real loss, worth keeping a trace of**: `Bank.json`'s own per-object
animation entries also have `loop`/`layer` keys (`loop: 1` once, on
`trashcanFire`'s `"fire"` animation; `layer: 2` three times, all on debug
`astar_*` pathfinding markers) — neither has a field on `Animation` to
land in, so reusing it means both are silently dropped on decode, the
same as any unrecognized JSON key. Accepted deliberately, given how thin
that evidence already was (1 and 3 occurrences out of 28 entries) — see
`Engine.Animation`'s own doc for the fuller writeup of this same trade.

**Field-mapping issues found, reported rather than silently smoothed
over:**

  - **Resolved:** `ambientLight` is a real `Color`, not a string.
    DeloresDev's own encoding (`"{0.631373,0.537255,0.576471,1}"`) isn't a
    standard CSS/hex form `avh4/elm-color`'s `Color` understands directly,
    so — the same reshaping this module's other "Resolved" bullets already
    describe — `Bank.json` was changed to use `#rrggbbaa` hex instead
    (`"#a18993ff"`), decoded via `Engine.Helpers.stringToColor`/
    `colorToString`, the same hex codec `SaveGame.elm`'s `Actor.textColor`
    already used (extracted there into `Engine.Helpers` specifically so
    both could share it, with alpha added since `SaveGame.elm`'s original
    version was RGB-only). `color1`/`color2` (once `lights` is tackled)
    can reuse the same codec.
  - **Wiped:** `roomBounds` (the scene-level one — unrelated to
    `ObjectEntry.hotspot`'s own rect, `Geometry.Rect` now, see the
    "Resolved" bullet below) has been removed entirely — field, codec,
    and `Bank.json` key. Not because it was redundant with `roomSize`:
    a real room (`Bathroom.wimpy`,
    checked directly, not just `Overview.md`'s transcription) has
    `room_bounds` extent `320×240` against `room_size` `320×180` — genuinely
    different numbers. Removed because `design/Engine Implementation.md`'s
    "Cross-checking against a real, related engine" section found the
    real `engines/twp` engine never parses `room_bounds` into `Room` at
    all (zero matches anywhere in that engine's source) — camera bounds
    come from `roomSize` alone. Kept-around-just-in-case geometry that a
    real, related engine demonstrably never uses isn't worth the field.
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
  - **Resolved:** `roomSize` decodes via the same `AltMath.Vector2.Extra
    .codec` `SaveGame.elm`/`Geometry.elm` already use for every other
    `Vec2` in this codebase — a JSON _object_ (`{"x": ..., "y": ...}`),
    not a `[x, y]` array. `Bank.json` was changed to match (originally
    ported from `.wimpy`'s own `(x,y)` tuple syntax as a 2-element array,
    per the earlier, now-superseded conversion). `objects[].position`/
    `usePosition` were converted the same way, for the same benefit, once
    `ObjectEntry` (below) needed them.
  - **Resolved: `hotspot` decodes as `Geometry.Rect`, not a bespoke
    corner-pair type.** `.wimpy`'s own `hotspot: ((minX,minY),(maxX,maxY))`
    shape is a genuine reparametrization of `Rect`'s own `{position,
    width, height}` — `position = min`, `width = maxX - minX`,
    `height = maxY - minY` — not a lossy fit: checked all 14 real objects
    with a `hotspot` in `Bank.json`, every one has `max >= min` on both
    axes, so width/height always come out non-negative, and the
    transform is fully invertible either way. `Bank.json` was changed to
    the `{"position": ..., "width": ..., "height": ...}` shape directly
    (computed via that same formula, via script, not by hand) so
    `hotspot` reuses `Geometry.rectCodec` — the exact codec `Actor.hitBox`
    already uses — rather than a second, bespoke `Bounds` type that used
    to exist here just for this. `position` stays exactly as local-space/
    object-relative as the old `min` corner already was — DeloresDev's
    own docs confirm `hotspot` is "relative to `pos`," and this reshaping
    doesn't touch that, only which two numbers alongside it express the
    rect's extent.
    `objects[].usePosition2`/`useDirection2` (the small number of objects
    with a second interaction angle, e.g. `wallClock`) and `lights`' own
    `pos`/`clipping` are still `.wimpy`-style arrays, left unconverted —
    nothing decodes them yet, so there was nothing to gain by converting
    them ahead of need.
  - **Resolved:** `objects[].kind` (`ObjectEntry`, below) is no longer
    decoded from _presence_ of `prop`/`spot`/`trigger` — `.wimpy`/`Bank.wimpy`
    and the real `engines/twp` engine do encode it that way (see
    `ObjectKind`'s own doc for that evidence, still accurate about the
    _source_ format), but `Bank.json` was changed to encode `kind` as one
    explicit field instead (`"kind": "Prop"`, etc.), the same
    `Codec.enum Codec.string [...]` pattern `Engine.Direction.codec`
    already uses — so `objectEntryCodec` is now an ordinary `Codec.object`
    composition too, no hand-built `Codec.build` needed.

`layers[].zOrder` (renamed here from `zsort`, matching both the JSON's
own field name and `Engine.elm`'s existing `Actor.zOrder : Float`) is the
one place a JSON key and an Elm field name were still deliberately kept
in sync by renaming the _Elm_ side, not just decoding under a different
name — every other field above already had a matching camelCase JSON key
to decode from directly.

**`BoundObject`/`bind`, at the bottom of this module, merge this
`Scene`'s geometry with a `define_scene`-returned table's own Zak
fields** — kept here rather than in a separate `Engine.Scene.Assembly`
module: it's scene-specific merge logic with nowhere else obvious to live,
and this codebase already prefers fewer modules over one-function ones
(see `Engine.Load`, which stays generic on purpose since it's shared by
both actors and scenes).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Animation as Animation exposing (Animation)
import Engine.Direction as Direction exposing (Direction)
import Engine.Helpers
import Engine exposing (Room, Scale)
import Engine.Load as Load
import Geometry exposing (Rect)
import Json.Decode as Decode
import Json.Encode as Encode
import Room
import Zak.Runtime exposing (State, Value(..))


type alias Scene =
    { name : String
    , background : List String
    , sheet : String
    , roomScale : Int
    , ambientLight : Color
    , layers : List LayerEntry
    , objects : List ObjectEntry
    , roomSize : Vec2
    , scaling : List String
    , walkboxes : List Walkbox
    }


{-| `background`/`name` are lists, not a single frame name, because a
background or layer can genuinely be *several* frame names tiled
edge-to-edge into one wider image — confirmed against real data, not
speculative: `src/Game/AStreet.wimpy`'s own `background` is
`["background_left", "background_right"]`, and its `foreground` layer
is `["foreground_left", "foreground_right"]` too. Checked directly in
`SpriteSheets/AStreet.json`: `background_left`'s `sourceSize.width` is
`2000`, `background_right`'s is `600` — summing to exactly `2600`,
`AStreet.wimpy`'s own `room_size.x`. `Bank.json` never needed more than
one frame per layer, so it was converted the same way (`"background"`
→ `["background"]`, etc.) to keep one uniform `List String` shape
rather than a codec that has to accept either a bare string or an
array.
-}
type alias LayerEntry =
    { name : List String
    , parallax : Float
    , zOrder : Int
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
— _"Room object (hotspot/prop/spot/trigger)"_ (`Overview.md:369`) — and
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

**This is evidence about the _source_ format, not about our own
`Bank.json` any more.** `.wimpy`/`Bank.wimpy`/`engines/twp` all really do
encode this via presence of separate `prop`/`spot`/`trigger` keys — but
`Bank.json` itself was changed to encode `kind` as one explicit field
instead (`"kind": "Prop"`, etc., decoded by `objectKindCodec`, below),
the same `Codec.enum Codec.string [...]` reshaping `Engine.Direction.codec`
already does — matching this module's own established pattern of
reshaping `Bank.json` away from `.wimpy`'s raw syntax (`roomSize`/
`objects[].position` got the same treatment, see this module's own doc
above) rather than keeping a presence-based decoder just because that's
how the source data looked.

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
  - `Prop` (`prop: 1`) — _"purely decorative (non-interactive) layered
    art, no hotspot"_ (`Overview.md:86`).
  - `Trigger` (`trigger: 1`) — _"invisible zone objects used for
    camera/logic triggers"_ (`Overview.md:87-89`).
  - `Spot` (`spot: 1`) — _"named walk-to positions actors are moved to
    programmatically"_ (`Overview.md:90-92`), no rendering at all.

**Which position-ish fields each kind actually carries, verified by
cross-tabulating all 44 objects in `src/Game/Bank.json` against their
real fields** (not assumed from the prose above alone):

    Kind      position  usePosition  hotspot  useDirection  zOrder
    Default      x           x          x           x           x
    Trigger      x           x          x           x           x
    Prop         x           -          -           -           x
    Spot         x           -          -           x           -

Two things worth knowing before ever writing the decoder for this:

  - **`Spot` is not position-only** — every one of the 15 `spot: 1`
    objects also has `useDirection` (a spot is somewhere an actor gets
    walked to and must face a particular way once there — the same
    reason `Default`/`Trigger` need a direction; `Prop`, which nothing
    ever interacts with, needs none at all).
  - **`Default` and `Trigger` are field-shape-identical** — same
    position/usePosition/hotspot/useDirection fields either way. The
    _only_ thing distinguishing them is `kind` itself, not any other
    field's presence (`Bank.json` has exactly one `Trigger` object,
    `triggerTest` — this is a single data point, not a confirmed rule, if
    another room file ever gets ported).
  - **`zOrder` tracks render-ability, not the position-ish split above**:
    every one of the 26 `Default`/`Trigger`/`Prop` objects has it (13/13,
    1/1, 12/12), and none of the 18 `Spot` objects do — consistent with
    `Spot`'s own doc, below, that a spot has _"no rendering at all"_ and
    so has nothing to depth-sort against the room's `background`/`layers`
    (whose own `LayerEntry.zOrder`, above, is a depth-sort value too, but
    on a different numeric convention — confirmed live, not assumed:
    real object `zOrder`s are large positives (`44`-`168`), real layer
    `zOrder`s are small and can be negative (`-2`..`2`), and `SceneStudio`
    needs a *different* CSS-`z-index` mapping for each, not one shared
    formula — see its own `viewObject`/`zIndexFor` doc for why).

Explicitly **not** modeling a `door_verbs`-style capability flag here (see
`design/Engine Implementation.md`'s "Verbs" section) — that turned out to
be a one-time, construction-time convenience that pre-populates ordinary
`verb_*` fields, not a persistent trait an object carries, so it doesn't
belong in a _kind_ classification like this one at all.

-}
type ObjectKind
    = Default
    | Prop
    | Trigger
    | Spot


{-| One `objects[]` entry's _geometry_, plus its animations — everything a
scene-assembly step (merging this against a Zak-defined scene's own
behavior tables by name) needs: `kind`, position, the use-position/
direction pair, and `zOrder` (for depth-sorting against `Scene.layers`'
own `LayerEntry.zOrder`), each present exactly when the `kind` has them
(see `ObjectKind`'s own doc for exactly which kinds carry which of
these, verified against real data). Deliberately not the _whole_
`objects[]` entry — a handful of other object-level fields aren't
decoded, on purpose (see this module's own doc).

**`animations` reuses `Engine.Animation.Animation` directly, rather than
a smaller, bespoke type** — see this module's own doc for why that's a
real fit (not a stretch) and what's lost by reusing it (`loop`/`layer`,
real keys on some real entries here, silently dropped since `Animation`
has no fields for either).
-}
type alias ObjectEntry =
    { name : String
    , kind : ObjectKind
    , position : Vec2
    , usePosition : Maybe Vec2
    , hotspot : Maybe Rect
    , useDirection : Maybe Direction
    , zOrder : Maybe Int
    , animations : List Animation
    }


{-| Has to read `sheet` before it can decode `objects` at all — each
`ObjectEntry.animations` entry needs `sheet` denormalized onto it (see
`ObjectEntry`'s own doc), the same "read this one field first, thread it
into a nested codec" shape `Engine.Animation.codec` already uses for
itself. Every other field is an ordinary `Codec.object` composition
(`sceneCodec`, below) once `sheet` is known.
-}
codec : Codec Scene
codec =
    Codec.build encodeScene decodeScene


decodeScene : Decode.Decoder Scene
decodeScene =
    Decode.field "sheet" Decode.string
        |> Decode.andThen (\sheet -> Codec.decoder (sceneCodec sheet))


encodeScene : Scene -> Encode.Value
encodeScene scene =
    Codec.encoder (sceneCodec scene.sheet) scene


sceneCodec : String -> Codec Scene
sceneCodec sheet =
    Codec.object Scene
        |> Codec.field "name" .name Codec.string
        |> Codec.field "background" .background (Codec.list Codec.string)
        |> Codec.field "sheet" .sheet Codec.string
        |> Codec.field "roomScale" .roomScale Codec.int
        |> Codec.field "ambientLight" .ambientLight colorCodec
        |> Codec.field "layers" .layers (Codec.list layerCodec)
        |> Codec.field "objects" .objects (Codec.list (objectEntryCodec sheet))
        |> Codec.field "roomSize" .roomSize Vector2.codec
        |> Codec.field "scaling" .scaling (Codec.list Codec.string)
        |> Codec.field "walkboxes" .walkboxes (Codec.list walkboxCodec)
        |> Codec.buildObject


{-| `#rrggbb`/`#rrggbbaa` hex, via `Engine.Helpers` — the same codec
`SaveGame.elm`'s `Actor.textColor` uses.
-}
colorCodec : Codec Color
colorCodec =
    Codec.map Engine.Helpers.stringToColor Engine.Helpers.colorToString Codec.string


layerCodec : Codec LayerEntry
layerCodec =
    Codec.object LayerEntry
        |> Codec.field "name" .name (Codec.list Codec.string)
        |> Codec.field "parallax" .parallax Codec.float
        |> Codec.field "zOrder" .zOrder Codec.int
        |> Codec.buildObject


walkboxCodec : Codec Walkbox
walkboxCodec =
    Codec.object Walkbox
        |> Codec.field "polygon" .polygon Codec.string
        |> Codec.buildObject


{-| Still an ordinary `Codec.object` composition — `kind` is one explicit
JSON field (see this module's own doc and `objectKindCodec`, below), so
every field here fits `Codec.field`/`Codec.optionalField` directly.
`Codec.optionalField` (confirmed against the installed `elm-codec`
source, not just assumed from its name) decodes a missing field to
`Nothing` and _fails_ if the field is present but malformed — unlike the
deprecated `Codec.maybeField`, which silently swallows a malformed value
into `Nothing` too. That's the right fit for `usePosition`/`hotspot`/
`useDirection`, which are genuinely absent (not `null`) for the kinds
that don't carry them.

Parameterized by `sheet` (denormalized onto each `animations` entry) for
the same reason `Engine.Animation.animationCodec` is — a lambda
constructor instead of `ObjectEntry` directly, only because
`Codec.optionalField`'s own `Maybe (List Animation)` needs unwrapping to
`animations`' real, always-a-list type via `Maybe.withDefault []`, not
because of the `sheet` parameter itself.
-}
objectEntryCodec : String -> Codec ObjectEntry
objectEntryCodec sheet =
    Codec.object
        (\name kind position usePosition hotspot useDirection zOrder animations ->
            ObjectEntry name kind position usePosition hotspot useDirection zOrder (Maybe.withDefault [] animations)
        )
        |> Codec.field "name" .name Codec.string
        |> Codec.field "kind" .kind objectKindCodec
        |> Codec.field "position" .position Vector2.codec
        |> Codec.optionalField "usePosition" .usePosition Vector2.codec
        |> Codec.optionalField "hotspot" .hotspot Geometry.rectCodec
        |> Codec.optionalField "useDirection" .useDirection Direction.codec
        |> Codec.optionalField "zOrder" .zOrder Codec.int
        |> Codec.optionalField "animations" (Engine.Helpers.nonEmpty .animations) (Codec.list (Animation.animationCodec sheet))
        |> Codec.buildObject


{-| `"Default"`/`"Prop"`/`"Trigger"`/`"Spot"`, matching each constructor's
own name — the same `Codec.enum Codec.string [...]` pattern
`Engine.Direction.codec` already uses, not a bespoke encoding.
-}
objectKindCodec : Codec ObjectKind
objectKindCodec =
    Codec.enum Codec.string
        [ ( "Default", Default )
        , ( "Prop", Prop )
        , ( "Trigger", Trigger )
        , ( "Spot", Spot )
        ]


{-| One of a `define_scene`-returned table's own top-level object-shaped
fields, matched against this `Scene`'s decoded `objects` geometry by name
— see `bind`, below, for what "matched" means. Named for what it _is_:
an object bound to Zak's side, via its own live `behavior : Value`.
Deliberately **not** a real `Engine.Actor`: turning this into
one needs a sprite/atlas loading pipeline (doesn't exist yet) and
`pendingChanges` (still only designed, not implemented) to call a Zak
verb from an Elm `Script` closure — see `design/Engine Implementation.md`'s
open points. `behavior` stays the raw Zak `Value`; read specific fields
from it later via `Engine.Load.readField`/`fields`, once verb-calling
exists.
-}
type alias BoundObject =
    { name : String
    , geometry : Maybe ObjectEntry
    , behavior : Value
    }


{-| Merges this `Scene`'s decoded geometry (`objects`) with a
`define_scene`-returned table's own top-level fields, keyed by name.
Mirrors the real ScummVM `engines/twp` engine's own post-load object
promotion (`onGetPairs` — see `design/Engine Implementation.md`'s
"Cross-checking against a real, related engine" section) rather than
requiring a separate `define_object` call: every top-level field on
`sceneValue` that is itself a nested table (a `VTable` — plain
scalar/function fields like `music_pool`/`enter` are scene-level
behavior, not objects, and are left alone here) becomes one
`BoundObject`:

  - a field whose name matches one of this `Scene`'s own `objects` gets
    that entry's geometry attached (`geometry = Just ...`);
  - one that doesn't match still gets an entry, with `geometry = Nothing`
    — matching `onGetPairs`'s own permissiveness (TWP creates an object
    with no wimpy backing as long as it has a name, `twp.cpp:1436-1444`),
    chosen deliberately over silently dropping a Zak-only object a script
    author wrote on purpose.

**Not modeled: `onGetPairs`'s `icon`-field → inventory-item promotion.**
That's confirmed only in `engines/twp` (`twp.cpp:1412`), a sibling engine
with its own different verb UI (see this session's own "verify, don't
assume" rule) — no equivalent has been found in DeloresDev's own docs, so
it isn't assumed to carry over. Revisit if/when real DeloresDev evidence
of an icon-driven inventory classification turns up.

-}
bind : Scene -> State -> Value -> Dict String BoundObject
bind scene state sceneValue =
    Load.fields state sceneValue
        |> Dict.toList
        |> List.filterMap (bindObject scene)
        |> Dict.fromList


bindObject : Scene -> ( String, Value ) -> Maybe ( String, BoundObject )
bindObject scene ( name, value ) =
    case value of
        VTable _ ->
            Just
                ( name
                , { name = name
                  , geometry = scene.objects |> List.filter (\o -> o.name == name) |> List.head
                  , behavior = value
                  }
                )

        _ ->
            Nothing


{-| Builds a real, playable `Engine.Room` from a `Scene`'s geometry --
`id`/`width`/`height`/`scaling` come from real fields; `walkGraph` stays
`Graph.empty` (turning `walkboxes`'s raw polygon strings into an actual
navigation graph is separate, unstarted work) and `artworkUrl` stays `""`
(no real-art rendering yet -- renders as `Room.render`'s own existing
purple-placeholder-plus-label fallback until the layered/sprite-sheet
Canvas renderer lands). `enter`/`exit` stay `Room.make`'s own no-op
closures -- real behavior arrives later via `Room.setZakBehavior` once a
`define_scene` table for this same room has been run and matched by id,
the same two-step shape `Actor.template`/`Actor.setZakBehavior` already
follow for actors.

**Temporary bridge, not a permanent parallel structure**: once the real
layered/sprite-sheet renderer lands, `Engine.Room` and `Engine.Scene`
should converge onto just `Engine.Scene` (mirroring how `Actor` absorbed
`ActorDef` earlier this session) -- this function exists only to make a
`Scene` usable by today's `Room`-shaped rendering/dispatch code in the
meantime.
-}
toRoom : Scene -> Room
toRoom scene =
    let
        room =
            Room.make scene.name
    in
    { room
        | width = scene.roomSize.x
        , height = scene.roomSize.y
        , scaling = parseScaling scene.scaling
    }


{-| Parses `Scene.scaling`'s two `"<scale>@<y>"` strings (e.g. `"1.304@14"`,
`".80@82"` -- confirmed against real `Diner.json`) into `Engine.Scale`,
sorted so `minY < maxY` regardless of the source order, taking the
smallest/largest `y` if there happen to be more than two calibration
points (real `Diner.json` only ever has two; `Engine.Scale` itself only
has room for a two-point linear interpolation either way). Falls back to
a flat, always-1.0 scale if there's no usable point at all -- structural,
no hard crash, same as this module's other decode fallbacks.
-}
parseScaling : List String -> Scale
parseScaling entries =
    case entries |> List.filterMap parseScalePoint |> List.sortBy .y of
        [] ->
            { minScale = 1, minY = 0, maxScale = 1, maxY = 0 }

        first :: rest ->
            let
                last =
                    List.foldl (\point _ -> point) first rest
            in
            { minScale = first.scale, minY = first.y, maxScale = last.scale, maxY = last.y }


parseScalePoint : String -> Maybe { scale : Float, y : Float }
parseScalePoint entry =
    case String.split "@" entry of
        [ scaleStr, yStr ] ->
            Maybe.map2 (\scale y -> { scale = scale, y = y }) (String.toFloat scaleStr) (String.toFloat yStr)

        _ ->
            Nothing
