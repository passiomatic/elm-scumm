module Engine.Scene exposing
    ( Flicker
    , LayerEntry
    , LayerMesh
    , Light
    , ObjectEntry
    , ObjectKind(..)
    , Scale
    , Scene
    , codec
    , entitiesWithZOrder
    , find
    , layerMeshes
    , make
    , natives
    , parseScaling
    , runEnter
    , runExit
    , scaleAt
    , setEnterScript
    , setExitScript
    , setZakBehavior
    )

{-| A scene's _geometry_ — background, layers, room bounds, walkboxes —
decoded from a `.wimpy`-derived JSON asset (see `design/Engine
Implementation.md`'s "Geometry vs. behavior" split, and `Game/Bank.json`
for a real, complete example ported from DeloresDev's own `Bank.wimpy`).
"Scene" rather than "Room": the same generalization `design/Overview.md`
already uses elsewhere, not tied to indoor/room-shaped spaces specifically.

Uses `miniBill/elm-codec` (`Codec.object`/`Codec.field`/`Codec.buildObject`),
matching this codebase's own established convention — see `SaveGame.elm`
and `Geometry.rectCodec`/`AltMath.Vector2.Extra.codec` — rather than
introducing a second, parallel `Json.Decode`-based style.

**`lights` is decoded (`Light`, below) but not yet rendered** — see its
own doc for what each field means. **Most of `objects`** is deliberately
omitted, though: `objects` is decoded (`ObjectEntry`, below) for its _geometry_ and its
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
    `colorToString` (originally extracted from `SaveGame.elm`'s own
    private hex codec, written for the now-removed `Actor.textColor`,
    with alpha added since that original version was RGB-only).
    `Light.color`/`Flicker.color` reuse the same codec (rgb-only
    `#rrggbb`, since a light's own source alpha is always unused).
  - **Wiped:** `roomBounds` (the scene-level one — unrelated to
    `ObjectEntry.hotspot`'s own rect, `Geometry.Rect` now, see the
    "Resolved" bullet below) has been removed entirely — field, codec,
    and `Bank.json` key. Not because it was redundant with `size`:
    a real room (`Bathroom.wimpy`,
    checked directly, not just `Overview.md`'s transcription) has
    `room_bounds` extent `320×240` against `room_size` `320×180` — genuinely
    different numbers. Removed because `design/Engine Implementation.md`'s
    "Cross-checking against a real, related engine" section found the
    real `engines/twp` engine never parses `room_bounds` into `Room` at
    all (zero matches anywhere in that engine's source) — camera bounds
    come from `size` alone. Kept-around-just-in-case geometry that a
    real, related engine demonstrably never uses isn't worth the field.
  - `scaling` is a JSON array of `"scale@y"` strings (e.g. `"1.2@180"`,
    three breakpoints in `Bank.json`), kept unparsed here;
    `parseScaling` turns it into a `Scale` with every point.
  - **Resolved:** `walkboxes[].polygon` is a single string of
    semicolon-separated `(x,y)` pairs (`"(266,75);(363,75);..."`),
    DeloresDev's own encoding for a polygon — not JSON structure at all,
    just a string blob at this level, same as `scaling` above. `Walkbox`
    (still this raw, unparsed form) and its own `parse`/`contains`/
    `clampToWalkable` now live in `Engine.Walkbox`, not here — this
    module only decodes it, matching how `Scale` (below) and
    `Engine.Scene.parseScaling`/`scaleAt` are already split between "the
    type" and "this module's own operations over it."
  - **Resolved:** `size` (the JSON key was `roomSize` until this got
    renamed too, alongside the Elm-side field, to drop the redundant
    "room" prefix now that a scene-wide vocabulary migration is under
    way — see `design/...`/this module's own `Scene` vs `Room` framing)
    decodes via the same `AltMath.Vector2.Extra.codec` `SaveGame.elm`/
    `Engine.Geometry` already use for every other `Vec2` in this codebase —
    a JSON _object_ (`{"x": ..., "y": ...}`), not a `[x, y]` array.
    `Bank.json` was changed to match (originally ported from `.wimpy`'s
    own `(x,y)` tuple syntax as a 2-element array, per the earlier,
    now-superseded conversion). `objects[].position`/`usePosition` were
    converted the same way, for the same benefit, once `ObjectEntry`
    (below) needed them.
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
    `hotspot` reuses `Geometry.rectCodec` — the exact codec `Actor.hotspot`
    already uses — rather than a second, bespoke `Bounds` type that used
    to exist here just for this. `position` stays exactly as local-space/
    object-relative as the old `min` corner already was — DeloresDev's
    own docs confirm `hotspot` is "relative to `pos`," and this reshaping
    doesn't touch that, only which two numbers alongside it express the
    rect's extent.
    `objects[].usePosition2`/`useDirection2` (the small number of objects
    with a second interaction angle, e.g. `wallClock`) are still
    `.wimpy`-style arrays, left unconverted — nothing decodes them yet,
    so there was nothing to gain by converting them ahead of need.
  - **Resolved:** `objects[].kind` (`ObjectEntry`, below) is no longer
    decoded from _presence_ of `prop`/`spot`/`trigger` — `.wimpy`/`Bank.wimpy`
    and the real `engines/twp` engine do encode it that way (see
    `ObjectKind`'s own doc for that evidence, still accurate about the
    _source_ format), but `Bank.json` was changed to encode `kind` as one
    explicit field instead (`"kind": "Prop"`, etc.), the same
    `Codec.enum Codec.string [...]` pattern `Engine.Direction.codec`
    already uses — so `objectEntryCodec` is now an ordinary `Codec.object`
    composition too, no hand-built `Codec.build` needed.

`layers[].zOrder` (renamed here from `zsort`, matching the JSON's own
field name) is the one place a JSON key and an Elm field name were still
deliberately kept in sync by renaming the _Elm_ side, not just decoding
under a different name — every other field above already had a matching
camelCase JSON key
to decode from directly.

**`objects[]` no longer merges with a `define_scene` table's own fields
here.** That design (`BoundObject`/`bind`) was replaced by
`Engine.Actor.objectActors`, which builds a real `Actor` per object
instead of a separate bridge type — `Engine.Boot.attachAll`'s existing,
already-generic by-id matching then attaches any `define_actor` a `.zak`
file defines for one, the same mechanism every other actor already goes
through, rather than a scene-specific merge step of its own.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Animation as Animation exposing (Animation)
import Engine.Direction as Direction exposing (Direction)
import Engine.Helpers
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.SceneFx as SceneFx
import Engine.Walkbox exposing (Walkbox)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Geometry as Geometry exposing (Rect)
import Json.Decode as Decode
import Json.Encode as Encode
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector3 as V3 exposing (Vec3)
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture as Texture exposing (Texture)
import Zak exposing (Problem(..), Value(..), World)


{-| A room's scaling curve: its calibration points, sorted by `y` (room
pixels, top-down). `parseScaling` builds it, `scaleAt` reads it.
-}
type alias Scale =
    List { y : Float, scale : Float }


type alias Scene =
    { id : SceneId
    , name : String
    , background : List String
    , sheet : String
    , roomScale : Int
    , ambientLight : Color
    , layers : List LayerEntry
    , objects : List ObjectEntry
    , size : Vec2
    , scaling : List String
    , walkboxes : List Walkbox
    , lights : List Light
    , enter : ActorId -> List WorldChange
    , exit : ActorId -> List WorldChange
    , zakBehavior : Maybe Value
    }


{-| `background`/`name` are lists, not a single frame name, because a
background or layer can genuinely be *several* frame names tiled
edge-to-edge into one wider image — confirmed against real data, not
speculative: `Game/AStreet.wimpy`'s own `background` is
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


{-| One authored room light -- data only, nothing renders it yet. Field
meanings come from surveying all 61 lights across every real DeloresDev
room (`.wimpy`), cross-checked against the rooms' own `.dinky` scripts --
not from `engines/twp`, whose lights are created by script with a
different, cone-based field set (`createLight`/`lightConeAngle`/...) and
never read from the room file at all:

  - `id`: contiguous `0..n-1` per room -- the handle DeloresDev's own
    `roomLightEnable(id, YES/NO)` addresses.
  - `position`: the light's center, top-down room pixels (flipped from
    `.wimpy`'s floor-up at conversion time, `scripts/convert_wimpy.py`).
    Floor-up is **inferred**, not documented: MainStreet's three evenly
    spaced street-lamp lights only land on the sidewalk read that way --
    to confirm visually once lights actually render.
  - `color`: rgb only -- the source alpha is always 0 (61/61), unused.
  - `innerRadius`/`outerRadius`: radial falloff, inner always `<` outer;
    `innerRadius` can be `0` (3 real lights). The exact curve between the
    two is unknown.
  - `flicker`: `color2`/`rate` in the source, present only on the two
    trashcan-fire lights (AStreet 0, Bank 4) -- a data-driven shimmer.
    Neon-style flicker is something else entirely: script loops toggling
    `roomLightEnable`. `rate`'s unit is unknown.
  - `clipping`: a rect relative to `position`, same top-down-additive
    shape as `ObjectEntry.hotspot` (every real one contains the origin);
    `Nothing` where the source has its `((0,0),(0,0))` "no clipping"
    sentinel.

No `on` flag here: whether a light is on is runtime state
(`roomLightEnable`), not authored data -- and lights start **on** (scripts
only ever toggle 6 of the 61; the other 55 would never show otherwise).
-}
type alias Light =
    { id : Int
    , position : Vec2
    , color : Color
    , innerRadius : Float
    , outerRadius : Float
    , flicker : Maybe Flicker
    , clipping : Maybe Rect
    }


{-| A light's shimmer: the second color it flickers toward, and how fast
(unit unknown -- both real flickering lights use `0.0105`).
-}
type alias Flicker =
    { color : Color
    , rate : Float
    }


{-| What kind of thing one `objects[]` entry is — one field of
`ObjectEntry`, below. Grounded in
`.wimpy`'s own real classification, not invented: `design/DeloresDev
Engine Overview.md`'s synthesized data-model table names this exact set
— _"Room object (hotspot/prop/spot/trigger)"_ (`Overview.md:369`) — and
`Game/Bank.wimpy`/`Bank.json` has real, concrete examples of each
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
reshaping `Bank.json` away from `.wimpy`'s raw syntax (`size`/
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
cross-tabulating all 44 objects in `Game/Bank.json` against their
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


{-| `scaling` is normally a flat JSON array of `"scale@y"` strings (see
this module's own doc). `MainStreet.json` has a list of zones instead
(`[{"scaling": [...]}, {"trigger": "scalingBank", "scaling": [...]}, ...]`):
the first is the room's base curve, the others take over while an actor is
inside the named trigger object. Only the base curve is used for now --
it's decoded as the room's one curve, and the trigger zones are dropped.
Encodes back out as the plain flat shape always.
-}
scalingCodec : Codec (List String)
scalingCodec =
    Codec.build
        (Codec.encoder (Codec.list Codec.string))
        (Decode.oneOf
            [ Decode.list Decode.string
            , Decode.list (Decode.field "scaling" (Decode.list Decode.string))
                |> Decode.map (List.head >> Maybe.withDefault [])
            ]
        )


{-| `enter`/`exit`/`zakBehavior` aren't in the JSON geometry file at all --
they default here exactly as `make` does (no-op closures, no attached
Zak table), the same two-step shape `Actor.make`/`Actor.setZakBehavior`
already follow: real behavior arrives later via `setZakBehavior` once a
`define_scene` table for this same scene has been run and matched by id
(in practice, `Engine.Boot.attachAll`).
-}
sceneCodec : String -> Codec Scene
sceneCodec sheet =
    Codec.object
        (\name background sheet_ roomScale ambientLight layers objects size scaling walkboxes lights ->
            { id = 0
            , name = name
            , background = background
            , sheet = sheet_
            , roomScale = roomScale
            , ambientLight = ambientLight
            , layers = layers
            , objects = objects
            , size = size
            , scaling = scaling
            , walkboxes = walkboxes
            , lights = Maybe.withDefault [] lights
            , enter = \_ -> []
            , exit = \_ -> []
            , zakBehavior = Nothing
            }
        )
        |> Codec.field "name" .name Codec.string
        |> Codec.field "background" .background (Codec.list Codec.string)
        |> Codec.field "sheet" .sheet Codec.string
        |> Codec.field "roomScale" .roomScale Codec.int
        |> Codec.field "ambientLight" .ambientLight colorCodec
        |> Codec.field "layers" .layers (Codec.list layerCodec)
        |> Codec.field "objects" .objects (Codec.list (objectEntryCodec sheet))
        |> Codec.field "size" .size Vector2.codec
        |> Codec.field "scaling" .scaling scalingCodec
        |> Codec.field "walkboxes" .walkboxes (Codec.list Engine.Walkbox.codec)
        -- Optional: a room with no lights at all (DeloresDev's own Bathroom,
        -- QuickiePal, ...) has no `lights` key -- same `optionalField` +
        -- `nonEmpty` shape `objectEntryCodec` uses for `animations`.
        |> Codec.optionalField "lights" (Engine.Helpers.nonEmpty .lights) (Codec.list lightCodec)
        |> Codec.buildObject


{-| `#rrggbb`/`#rrggbbaa` hex, via `Engine.Helpers`.
-}
colorCodec : Codec Color
colorCodec =
    Codec.map Engine.Helpers.stringToColor Engine.Helpers.colorToString Codec.string


{-| `flicker`/`clipping` are genuinely absent (not `null`) on lights that
don't have them -- `Codec.optionalField`, same reasoning as
`objectEntryCodec`'s own doc.
-}
lightCodec : Codec Light
lightCodec =
    Codec.object Light
        |> Codec.field "id" .id Codec.int
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "color" .color colorCodec
        |> Codec.field "innerRadius" .innerRadius Codec.float
        |> Codec.field "outerRadius" .outerRadius Codec.float
        |> Codec.optionalField "flicker" .flicker flickerCodec
        |> Codec.optionalField "clipping" .clipping Geometry.rectCodec
        |> Codec.buildObject


flickerCodec : Codec Flicker
flickerCodec =
    Codec.object Flicker
        |> Codec.field "color" .color colorCodec
        |> Codec.field "rate" .rate Codec.float
        |> Codec.buildObject


layerCodec : Codec LayerEntry
layerCodec =
    Codec.object LayerEntry
        |> Codec.field "name" .name (Codec.list Codec.string)
        |> Codec.field "parallax" .parallax Codec.float
        |> Codec.field "zOrder" .zOrder Codec.int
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


-- SCENE LIFECYCLE (moved here from the now-deleted src/Room.elm; the
-- geometry/behavior split this module used to bridge via a separate
-- `Engine.Room` type has fully converged onto this one `Scene` type).


{-| A default, empty `Scene` -- real per-instance geometry (`layers`/
`objects`/`size`/`scaling`/etc.) normally comes from decoding a real JSON
asset (`codec`); this is what tests reach for instead. `enter`/`exit`/
`zakBehavior` stay their no-op/`Nothing` defaults until `setEnterScript`/
`setExitScript`/`setZakBehavior` (or, in practice, `Engine.Boot.attachAll`
matching a `define_scene` table by name) replace them -- the decoder
(`sceneCodec`) defaults them the exact same way for a real, loaded scene.
`id` is 0 until the rooms are numbered at load (`Main.startPlaying`).
-}
make : String -> Scene
make name =
    { id = 0
    , name = name
    , background = []
    , sheet = ""
    , roomScale = 1
    , ambientLight = Engine.Helpers.stringToColor "#ffffffff"
    , layers = []
    , objects = []
    , size = Vector2.vec2 320 defaultRoomHeight
    , scaling = []
    , walkboxes = []
    , lights = []
    , enter = \_ -> []
    , exit = \_ -> []
    , zakBehavior = Nothing
    }


{-| `make`'s own placeholder height -- unrelated to this module's own
`roomHeight` *parameter* name used elsewhere (`objectPositionY`,
`objectEntity`), which is always a real scene's actual, current height,
never this hardcoded default.
-}
defaultRoomHeight : Float
defaultRoomHeight =
    192


setEnterScript : (ActorId -> List WorldChange) -> Scene -> Scene
setEnterScript fn scene =
    { scene | enter = fn }


setExitScript : (ActorId -> List WorldChange) -> Scene -> Scene
setExitScript fn scene =
    { scene | exit = fn }


{-| Attaches the Zak table `define_scene` returned for this scene, the same
role `Actor.setZakBehavior` plays for actors -- `runEnter`/`runExit` try a
field on it (`"enter"`/`"exit"`) before ever falling back to this scene's own
`enter`/`exit` Elm closures.
-}
setZakBehavior : Value -> Scene -> Scene
setZakBehavior value scene =
    { scene | zakBehavior = Just value }


{-| Runs this scene's `enter` hook for `actorId` (the actor arriving) --
Zak-first: if `scene.zakBehavior` is set and its table defines an `"enter"`
field, that Zak function runs (as `enter(self, from_door)`, matching
Dinky's own `enter(from_door=null)` shape; `from_door` is always `Nil` for
now -- no door carries its own Zak table yet), draining whatever effects it
queues into `WorldChange`s the same way `Actor.callVerb` already does.
Falls back to the scene's own Elm `enter` closure otherwise, unchanged.
-}
runEnter : Scene -> ActorId -> World -> ( List WorldChange, World )
runEnter scene actorId state =
    case zakHook "enter" [ Nil ] scene state of
        Just result ->
            result

        Nothing ->
            ( scene.enter actorId, state )


{-| Runs this scene's `exit` hook -- same Zak-first/Elm-fallback shape as
`runEnter`, but calling `exit(self)` with no extra argument, matching
Dinky's own `exit()` shape.
-}
runExit : Scene -> ActorId -> World -> ( List WorldChange, World )
runExit scene actorId state =
    case zakHook "exit" [] scene state of
        Just result ->
            result

        Nothing ->
            ( scene.exit actorId, state )


zakHook : String -> List Value -> Scene -> World -> Maybe ( List WorldChange, World )
zakHook fieldName extraArgs scene state =
    scene.zakBehavior
        |> Maybe.andThen
            (\selfValue ->
                Zak.getField fieldName selfValue state
                    |> Maybe.map (\fnValue -> callHook state fnValue (selfValue :: extraArgs))
            )


{-| Calls an already-resolved Zak `enter`/`exit` function and drains
whatever effects it queued immediately, mirroring `Actor.callVerb` exactly
(an error becomes a `ScriptError`, leaving `state` as it was before
this call).
-}
callHook : World -> Value -> List Value -> ( List WorldChange, World )
callHook state fnValue args =
    case Zak.call fnValue args state of
        Ok ( _, state1 ) ->
            let
                ( effects, state2 ) =
                    Zak.takeEffects state1
            in
            ( List.filterMap Engine.toWorldChange effects, state2 )

        Err error ->
            ( [ ScriptError (Zak.errorToString "" error) ], state )


find : SceneId -> Zipper Scene -> Maybe (Zipper Scene)
find id scenes =
    Zipper.findFirst (\scene -> scene.id == id) scenes



-- ZAK NATIVES ("Scene.*")


{-| `Scene.*` -- `enter_from`/`current`/`transition`. Named after the Zak
table they feed, as `Engine.Actor`'s own `natives`. What they share with
those (`Engine.currentActorId`, `Engine.idValue`) lives in `Engine`,
since `Engine.Actor` imports this module and not the reverse.
-}
natives : List ( String, Zak.Native )
natives =
    [ ( "Scene"
      , Zak.nativeTable
            [ ( "enter_from", Zak.nativeFunction enterFromNative )
            , ( "current", Zak.nativeFunction (Engine.reservedGlobal "_current_scene") )
            , ( "transition", Zak.nativeFunction transitionNative )
            ]
      )
    ]


{-| `Scene.enter_from(door)` — queues an `"enter_scene"` effect naming the
live selection (`Engine.currentActorId state`, resolved from the reserved
`_current_actor` global `Actor.select` maintains) and `door`'s own id,
bridged into `Engine.WorldChange.ChangeRoom` by `Engine.toWorldChange`
(the existing, real mechanism `Main.elm`'s `ChangeRoom` handler already
implements in full: finds the destination scene off `door`'s own
`roomId`, positions/faces the entering actor at `door`'s own
`usePosition`/`useDirection`, runs the old room's `exit` and the new
room's `enter` scripts). One argument only, not the real API's broader
`enterRoom(room|object[,door])` — this engine has no way to enter a room
by name/object alone, without a door supplying both the destination *and*
where to place the arriving actor, so this native doesn't pretend
otherwise. The selected actor's id travels inside the effect's own args,
like every other effect's subject, so `Engine.toWorldChange` needs
nothing but the effect itself.

No validation here beyond resolving `door` to an id: `ChangeRoom`'s own
handler already has real error paths (`ScriptError`, not a crash) for a
door with no `roomId`, or a `roomId` that doesn't resolve to a real
scene — duplicating those checks here would just be two places that can
disagree. Nobody selected yet (`Engine.currentActorId state == Nothing`)
*is* validated here, though, with a real `Problem` rather than a
silent no-op or a crash — reusing `UndefinedName "_current_actor"`
rather than inventing a new `Problem` case just for this, since
that's exactly what's true: the reserved global genuinely isn't bound
yet.

Leaving a room stops its local threads, as TWP's `exitRoom` does ("stop
all local threads", `engines/twp/twp.cpp:1725`), and this native does it
right away (`Zak.stopLocalThreads`): in DeloresDev
`enterRoom` is synchronous, so the old room's local threads stop before
the script's next line. Threads started with `Thread.start_global`, and
threads started after this call (e.g. `exit_scene_from_door`'s autoclose
thread), keep running. So does the thread that called it, if it's still
running: only a suspended thread can be stopped. The room change itself
is still deferred until Main applies the effect, so the old room's exit
hook runs after its threads have stopped.
-}
enterFromNative : List Value -> World -> Result Problem ( Value, World )
enterFromNative args world =
    case args of
        [ doorValue ] ->
            case ( Engine.currentActorId world, Engine.actorId world doorValue ) of
                ( Just actorId, Just doorId ) ->
                    Ok ( Nil, Zak.emitEffect "enter_scene" [ Engine.idValue actorId, Engine.idValue doorId ] (Zak.stopLocalThreads world) )

                ( Nothing, _ ) ->
                    Err (UndefinedName "_current_actor")

                ( _, Nothing ) ->
                    Err (TypeError { expected = "a door table (with an id field)", got = doorValue })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.transition(name, time)` — queues a `"start_fx"` effect naming a
whole-screen scene effect (`"blinds_up"`/`"blinds_down"`/`"fade_in"`/
`"fade_out"`, `Engine.SceneFx.fromName`'s own vocabulary) and its
duration in seconds, bridged into `Engine.WorldChange.StartFx` by
`Engine.toWorldChange`. Fire-and-continue, like every other native
here and in `Engine.Actor` — does **not** block room changes or anything
else queued after it; a script waits out the effect's own duration
itself, explicitly, via `Thread.wait_for(time)`, matching both real
DeloresDev's own `overlayColorTo(...)`/`breaktime(...)` idiom and real
`engines/twp`'s own `roomFade(...)`/`breaktime(...)` idiom (neither
reference engine fires a room-transition effect automatically — see
`Main.elm`'s `ChangeRoom` handler, which used to).

Validated against `SceneFx.fromName` itself (not a separately-maintained
list of valid names here) so this native and the actual `WorldChange`
construction in `Engine.toWorldChange` can never disagree about which names are
real.
-}
transitionNative : List Value -> World -> Result Problem ( Value, World )
transitionNative args world =
    case args of
        [ String name, Number time ] ->
            case SceneFx.fromName name time of
                Just _ ->
                    Ok ( Nil, Zak.emitEffect "start_fx" [ String name, Number time ] world )

                Nothing ->
                    Err (Problem ("Scene.transition: unknown effect name " ++ name))

        [ String _, other ] ->
            Err (TypeError { expected = "a number (duration in seconds)", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "an effect name string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Parses `Scene.scaling`'s `"<scale>@<y>"` strings (e.g. `"1.304@166"`,
`".80@98"`) into `Scale`: every point, sorted by `y` whatever the
source order. Unparsable entries are skipped; none at all is an empty
curve, which `scaleAt` reads as a flat 1.0.

The `y`s are already top-down: `scripts/convert_wimpy.py` flips them once,
at conversion time, as it does every other position in the room data.
-}
parseScaling : List String -> Scale
parseScaling entries =
    entries
        |> List.filterMap parseScalePoint
        |> List.sortBy .y


parseScalePoint : String -> Maybe { y : Float, scale : Float }
parseScalePoint entry =
    case String.split "@" entry of
        [ scaleStr, yStr ] ->
            Maybe.map2 (\scale y -> { y = y, scale = scale }) (String.toFloat scaleStr) (String.toFloat yStr)

        _ ->
            Nothing


{-| An actor's render scale at room `y` (its feet): linear between the two
calibration points around `y`, and clamped to the first/last point's
scale outside them, as TWP's `Scaling::getScaling` (`room.cpp`). An empty
curve is a flat 1.0.
-}
scaleAt : Scale -> Float -> Float
scaleAt points y =
    case points of
        [] ->
            1

        first :: rest ->
            if y <= first.y then
                first.scale

            else
                scaleFrom first rest y


{-| `scaleAt` past `previous`: interpolates toward the first point below
`y`, or holds `previous.scale` past the last one.
-}
scaleFrom : { y : Float, scale : Float } -> Scale -> Float -> Float
scaleFrom previous rest y =
    case rest of
        [] ->
            previous.scale

        next :: more ->
            if y < next.y then
                previous.scale + (y - previous.y) / (next.y - previous.y) * (next.scale - previous.scale)

            else
                scaleFrom next more y



-- GEOMETRY / Z-ORDER HELPERS (shared by the WebGL renderer below)


{-| `background` treated as one more `LayerEntry` (`parallax = 1`, the
same "pans at the normal rate" default every real per-object parallax
value already falls back to when absent) at `zOrder = 0`, sorting it in
alongside `scene.layers` -- matching `Tools/SceneStudio.elm`'s own
`allSceneLayers`.
-}
allSceneLayers : Scene -> List LayerEntry
allSceneLayers scene =
    LayerEntry scene.background 1 0
        :: scene.layers
        |> List.sortBy .zOrder



{-| Layers land in `-2..2` (real data never goes further); foreground
layers (`zOrder < 0`) get a huge offset (`10000 - zOrder`) so they always
win against every object; everything else is `-zOrder`. See
`Tools/SceneStudio.elm`'s own `zIndexFor` doc for the live evidence this
offset scheme is checked against. `entitiesWithZOrder` (the WebGL
renderer) sorts by this, ascending, back-to-front -- WebGL has no
`z-index` of its own, so this numeric key stands in for one.
-}
layerZOrder : Int -> Int
layerZOrder zOrder =
    if zOrder < 0 then
        10000 - zOrder

    else
        -zOrder



-- WEBGL RENDERING (the real renderer -- the HTML/CSS renderer that used
-- to live here, an interim step proving the geometry/parallax/z-order
-- math was right before committing to a real GPU renderer, has been
-- deleted now that every real room renders through this instead).
--
-- The layers' own shaders and quad maths are at the end of this section
-- (`Vertex`/`Uniforms`, `vertexShader`/`fragmentShader`, `layerEntity`,
-- `quad`). Actors and objects aren't drawn here: they're sprites
-- (`Engine.Sprite`).


{-| Every one of this `Scene`'s own _layer_ entities (its own tiles
batched into one mesh, since a layer's tiles never need to individually
interleave in z-order with anything else) -- each tagged with its own
sort key (`layerZOrder`), **unsorted**.

**No longer renders `scene.objects` at all** -- that used to be this
function's other half (`objectEntity`/`renderableFrame`, both deleted),
a static, first-frame-only render taken straight off `ObjectEntry.
animations`, entirely disconnected from Zak. Every scene object is
already promoted into a real `Actor` (`Engine.Actor.objectActors`), so
`Main.elm`'s own per-actor loop (`Engine.Actor.toEntity`, fed by its own
costume-resolution step) already draws every one of them, live and
Zak-driven, exactly the same way it draws Delores/Coroner -- see
`design/Engine Implementation.md`'s "Costume" section. Duplicating that
rendering here too would double-draw every object.

Replaces the old `entitiesBehindActors`/`entitiesInFrontOfActors` pair --
their whole reason to exist was partitioning entities around a
DOM-stacked `Canvas` actor layer sandwiched between two WebGL canvases.
Now that actors (and objects) render as real entities within this same
combined list (see `Main.elm`'s own `sceneView`), that split serves no
purpose: the caller appends its own `(Int, Entity)` pairs to what this
returns, sorts the combined list by the tagged key, and draws everything
through one `WebGL.toHtmlWith` call. `Scene` itself stays actor-agnostic
here -- it has no idea an actor exists, it just hands back "my own
stuff, each tagged with where it belongs in the draw order."

`projection` is the caller's own orthographic matrix (see `Uniforms`'
doc) -- built once per frame in `Main.elm`, not here, since it depends on
the canvas' own logical size, nothing this module knows about.

Draw order alone determines what's on top (`entityFor` disables depth
testing) -- matching the CSS renderer's own `z-index`-is-just-a-sort-key
semantics exactly, just expressed as a sortable tag instead of a CSS
property. Concretely, and why the tag can't just be list order or raw
`zOrder`: Diner's `sky` (zOrder 2) and `hills` (zOrder 1) both sit
alongside `background` (zOrder 0) in `scene.layers`/`background`, but
`layerZOrder` maps those to -2/-1/0 respectively, so `sky` (furthest
back) must draw *first* and `background` *last* -- the reverse of
sorting by raw `zOrder` ascending, which would draw `background` first
and `sky` last, painting the sky gradient over the whole room. Confirmed
live: that exact bug was what made the floor render as a smeared
gradient before this sort key existed.

Takes prebuilt `LayerMesh`es (`layerMeshes`, below), never builds a mesh
itself -- every per-frame input (`projection`, `camera`, `ambientColor`)
is a uniform, so the meshes stay the exact same JS objects frame after
frame, which is what `elm-explorations/webgl`'s own buffer cache keys on
(a `WeakMap` by mesh identity, `Elm/Kernel/WebGL.js`): a mesh rebuilt in
`view` misses it every frame and re-uploads its vertices to the GPU.
-}
entitiesWithZOrder : Mat4 -> Vec2 -> Texture -> Color -> List LayerMesh -> List ( Int, Entity )
entitiesWithZOrder projection camera atlas ambientColor meshes =
    meshes
        |> List.map (\layer -> ( layer.sortKey, layerEntity projection camera layer.parallax ambientColor atlas layer.mesh ))


{-| One layer's static, GPU-ready geometry: its tiles batched into a
single mesh, plus the two per-layer values `entitiesWithZOrder` still
needs at draw time (`layerZOrder`'s sort key, the parallax uniform).
-}
type alias LayerMesh =
    { sortKey : Int
    , parallax : Float
    , mesh : Mesh Vertex
    }


{-| Builds every layer's mesh for a scene -- meant to run once, when the
scene's sheet and texture are both loaded (`Main.initPlaying`), with the
result kept in the model and handed to `entitiesWithZOrder` each frame.
Only needs the texture for its size (UV normalization), not its pixels.
-}
layerMeshes : Texture -> SpriteSheet -> Scene -> List LayerMesh
layerMeshes atlas sheet scene =
    allSceneLayers scene
        |> List.map
            (\layer ->
                { sortKey = layerZOrder layer.zOrder
                , parallax = layer.parallax
                , mesh = tilesMesh atlas sheet layer.name
                }
            )


{-| Lays out a layer's frame names left-to-right, into one combined mesh:
tile _N_ starts at the sum of every earlier tile's own `sourceSize.x` --
a name that doesn't resolve to a real frame is skipped rather than
breaking the whole layer's layout.
-}
tilesMesh : Texture -> SpriteSheet -> List String -> Mesh Vertex
tilesMesh atlas sheet names =
    let
        ( atlasWidth, atlasHeight ) =
            atlasSize atlas

        step : String -> ( Float, List ( Vertex, Vertex, Vertex ) ) -> ( Float, List ( Vertex, Vertex, Vertex ) )
        step name ( tileX, triangles ) =
            case SpriteSheet.frame name sheet of
                Nothing ->
                    ( tileX, triangles )

                Just geometry ->
                    ( tileX + geometry.sourceSize.x
                    , triangles ++ quad atlasWidth atlasHeight tileX 0 geometry
                    )
    in
    List.foldl step ( 0, [] ) names |> Tuple.second |> WebGL.triangles


{-| One vertex of a layer mesh: `position` is plain room-space pixels (top-left origin,
X right, Y down), *before* camera/parallax is applied -- that happens in
`vertexShader`, driven by `Uniforms.cameraOffset`/`.parallax`, so the
same static mesh works for every frame regardless of where the camera
currently is. `uv` is normalized (0..1) texture-atlas coordinates,
precomputed to point at this vertex's own corner of its frame's packed
rect (see `quad`).

Uses `Math.Vector2.Vec2` (`elm-explorations/linear-algebra`), not this
codebase's own `AltMath.Vector2.Vec2` -- WebGL meshes/uniforms require
the former. `toGL` is the one place these two math packages meet,
matching this project's "engine-wide math type stays as-is, convert only
at the WebGL boundary" decision.
-}
type alias Vertex =
    { position : V2.Vec2
    , uv : V2.Vec2
    }


{-| `projection` is a plain orthographic matrix mapping room-space pixels
(post camera/parallax) to clip space -- see `Main.elm`'s own projection
builder for why `top`/`bottom` are swapped (flips Y so "down" stays
"down" instead of WebGL's own Y-up clip space). `cameraOffset`/
`parallax` together compute `-camera.x * layer.parallax` in the vertex
shader. `atlas` is the loaded sprite-sheet texture every entity built
here samples from. `ambientColor` is the current room's own `Scene.
ambientLight`, converted once at the WebGL boundary (`ambientVec3`) --
see `fragmentShader`'s own doc for how it's applied.
-}
type alias Uniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : Float
    , atlas : Texture
    , ambientColor : Vec3
    }


vertexShader : Shader Vertex Uniforms { vUv : V2.Vec2 }
vertexShader =
    [glsl|

attribute vec2 position;
attribute vec2 uv;
uniform mat4 projection;
uniform vec2 cameraOffset;
uniform float parallax;
varying vec2 vUv;

void main () {
    vec2 screenPosition = position - cameraOffset * parallax;
    gl_Position = projection * vec4(screenPosition, 0.0, 1.0);
    vUv = uv;
}

|]


{-| Textured-quad sampling, tinted by the current room's own ambient light
-- confirmed directly against the real reference engine's own shader
(`engines/twp/lighting.cpp`'s real fragment shader, fetched via `gh api`):
a plain multiplicative tint on the sampled RGB, alpha untouched, clamped
to `1.0` per channel (matches the real shader's own `min` -- defensive:
nothing this engine authors can exceed white today, but this is exactly
where a future point-light's own additive contribution would join the
same clamp, unmodified). Standard alpha blending (`layerEntity`'s
`Blend.add` setting) makes a trimmed frame's transparent padding actually
transparent instead of opaque black/white, same as before this existed.
-}
fragmentShader : Shader {} Uniforms { vUv : V2.Vec2 }
fragmentShader =
    [glsl|

precision mediump float;
uniform sampler2D atlas;
uniform vec3 ambientColor;
varying vec2 vUv;

void main () {
    vec4 texColor = texture2D(atlas, vUv);
    gl_FragColor = vec4(texColor.rgb * min(ambientColor, vec3(1.0, 1.0, 1.0)), texColor.a);
}

|]


{-| One layer's entity: its prebuilt mesh, drawn with the camera, the
layer's parallax and the room's ambient light as uniforms.
-}
layerEntity : Mat4 -> Vec2 -> Float -> Color -> Texture -> Mesh Vertex -> Entity
layerEntity projection camera parallax ambientColor atlas mesh =
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        vertexShader
        fragmentShader
        mesh
        { projection = projection
        , cameraOffset = toGL camera
        , parallax = parallax
        , atlas = atlas
        , ambientColor = ambientVec3 ambientColor
        }


{-| Builds both triangles of one frame's quad, in room-space pixels, with
UV coordinates pointing at that frame's own packed rect in the atlas.
`origin` is the quad's own top-left corner *before* the frame's own
`offset` (its trim position within its `sourceSize` canvas) -- its
caller (`Engine.Scene.tilesMesh`) passes a tile's running X position; a
frame is drawn at `offset` inside whatever local origin was passed.

UV math: an atlas pixel `(px, py)` (top-left origin, Y-down, exactly
what `frame.x`/`.y` already are) becomes `(px / atlasWidth, 1 - py /
atlasHeight)` -- the `1 -` is not a bug, it's `Engine.Assets.fetchTexture`'s
own `flipY = True` talking: the loaded texture's row 0 (`v = 0`) is the
*bottom* of the original image, so a pixel measured from the *top* needs
its V coordinate inverted to land on the right texel.

Triangle winding isn't controlled for (no backface culling is enabled
anywhere this is used), so it doesn't matter which diagonal splits the
quad or which order each triangle's three corners come in.

No mirroring here: tiles never flip.
-}
quad : Float -> Float -> Float -> Float -> FrameGeometry -> List ( Vertex, Vertex, Vertex )
quad atlasWidth atlasHeight originX originY geometry =
    let
        left =
            originX + geometry.offset.x

        top =
            originY + geometry.offset.y

        right =
            left + geometry.frame.width

        bottom =
            top + geometry.frame.height

        uvAt atlasX atlasY =
            V2.vec2 (atlasX / atlasWidth) (1 - atlasY / atlasHeight)

        uvLeftX =
            geometry.frame.x

        uvRightX =
            geometry.frame.x + geometry.frame.width

        topLeft =
            { position = V2.vec2 left top, uv = uvAt uvLeftX geometry.frame.y }

        topRight =
            { position = V2.vec2 right top, uv = uvAt uvRightX geometry.frame.y }

        bottomLeft =
            { position = V2.vec2 left bottom, uv = uvAt uvLeftX (geometry.frame.y + geometry.frame.height) }

        bottomRight =
            { position = V2.vec2 right bottom, uv = uvAt uvRightX (geometry.frame.y + geometry.frame.height) }
    in
    [ ( topLeft, topRight, bottomRight ), ( topLeft, bottomRight, bottomLeft ) ]


atlasSize : Texture -> ( Float, Float )
atlasSize atlas =
    let
        ( width, height ) =
            Texture.size atlas
    in
    ( toFloat width, toFloat height )


{-| `AltMath.Vector2.Vec2` -> `Math.Vector2.Vec2` -- the one conversion
the uniforms need (`cameraOffset`); every other type stays
`AltMath` all the way through, matching this project's "engine-wide math
type stays as-is, convert only at the WebGL boundary" decision.
-}
toGL : Vec2 -> V2.Vec2
toGL v =
    V2.vec2 v.x v.y


{-| `Color` (`avh4/elm-color`, `Scene.ambientLight`'s own field type) ->
the plain `(r, g, b)` triple `ambientColor`'s uniform needs -- the other
half of `toGL`'s own "convert only at the WebGL boundary" rule, kept as
its own testable function since GLSL itself can't be unit-tested but this
conversion can be. Drops alpha: an ambient tint has no transparency of
its own to contribute, `fragmentShader`'s own multiply only ever touches
RGB.
-}
ambientVec3 : Color -> Vec3
ambientVec3 color =
    let
        { red, green, blue } =
            Color.toRgba color
    in
    V3.vec3 red green blue
