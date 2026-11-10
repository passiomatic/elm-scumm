module Engine.Scene exposing
    ( DrawOrder
    , LayerEntry
    , LayerMesh
    , ObjectEntry
    , ObjectKind(..)
    , Saved
    , Scene
    , SceneId
    , addText
    , clearTexts
    , codec
    , enableLight
    , enableWalkbox
    , entitiesWithZOrder
    , find
    , firstId
    , idOf
    , inspect
    , isLayerShown
    , isVoid
    , layerArtOrder
    , layerBand
    , layerMeshes
    , layerParallax
    , layerWarning
    , make
    , objectLayerWarnings
    , parseScaling
    , rebuildWalkRegions
    , restore
    , runEnter
    , runExit
    , save
    , scaleAt
    , sceneThreadsOwner
    , setAmbientLight
    , setLayerVisible
    , setZakBehavior
    , shownLayerMeshes
    , void
    , walkboxWarning
    )

{-| A scene's _geometry_ — background, layers, scene bounds, walkboxes —
decoded from a `.wimpy`-derived JSON asset (see `design/Engine
Implementation.md`'s "Geometry vs. behavior" split, and `delores/Bank.json`
for a real, complete example ported from DeloresDev's own `Bank.wimpy`).
"Scene" rather than "Room": a more general term, not tied to
indoor/room-shaped spaces specifically.

Uses `miniBill/elm-codec` (`Codec.object`/`Codec.field`/`Codec.buildObject`),
matching this codebase's own established convention — see `Engine.SaveGame`
and `Rect.codec`/`AltMath.Vector2.Extra.codec` — rather than
introducing a second, parallel `Json.Decode`-based style.

The scene's `ambientLight` and `lights` keys are decoded into one
`lighting` field (`Engine.Lighting`, which documents what each light
field means). **Every key in the scene files is decoded**, including a
few nothing reads yet (objects' and animations'
`layer`, `ScalingTrigger`s), so Scene Studio can save a scene without
losing any of it. Encoding writes the keys in the files' own order, so an
unedited scene encodes back to the same bytes (with `JSON.stringify`'s
4-space indent).

**`objects[].animations` reuses `Engine.Animation.Animation`/`Engine.Animation.codec`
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
    decodes via the same `AltMath.Vector2.Extra.codec` `Engine.SaveGame`/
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
  - **Resolved:** `objects[].kind` is one explicit field (`"kind":
    "Prop"`), where `.wimpy` marks an object with a `prop`, `spot` or
    `trigger` key (see `ObjectKind`).

`layers[].zOrder` (renamed here from `zsort`, matching the JSON's own
field name) is the one place a JSON key and an Elm field name were still
deliberately kept in sync by renaming the _Elm_ side, not just decoding
under a different name — every other field above already had a matching
camelCase JSON key
to decode from directly.

**`objects[]` no longer merges with a `define_scene` table's own fields
here.** That design (`BoundObject`/`bind`) was replaced by
`Engine.Game.init`, which builds a real `Actor` per object
instead of a separate bridge type — `define_scene` then attaches each
`define_object` it holds to its object by id (`Scene.define`,
`Engine.Natives.Scene`).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Color exposing (Color)
import Color.Extra
import Dict exposing (Dict)
import Engine.Animation as Animation exposing (Animation)
import Engine.Callback as Callback
import Engine.Direction as Direction exposing (Direction)
import Engine.Helpers
import Engine.Lighting as Lighting exposing (Lighting)
import Engine.Pathfinding as Pathfinding
import Engine.Rect as Rect exposing (Rect)
import Engine.SceneText exposing (SceneText)
import Engine.Sprite as Sprite
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Walkbox exposing (Walkbox)
import Json.Decode as Decode
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
import Math.Vector2 as V2
import Set exposing (Set)
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Texture as Texture exposing (Texture)
import Zak exposing (Value(..), World)



-- IDS


{-| A scene's engine id: a number, allocated when the scenes load (from
`firstId`, in name order). Its own namespace, apart from
`Engine.Actor.ActorId`. The scene's name (`Scene.name`) is its asset key
and its global name in Zak.
-}
type alias SceneId =
    Int


{-| The loaded scenes are numbered from 1. 0 is `void`'s, the scene the
game is in before a script enters a real one.
-}
firstId : SceneId
firstId =
    1


{-| A scene table's engine id, stamped as `_id` by `define_scene`: the
same field as an actor's (`Engine.Actor.idOf`), in the scenes' own
namespace. `Nothing` if `value` isn't a table, or has no numeric `_id`.
-}
idOf : World game -> Value -> Maybe SceneId
idOf world value =
    case Zak.getField "_id" value world of
        Just (Number id) ->
            Just (round id)

        _ ->
            Nothing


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

    {- The enabled walkboxes' regions and visibility graphs
       (`Engine.Pathfinding.regions`), for every walk in this scene to
       reuse. Built when the scene loads, and again only when its disabled
       walkboxes change (`rebuildWalkRegions`).
    -}
    , walkRegions : List Pathfinding.Region
    , zakBehavior : Maybe Value

    {- Whether it's a close-up (`"closeUp": true` in its file, absent when
       false): a scene the player only looks at, which ESC leaves for the
       selected actor's own, as DeloresDev's rooms with `closeup = YES`.
    -}
    , isCloseUp : Bool

    {- The layers a script has hidden (`Scene.set_layer_visible`), by their
       number (`LayerEntry.zOrder`). Runtime state, not in the scene's
       file: every layer starts shown.
    -}
    , hiddenLayers : Set Int

    {- The walkboxes a script has disabled (`Scene.set_walkbox_enabled`),
       by name (`Walkbox.name`). Runtime state, not in the scene's file:
       every walkbox starts enabled.
    -}
    , disabledWalkboxes : Set String

    {- The texts drawn over it (`Scene.draw_text`), in the order they were
       drawn. Runtime state, not in the scene's file: leaving the scene
       clears them (`clearTexts`), and its `enter` draws them again.
    -}
    , texts : List SceneText
    }


{-| `background`/`name` are lists, not a single frame name, because a
background or layer can genuinely be _several_ frame names tiled
edge-to-edge into one wider image — confirmed against real data, not
speculative: in DeloresDev's `AStreet.wimpy`, `background` is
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
    { names : List String
    , parallax : Vec2
    , zOrder : Int
    }


{-| What one `objects[]` entry is, as `.wimpy` sorts objects: a `prop`,
`spot` or `trigger` key, or none of them (`Default`). TWP has the same
four (`ObjectType` in `engines/twp/object.h`).

  - `Default`: something the player can click (an `Engine.Actor` of the
    `Object` kind, `Engine.Actor.isClickable`).
  - `Prop`: art drawn in the scene, never clickable.
  - `Trigger`: an invisible zone, its hotspot, that scripts react to when
    the player walks in or out (an `Engine.Actor` of the `Trigger` kind,
    as DeloresDev's `_enterObject` arms only `OBJECT_TRIGGER` objects).
  - `Spot`: a place scripts send actors to, facing a given way.

Each object's actor keeps it as its kind (`Engine.Actor.Kind`). The fields
each kind has, across every Delores scene:

    Kind      hotspot  usePosition  useDirection  zOrder  animations
    Default      x          x            x           x       some
    Trigger      x          x            x           x        -
    Prop         -          -            -           x       most
    Spot         -          -            x           -        -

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
own `LayerEntry.zOrder`), each present only for the kinds that have them
(see `ObjectKind`).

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

    {- The layer the object is drawn on, by its `zOrder` (the sky's
       stars, the Vista's distant buildings): it scrolls with that layer
       and is drawn in its band (`DrawOrder`). None is the background, 0.
    -}
    , layer : Maybe Int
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
Zak table), the same two-step shape an actor's constructor and `Actor.setZakBehavior`
already follow: real behavior arrives later via `setZakBehavior` once a
`define_scene` table for this same scene has been run and matched by id
(`Scene.define`, `Engine.Natives.Scene`).
-}
codec : Codec Scene
codec =
    Codec.object
        (\ambient background name closeUp pixelScale sheet layers lights objects size ( scaling, scalingTriggers ) walkboxes ->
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
            , isCloseUp = Maybe.withDefault False closeUp
            , hiddenLayers = Set.empty
            , disabledWalkboxes = Set.empty
            , texts = []
            }
        )
        |> Codec.field "ambientLight" (.lighting >> .ambient) Color.Extra.codec
        |> Codec.field "background" .background (Codec.list Codec.string)
        |> Codec.field "name" .name Codec.string
        -- Optional: only a close-up has the key, so every other scene's
        -- file stays as it is.
        |> Codec.optionalField "closeUp"
            (\scene ->
                if scene.isCloseUp then
                    Just True

                else
                    Nothing
            )
            Codec.bool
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
        |> Codec.field "names" .names (Codec.list Codec.string)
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


{-| `Codec.optionalField` (confirmed against the installed `elm-codec`
source, not just assumed from its name) decodes a missing field to
`Nothing` and _fails_ if the field is present but malformed — unlike the
deprecated `Codec.maybeField`, which silently swallows a malformed value
into `Nothing` too. That's the right fit for `usePosition`/`hotspot`/
`useDirection`, which are genuinely absent (not `null`) for the kinds
that don't have them.

A lambda constructor instead of `ObjectEntry` directly, because
`Codec.optionalField`'s `Maybe (List Animation)` is unwrapped to
`animations`' always-a-list type (`Maybe.withDefault []`).

-}
objectEntryCodec : Codec ObjectEntry
objectEntryCodec =
    Codec.object
        (\layer name kind useDirection zOrder animations hotspot position usePosition ->
            ObjectEntry name kind position usePosition hotspot useDirection zOrder (Maybe.withDefault [] animations) layer
        )
        |> Codec.optionalField "layer" .layer Codec.int
        |> Codec.field "name" .name Codec.string
        |> Codec.field "kind" .kind objectKindCodec
        |> Codec.optionalField "useDirection" .useDirection Direction.codec
        |> Codec.optionalField "zOrder" .zOrder Codec.int
        |> Codec.optionalField "animations" (Engine.Helpers.nonEmpty .animations) (Codec.list Animation.codec)
        |> Codec.optionalField "hotspot" .hotspot Rect.codec
        |> Codec.field "position" .position Vector2.codec
        |> Codec.optionalField "usePosition" .usePosition Vector2.codec
        |> Codec.buildObject


{-| Each kind written as its constructor's name (`"Prop"`).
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
`new_game()`) or a save is loaded, so the scripts alone decide where the
game starts. TWP's null
`_room` before its first `enterRoom`.

It's empty: no layers, objects, walkboxes, lights or Zak table. So
drawing, clicking or ticking it does nothing, and leaving it runs no
`exit` (`runExit` finds no table). Its id, 0, is below `firstId`,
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


{-| What the debug inspector shows of the scene (`Engine.Ui.Inspector`):
a label and a value per row.
-}
inspect : Scene -> List ( String, String )
inspect scene =
    let
        count items =
            String.fromInt (List.length items)

        outOf off all label =
            if Set.isEmpty off then
                count all

            else
                count all ++ " (" ++ String.fromInt (Set.size off) ++ " " ++ label ++ ")"
    in
    [ ( "Name", scene.name )
    , ( "Id", String.fromInt scene.id )
    , ( "Size", String.fromInt (round scene.size.x) ++ "×" ++ String.fromInt (round scene.size.y) )
    , ( "Pixel scale", String.fromInt scene.pixelScale )
    , ( "Sheet", scene.sheet )
    , ( "Close-up"
      , if scene.isCloseUp then
            "yes"

        else
            "no"
      )
    , ( "Layers", outOf scene.hiddenLayers scene.layers "hidden" )
    , ( "Walkboxes", outOf scene.disabledWalkboxes scene.walkboxes "off" )
    , ( "Lights", count scene.lighting.lights )
    , ( "Ambient light", Color.Extra.toString scene.lighting.ambient )
    ]


{-| A default, empty `Scene` -- real per-instance geometry (`layers`/
`objects`/`size`/`scaling`/etc.) normally comes from decoding a real JSON
asset (`codec`); this is what tests reach for instead. `zakBehavior`
stays `Nothing` until `setZakBehavior` (`Scene.define`, matching a
`define_scene` table by id) sets it -- the decoder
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
    , isCloseUp = False
    , hiddenLayers = Set.empty
    , disabledWalkboxes = Set.empty
    , texts = []
    }


{-| `make`'s placeholder height, in scene pixels.
-}
defaultHeight : Float
defaultHeight =
    192


{-| Attaches the Zak table `define_scene` returned for this scene, the same
role `Actor.setZakBehavior` plays for actors -- `runEnter` and `runExit`
call its `"enter"` and `"exit"`.
-}
setZakBehavior : Value -> Scene -> Scene
setZakBehavior value scene =
    { scene | zakBehavior = Just value }


{-| A scene owns its `enter` and what that starts (Dave's cooking, the
Alleyway neon), and the trigger callbacks run while it's current. Leaving
the scene stops them (`Scene.enter_from`, `Scene.runExit`).
-}
sceneThreadsOwner : SceneId -> Zak.ThreadOwner
sceneThreadsOwner id =
    "scene:" ++ String.fromInt id


{-| Enters this scene, as TWP's `enterRoom` (`engines/twp/twp.cpp:1651-1665`):
runs the scene's own `enter(self, from_door)`, if it has one, then tells the
game, with `Game.on_entered_scene(self)` if the game set one (TWP's
`enteredRoom`). In Delores it starts the scene's music and
ambience. `from_door` is always `nil` for now.

Both run as threads the scene owns (`sceneThreadsOwner`), so they
can wait, and what they start (Dave's cooking, the Alleyway neon) is the
scene's and stops when the scene is left. A scene with no Zak table
changes nothing.

What it queues stays queued, in order with the caller's own effects:
`Scene.enter_from` calls this from inside a script. An error is logged,
and the world is left as that step found it.

-}
runEnter : Scene -> World game -> World game
runEnter scene world =
    case scene.zakBehavior of
        Just selfValue ->
            world
                |> Callback.run (sceneThreadsOwner scene.id) (Callback.Hook selfValue "enter") [ selfValue, Nil ]
                |> Callback.run (sceneThreadsOwner scene.id) (Callback.Game "on_entered_scene") [ selfValue ]

        Nothing ->
            world


{-| Leaves this scene, as TWP's `enterRoom` leaves the old one
(`engines/twp/twp.cpp:1699-1723`): runs the scene's own `exit(self)`, if
it has one, then tells the game, with `Game.on_exited_scene(self)` if
the game set one (TWP's `exitedRoom`), then stops every thread the
scene owns -- those the two started too.

Both run as the scene's threads, so they end at their first wait: the
scene they belong to is going away. Silently, though, where a wait in a
plain call is an error: an open issue (`design/Unimplemented.md`, "An
`exit` that waits ends silently").

What it queues stays queued, as for `runEnter`. An error is logged, and
the scene's threads stop all the same.

-}
runExit : Scene -> World game -> World game
runExit scene world =
    case scene.zakBehavior of
        Just selfValue ->
            world
                |> Callback.run (sceneThreadsOwner scene.id) (Callback.Hook selfValue "exit") [ selfValue ]
                |> Callback.run (sceneThreadsOwner scene.id) (Callback.Game "on_exited_scene") [ selfValue ]
                |> Zak.stopThreads (sceneThreadsOwner scene.id)

        Nothing ->
            Zak.stopThreads (sceneThreadsOwner scene.id) world


find : SceneId -> Zipper Scene -> Maybe (Zipper Scene)
find id scenes =
    Zipper.findFirst (\scene -> scene.id == id) scenes



-- WHAT SCRIPTS CHANGE


{-| The scene `id`'s ambient light becomes `color`, until a script changes
it again (`Scene.set_ambient_light`). It isn't reset when the scene is
entered again, as in TWP, whose rooms keep what `setAmbientLight` set; the
scene's file only gives its first value. Saves keep it (`Engine.SaveGame`).
-}
setAmbientLight : SceneId -> Color -> Zipper Scene -> Zipper Scene
setAmbientLight id color =
    updateLighting id (\lighting -> { lighting | ambient = color })


{-| The scene `id`'s light `lightId` turns on or off
(`Scene.enable_light`, `Lighting.enableLight`), until a script switches it
again. Like the ambient, it isn't reset when the scene is entered again,
and saves keep it.
-}
enableLight : SceneId -> Int -> Bool -> Zipper Scene -> Zipper Scene
enableLight id lightId on =
    updateLighting id (Lighting.enableLight lightId on)


updateLighting : SceneId -> (Lighting -> Lighting) -> Zipper Scene -> Zipper Scene
updateLighting id update =
    updateScene id (\scene -> { scene | lighting = update scene.lighting })


{-| The scene `id`'s layer `layer` shows or hides (`Scene.set_layer_visible`)
until a script switches it again. Like the lights, it isn't reset when the
scene is entered again, and saves keep it.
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


{-| The scene `id`'s walkbox `name` is enabled or disabled
(`Scene.set_walkbox_enabled`) until a script switches it again, and its
walk regions are rebuilt from the enabled walkboxes, as TWP rebuilds its
merged walkbox polygon. Walks already under way keep their path, as in
TWP. Like the layers, it isn't reset when the scene is entered again;
saves keep it (`Engine.SaveGame`).
-}
enableWalkbox : SceneId -> String -> Bool -> Zipper Scene -> Zipper Scene
enableWalkbox id name enabled =
    updateScene id
        (\scene ->
            rebuildWalkRegions
                (if enabled then
                    Set.remove name scene.disabledWalkboxes

                 else
                    Set.insert name scene.disabledWalkboxes
                )
                scene
        )


{-| `scene`'s walk regions rebuilt from its walkboxes but the `disabled`
ones, which become its disabled walkboxes: a new visibility graph for
each region (`Engine.Pathfinding.regions`), not cheap. Disabling what's
already disabled rebuilds nothing, so an `enter` that disables the same
walkboxes on every visit costs nothing.
-}
rebuildWalkRegions : Set String -> Scene -> Scene
rebuildWalkRegions disabled scene =
    if disabled == scene.disabledWalkboxes then
        scene

    else
        { scene
            | disabledWalkboxes = disabled
            , walkRegions = Pathfinding.regions (Engine.Walkbox.enabled disabled scene.walkboxes)
        }


{-| A warning for a walkbox name `scene` has none called: most walkboxes
have no name, and only the named ones can be disabled. `Nothing` when it has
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


{-| The scene `id` draws `text` over itself, on top of the texts it
already has (`Scene.draw_text`).
-}
addText : SceneId -> SceneText -> Zipper Scene -> Zipper Scene
addText id text =
    updateScene id (\scene -> { scene | texts = scene.texts ++ [ text ] })


{-| The scene `id` drops its texts, as it's left.
-}
clearTexts : SceneId -> Zipper Scene -> Zipper Scene
clearTexts id =
    updateScene id (\scene -> { scene | texts = [] })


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


{-| Where everything is drawn: a pair sorted ascending, back to front --
WebGL has no `z-index` of its own, so this key stands in for one.

  - First the band of the layer it's on (`layerBand`).
  - Then its place within the band: the layer's own art first
    (`layerArtOrder`), then the actors and objects on it, by their own
    `zOrder` (`Engine.Actor.objectZOrder`, `Engine.Actor.actorZOrder`).

That's TWP's scene graph: each layer is a node that draws its tiles,
then its children, the objects on it, sorted by their own zsort
(`ParallaxNode::drawCore`, `Node::onDrawChildren`).

-}
type alias DrawOrder =
    ( Int, Int )


{-| A layer's band in the draw order (`DrawOrder`), from its `zOrder`
(DeloresDev's `zsort`): the higher the `zOrder`, the further back. The
sky (2) is behind the hills (1), behind the background (0), behind the
foregrounds (-1, -2), so the band is just `-zOrder`.
-}
layerBand : Int -> Int
layerBand zOrder =
    -zOrder


{-| A layer's own art, drawn first in its band, before every actor or
object on it.
-}
layerArtOrder : Int
layerArtOrder =
    -1000000


{-| How fast the layer `zOrder` scrolls with the camera, per axis: the
background (0) and a layer the scene doesn't have move with it, at 1.
-}
layerParallax : Int -> Scene -> Vec2
layerParallax zOrder scene =
    allSceneLayers scene
        |> List.filter (\layer -> layer.zOrder == zOrder)
        |> List.head
        |> Maybe.map .parallax
        |> Maybe.withDefault (Vector2.vec2 1 1)


{-| Whether the layer `zOrder` is shown: not hidden by `Scene.hide_layer`
(`setLayerVisible`). The objects on a hidden layer are hidden with it, as
hiding a TWP layer node hides its children.
-}
isLayerShown : Int -> Scene -> Bool
isLayerShown zOrder scene =
    not (Set.member zOrder scene.hiddenLayers)


{-| A warning for each of `scene`'s objects that names a layer the scene
doesn't have (`ObjectEntry.layer`): it's drawn on the background instead
(`layerParallax`).
-}
objectLayerWarnings : Scene -> List String
objectLayerWarnings scene =
    scene.objects
        |> List.filterMap
            (\entry ->
                entry.layer
                    |> Maybe.andThen (\layer -> layerWarning layer scene)
                    |> Maybe.map (\warning -> entry.name ++ ": " ++ warning)
            )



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
draw order (`DrawOrder`: its band, art first), **unsorted**.

**No longer renders `scene.objects` at all** -- that used to be this
function's other half (`objectEntity`/`renderableFrame`, both deleted),
a static, first-frame-only render taken straight off `ObjectEntry.
animations`, entirely disconnected from Zak. Every scene object is
already promoted into a real `Actor` (`Engine.Game.init`), so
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
`layerBand` maps those to -2/-1/0 respectively, so `sky` (furthest
back) must draw _first_ and `background` _last_ -- the reverse of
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
entitiesWithZOrder : Mat4 -> Vec2 -> Texture -> List LayerMesh -> List ( DrawOrder, Entity )
entitiesWithZOrder projection camera atlas meshes =
    meshes
        |> List.map (\layer -> ( ( layerBand layer.zOrder, layerArtOrder ), layerEntity projection camera layer.parallax atlas layer.mesh ))


{-| One layer's static, GPU-ready geometry: its tiles batched into a
single mesh, plus the two per-layer values `entitiesWithZOrder` still
needs at draw time (its `zOrder`, for the draw order, and the parallax
uniform).
-}
type alias LayerMesh =
    { zOrder : Int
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
                , parallax = layer.parallax
                , mesh = tilesMesh atlas sheet layer.names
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
X right, Y down), _before_ camera/parallax is applied -- that happens in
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
(`layerEntity`'s `Sprite.alphaBlend` setting) makes a trimmed frame's transparent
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
        [ Sprite.alphaBlend ]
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
`origin` is the quad's own top-left corner _before_ the frame's own
`offset` (its trim position within its `sourceSize` canvas) -- its
caller (`Engine.Scene.tilesMesh`) passes a tile's running X position; a
frame is drawn at `offset` inside whatever local origin was passed.

UV math: an atlas pixel `(px, py)` (top-left origin, Y-down, exactly
what `frame.x`/`.y` already are) becomes `(px / atlasWidth, 1 - py /
atlasHeight)` -- the `1 -` is not a bug, it's `Engine.Assets.fetchTexture`'s
own `flipY = True` talking: the loaded texture's row 0 (`v = 0`) is the
_bottom_ of the original image, so a pixel measured from the _top_ needs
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



-- SAVES


{-| What a save keeps of a scene (`Engine.SaveGame`): the fields scripts
change, laid over the booted scene by `restore`. Its layers hidden, by
`zOrder`; its walkboxes turned off, by name; its ambient color; and its
lights, by id, on or off.
-}
type alias Saved =
    { hiddenLayers : Set Int
    , disabledWalkboxes : Set String
    , ambient : Color
    , lights : Dict Int Bool
    }


{-| What a save keeps of `scene` (`Saved`).
-}
save : Scene -> Saved
save scene =
    { hiddenLayers = scene.hiddenLayers
    , disabledWalkboxes = scene.disabledWalkboxes
    , ambient = scene.lighting.ambient
    , lights = Dict.fromList (List.map (\light -> ( light.id, light.on )) scene.lighting.lights)
    }


{-| Lays `saved` over `scene`, as the boot made it, and gives back a
warning for each layer, walkbox or light the scene no longer has, which
is skipped.
-}
restore : Saved -> Scene -> ( Scene, List String )
restore saved scene =
    let
        ( layers, layerWarnings ) =
            keepKnown (\layer -> layerWarning layer scene) (Set.toList saved.hiddenLayers)

        ( walkboxes, walkboxWarnings ) =
            keepKnown (\name -> walkboxWarning name scene) (Set.toList saved.disabledWalkboxes)

        lightIds =
            Set.fromList (List.map .id scene.lighting.lights)

        ( lights, lightWarnings ) =
            keepKnown
                (\( id, _ ) ->
                    if Set.member id lightIds then
                        Nothing

                    else
                        Just (scene.name ++ " has no light " ++ String.fromInt id)
                )
                (Dict.toList saved.lights)

        lighting =
            List.foldl (\( id, on ) -> Lighting.enableLight id on) scene.lighting lights
    in
    ( { scene
        | hiddenLayers = Set.fromList layers
        , lighting = { lighting | ambient = saved.ambient }
      }
        |> rebuildWalkRegions (Set.fromList walkboxes)
    , layerWarnings ++ walkboxWarnings ++ lightWarnings
    )


{-| The items `warning` has nothing to say about, and its warnings for the
others.
-}
keepKnown : (a -> Maybe String) -> List a -> ( List a, List String )
keepKnown warning items =
    List.foldr
        (\item ( kept, warnings ) ->
            case warning item of
                Just message ->
                    ( kept, message :: warnings )

                Nothing ->
                    ( item :: kept, warnings )
        )
        ( [], [] )
        items
