module Engine.Scene exposing
    ( LayerEntry
    , ObjectEntry
    , ObjectKind(..)
    , Scene
    , Walkbox
    , codec
    , entitiesWithZOrder
    , find
    , frameEntity
    , layersMatching
    , make
    , objectPositionY
    , objectsMatching
    , parseScaling
    , runEnter
    , runExit
    , setEnterScript
    , setExitScript
    , setZakBehavior
    , viewBehindActors
    , viewInFrontOfActors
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
  - `scaling` is a JSON array of `"scale@y"` strings (e.g. `"1.2@0"`,
    three breakpoints in `Bank.json`). `Engine.Scale` is
    `{ minScale, minY, maxScale, maxY }`,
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
import Engine.Animation as Animation exposing (Animation)
import Engine.Direction as Direction exposing (Direction)
import Engine.Helpers
import Engine exposing (ActorId, Scale, SceneId, WorldChange(..))
import Engine.Load as Load
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Geometry as Geometry exposing (Rect)
import Html exposing (Html, div, text)
import Html.Attributes exposing (style)
import Json.Decode as Decode
import Json.Encode as Encode
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
import Math.Vector2 as V2
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture as Texture exposing (Texture)
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (State, Value(..))


type alias Scene =
    { name : String
    , background : List String
    , sheet : String
    , roomScale : Int
    , ambientLight : Color
    , layers : List LayerEntry
    , objects : List ObjectEntry
    , size : Vec2
    , scaling : List String
    , walkboxes : List Walkbox
    , enter : ActorId -> List WorldChange
    , exit : ActorId -> List WorldChange
    , zakBehavior : Maybe Value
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
        (\name background sheet_ roomScale ambientLight layers objects size scaling walkboxes ->
            { name = name
            , background = background
            , sheet = sheet_
            , roomScale = roomScale
            , ambientLight = ambientLight
            , layers = layers
            , objects = objects
            , size = size
            , scaling = scaling
            , walkboxes = walkboxes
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


-- SCENE LIFECYCLE (moved here from the now-deleted src/Room.elm; the
-- geometry/behavior split this module used to bridge via a separate
-- `Engine.Room` type has fully converged onto this one `Scene` type).


{-| A default, empty `Scene` -- real per-instance geometry (`layers`/
`objects`/`size`/`scaling`/etc.) normally comes from decoding a real JSON
asset (`codec`); this is what tests reach for instead. `enter`/`exit`/
`zakBehavior` stay their no-op/`Nothing` defaults until `setEnterScript`/
`setExitScript`/`setZakBehavior` (or, in practice, `Engine.Boot.attachAll`
matching a `define_scene` table by id) replace them -- the decoder
(`sceneCodec`) defaults them the exact same way for a real, loaded scene.
-}
make : SceneId -> Scene
make id =
    { name = id
    , background = []
    , sheet = ""
    , roomScale = 1
    , ambientLight = Engine.Helpers.stringToColor "#ffffffff"
    , layers = []
    , objects = []
    , size = Vector2.vec2 320 defaultRoomHeight
    , scaling = []
    , walkboxes = []
    , enter = \_ -> []
    , exit = \_ -> []
    , zakBehavior = Nothing
    }


{-| `make`'s own placeholder height -- unrelated to this module's own
`roomHeight` *parameter* name used elsewhere (`objectPositionY`,
`viewObjectPure`, `objectEntity`), which is always a real scene's actual,
current height, never this hardcoded default.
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
Dinky's own `enter(from_door=null)` shape; `from_door` is always `VNil` for
now -- no door carries its own Zak table yet), draining whatever effects it
queues into `WorldChange`s the same way `Actor.callVerb` already does.
Falls back to the scene's own Elm `enter` closure otherwise, unchanged.
-}
runEnter : Scene -> ActorId -> State -> ( List WorldChange, State )
runEnter scene actorId state =
    case zakHook "enter" [ VNil ] scene state of
        Just result ->
            result

        Nothing ->
            ( scene.enter actorId, state )


{-| Runs this scene's `exit` hook -- same Zak-first/Elm-fallback shape as
`runEnter`, but calling `exit(self)` with no extra argument, matching
Dinky's own `exit()` shape.
-}
runExit : Scene -> ActorId -> State -> ( List WorldChange, State )
runExit scene actorId state =
    case zakHook "exit" [] scene state of
        Just result ->
            result

        Nothing ->
            ( scene.exit actorId, state )


zakHook : String -> List Value -> Scene -> State -> Maybe ( List WorldChange, State )
zakHook fieldName extraArgs scene state =
    scene.zakBehavior
        |> Maybe.andThen
            (\selfValue ->
                Load.readField state selfValue fieldName
                    |> Maybe.map (\fnValue -> callHook state fnValue (selfValue :: extraArgs))
            )


{-| Calls an already-resolved Zak `enter`/`exit` function and drains
whatever effects it queued immediately, mirroring `Actor.callVerb` exactly
(a `RuntimeError` becomes a `ScriptError`, leaving `state` as it was before
this call).
-}
callHook : State -> Value -> List Value -> ( List WorldChange, State )
callHook state fnValue args =
    case Interpreter.call state fnValue args of
        Ok ( _, state1 ) ->
            let
                ( effects, state2 ) =
                    Interpreter.drainEffects state1
            in
            ( List.filterMap Load.toWorldChange effects, state2 )

        Err error ->
            ( [ ScriptError (Debug.toString error) ], state )


find : SceneId -> Zipper Scene -> Maybe (Zipper Scene)
find id scenes =
    Zipper.findFirst (\scene -> scene.name == id) scenes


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



-- RENDERING (HTML/CSS, an interim step before a real WebGL renderer)


{-| Renders everything that belongs *behind* the live game's actors --
`background` plus every layer/object with `zOrder >= 0` -- via plain
HTML/CSS `div`s (`background-image`/`background-position` cropping), the
same technique `Tools/SceneStudio.elm` already uses and has proven
against real content. Duplicated here rather than shared with that tool
(a deliberate choice, not an oversight -- see this repo's own plan
history): SceneStudio keeps its own copy for its editor-specific concerns
(zoom, selection, hit-testing for authoring), this one stays a plain
function of `Scene`/`SpriteSheet` data, generic over `msg`.

`camera` is the current `Viewport.translation` (room-space pixels the
camera has scrolled by) -- threaded into each layer's own parallax
math (`viewParallaxLayer`) and into each object's position (implicitly
`parallax = 1`, the same rate actors themselves pan at), so this stays
pixel-aligned with the `Canvas`-drawn actors as the camera moves. No
outer translate wrapper needed at the call site beyond a plain pixel
`scale` -- panning is handled in here, per-element, exactly the way
`SceneStudio`'s own (currently inert, `cameraX = 0`) parallax formula was
already built to work once given a real camera position.
-}
viewBehindActors : Vec2 -> String -> SpriteSheet -> Scene -> Html msg
viewBehindActors camera imageUrl sheet scene =
    viewSceneLayer camera imageUrl sheet scene (\zOrder -> zOrder >= 0)


{-| Renders everything that belongs *in front of* the live game's actors
-- every layer/object with `zOrder < 0` (in practice, just DeloresDev's
own `near_foreground`/`mid_foreground` convention -- confirmed against
real `Diner.json` content, never a real object). Same technique and
camera handling as `viewBehindActors`; kept as a separate function
(rather than one function returning two `Html`s) so the call site can
freely place each one at a different `z-index` relative to the actors'
own `Canvas` element.
-}
viewInFrontOfActors : Vec2 -> String -> SpriteSheet -> Scene -> Html msg
viewInFrontOfActors camera imageUrl sheet scene =
    viewSceneLayer camera imageUrl sheet scene (\zOrder -> zOrder < 0)


viewSceneLayer : Vec2 -> String -> SpriteSheet -> Scene -> (Int -> Bool) -> Html msg
viewSceneLayer camera imageUrl sheet scene keep =
    div []
        (List.concat
            [ layersMatching keep scene
                |> List.map (viewParallaxLayer camera imageUrl sheet)
            , objectsMatching keep scene
                |> List.map (viewObjectPure camera scene.size.y imageUrl sheet)
            ]
        )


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


{-| Every layer (background included, see `allSceneLayers`) whose own
`zOrder` satisfies `keep` -- the partitioning `viewBehindActors`/
`viewInFrontOfActors` are built from, exposed on its own (data in, data
out, no `Html` involved) so it's directly testable against real scene
content.
-}
layersMatching : (Int -> Bool) -> Scene -> List LayerEntry
layersMatching keep scene =
    allSceneLayers scene |> List.filter (\layer -> keep layer.zOrder)


{-| Every object whose own `zOrder` satisfies `keep` -- objects with no
`zOrder` at all (`Trigger`/`Spot`, see `ObjectEntry`'s own doc) match
neither `keep` nor its negation, and are excluded from both
`viewBehindActors` and `viewInFrontOfActors` either way (consistent with
them never rendering anything regardless, per `renderableFrame`).
-}
objectsMatching : (Int -> Bool) -> Scene -> List ObjectEntry
objectsMatching keep scene =
    scene.objects |> List.filter (\object -> object.zOrder |> Maybe.map keep |> Maybe.withDefault False)


viewParallaxLayer : Vec2 -> String -> SpriteSheet -> LayerEntry -> Html msg
viewParallaxLayer camera imageUrl sheet layer =
    div
        [ style "position" "absolute"
        , style "left" (px (-camera.x * layer.parallax))
        , style "top" "0"
        , style "z-index" (zIndexFor layer.zOrder)
        ]
        (viewTiles imageUrl sheet layer.name)


{-| Lays out a layer's frame names left-to-right: tile _N_'s canvas
starts at the sum of every earlier tile's own `sourceSize.x`. A name that
doesn't resolve to a real frame is skipped rather than breaking the whole
layer's layout.
-}
viewTiles : String -> SpriteSheet -> List String -> List (Html msg)
viewTiles imageUrl sheet names =
    let
        step : String -> ( Float, List (Html msg) ) -> ( Float, List (Html msg) )
        step name ( tileX, tiles ) =
            case SpriteSheet.frame name sheet of
                Nothing ->
                    ( tileX, tiles )

                Just geometry ->
                    ( tileX + geometry.sourceSize.x
                    , tiles
                        ++ [ div
                                [ style "position" "absolute"
                                , style "left" (px tileX)
                                , style "top" "0"
                                ]
                                [ viewFrame [] imageUrl geometry ]
                           ]
                    )
    in
    List.foldl step ( 0, [] ) names |> Tuple.second


{-| One object, if it has anything to show (see `renderableFrame`'s own
doc for exactly which objects that is) -- `position` anchors the
sprite's _center_, and `camera` shifts it at the same rate actors
themselves pan at (`parallax = 1` implicitly -- objects don't carry
their own `parallax` value the way layers do).
-}
viewObjectPure : Vec2 -> Float -> String -> SpriteSheet -> ObjectEntry -> Html msg
viewObjectPure camera roomHeight imageUrl sheet object =
    case renderableFrame sheet object of
        Nothing ->
            text ""

        Just ( zOrder, geometry ) ->
            div
                [ style "position" "absolute"
                , style "left" (px (object.position.x - geometry.sourceSize.x / 2 - camera.x))
                , style "top" (px (objectPositionY roomHeight object - geometry.sourceSize.y / 2 - camera.y))
                , style "z-index" (objectZIndexFor zOrder)
                ]
                [ viewFrame [] imageUrl geometry ]


{-| `position.y` measures height _above the floor_, not distance down
from the ceiling -- see `Tools/SceneStudio.elm`'s own `objectPositionY`
doc for the full, evidence-based derivation. `offset`/`sourceSize` (a
frame's own trim geometry within its atlas canvas) stay plain image-space
Y-down throughout, unaffected by this -- only the object's own `position`
anchor needs the floor-up-to-CSS flip.
-}
objectPositionY : Float -> ObjectEntry -> Float
objectPositionY roomHeight object =
    roomHeight - object.position.y


{-| Layers land in `-2..2` (real data never goes further); foreground
layers (`zOrder < 0`) get a huge offset (`10000 - zOrder`) so they always
win against every object; everything else is `-zOrder`. See
`Tools/SceneStudio.elm`'s own `zIndexFor` doc for the live evidence this
offset scheme is checked against.
-}
zIndexFor : Int -> String
zIndexFor zOrder =
    String.fromInt (layerZOrder zOrder)


{-| The numeric core of `zIndexFor`, factored out so `entitiesWithZOrder`
(the WebGL renderer) can sort by the exact same total order the CSS
renderer already gets "for free" via `z-index` -- WebGL has no such
thing, so draw-order (ascending `layerZOrder`/`objectZOrder`,
back-to-front) is what stands in for it there. Named `*ZOrder`, not
`*ZIndex` -- unlike `zIndexFor`/`objectZIndexFor` (which really do
produce a CSS `z-index` string), this is a general-purpose numeric sort
key with nothing CSS-specific about it; `Scene.zOrder`/`LayerEntry.zOrder`/
`ObjectEntry.zOrder` already establish "z-order" as this codebase's own
vocabulary for the underlying concept.
-}
layerZOrder : Int -> Int
layerZOrder zOrder =
    if zOrder < 0 then
        10000 - zOrder

    else
        -zOrder


{-| Objects negate their own `zOrder` too (lower `zOrder` = closer to
camera, same direction as `zIndexFor`), offset by a constant
(`1000 - zOrder`) safely above every real object's own `zOrder` and
safely below the foreground layers' huge offset -- see
`Tools/SceneStudio.elm`'s own `objectZIndexFor` doc for the live evidence
(`Diner`'s `hotDog*`/`kitchen` pair) this scheme is checked against.
-}
objectZIndexFor : Int -> String
objectZIndexFor zOrder =
    String.fromInt (objectZOrder zOrder)


{-| The numeric core of `objectZIndexFor` -- see `layerZOrder`'s own doc
for why `entitiesWithZOrder` needs this as a plain `Int`, not a CSS
string.
-}
objectZOrder : Int -> Int
objectZOrder zOrder =
    1000 - zOrder


{-| An object's `zOrder` and its first animation's first frame's
geometry, only when every step actually resolves to something real --
gates out `Trigger`/`Spot` (no `zOrder`), objects with no `animations` at
all, and any animation with an empty `frames` list or a frame name the
sheet doesn't actually have.
-}
renderableFrame : SpriteSheet -> ObjectEntry -> Maybe ( Int, FrameGeometry )
renderableFrame sheet object =
    case ( object.zOrder, List.head object.animations |> Maybe.andThen (.frames >> List.head) ) of
        ( Just zOrder, Just frameName ) ->
            SpriteSheet.frame frameName sheet |> Maybe.map (\geometry -> ( zOrder, geometry ))

        _ ->
            Nothing


{-| A named frame cropped from the atlas image via plain CSS
`background-position`, positioned at `offset` inside a canvas sized to
`sourceSize` -- see `Engine.SpriteSheet.FrameGeometry`'s own doc for why
that's the right way to draw a (possibly trimmed) frame without it
visually jumping relative to its siblings.
-}
viewFrame : List (Html.Attribute msg) -> String -> FrameGeometry -> Html msg
viewFrame extraAttrs imageUrl geometry =
    div
        ([ style "position" "absolute"
         , style "left" (px geometry.offset.x)
         , style "top" (px geometry.offset.y)
         , style "width" (px geometry.frame.width)
         , style "height" (px geometry.frame.height)
         , style "background-image" ("url(\"" ++ imageUrl ++ "\")")
         , style "background-repeat" "no-repeat"
         , style "background-position" (px -geometry.frame.x ++ " " ++ px -geometry.frame.y)
         ]
            ++ extraAttrs
        )
        []


px : Float -> String
px value =
    String.fromFloat value ++ "px"



-- WEBGL RENDERING (the real renderer -- see design/... plan history for
-- why the HTML/CSS renderer above exists at all: it was the interim
-- step proving the geometry/parallax/z-order math was right before
-- committing to a real GPU renderer, and it stays for now as a fallback/
-- reference; the plan is to delete it once this is proven correct for
-- every real room).


{-| One vertex: `position` is plain room-space pixels (top-left origin,
X right, Y down -- the exact same coordinate space `viewFrame`'s CSS
`left`/`top` math already uses), *before* camera/parallax is applied --
that happens in `vertexShader`, driven by `Uniforms.cameraOffset`/
`.parallax`, so the same static mesh works for every frame regardless of
where the camera currently is. `uv` is normalized (0..1) texture-atlas
coordinates, precomputed to point at this vertex's own corner of its
frame's packed rect (see `quad`).

Uses `Math.Vector2.Vec2` (`elm-explorations/linear-algebra`), not this
module's own `AltMath.Vector2.Vec2` -- WebGL meshes/uniforms require the
former. `toGL` is the one place these two math packages meet, matching
the "thin adapter at the boundary, not a wholesale migration" decision
this project made before starting the WebGL renderer.
-}
type alias Vertex =
    { position : V2.Vec2
    , uv : V2.Vec2
    }


{-| `projection` is a plain orthographic matrix mapping room-space pixels
(post camera/parallax) to clip space -- see `Main.elm`'s own projection
builder for why `top`/`bottom` are swapped (flips Y so "down" stays
"down" instead of WebGL's own Y-up clip space). `cameraOffset`/
`parallax` together reproduce `viewParallaxLayer`/`viewObjectPure`'s own
`-camera.x * layer.parallax` math, just in the vertex shader instead of
in a CSS `left`. `atlas` is the loaded sprite-sheet texture every
entity built here samples from.
-}
type alias Uniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : Float
    , atlas : Texture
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


{-| Plain textured-quad sampling -- no lighting, no tinting (not
implemented at all yet, same gap the HTML/CSS renderer above has).
Standard alpha blending (`entityFor`'s own `Blend.add` setting) makes a
trimmed frame's transparent padding actually transparent instead of
opaque black/white, the same way a `background-image` PNG's own alpha
channel already does for the CSS renderer.
-}
fragmentShader : Shader {} Uniforms { vUv : V2.Vec2 }
fragmentShader =
    [glsl|

precision mediump float;
uniform sampler2D atlas;
varying vec2 vUv;

void main () {
    gl_FragColor = texture2D(atlas, vUv);
}

|]


{-| `AltMath.Vector2.Vec2` -> `Math.Vector2.Vec2` -- the one conversion
this module's WebGL half needs (`Uniforms.cameraOffset`); every other
type stays `AltMath` all the way through, matching this project's
"engine-wide math type stays as-is, convert only at the WebGL boundary"
decision.
-}
toGL : Vec2 -> V2.Vec2
toGL v =
    V2.vec2 v.x v.y


{-| Every one of this `Scene`'s own entities -- every layer (its own
tiles batched into one mesh, since a layer's tiles never need to
individually interleave in z-order with anything else) plus one entity
per renderable object (kept separate, *not* batched into one big objects
mesh, specifically so each object's own `zOrder` still determines its
individual place in the draw-order sequence relative to every layer --
batching them would silently break z-ordering for any object whose
`zOrder` falls between two layers, even though nothing in today's real
scenes happens to exercise that case) -- each tagged with its own sort
key (`layerZOrder`/`objectZOrder`), **unsorted and unsplit**.

Replaces the old `entitiesBehindActors`/`entitiesInFrontOfActors` pair --
their whole reason to exist was partitioning entities around a
DOM-stacked `Canvas` actor layer sandwiched between two WebGL canvases.
Now that actors render as real entities within this same list (see
`Main.elm`'s own `sceneView`), that split serves no purpose: the caller
appends its own `(Int, Entity)` pairs (actors) to what this returns,
sorts the combined list by the tagged key, and draws everything through
one `WebGL.toHtmlWith` call. `Scene` itself stays actor-agnostic here --
it has no idea an actor exists, it just hands back "my own stuff, each
tagged with where it belongs in the draw order."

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

Deliberately not optimized yet: every mesh here is rebuilt from scratch
on every call (i.e. every `view`), which the `elm-explorations/webgl`
package's own docs advise against for genuinely static geometry like
this. Correctness first, matching this project's own established
"prove it works, then batch/optimize only if profiling calls for it"
precedent (see the original WebGL-migration plan's own object-count
reasoning) -- revisit if this is ever measured to matter.
-}
entitiesWithZOrder : Mat4 -> Vec2 -> Texture -> SpriteSheet -> Scene -> List ( Int, Entity )
entitiesWithZOrder projection camera atlas sheet scene =
    List.concat
        [ allSceneLayers scene
            |> List.map (\layer -> ( layerZOrder layer.zOrder, layerEntity projection camera atlas sheet layer ))
        , scene.objects
            |> List.filterMap (objectEntity projection camera atlas sheet scene.size.y)
        ]


layerEntity : Mat4 -> Vec2 -> Texture -> SpriteSheet -> LayerEntry -> Entity
layerEntity projection camera atlas sheet layer =
    entityFor projection camera layer.parallax atlas (tilesMesh atlas sheet layer.name)


{-| Same left-to-right tiling as `viewTiles` (tile _N_ starts at the sum
of every earlier tile's own `sourceSize.x`), producing one combined mesh
instead of one `Html` node per tile -- a name that doesn't resolve to a
real frame is skipped, same as `viewTiles`.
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
                    , triangles ++ quad atlasWidth atlasHeight tileX 0 False geometry
                    )
    in
    List.foldl step ( 0, [] ) names |> Tuple.second |> WebGL.triangles


{-| One object, if it has anything to show (`renderableFrame`'s own
gating -- `Trigger`/`Spot`, an object with no `animations`, or a frame
name the sheet doesn't have all resolve to `Nothing` here too). Anchors
the same way `viewObjectPure` does: `position` is the sprite's own
*center*, `objectPositionY` flips the floor-up Y convention to top-down.
Returns the object's own `objectZOrder` alongside its `Entity` -- see
`entitiesWithZOrder`'s own doc for why every object needs to carry its
individual sort key rather than just relying on array order.
-}
objectEntity : Mat4 -> Vec2 -> Texture -> SpriteSheet -> Float -> ObjectEntry -> Maybe ( Int, Entity )
objectEntity projection camera atlas sheet roomHeight object =
    renderableFrame sheet object
        |> Maybe.map
            (\( zOrder, geometry ) ->
                let
                    anchor =
                        Vector2.vec2 object.position.x (objectPositionY roomHeight object)
                in
                -- Objects don't carry their own `parallax` (same implicit
                -- `parallax = 1` `viewObjectPure`'s own doc already notes)
                -- or their own mirroring -- objects never flip today.
                ( objectZOrder zOrder, frameEntity projection camera atlas anchor False geometry )
            )


{-| Builds one entity for a single frame, anchored at a world-space point
(`anchor`) -- the frame's own `sourceSize` box centered on that point,
same convention `objectEntity` already uses for scene objects. Exposed
(rather than kept internal) so `Main.elm` can build an entity for an
actor's current animation frame the same way, without duplicating the
`quad`/`entityFor`/`atlasSize` plumbing -- see this codebase's own plan
history for why an actor needs this: it renders as a real entity within
this same WebGL scene now, not via a separate `Canvas`-drawn sprite.

Deliberately simpler than the old Canvas-era anchor concept this
replaced (an authored, per-actor `pivot` plus a `scaleFactor`/
direction-flip transform, calibrated against placeholder art's own
dimensions, since deleted along with the rest of this codebase's `Canvas`
removal): this `anchor` is just "the point this frame's `sourceSize` box
is centered on," nothing calibrated -- good enough to render *something*
recognizable; expect it to need real per-actor calibration once more than
a first pass matters.

`flip` passes straight through to `quad` -- see its own doc for exactly
what mirroring does and doesn't do here.
-}
frameEntity : Mat4 -> Vec2 -> Texture -> Vec2 -> Bool -> FrameGeometry -> Entity
frameEntity projection camera atlas anchor flip geometry =
    let
        ( atlasWidth, atlasHeight ) =
            atlasSize atlas

        originX =
            anchor.x - geometry.sourceSize.x / 2

        originY =
            anchor.y - geometry.sourceSize.y / 2

        mesh =
            WebGL.triangles (quad atlasWidth atlasHeight originX originY flip geometry)
    in
    entityFor projection camera 1 atlas mesh


entityFor : Mat4 -> Vec2 -> Float -> Texture -> Mesh Vertex -> Entity
entityFor projection camera parallax atlas mesh =
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        vertexShader
        fragmentShader
        mesh
        { projection = projection
        , cameraOffset = toGL camera
        , parallax = parallax
        , atlas = atlas
        }


atlasSize : Texture -> ( Float, Float )
atlasSize atlas =
    let
        ( width, height ) =
            Texture.size atlas
    in
    ( toFloat width, toFloat height )


{-| Builds both triangles of one frame's quad, in room-space pixels, with
UV coordinates pointing at that frame's own packed rect in the atlas.
`origin` is the quad's own top-left corner *before* the frame's own
`offset` (its trim position within its `sourceSize` canvas) -- callers
pass a tile's running X position (`tilesMesh`) or an object's computed
top-left (`objectEntity`), matching `viewFrame`'s own `left`/`top` (a
frame is drawn at `offset` inside whatever local origin its caller
already placed it at).

UV math: an atlas pixel `(px, py)` (top-left origin, Y-down, exactly
what `frame.x`/`.y` already are) becomes `(px / atlasWidth, 1 - py /
atlasHeight)` -- the `1 -` is not a bug, it's `Engine.Assets.fetchTexture`'s
own `flipY = True` talking: the loaded texture's row 0 (`v = 0`) is the
*bottom* of the original image, so a pixel measured from the *top* needs
its V coordinate inverted to land on the right texel.

Triangle winding isn't controlled for (no backface culling is enabled
anywhere in this module), so it doesn't matter which diagonal splits the
quad or which order each triangle's three corners come in.

`flip`, when `True`, swaps which screen-space corner samples which edge
of the atlas rect (left corners sample the *right* edge's U and vice
versa) instead of moving any vertex position -- the quad's own footprint
(and so `frameEntity`'s `anchor` centering) stays exactly where it was,
only the pixels drawn inside it mirror horizontally. **Known
simplification**: only the sampled UVs mirror, not `geometry.offset`
itself -- a frame trimmed asymmetrically (more padding on one side than
the other) will mirror with its trim on the "wrong" side too. Good
enough to read as a recognizable mirror; not attempted to correct here
(see `Main.elm`'s own `poseSuffix` doc for why this exists -- DeloresDev
has no real `_left` art, only a runtime mirror of `_right`).
-}
quad : Float -> Float -> Float -> Float -> Bool -> FrameGeometry -> List ( Vertex, Vertex, Vertex )
quad atlasWidth atlasHeight originX originY flip geometry =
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

        ( uvLeftX, uvRightX ) =
            if flip then
                ( geometry.frame.x + geometry.frame.width, geometry.frame.x )

            else
                ( geometry.frame.x, geometry.frame.x + geometry.frame.width )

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
