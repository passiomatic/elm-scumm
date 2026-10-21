module Engine.Scene exposing
    ( LayerEntry
    , LayerMesh
    , ObjectEntry
    , ObjectKind(..)
    , Scene
    , codec
    , enableLight
    , entitiesWithZOrder
    , find
    , isVoid
    , layerMeshes
    , make
    , natives
    , parseScaling
    , runEnter
    , runExit
    , scaleAt
    , setAmbientLight
    , setLayerVisible
    , layerWarning
    , shownLayerMeshes
    , setWalkboxVisible
    , walkboxWarning
    , setZakBehavior
    , stampCurrent
    , void
    )

{-| A scene's _geometry_ — background, layers, scene bounds, walkboxes —
decoded from a `.wimpy`-derived JSON asset (see `design/Engine
Implementation.md`'s "Geometry vs. behavior" split, and `Game/Bank.json`
for a real, complete example ported from DeloresDev's own `Bank.wimpy`).
"Scene" rather than "Room": a more general term, not tied to
indoor/room-shaped spaces specifically.

Uses `miniBill/elm-codec` (`Codec.object`/`Codec.field`/`Codec.buildObject`),
matching this codebase's own established convention — see `SaveGame.elm`
and `Rect.codec`/`AltMath.Vector2.Extra.codec` — rather than
introducing a second, parallel `Json.Decode`-based style.

The scene's `ambientLight` and `lights` keys are decoded into one
`lighting` field (`Engine.Lighting`, which documents what each light
field means). **Every key in the scene files is decoded**, including a
few nothing reads yet (objects' `layer`/`usepos2`/`usedir2`, animations'
`layer`, `ScalingTrigger`s), so Scene Studio can save a scene without
losing any of it. Encoding writes the keys in the files' own order, so an
unedited scene encodes back to the same bytes (with `JSON.stringify`'s
4-space indent).

**`objects[].animations` reuses `Engine.Animation.Animation`/`animationCodec`
directly, rather than a smaller, bespoke type just for this.** Bank.json's
own per-object animations are always flat (`{"name": "closed", "frames":
[...]}`, no `"layers"` key in any of the 28 real entries checked), which
fits `Animation`'s own `frames`-without-`layers` shape exactly — the same
real `engines/twp` struct evidence (`Animation`'s own doc) that a flat
animation and a layered rig animation are the same underlying shape,
just with `layers` left empty. They're drawn from the scene's own sheet
(`Scene.sheet`).

**Field-mapping issues found, reported rather than silently smoothed
over:**

  - **Resolved:** the `ambientLight` key is a real `Color`, not a string.
    DeloresDev's own encoding (`"{0.631373,0.537255,0.576471,1}"`) isn't a
    standard CSS/hex form `avh4/elm-color`'s `Color` understands directly,
    so — the same reshaping this module's other "Resolved" bullets already
    describe — `Bank.json` was changed to use `#rrggbbaa` hex instead
    (`"#a18993ff"`), decoded via `Color.Extra.codec`. The lights' colors
    (`Engine.Lighting`) use the same codec (rgb-only
    `#rrggbb`, since a light's own source alpha is always unused).
  - **Wiped:** `roomBounds` (the scene-level one — unrelated to
    `ObjectEntry.hotspot`'s own rect, `Rect` now, see the
    "Resolved" bullet below) has been removed entirely — field, codec,
    and `Bank.json` key. Not because it was redundant with `size`:
    a real scene (`Bathroom.wimpy`,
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
  - **Resolved:** `size` (renamed from `roomSize`, JSON key included)
    decodes via the same `AltMath.Vector2.Extra.codec` `SaveGame.elm`/
    `Engine.Geometry` already use for every other `Vec2` in this codebase —
    a JSON _object_ (`{"x": ..., "y": ...}`), not a `[x, y]` array.
    `Bank.json` was changed to match (originally ported from `.wimpy`'s
    own `(x,y)` tuple syntax as a 2-element array, per the earlier,
    now-superseded conversion). `objects[].position`/`usePosition` were
    converted the same way, for the same benefit, once `ObjectEntry`
    (below) needed them.
  - **Resolved: `hotspot` decodes as `Rect`, not a bespoke
    corner-pair type.** `.wimpy`'s own `hotspot: ((minX,minY),(maxX,maxY))`
    shape is a genuine reparametrization of `Rect`'s own `{position,
    width, height}` — `position = min`, `width = maxX - minX`,
    `height = maxY - minY` — not a lossy fit: checked all 14 real objects
    with a `hotspot` in `Bank.json`, every one has `max >= min` on both
    axes, so width/height always come out non-negative, and the
    transform is fully invertible either way. `Bank.json` was changed to
    the `{"position": ..., "width": ..., "height": ...}` shape directly
    (computed via that same formula, via script, not by hand) so
    `hotspot` reuses `Rect.codec` — the exact codec `Actor.hotspot`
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
import Color.Extra
import Dict exposing (Dict)
import Engine.Animation as Animation exposing (Animation)
import Engine.Direction as Direction exposing (Direction)
import Engine.Helpers
import Engine.Lighting as Lighting exposing (Lighting)
import Engine.Pathfinding as Pathfinding
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.SceneFx as SceneFx
import Engine.Walkbox exposing (Walkbox)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Rect as Rect exposing (Rect)
import Json.Decode as Decode
import Set exposing (Set)
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
import Math.Vector2 as V2
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture as Texture exposing (Texture)
import Zak exposing (Problem(..), Value(..), World)


{-| A scene's scaling curve: its calibration points, sorted by `y` (scene
pixels, top-down). `parseScaling` builds it, `scaleAt` reads it.
-}
type alias Scale =
    List { y : Float, scale : Float }


{-| A scaling curve that takes over from the scene's own (`scaling`)
while an actor is inside the trigger object named `trigger`
(MainStreet's park and city hall). Kept so saving a scene doesn't lose
them; the game doesn't use them yet.
-}
type alias ScalingTrigger =
    { trigger : String
    , scaling : List String
    }


type alias Scene =
    { id : SceneId
    , name : String
    , background : List String
    , sheet : String
    , pixelScale : Int
    , lighting : Lighting
    , layers : List LayerEntry
    , objects : List ObjectEntry
    , size : Vec2
    , scaling : List String
    , scalingTriggers : List ScalingTrigger
    , walkboxes : List Walkbox

    {- The shown walkboxes' regions and visibility graphs
       (`Engine.Pathfinding.regions`), for every walk in this scene to
       reuse. Built when the scene loads, and again only when a script
       hides or shows a walkbox (`setWalkboxVisible`).
    -}
    , walkRegions : List Pathfinding.Region
    , zakBehavior : Maybe Value

    {- The layers a script has hidden (`Scene.set_layer_visible`), by their
       number (`LayerEntry.zOrder`). Runtime state, not in the scene's
       file: every layer starts shown.
    -}
    , hiddenLayers : Set Int

    {- The walkboxes a script has hidden (`Scene.set_walkbox_visible`), by
       name (`Walkbox.name`). Runtime state, not in the scene's file: every
       walkbox starts shown.
    -}
    , hiddenWalkboxes : Set String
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
    , parallax : Vec2
    , zOrder : Int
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
    another scene file ever gets ported).
  - **`zOrder` tracks render-ability, not the position-ish split above**:
    every one of the 26 `Default`/`Trigger`/`Prop` objects has it (13/13,
    1/1, 12/12), and none of the 18 `Spot` objects do — consistent with
    `Spot`'s own doc, below, that a spot has _"no rendering at all"_ and
    so has nothing to depth-sort against the scene's `background`/`layers`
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
these, verified against real data).

**`animations` reuses `Engine.Animation.Animation` directly, rather than
a smaller, bespoke type** — see this module's own doc for why that's a
real fit (not a stretch).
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

    {- Kept only so saving a scene doesn't lose them; nothing reads them
       yet. `layer` is the parallax layer the object is drawn on (the sky's
       stars); `usepos2`/`usedir2` are a second use position and direction,
       named as in the data.
    -}
    , layer : Maybe Int
    , usepos2 : Maybe Vec2
    , usedir2 : Maybe Direction
    }


{-| `scaling` is normally a flat JSON array of `"scale@y"` strings (see
`parseScaling`), but a scene with scaling trigger zones has a list of
objects instead (`[{"scaling": [...]}, {"trigger": "scalingBank",
"scaling": [...]}, ...]`): the entry with no `trigger` is the scene's
own curve, the others are `ScalingTrigger`s. Encodes back to the same
shape it was read from: the flat array when there are no triggers.
-}
scalingCodec : Codec ( List String, List ScalingTrigger )
scalingCodec =
    let
        scalingEntryCodec =
            Codec.object (\trigger scaling -> ( trigger, scaling ))
                |> Codec.optionalField "trigger" Tuple.first Codec.string
                |> Codec.field "scaling" Tuple.second (Codec.list Codec.string)
                |> Codec.buildObject

        fromEntries entries =
            ( entries
                |> List.filter (Tuple.first >> (==) Nothing)
                |> List.head
                |> Maybe.map Tuple.second
                |> Maybe.withDefault []
            , List.filterMap
                (\( trigger, scaling ) -> Maybe.map (\name -> { trigger = name, scaling = scaling }) trigger)
                entries
            )
    in
    Codec.build
        (\( scaling, triggers ) ->
            case triggers of
                [] ->
                    Codec.encoder (Codec.list Codec.string) scaling

                _ ->
                    Codec.encoder (Codec.list scalingEntryCodec)
                        (( Nothing, scaling ) :: List.map (\entry -> ( Just entry.trigger, entry.scaling )) triggers)
        )
        (Decode.oneOf
            [ Decode.list Decode.string |> Decode.map (\scaling -> ( scaling, [] ))
            , Decode.list (Codec.decoder scalingEntryCodec) |> Decode.map fromEntries
            ]
        )


{-| A scene file. `enter`/`exit`/`zakBehavior` aren't in it at all --
they default here exactly as `make` does (no-op closures, no attached
Zak table), the same two-step shape `Actor.make`/`Actor.setZakBehavior`
already follow: real behavior arrives later via `setZakBehavior` once a
`define_scene` table for this same scene has been run and matched by id
(in practice, `Engine.Boot.attachAll`).
-}
codec : Codec Scene
codec =
    Codec.object
        (\ambient background name pixelScale sheet layers lights objects size ( scaling, scalingTriggers ) walkboxes ->
            { id = 0
            , name = name
            , background = background
            , sheet = sheet
            , pixelScale = pixelScale
            , lighting = { ambient = ambient, lights = Maybe.withDefault [] lights }
            , layers = layers
            , objects = objects
            , size = size
            , scaling = scaling
            , scalingTriggers = scalingTriggers
            , walkboxes = walkboxes
            , walkRegions = Pathfinding.regions walkboxes
            , zakBehavior = Nothing
            , hiddenLayers = Set.empty
            , hiddenWalkboxes = Set.empty
            }
        )
        |> Codec.field "ambientLight" (.lighting >> .ambient) Color.Extra.codec
        |> Codec.field "background" .background (Codec.list Codec.string)
        |> Codec.field "name" .name Codec.string
        |> Codec.field "pixelScale" .pixelScale Codec.int
        |> Codec.field "sheet" .sheet Codec.string
        |> Codec.field "layers" .layers (Codec.list layerCodec)
        -- Optional: a scene with no lights at all (DeloresDev's own Bathroom,
        -- QuickiePal, ...) has no `lights` key -- same `optionalField` +
        -- `nonEmpty` shape `objectEntryCodec` uses for `animations`.
        |> Codec.optionalField "lights" (Engine.Helpers.nonEmpty (.lighting >> .lights)) (Codec.list Lighting.lightCodec)
        |> Codec.field "objects" .objects (Codec.list objectEntryCodec)
        |> Codec.field "size" .size Vector2.codec
        |> Codec.field "scaling" (\scene -> ( scene.scaling, scene.scalingTriggers )) scalingCodec
        |> Codec.field "walkboxes" .walkboxes (Codec.list Engine.Walkbox.codec)
        |> Codec.buildObject


layerCodec : Codec LayerEntry
layerCodec =
    Codec.object LayerEntry
        |> Codec.field "name" .name (Codec.list Codec.string)
        |> Codec.field "parallax" .parallax parallaxCodec
        |> Codec.field "zOrder" .zOrder Codec.int
        |> Codec.buildObject


{-| How fast a layer pans with the camera, per axis. A plain number `p`
is `(p, 1)`: it pans sideways at `p` and vertically with the background,
as TWP's `parseParallax` reads a number (`room.cpp:54-62`). An `{ x, y }`
pair sets both, from `.wimpy`'s `(x,y)` (CityHall's and BookStore's
layers, both taller than the screen). Written back the same way: a
number when `y` is 1.
-}
parallaxCodec : Codec Vec2
parallaxCodec =
    Codec.build
        (\parallax ->
            if parallax.y == 1 then
                Codec.encodeToValue Codec.float parallax.x

            else
                Codec.encodeToValue Vector2.codec parallax
        )
        (Decode.oneOf
            [ Decode.float |> Decode.map (\x -> Vector2.vec2 x 1)
            , Codec.decoder Vector2.codec
            ]
        )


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

A lambda constructor instead of `ObjectEntry` directly, because
`Codec.optionalField`'s `Maybe (List Animation)` is unwrapped to
`animations`' always-a-list type (`Maybe.withDefault []`).
-}
objectEntryCodec : Codec ObjectEntry
objectEntryCodec =
    Codec.object
        (\layer name kind useDirection usedir2 zOrder animations hotspot position usePosition usepos2 ->
            ObjectEntry name kind position usePosition hotspot useDirection zOrder (Maybe.withDefault [] animations) layer usepos2 usedir2
        )
        |> Codec.optionalField "layer" .layer Codec.int
        |> Codec.field "name" .name Codec.string
        |> Codec.field "kind" .kind objectKindCodec
        |> Codec.optionalField "useDirection" .useDirection Direction.codec
        |> Codec.optionalField "usedir2" .usedir2 Direction.codec
        |> Codec.optionalField "zOrder" .zOrder Codec.int
        |> Codec.optionalField "animations" (Engine.Helpers.nonEmpty .animations) (Codec.list Animation.animationCodec)
        |> Codec.optionalField "hotspot" .hotspot Rect.codec
        |> Codec.field "position" .position Vector2.codec
        |> Codec.optionalField "usePosition" .usePosition Vector2.codec
        |> Codec.optionalField "usepos2" .usepos2 pairCodec
        |> Codec.buildObject


{-| A point written as a `[x, y]` array (`usepos2`), unlike the `{x, y}`
objects everything else uses.
-}
pairCodec : Codec Vec2
pairCodec =
    Codec.list Codec.float
        |> Codec.andThen
            (\list ->
                case list of
                    [ x, y ] ->
                        Codec.succeed (Vector2.vec2 x y)

                    _ ->
                        Codec.fail "expected an [x, y] pair"
            )
            (\v -> [ v.x, v.y ])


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


-- SCENE LIFECYCLE


{-| The scene the game is in before any other: current from the start
until a script enters a real one (`Scene.enter_from`, from `Boot.zak`'s
`main()`), so the scripts alone decide where the game starts. TWP's null
`_room` before its first `enterRoom`.

It's empty: no layers, objects, walkboxes, lights or Zak table. So
drawing, clicking or ticking it does nothing, and leaving it runs no
`exit` (`runExit` finds no table). Its id, 0, is below `Engine.firstSceneId`,
so no loaded scene and no actor is ever in it.
-}
void : Scene
void =
    make "Void"


{-| Whether `scene` is `void`, by its id. A scene `make` built and nothing
numbered yet has the same id, 0; only scenes the game has numbered are
asked.
-}
isVoid : Scene -> Bool
isVoid scene =
    scene.id == void.id


{-| A default, empty `Scene` -- real per-instance geometry (`layers`/
`objects`/`size`/`scaling`/etc.) normally comes from decoding a real JSON
asset (`codec`); this is what tests reach for instead. `zakBehavior`
stays `Nothing` until `setZakBehavior` (in practice, `Engine.Boot.attachAll`
matching a `define_scene` table by name) sets it -- the decoder
(`codec`) defaults it the exact same way for a real, loaded scene.
`id` is 0 until the scenes are numbered at load (`Main.startPlaying`).
-}
make : String -> Scene
make name =
    { id = 0
    , name = name
    , background = []
    , sheet = ""
    , pixelScale = 1
    , lighting = Lighting.default
    , layers = []
    , objects = []
    , size = Vector2.vec2 320 defaultHeight
    , scaling = []
    , scalingTriggers = []
    , walkboxes = []
    , walkRegions = []
    , zakBehavior = Nothing
    , hiddenLayers = Set.empty
    , hiddenWalkboxes = Set.empty
    }


{-| `make`'s placeholder height, in scene pixels.
-}
defaultHeight : Float
defaultHeight =
    192


{-| Attaches the Zak table `define_scene` returned for this scene, the same
role `Actor.setZakBehavior` plays for actors -- `runEnter` hands it to
`_on_enter_scene`, which runs its `"enter"`, and `runExit` tries its
`"exit"`.
-}
setZakBehavior : Value -> Scene -> Scene
setZakBehavior value scene =
    { scene | zakBehavior = Just value }


{-| Enters this scene: calls the Zak global `_on_enter_scene(self,
from_door)` (`Game/SystemHelpers.zak`, DeloresDev's `_enterRoom`), which
starts the scene's music and ambience and then runs its own `enter` hook,
if it has one. `from_door` is always `nil` for now. It runs as a thread
the scene owns (`Engine.sceneThreadsOwner`), so `enter` can wait, and what
it starts (Dave's cooking, the Alleyway neon) is the scene's and stops
when the scene is left. What it queues before its first wait comes back
as `WorldChange`s. A scene with no Zak table changes nothing.
-}
runEnter : Scene -> World game -> ( List WorldChange, World game )
runEnter scene world =
    case scene.zakBehavior of
        Just selfValue ->
            Engine.startGlobalThread (Engine.sceneThreadsOwner scene.id) "_on_enter_scene" [ selfValue, Nil ] world

        Nothing ->
            ( [], world )


{-| Leaves this scene: runs its `exit` hook, if any, as `exit(self)`
(Dinky's `exit()`), then stops every thread the scene owns -- those
`exit` started too. `exit` is a plain call, so it can't wait: the scene
it belongs to is going away.
-}
runExit : Scene -> World game -> ( List WorldChange, World game )
runExit scene world =
    let
        owner =
            Engine.sceneThreadsOwner scene.id

        ( changes, world1 ) =
            case zakHook "exit" scene world of
                Just ( selfValue, fnValue ) ->
                    world
                        |> Zak.setThreadOwner owner
                        |> Engine.call fnValue [ selfValue ]
                        |> Tuple.mapSecond (Zak.setThreadOwner Engine.gameThreadsOwner)

                Nothing ->
                    ( [], world )
    in
    ( changes, Zak.stopThreads owner world1 )


{-| This scene's Zak table and its hook named `fieldName`, if it has both.
-}
zakHook : String -> Scene -> World game -> Maybe ( Value, Value )
zakHook fieldName scene world =
    scene.zakBehavior
        |> Maybe.andThen
            (\selfValue ->
                Zak.getField fieldName selfValue world
                    |> Maybe.map (\fnValue -> ( selfValue, fnValue ))
            )


find : SceneId -> Zipper Scene -> Maybe (Zipper Scene)
find id scenes =
    Zipper.findFirst (\scene -> scene.id == id) scenes


{-| Makes `scene` the one `Scene.current()` returns: binds its Zak table
to the reserved global `_current_scene` (`nil` for a scene with none).
A native here can't reach the game's scenes (`Engine.Script.Game` is
above this module) until `Scene.*` moves up to `Engine.Script.Scene`
(`design/TWP-like Model.md`, B.4), so the game stamps this before calling
into Zak, as it stamps the actors' flags (`Actor.refreshLiveState`): before every engine-called global
(`Main.callZak`), and in `SceneEnterFrom` before the new scene's `enter`, so
`enter` sees the scene it's entering.
-}
stampCurrent : Scene -> World game -> World game
stampCurrent scene world =
    Zak.setGlobal "_current_scene" (Maybe.withDefault Nil scene.zakBehavior) world



-- ZAK NATIVES ("Scene.*")


{-| `Scene.*` -- `enter_from`/`current`/`transition`/`flash`/`enable_trigger`/`set_ambient_light`/`enable_light`/`set_layer_visible`/`set_walkbox_visible`/`start_thread`. Named after the Zak
table they feed, as `Engine.Actor`'s own `natives`. What they share with
those (`Engine.currentActorId`, `Engine.idValue`) lives in `Engine`,
since `Engine.Actor` imports this module and not the reverse.
-}
natives : List ( String, Zak.Native game )
natives =
    [ ( "Scene"
      , Zak.nativeTable
            [ ( "enter_from", Zak.nativeFunction enterFromNative )
            , ( "current", Zak.nativeFunction (Engine.reservedGlobal "_current_scene") )
            , ( "transition", Zak.nativeFunction transitionNative )
            , ( "flash", Zak.nativeFunction flashNative )
            , ( "enable_trigger", Zak.nativeFunction enableTriggerNative )
            , ( "set_ambient_light", Zak.nativeFunction setAmbientLightNative )
            , ( "enable_light", Zak.nativeFunction enableLightNative )
            , ( "set_layer_visible", Zak.nativeFunction setLayerVisibleNative )
            , ( "set_walkbox_visible", Zak.nativeFunction setWalkboxVisibleNative )
            , ( "start_thread", Zak.nativeFunction startThreadNative )
            ]
      )
    ]


{-| `Scene.enable_trigger(trigger, on)`, DeloresDev's `enableTrigger`:
`false` queues a `"disable_trigger"` effect, so `trigger` stops reporting
until the scene is entered again (`Engine.Trigger.disable`). `_on_trigger`
uses it for a `once` trigger.

`true` is an error for now: whether turning a trigger back on resets it to
"outside" is still undecided (`design/Triggers.md`, "Decisions"), and no
ported scene needs it.
-}
enableTriggerNative : List Value -> World game -> Result Problem ( Value, World game )
enableTriggerNative args world =
    case args of
        [ triggerValue, Bool on ] ->
            case Engine.actorId world triggerValue of
                Just triggerId ->
                    if on then
                        Err (Problem "Scene.enable_trigger: turning a trigger back on isn't supported yet")

                    else
                        Ok ( Nil, Zak.emitEffect "disable_trigger" [ Engine.idValue triggerId ] world )

                Nothing ->
                    Err (TypeError { expected = "a trigger table (with an id field)", got = triggerValue })

        [ _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.enter_from(door)` — queues an `"enter_scene"` effect naming the
live selection (`Engine.currentActorId state`, resolved from the reserved
`_current_actor` global `Actor.select` maintains) and `door`'s own id,
bridged into `Engine.WorldChange.SceneEnterFrom` by `Engine.toWorldChange`
(the existing, real mechanism `Main.elm`'s `SceneEnterFrom` handler already
implements in full: finds the destination scene off `door`'s own
`sceneId`, positions/faces the entering actor at `door`'s own
`usePosition`/`useDirection`, runs the old scene's `exit` and the new
scene's `enter` scripts). One argument only, not the real API's broader
`enterRoom(room|object[,door])` — this engine has no way to enter a scene
by name/object alone, without a door supplying both the destination *and*
where to place the arriving actor, so this native doesn't pretend
otherwise. The selected actor's id travels inside the effect's own args,
like every other effect's subject, so `Engine.toWorldChange` needs
nothing but the effect itself.

No validation here beyond resolving `door` to an id: `SceneEnterFrom`'s own
handler already has real error paths (`ScriptError`, not a crash) for a
door with no `sceneId`, or a `sceneId` that doesn't resolve to a real
scene — duplicating those checks here would just be two places that can
disagree. Nobody selected yet (`Engine.currentActorId state == Nothing`)
*is* validated here, though, with a real `Problem` rather than a
silent no-op or a crash — reusing `UndefinedName "_current_actor"`
rather than inventing a new `Problem` case just for this, since
that's exactly what's true: the reserved global genuinely isn't bound
yet.

Leaving a scene stops the threads it owns, as TWP's `exitRoom` stops the
local ones (`engines/twp/twp.cpp:1725`), and this native does it right
away (`Zak.stopThreads` on `Engine.sceneThreadsOwner` of the current
scene, `_current_scene`): in DeloresDev `enterRoom` is synchronous, so the
old scene's threads stop before the script's next line. A door's verb
belongs to the actor's action, not the scene, so it carries on (TWP has to
spare the calling thread for that). Before the first scene, there's no
current scene and nothing to stop. If the thread that called it is one of
the scene's own, it carries on to its next wait and ends there, as a
running thread does when it's stopped. The scene change itself
is still deferred until Main applies the effect, so the old scene's exit
hook runs after its threads have stopped.
-}
enterFromNative : List Value -> World game -> Result Problem ( Value, World game )
enterFromNative args world =
    case args of
        [ doorValue ] ->
            case ( Engine.currentActorId world, Engine.actorId world doorValue ) of
                ( Just actorId, Just doorId ) ->
                    Ok ( Nil, Zak.emitEffect "enter_scene" [ Engine.idValue actorId, Engine.idValue doorId ] (stopCurrentSceneThreads world) )

                ( Nothing, _ ) ->
                    Err (UndefinedName "_current_actor")

                ( _, Nothing ) ->
                    Err (TypeError { expected = "a door table (with an id field)", got = doorValue })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.start_thread(fn)`: starts `fn` as a thread owned by the current
scene (`Engine.sceneThreadsOwner`), and gives back its id, as
`Thread.start` does. DeloresDev's `startthread`: its threads are the
room's, whoever starts them ("the thread will be killed when leaving the
current room", `debug_functions.html`). So leaving the scene stops it,
and the player's next click doesn't, even when a verb started it:
`Thread.start` there would give it the verb's owner, the actor's action
(`design/Cutscene.md`).

The current scene is `Scene.current()`'s, which only changes once the game
applies a `Scene.enter_from`: right after one, it's still the scene being
left, and leaving it (`runExit`) stops a thread started then. So the door
autoclose, started right after `enter_from`, can't use it yet
(`exit_scene_from_door`).
-}
startThreadNative : List Value -> World game -> Result Problem ( Value, World game )
startThreadNative args world =
    case args of
        [ fn ] ->
            case Zak.getGlobal "_current_scene" world |> Maybe.andThen (Engine.sceneId world) of
                Just id ->
                    Zak.startThread (Engine.sceneThreadsOwner id) fn [] world
                        |> Result.mapError Zak.errorProblem

                Nothing ->
                    Err (UndefinedName "_current_scene")

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| Stops the threads of the scene `Scene.current()` returns, if any.
-}
stopCurrentSceneThreads : World game -> World game
stopCurrentSceneThreads world =
    case Zak.getGlobal "_current_scene" world |> Maybe.andThen (Engine.sceneId world) of
        Just id ->
            Zak.stopThreads (Engine.sceneThreadsOwner id) world

        Nothing ->
            world


{-| `Scene.transition(name, time)` — queues a `"start_fx"` effect naming a
whole-screen scene effect (`"blinds_up"`/`"blinds_down"`/`"fade_in"`/
`"fade_out"`, `Engine.SceneFx.fromName`'s own vocabulary) and its
duration in seconds, bridged into `Engine.WorldChange.StartFx` by
`Engine.toWorldChange`. Fire-and-continue, like every other native
here and in `Engine.Actor` — does **not** block scene changes or anything
else queued after it; a script waits out the effect's own duration
itself, explicitly, via `Thread.wait_for(time)`, matching both real
DeloresDev's own `overlayColorTo(...)`/`breaktime(...)` idiom and real
`engines/twp`'s own `roomFade(...)`/`breaktime(...)` idiom (neither
reference engine fires a scene-transition effect automatically — see
`Main.elm`'s `SceneEnterFrom` handler, which used to).

Validated against `SceneFx.fromName` itself (not a separately-maintained
list of valid names here) so this native and the actual `WorldChange`
construction in `Engine.toWorldChange` can never disagree about which names are
real.
-}
transitionNative : List Value -> World game -> Result Problem ( Value, World game )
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


{-| `Scene.flash(color, time)`, DeloresDev's `overlayFlashColor`: queues a
`"flash"` effect, which `Engine.toWorldChange` turns into a
`SceneFx.flash`. `color` is a `"#rrggbb"` or `"#rrggbbaa"` string, like an
actor's `talk_color`; `time` is how long it takes to fade, in seconds.
Fire-and-continue, like `Scene.transition`.
-}
flashNative : List Value -> World game -> Result Problem ( Value, World game )
flashNative args world =
    case args of
        [ String color, Number time ] ->
            if Color.Extra.parse color == Nothing then
                Err (Problem ("Scene.flash: not a #rrggbb or #rrggbbaa color: " ++ color))

            else if time <= 0 then
                Err (Problem "Scene.flash: the time must be more than 0")

            else
                Ok ( Nil, Zak.emitEffect "flash" [ String color, Number time ] world )

        [ String _, other ] ->
            Err (TypeError { expected = "a number (duration in seconds)", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "a color string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.set_ambient_light(scene, color)`: DeloresDev's
`ambientLight(room, color)`, TWP's `setAmbientLight`. Queues a
`"set_ambient_light"` effect, which `Engine.toWorldChange` turns into a
`SceneSetAmbientLight` (`setAmbientLight`). `color` is a `"#rrggbb"` or
`"#rrggbbaa"` string, like an actor's `talk_color`.

`scene` is any scene, not only the current one: DeloresDev's Bathroom sets
its own while Delores is outside, when the door is opened from the
QuickiePalOutside side. DeloresDev's form without a room (the current one)
isn't offered; a script names its scene.
-}
setAmbientLightNative : List Value -> World game -> Result Problem ( Value, World game )
setAmbientLightNative args world =
    case args of
        [ sceneValue, String color ] ->
            case Engine.sceneId world sceneValue of
                Just id ->
                    if not (isScene world id) then
                        Err (TypeError { expected = "a scene table", got = sceneValue })

                    else if Color.Extra.parse color == Nothing then
                        Err (Problem ("Scene.set_ambient_light: not a #rrggbb or #rrggbbaa color: " ++ color))

                    else
                        Ok ( Nil, Zak.emitEffect "set_ambient_light" [ Engine.idValue id, String color ] world )

                Nothing ->
                    Err (TypeError { expected = "a scene table", got = sceneValue })

        [ _, other ] ->
            Err (TypeError { expected = "a color string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.enable_light(scene, id, on)`: DeloresDev's `roomLightEnable(id,
state)`, which turns the light `id` from the scene's file on or off. Queues
an `"enable_light"` effect, which `Engine.toWorldChange` turns into a
`SceneEnableLight` (`enableLight`).

The scene is named, as in `Scene.set_ambient_light`; DeloresDev's form
always acts on the current scene. Whether the scene has a light `id` is
only known once the effect is applied, from the scene's file: an `id` it
has no light for changes nothing.
-}
enableLightNative : List Value -> World game -> Result Problem ( Value, World game )
enableLightNative args world =
    case args of
        [ sceneValue, Number lightId, Bool on ] ->
            case Engine.sceneId world sceneValue of
                Just id ->
                    if not (isScene world id) then
                        Err (TypeError { expected = "a scene table", got = sceneValue })

                    else if lightId < 0 || lightId /= toFloat (round lightId) then
                        Err (Problem ("Scene.enable_light: not a light id: " ++ String.fromFloat lightId))

                    else
                        Ok ( Nil, Zak.emitEffect "enable_light" [ Engine.idValue id, Number lightId, Bool on ] world )

                Nothing ->
                    Err (TypeError { expected = "a scene table", got = sceneValue })

        [ _, Number _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a light id (a number)", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Scene.set_layer_visible(scene, layer, visible)`: DeloresDev's
`roomLayer(room, layer, state)`, TWP's too, which shows or hides one of
the scene's layers. `layer` is its number in the scene's file
(`LayerEntry.zOrder`, DeloresDev's `zsort`), as in both engines: the
Bathroom swaps its foreground art with its lighting,
`Scene.set_layer_visible(Bathroom, -1, true)`. Queues a
`"set_scene_layer_visible"` effect, which `Engine.toWorldChange` turns into
a `SceneSetLayerVisible` (`setLayerVisible`).

Scripts can't see a scene's layers (they're in its file), so a number the
scene has no layer for is only caught when the change is applied: a
console warning there.
-}
setLayerVisibleNative : List Value -> World game -> Result Problem ( Value, World game )
setLayerVisibleNative args world =
    case args of
        [ sceneValue, Number layer, Bool visible ] ->
            case Engine.sceneId world sceneValue of
                Just id ->
                    if not (isScene world id) then
                        Err (TypeError { expected = "a scene table", got = sceneValue })

                    else if layer /= toFloat (round layer) then
                        Err (Problem ("Scene.set_layer_visible: not a layer number: " ++ String.fromFloat layer))

                    else
                        Ok ( Nil, Zak.emitEffect "set_scene_layer_visible" [ Engine.idValue id, Number layer, Bool visible ] world )

                Nothing ->
                    Err (TypeError { expected = "a scene table", got = sceneValue })

        [ _, Number _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a layer number", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Scene.set_walkbox_visible(scene, name, visible)`: DeloresDev's
`walkboxHidden(name, state)`, TWP's too, with the scene named and the
state turned around, as `Scene.set_layer_visible`. A hidden walkbox can't
be walked into, nor can the walkboxes that only connect through it: the
SheriffsOffice hides the small `jail_door` walkbox while the jail door is
shut, `Scene.set_walkbox_visible(SheriffsOffice, "jail_door", false)`.
Queues a `"set_scene_walkbox_visible"` effect, which
`Engine.toWorldChange` turns into a `SceneSetWalkboxVisible`
(`setWalkboxVisible`).

DeloresDev's returns how many walkboxes changed, which no script reads;
this returns nil. A name the scene has no walkbox for is caught when the
change is applied, with a console warning, as a layer number is.
-}
setWalkboxVisibleNative : List Value -> World game -> Result Problem ( Value, World game )
setWalkboxVisibleNative args world =
    case args of
        [ sceneValue, String name, Bool visible ] ->
            case Engine.sceneId world sceneValue of
                Just id ->
                    if isScene world id then
                        Ok ( Nil, Zak.emitEffect "set_scene_walkbox_visible" [ Engine.idValue id, String name, Bool visible ] world )

                    else
                        Err (TypeError { expected = "a scene table", got = sceneValue })

                Nothing ->
                    Err (TypeError { expected = "a scene table", got = sceneValue })

        [ _, String _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a walkbox name", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| Whether `id` is a scene's, one of `_scenes` (`Engine.Boot.seedScenes`):
an object's table has an `_id` too.
-}
isScene : World game -> SceneId -> Bool
isScene world id =
    Zak.getGlobal "_scenes" world
        |> Maybe.andThen (\scenes -> Zak.fields scenes world)
        |> Maybe.map (Dict.values >> List.any (\entry -> Zak.getField "id" entry world == Just (Engine.idValue id)))
        |> Maybe.withDefault False


{-| The scene `id`'s ambient light becomes `color`, until a script changes
it again (`Scene.set_ambient_light`). It isn't reset when the scene is
entered again, as in TWP, whose rooms keep what `setAmbientLight` set; the
scene's file only gives its first value. Not kept by saves.
-}
setAmbientLight : SceneId -> Color -> Zipper Scene -> Zipper Scene
setAmbientLight id color =
    updateLighting id (\lighting -> { lighting | ambient = color })


{-| The scene `id`'s light `lightId` turns on or off
(`Scene.enable_light`, `Lighting.enableLight`), until a script switches it
again. Like the ambient, it isn't reset when the scene is entered again,
and saves don't keep it.
-}
enableLight : SceneId -> Int -> Bool -> Zipper Scene -> Zipper Scene
enableLight id lightId on =
    updateLighting id (Lighting.enableLight lightId on)


updateLighting : SceneId -> (Lighting -> Lighting) -> Zipper Scene -> Zipper Scene
updateLighting id update =
    updateScene id (\scene -> { scene | lighting = update scene.lighting })


{-| The scene `id`'s layer `layer` shows or hides (`Scene.set_layer_visible`)
until a script switches it again. Like the lights, it isn't reset when the
scene is entered again, and saves don't keep it.
-}
setLayerVisible : SceneId -> Int -> Bool -> Zipper Scene -> Zipper Scene
setLayerVisible id layer visible =
    updateScene id
        (\scene ->
            { scene
                | hiddenLayers =
                    if visible then
                        Set.remove layer scene.hiddenLayers

                    else
                        Set.insert layer scene.hiddenLayers
            }
        )


{-| A warning for a layer number `scene` has no layer for: the background
is 0, the others are in its file. `Nothing` when it has one.
-}
layerWarning : Int -> Scene -> Maybe String
layerWarning layer scene =
    if List.member layer (List.map .zOrder (allSceneLayers scene)) then
        Nothing

    else
        Just
            (scene.name
                ++ " has no layer "
                ++ String.fromInt layer
                ++ " (its layers: "
                ++ String.join ", " (List.map (.zOrder >> String.fromInt) (allSceneLayers scene))
                ++ ")"
            )


{-| The scene `id`'s walkbox `name` shows or hides
(`Scene.set_walkbox_visible`) until a script switches it again, and its
walk regions are rebuilt from the shown walkboxes, as TWP rebuilds its
merged walkbox polygon. Walks already under way keep their path, as in
TWP. Setting what's already set rebuilds nothing, so an `enter` that hides
the same walkboxes on every visit costs nothing. Like the layers, it isn't
reset when the scene is entered again, and saves don't keep it.
-}
setWalkboxVisible : SceneId -> String -> Bool -> Zipper Scene -> Zipper Scene
setWalkboxVisible id name visible =
    updateScene id
        (\scene ->
            let
                hidden =
                    if visible then
                        Set.remove name scene.hiddenWalkboxes

                    else
                        Set.insert name scene.hiddenWalkboxes
            in
            if hidden == scene.hiddenWalkboxes then
                scene

            else
                { scene
                    | hiddenWalkboxes = hidden
                    , walkRegions = Pathfinding.regions (Engine.Walkbox.visible hidden scene.walkboxes)
                }
        )


{-| A warning for a walkbox name `scene` has none called: most walkboxes
have no name, and only the named ones can be hidden. `Nothing` when it has
one.
-}
walkboxWarning : String -> Scene -> Maybe String
walkboxWarning name scene =
    let
        names =
            List.filterMap .name scene.walkboxes
    in
    if List.member name names then
        Nothing

    else if List.isEmpty names then
        Just (scene.name ++ " has no walkbox named \"" ++ name ++ "\" (none of its walkboxes has a name)")

    else
        Just (scene.name ++ " has no walkbox named \"" ++ name ++ "\" (its named walkboxes: " ++ String.join ", " names ++ ")")


updateScene : SceneId -> (Scene -> Scene) -> Zipper Scene -> Zipper Scene
updateScene id update scenes =
    Zipper.map
        (\scene ->
            if scene.id == id then
                update scene

            else
                scene
        )
        scenes


{-| Parses `Scene.scaling`'s `"<scale>@<y>"` strings (e.g. `"1.304@166"`,
`".80@98"`) into `Scale`: every point, sorted by `y` whatever the
source order. Unparsable entries are skipped; none at all is an empty
curve, which `scaleAt` reads as a flat 1.0.

The `y`s are already top-down: `scripts/convert_wimpy.py` flips them once,
at conversion time, as it does every other position in the scene data.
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


{-| An actor's render scale at scene `y` (its feet): linear between the two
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


{-| `background` treated as one more `LayerEntry` (`parallax = (1, 1)`, the
same "pans at the normal rate" default every real per-object parallax
value already falls back to when absent) at `zOrder = 0`, sorting it in
alongside `scene.layers` -- matching `Tools/SceneStudio.elm`'s own
`allSceneLayers`.
-}
allSceneLayers : Scene -> List LayerEntry
allSceneLayers scene =
    LayerEntry scene.background (Vector2.vec2 1 1) 0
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
-- deleted now that every real scene renders through this instead).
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
and `sky` last, painting the sky gradient over the whole scene. Confirmed
live: that exact bug was what made the floor render as a smeared
gradient before this sort key existed.

Takes prebuilt `LayerMesh`es (`layerMeshes`, below), never builds a mesh
itself -- every per-frame input (`projection`, `camera`)
is a uniform, so the meshes stay the exact same JS objects frame after
frame, which is what `elm-explorations/webgl`'s own buffer cache keys on
(a `WeakMap` by mesh identity, `Elm/Kernel/WebGL.js`): a mesh rebuilt in
`view` misses it every frame and re-uploads its vertices to the GPU.
-}
entitiesWithZOrder : Mat4 -> Vec2 -> Texture -> List LayerMesh -> List ( Int, Entity )
entitiesWithZOrder projection camera atlas meshes =
    meshes
        |> List.map (\layer -> ( layer.sortKey, layerEntity projection camera layer.parallax atlas layer.mesh ))


{-| One layer's static, GPU-ready geometry: its tiles batched into a
single mesh, plus the two per-layer values `entitiesWithZOrder` still
needs at draw time (`layerZOrder`'s sort key, the parallax uniform).
-}
type alias LayerMesh =
    { zOrder : Int
    , sortKey : Int
    , parallax : Vec2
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
                { zOrder = layer.zOrder
                , sortKey = layerZOrder layer.zOrder
                , parallax = layer.parallax
                , mesh = tilesMesh atlas sheet layer.name
                }
            )


{-| The layer meshes `scene` shows: every one but those a script has
hidden (`hiddenLayers`).
-}
shownLayerMeshes : Scene -> List LayerMesh -> List LayerMesh
shownLayerMeshes scene meshes =
    List.filter (\mesh -> not (Set.member mesh.zOrder scene.hiddenLayers)) meshes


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


{-| One vertex of a layer mesh: `position` is plain scene-space pixels (top-left origin,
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


{-| `projection` is a plain orthographic matrix mapping scene-space pixels
(post camera/parallax) to clip space -- see `Main.elm`'s own projection
builder for why `top`/`bottom` are swapped (flips Y so "down" stays
"down" instead of WebGL's own Y-up clip space). `cameraOffset`/
`parallax` together compute `-camera * layer.parallax`, per axis, in the
vertex shader. `atlas` is the loaded sprite-sheet texture every entity built
here samples from. No lighting: tile art is never lit, it's already
painted with the scene's light (`Engine.Lighting`).
-}
type alias Uniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : V2.Vec2
    , atlas : Texture
    }


vertexShader : Shader Vertex Uniforms { vUv : V2.Vec2 }
vertexShader =
    [glsl|

attribute vec2 position;
attribute vec2 uv;
uniform mat4 projection;
uniform vec2 cameraOffset;
uniform vec2 parallax;
varying vec2 vUv;

void main () {
    vec2 screenPosition = position - cameraOffset * parallax;
    gl_Position = projection * vec4(screenPosition, 0.0, 1.0);
    vUv = uv;
}

|]


{-| Plain textured-quad sampling, untinted. Standard alpha blending
(`layerEntity`'s `Blend.add` setting) makes a trimmed frame's transparent
padding actually transparent instead of opaque black/white.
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


{-| One layer's entity: its prebuilt mesh, drawn with the camera and the
layer's parallax as uniforms.
-}
layerEntity : Mat4 -> Vec2 -> Vec2 -> Texture -> Mesh Vertex -> Entity
layerEntity projection camera parallax atlas mesh =
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        vertexShader
        fragmentShader
        mesh
        { projection = projection
        , cameraOffset = toGL camera
        , parallax = toGL parallax
        , atlas = atlas
        }


{-| Builds both triangles of one frame's quad, in scene-space pixels, with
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

