module Engine.Actor exposing
    ( CostumeAssets
    , absAnchor
    , absHotspot
    , absUsePosition
    , actorZOrder
    , animationName
    , blinkDurationMs
    , blinkLayerName
    , blinkPeriodMs
    , bodyLayerName
    , callGlobal
    , costumeName
    , defaultAnimationFps
    , findAt
    , flatAnimationFrame
    , get
    , getSafe
    , getTalking
    , getWalking
    , headLayerName
    , isBlinking
    , isCloseTo
    , isTalking
    , isWalking
    , defaultVerb
    , make
    , natives
    , objectActor
    , objectActors
    , objectZOrder
    , placeIntoRoom
    , poseSuffix
    , refreshLiveState
    , removeFromRoom
    , renderBalloon
    , resolveAnimationName
    , stampCurrentScene
    , setBalloon
    , setDirection
    , setHotspot
    , setInteractive
    , setAnchor
    , setLayerVisible
    , setIgnoresWalkboxes
    , setName
    , setCostume
    , setPlayingAnimation
    , setPosition
    , setRoom
    , setUseDirection
    , setUsePosition
    , setZOrder
    , setZakBehavior
    , silence
    , spriteRects
    , stopWalking
    , toEntity
    , update
    , visibleLayers
    , walkTo
    )

{-| Actor type helpers, plus the Zak `Actor.*` native functions -- one
module, not two. Used to be split across a top-level `src/Actor.elm`
(everything below down to `-- ZAK NATIVES`) and this file under
`src/Engine/` (originally *only* the natives) -- two modules sharing the
same base name (`Actor` vs `Engine.Actor`) for no real reason beyond
where each happened to be created, which was its own source of
confusion. Unified here, keeping this file's own name/location, since
that's the one the rest of `Engine.*` (`Engine.Scene`, `Engine.Animation`,
`Engine.Load`, ...) already follows.

Still two clearly separate *sections* internally, not blended together:
the actor-record helpers below have nothing to do with the Zak native
functions further down beyond both concerning "actors" -- see the
`-- ZAK NATIVES` section's own doc for why *that* split (from
`Engine.Natives`) is real, load-bearing design, unlike the split this
module's own history was.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Motor(..), SceneId, VerbId, WorldChange(..))
import Engine.Animation exposing (Animation, Layer)
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Load as Load
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (ObjectEntry, Scene)
import Engine.Walkbox as Walkbox exposing (Walkbox)
import Engine.Shaders as Shaders
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Geometry as Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector3 exposing (Vec3)
import Math.Vector4 as V4 exposing (Vec4)
import Set exposing (Set)
import Time exposing (Posix)
import Verb
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture exposing (Texture)
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


setName : String -> Actor -> Actor
setName value actor =
    { actor | name = value }


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    { actor | position = position }


setUsePosition : Vec2 -> Actor -> Actor
setUsePosition value actor =
    { actor | usePosition = value }


setUseDirection : Direction -> Actor -> Actor
setUseDirection value actor =
    { actor | useDirection = value }


setAnchor : Vec2 -> Actor -> Actor
setAnchor anchor actor =
    { actor | anchor = anchor }


setDirection : Direction -> Actor -> Actor
setDirection direction actor =
    { actor | direction = direction }


setHotspot : Rect -> Actor -> Actor
setHotspot rect actor =
    { actor | hotspot = rect }


{-| Backs `Actor.hide_layer`/`Actor.show_layer` -- `visible = False` hides
`layer` (adds it to `hiddenLayers`), `visible = True` shows it (removes
it). The one real primitive both natives share (`Engine.Actor.natives`'
own doc), matching real DeloresDev evidence that `actorHideLayer`/
`actorShowLayer(actor,layer[,state=true])` are the same underlying
operation under two names.
-}
setLayerVisible : String -> Bool -> Actor -> Actor
setLayerVisible layer visible actor =
    if visible then
        { actor | hiddenLayers = Set.remove layer actor.hiddenLayers }

    else
        { actor | hiddenLayers = Set.insert layer actor.hiddenLayers }


setIgnoresWalkboxes : Bool -> Actor -> Actor
setIgnoresWalkboxes ignoresWalkboxes actor =
    { actor | ignoresWalkboxes = ignoresWalkboxes }


setRoom : SceneId -> Actor -> Actor
setRoom roomId actor =
    { actor | roomId = Just roomId }


setInteractive : Bool -> Actor -> Actor
setInteractive value actor =
    { actor | interactive = value }


{-| Attaches the Zak table `define_actor` returned for this actor —
`runScript` reads verb fields off it directly (the `VerbId` string *is*
the field name) before ever falling back to `elmDispatch`'s generic
replies. `Nothing` (every actor's default, see `make`/`fromDef`) means "no
Zak behavior at all, use the generic replies" — there is no third state.
-}
setZakBehavior : Value -> Actor -> Actor
setZakBehavior value actor =
    { actor | zakBehavior = Just value }


{-| Starts (or replaces) a `play_animation` override (`loop` chosen by its
own third argument) -- `startTime` is stamped from the current frame's
own clock by the caller
(`Main.elm`'s `applyChangesHelp`, the only real call site), so
`layerFrame`'s own elapsed-time-since-start math lines up with when this
specific playback actually began, not some arbitrary point in an eternal
wall-clock cycle the way idle/walk animations use.
-}
setPlayingAnimation : String -> Bool -> Posix -> Actor -> Actor
setPlayingAnimation name loop startTime actor =
    { actor | playingAnimation = Just { name = name, loop = loop, startTime = startTime } }


textSpeed =
    0.075


setBalloon : String -> Actor -> Actor
setBalloon text actor =
    let
        timeout =
            max 0.7 (toFloat (String.length text) * textSpeed)

        data =
            { text = text
            , timeout = timeout
            }
    in
    replaceMotor (Talking data) actor


{-| Removes any currently active `Talking` motor, leaving other motors (e.g.
`Walking`) untouched. Used by `SilenceAllActors` to hush every actor at once
without reaching past this module's own API.
-}
silence : Actor -> Actor
silence actor =
    { actor
        | motors =
            List.filter
                (\motor ->
                    case motor of
                        Talking _ ->
                            False

                        _ ->
                            True
                )
                actor.motors
    }


{-| Removes any currently active `Walking` motor, leaving other motors (e.g.
`Talking`) untouched -- the exact mirror of `silence`, against `Walking`
instead. Backs `Actor.stop_walking(actor)`.
-}
stopWalking : Actor -> Actor
stopWalking actor =
    { actor
        | motors =
            List.filter
                (\motor ->
                    case motor of
                        Walking _ ->
                            False

                        _ ->
                            True
                )
                actor.motors
    }


removeFromRoom actor =
    { actor | roomId = Nothing }


{-| `sourceSize` is the actor's own rendered costume size (pixels), used to
resolve `actor.anchor`'s normalized ratio -- see `anchorOffset`'s own doc.
`vec2 0 0` for an actor with no costume, a no-op (matches this function's
own pre-anchor behavior).
-}
placeIntoRoom : Vec2 -> Vec2 -> Direction -> SceneId -> Actor -> Actor
placeIntoRoom sourceSize position direction roomId actor =
    { actor
        | roomId = Just roomId
        , direction = direction
    }
        |> setPosition (Vector2.sub position (anchorOffset sourceSize actor))


{-| One real `Actor` per `scene.objects[]` entry, keyed by id -- closes
the gap where Diner's 49 scene objects (hot dogs, cash register, doors,
walk-to spots, ...) were rendered by `Engine.Scene`'s own WebGL pipeline
but didn't exist as `Actor`s at all: not clickable (`findAt` only ever
sees `model.actors`), not walkable-to, not Zak-scriptable. Once these are
merged into `model.actors` *before* `Engine.Boot.attachBehaviors` runs,
that already-generic by-id attachment picks up a matching
`define_actor("hotDog1", {...})` automatically -- no changes needed
there. Replaces the old, never-wired-in `Engine.Scene.BoundObject`/`bind`
design with a real `Actor` directly, rather than a separate bridge type.
-}
objectActors : SceneId -> Scene -> Dict ActorId Actor
objectActors roomId scene =
    scene.objects
        |> List.map (objectActor roomId)
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList


{-| A scene object's own draw-order key -- moved here from `Engine.Scene`
(only ever consumed here and in `Main.elm`, never internally by that
module -- unlike its own `layerZOrder`, which `entitiesWithZOrder` still
needs). Objects negate their own `zOrder` (lower `zOrder` = closer to
camera, same direction as `Engine.Scene.layerZOrder`), offset by a
constant (`1000 - zOrder`) safely above every real object's own `zOrder`
and safely below the foreground layers' huge offset -- see
`Tools/SceneStudio.elm`'s own `objectZIndexFor` doc for the live evidence
(`Diner`'s `hotDog*`/`kitchen` pair) this scheme is checked against.
Applied once, at promotion time, by `objectActor` below (onto its own
`Actor.zOrder`) -- not read per-render-call the way it used to be in
`Engine.Scene`, now that object rendering goes through `toEntity`
alongside every other actor (see `Engine.Scene.entitiesWithZOrder`'s own
doc).
-}
objectZOrder : Int -> Int
objectZOrder zOrder =
    1000 - zOrder


{-| A costumed actor's own dynamic draw-order key -- the real engine's
own actor default, confirmed against `engines/twp` (the real TWP/Delores
source): no separate actor-vs-object z-order scheme exists there at all,
one shared field (`Node::setZSort`, `scenegraph.h:97-98`), static objects
authored from room JSON, actors defaulting to *"a sort order of their Y
position"* (`objectSort`'s own doc comment, `objlib.cpp:810-823`).

Reuses `objectZOrder`'s own formula/offset unchanged, rather than
inventing a second one -- an actor's Y is turned into a "virtual"
authored `zOrder` by inverting it against the room's own height (bigger
`y` = closer to the camera = smaller virtual `zOrder` = bigger key =
drawn later/in front, the same direction `engines/twp`'s own convention
implies), then run through the exact same function real objects already
use. Two boundary properties fall out for free, for any room: an actor
at the very back (`y = 0`) keys under every object whose own authored
`zOrder` is less than that room's height (real data never approaches
this -- `Diner`'s own real range is `44-168`, well under its `180`
height); an actor at the very front (`y = roomHeight`) keys at `1000`,
at or above every real (positive-`zOrder`) object, with no such bound.
Verified against `Game/Diner.json`'s own real numbers (`roomHeight =
180`): `kitchen`'s `zOrder = 74` (key `926`) -- an actor at `y = 104`
(Dave's own authored spot) keys `924`, under it (occluded, correct
against the real game's own reference rendering); an actor at `y = 150`
keys `970`, over it (drawn in front, correct).

Called once per frame per costumed actor, not cached -- see `Main.elm`'s
`playingUpdate`, `AnimationFrame` branch, the same place `actor.position`
itself already gets recomputed every frame. `y` is expected to already
be anchor-resolved (`absAnchor`'s "feet" point, not the raw sprite-center
`actor.position`) -- the same Y source `Engine.Scene.scaleAt`'s own
room-driven scale curve already uses, for the same reason (a real,
non-trivial difference for the default bottom-center anchor).
-}
actorZOrder : Float -> Float -> Int
actorZOrder roomHeight y =
    objectZOrder (round (roomHeight - y))


{-| **No longer visually inert** -- this actor's own costume resolution
(`Actor.costumeName`) still resolves `Nothing` (an object-actor has no
`default_costume` field), but `Main.elm`'s own costume-resolution step
falls back to this object's `ObjectEntry.animations` (its own room's
already-loaded sheet/texture) once `costumeName` comes up empty, so it
renders through the exact same `Actor.toEntity` every costumed actor
does -- see `design/Engine Implementation.md`'s "Costume" section.
`anchor`/`direction`/`motors` are still left at `make`'s own defaults --
confirmed dead reads for any actor whose resolved costume has no
`layers` (every object-sourced one): a `vec2 0 0` `sourceSize` makes
`anchor` a no-op regardless (see `anchorOffset`'s own doc), and there's
no rig-layer walk/direction pose to select for a flat animation either.

Fields that matter to the *logic* layer are mapped: `position`, `hotspot`
(from `object.hotspot`, `Geometry.rectZero` when absent), `interactive`
(from `object.kind` -- see below), `usePosition`/`useDirection` (from
`object.usePosition`/`.useDirection`, for `runScript`'s own
walk-up-to-use approach), and `zOrder` (from `object.zOrder`, scaled
through `objectZOrder` -- the one field that *is* now about
rendering, needed since `Actor.toEntity` has no `ObjectEntry` of its own
to read a zOrder off).

`interactive = (object.kind == Scene.Default)`, not `object.hotspot /=
Nothing` -- the two agree for `Prop`/`Spot` (neither ever carries a
`hotspot` at all, per `ObjectKind`'s own field table) but *not* for
`Trigger`: it does carry a `hotspot`, yet per `ObjectKind`'s own doc
(grounded in `Overview.md`/`engines/twp`) that's "invisible zone objects
used for camera/logic triggers," not a player-clickable verb hotspot --
hotspot-presence alone would have wrongly made a `Trigger` object
interactive the first time one gets ported (no `Diner.json` object is
`Trigger` today, so this was latent, not yet observed live). `Default`
is the only kind `Overview.md` itself calls "fully interactive (verbs,
animations)," so this is the one place `objectActor` does branch on
`object.kind` on purpose, unlike `Engine.Scene`'s own rendering logic,
which never reads `kind` at all.

**No Y-flip happens here anymore.** `object.position`/`.hotspot`/
`.usePosition` used to be authored "floor-up" (height above the floor,
not plain top-down room-space Y the way `Actor.position` is everywhere
else) -- `objectActor` used to flip all three itself, at construction
(`Scene.objectPositionY` for `position`, `toAdditiveHotspot`/
`toAdditiveOffset` for the other two, converting `hotspot`/`usePosition`
into the plain top-down-additive offsets `absHotspot`/`absUsePosition`
expect). `scripts/convert_wimpy.py` now bakes all three flips in once, at
conversion time, the same way it already does for `walkboxes[].polygon`
-- so `object.position`/`.hotspot`/`.usePosition` are already exactly
the values this function needs, no `roomHeight` parameter required
anymore (see this feature's own plan doc, "Normalize Y-coordinates at
the source for every remaining game entity", and `Tools/SceneStudio.elm`'s
own matching update).
-}
objectActor : SceneId -> ObjectEntry -> Actor
objectActor roomId object =
    make object.name object.name
        |> setPosition object.position
        |> setRoom roomId
        |> setInteractive (object.kind == Scene.Default)
        |> setHotspot (Maybe.withDefault Geometry.rectZero object.hotspot)
        |> setUsePosition (Maybe.withDefault Vector2.zero object.usePosition)
        |> setUseDirection (Maybe.withDefault Right object.useDirection)
        |> setZOrder (Maybe.withDefault (objectZOrder 0) (Maybe.map objectZOrder object.zOrder))


absHotspot : Actor -> Rect
absHotspot actor =
    let
        rect =
            actor.hotspot
    in
    { rect | x = actor.position.x + rect.x, y = actor.position.y + rect.y }


{-| `actor.anchor` is a normalized 0..1 ratio, not a pixel offset -- see
`Engine.Actor`'s own field doc. Resolved against `sourceSize` (the
costume's own pixel dimensions, uniform across every frame of a given
costume -- confirmed against real `SpriteSheets/Delores.json`), *not*
against `sourceSize / 2`: `spriteEntity` already centers a rendered frame
on `actor.position`, so the offset from that center to the ratio point is
`sourceSize * (anchor - 0.5)` -- e.g. the default `(0.5, 1.0)` (bottom
-center/"feet") works out to `(0, +sourceSize.y / 2)`, half the sprite's
height *below* `position` in this engine's Y-down room space. `vec2 0 0`
for `sourceSize` (no costume) always resolves to `(0,0)` regardless of
`anchor`, matching this function's pre-anchor no-op behavior exactly.
-}
anchorOffset : Vec2 -> Actor -> Vec2
anchorOffset sourceSize actor =
    vec2 (sourceSize.x * (actor.anchor.x - 0.5)) (sourceSize.y * (actor.anchor.y - 0.5))


{-| Where `actor.anchor` currently sits in room space -- see
`anchorOffset`'s own doc for what `sourceSize` needs to be and why.
-}
absAnchor : Vec2 -> Actor -> Vec2
absAnchor sourceSize actor =
    Vector2.add actor.position (anchorOffset sourceSize actor)


absUsePosition : Actor -> Vec2
absUsePosition actor =
    let
        p =
            actor.usePosition
    in
    vec2 (actor.position.x + p.x) (actor.position.y + p.y)


make : ActorId -> String -> Actor
make id name =
    { id = id
    , name = name
    , position = Vector2.zero
    , anchor = vec2 0.5 1.0
    , direction = Right
    , hotspot = Geometry.rectZero
    , usePosition = Vector2.zero
    , useDirection = Right
    , interactive = True
    , roomId = Nothing
    , motors = []
    , zakBehavior = Nothing
    , playingAnimation = Nothing
    , currentCostume = Nothing
    , costumeSize = Nothing
    , zOrder = objectZOrder 0
    , hiddenLayers = Set.empty
    , ignoresWalkboxes = False
    }



-- SCRIPT


{-| Calls a bare top-level Zak global function by name (not a field on any
particular table) -- the one bridge everything about click → walk → react
now rides on, since that whole orchestration moved into `Game/
SystemHelpers.zak` (`_on_object_clicked`/`_on_actor_arrived`, called from
`Main.elm`'s `MouseClicked`/arrival-detection sites, replacing the old
Elm-side `runScript`/`resolvePendingVerb`/`dispatchVerb`/`zakDispatch`/
`elmDispatch` machinery this module used to own directly).

Refreshes every actor's own live-state snapshot first (`refreshLiveState`/
`stampCurrentScene`, exactly what the old `dispatchVerb` already did
before any Zak call) -- see `stampActor`'s own doc for why its `_position`
stamp isn't just a plain `actor.position`. The one moment a Zak function
might read live actor/room state a `NativeFunction` otherwise has no
access to at all.
Looks `name` up in `state.heap` at `state.globalFrameId` -- the frame
ordinary top-level `let`s land in (`Zak.Interpreter.importSource`'s own
doc), *not* frame `0` (`bindReservedGlobal`'s own target, reserved for
things a `NativeZakExpr` getter needs to see) -- so this only ever
resolves a real imported/defined global, matching exactly what
`_on_object_clicked`/`_on_actor_arrived` are. A missing name (e.g.
`Game/SystemHelpers.zak` not wired into `Boot.zak`'s own imports)
surfaces as an ordinary `ScriptError` `WorldChange`, the same
loud-not-silent precedent every other boot/import gap in this project
already follows, rather than a crash.
-}
callGlobal : String -> List Value -> { a | actors : Dict ActorId Actor, zakState : State, rooms : Zipper Scene } -> ( List WorldChange, State )
callGlobal name args model =
    let
        freshState =
            refreshLiveState model.actors model.zakState
                |> stampCurrentScene (Zipper.current model.rooms)
    in
    case Dict.get freshState.globalFrameId freshState.heap |> Maybe.andThen (Dict.get name) of
        Just fnValue ->
            callVerb freshState fnValue args

        Nothing ->
            ( [ ScriptError ("Undefined Zak global: " ++ name) ], freshState )


{-| Stamps a live snapshot of every actor's own position/room/motor/
direction state directly onto its `zakBehavior` table -- the "query
gap" fix: a `NativeFunction` only ever receives `Zak.Runtime.State`
(deliberately game-agnostic) and `args`, never this live `Dict ActorId
Actor`, so this is the one moment that live data can reach a table a
script can later just read with plain dot-access (`Actor.walking?`/
`Actor.talking?`/`Actor.position`/`Actor.facing`/`Actor.in_room?`,
`natives` below -- all pure Zak source once these fields exist, no new
native code needed for them at all).

Reserved, underscore-prefixed field names (`_position`/`_room`/
`_walking?`/`_talking?`/`_direction`/`_use_position`/`_use_direction`/
`_interactive?`), matching this module's own established "semi-private"
convention (`_id`, `Engine.Natives`'s `_create_actor`) -- an actor with
no `zakBehavior` at all has no table to stamp, skipped.

`_position`/`_use_position` are real `{x=,y=}` `VTable`s, not a pair of
separate scalar fields -- a coordinate is never meaningfully partial, so
storage matches that directly (`buildPointTable`, below) rather than
reconstructing a table at every read site the way `Actor.position`'s own
getter used to. `_position` is `absAnchor (actor's own costumeSize, or a
`vec2 0 0` no-op if it has none) actor` -- **not** `actor.position`
directly -- confirmed live this session that the difference matters for
real: `Game/SystemHelpers.zak`'s own `_on_actor_arrived` compares an
arriving actor's `_position` against a target's `use_position`
(`target._position + target._use_position`) against a `MIN_USE_DIST` of
`5` -- if `_position` were the actor's raw `position` (the sprite's
*center*, per `Actor.toEntity`'s own rendering convention), that
comparison is off by roughly half the actor's own costume height,
always -- tens of pixels against a `5`px threshold, so every
`verb_use`-style proximity check on a real, feet-based `usePosition`
(any real door, any future "walk up to" target) would always fail.
`actor.costumeSize` (`Engine.elm`'s own doc) is refreshed once per frame
by `Main.elm`'s `playingUpdate`, not recomputed here, since `absAnchor`
needs the actor's own costume pixel size and this module has no asset
lookup of its own. Safe and correct for an object-actor too, not just a
costumed one: `costumeSize` is `Nothing` for anything with no costume
(every promoted object), unwrapped to `vec2 0 0` here, making `absAnchor`
a no-op there, so `_position` still matches a door's own exact authored
position exactly as before -- this only changes anything for a
*costumed* actor. `_use_position`/`_use_direction` are the same
treatment for `usePosition`/`useDirection` -- an object's own "stand
here, facing this way, to use me" point, real `objectUsePos`/
`objectUseDir`'s equivalent, needed so `_on_actor_arrived` (`Game/
SystemHelpers.zak`) can read a *target's* use point, not just an actor's
own live position -- deliberately *not* run through the same `absAnchor`
correction, since it's already a relative offset (added onto the
now-corrected `_position` at the point of use), not a raw position
needing the same anchor correction. `_interactive?` mirrors
`Actor.interactive`, the nearest existing equivalent to real
`objectTouchable` -- used by the same `_on_actor_arrived` to re-check a
target didn't become untouchable mid-walk.
-}
refreshLiveState : Dict ActorId Actor -> State -> State
refreshLiveState actors state =
    Dict.foldl (\_ actor state_ -> stampActor actor state_) state actors


{-| Writes a `{x=,y=}` point into `state.heap`, reusing `existing`'s own
cell in place if it's already a `VTable` (this field's value from the
*previous* stamp) rather than always allocating a fresh one -- shared by
`stampActor`'s own `_position`/`_use_position` fields, so a live-state
refresh doesn't duplicate the same two-field-table construction twice.

**Reuse, not always-fresh, is deliberate**: `stampActor` (below) is now
called every animation frame (`Main.elm`'s `tickZak`), not just at
click/arrival-dispatch time -- always allocating a fresh cell here (the
original behavior) would mean two new, never-reclaimed heap entries per
actor per *frame*, forever, since neither `Zak.Runtime` nor
`Zak.Interpreter` has any heap garbage collection at all. Reusing the
existing cell in place makes repeated stamping of the same actor
heap-neutral after its first stamp.

**Real, flagged behavior change from the old always-fresh version**: a
script that holds onto a `_position`/`_use_position` reference across time
(`let p = actor._position`) used to see it frozen at whatever it was when
read (each stamp replaced it with an entirely new table, so an old
reference just kept pointing at stale, never-updated values) -- now `p`
sees the *same* table mutate under it on every later stamp, live-updating
rather than a snapshot. Checked this doesn't affect anything today:
`Actor.position(actor)` (this module's own `natives`) already builds an
independent fresh `{x,y}` table from `_position.x`/`.y`'s plain `VNumber`
values on every call, so it's unaffected either way -- numbers have no
identity to alias. Nothing else in `Game/*.zak` or the test suite holds a
`_position`/`_use_position` reference across more than one statement.
-}
buildPointTable : Value -> Vec2 -> State -> ( Value, State )
buildPointTable existing point state =
    case existing of
        VTable id ->
            ( VTable id
            , { state | heap = Dict.insert id (Dict.fromList [ ( "x", VNumber point.x ), ( "y", VNumber point.y ) ]) state.heap }
            )

        _ ->
            let
                ( id, state1 ) =
                    Interpreter.allocCell state
            in
            ( VTable id
            , { state1 | heap = Dict.insert id (Dict.fromList [ ( "x", VNumber point.x ), ( "y", VNumber point.y ) ]) state1.heap }
            )


stampActor : Actor -> State -> State
stampActor actor state =
    case actor.zakBehavior of
        Just (VTable id) ->
            let
                fields =
                    Dict.get id state.heap |> Maybe.withDefault Dict.empty

                ( positionValue, state1 ) =
                    buildPointTable (Dict.get "_position" fields |> Maybe.withDefault VNil) (absAnchor (Maybe.withDefault (vec2 0 0) actor.costumeSize) actor) state

                ( useValue, state2 ) =
                    buildPointTable (Dict.get "_use_position" fields |> Maybe.withDefault VNil) actor.usePosition state1

                stamped =
                    fields
                        |> Dict.insert "_position" positionValue
                        |> Dict.insert "_room" (actor.roomId |> Maybe.map VString |> Maybe.withDefault VNil)
                        |> Dict.insert "_walking?" (VBool (isWalking actor))
                        |> Dict.insert "_talking?" (VBool (isTalking actor))
                        |> Dict.insert "_direction" (VString (Direction.name actor.direction))
                        |> Dict.insert "_use_position" useValue
                        |> Dict.insert "_use_direction" (VString (Direction.name actor.useDirection))
                        |> Dict.insert "_interactive?" (VBool actor.interactive)
            in
            { state2 | heap = Dict.insert id stamped state2.heap }

        _ ->
            state


{-| Stamps `scene`'s own `zakBehavior` value onto a reserved global name,
`_current_scene` -- the same "live snapshot a `NativeFunction` otherwise
has no access to" fix `stampActor`/`refreshLiveState` already are, one
level up: a scene isn't an actor's own table, it's the *current room
itself*, so this writes into the global scope frame directly (heap id
`0` -- confirmed via `Zak.Runtime.Env`/`Heap`: a scope frame's own heap
id doubles as its key in `Heap = Dict Int (Dict String Value)`, and the
outermost/global scope is always frame `0`) rather than some specific
table's own cell. `VNil` for a scene with no `zakBehavior` at all
(shouldn't happen for any real, `define_scene`d room, but no different a
fallback than `stampActor`'s own implicit "nothing to stamp" case).

Leading-underscore name, not bare `current_scene` -- Zak code reads this
through `Scene.current()` (this module's own `natives`), not by naming
the reserved global directly, matching the same "semi-private" convention
`_id`/`_x`/`_walking?`/`_current_actor` already use.

Called from the same place `stampActor`/`refreshLiveState` already are
(`dispatchVerb`'s own live-state refresh) for the same reason: `_current_
scene` should be exactly as fresh as actor live-state already is, not
fresher (see `dispatchVerb`'s own doc) -- plus once more, directly, from
`Main.elm`'s `ChangeRoom` handler right before running the destination
room's own `enter` script, since that's the one moment this value
actually *changes* and the enter script itself should see the room it's
entering, not the one being left.
-}
stampCurrentScene : Scene -> State -> State
stampCurrentScene scene state =
    bindReservedGlobal "_current_scene" (Maybe.withDefault VNil scene.zakBehavior) state


{-| Binds `name -> value` directly into heap frame `0` (`globalEnv`,
`Zak.Interpreter.initialWorld`'s own fixed root scope) -- shared by
`stampCurrentScene` and `selectNative`, the two reserved-global writers
that specifically need a `NativeZakExpr` getter (`Scene.current()`/
`Actor.current()`) to be able to read them back. Frame `0` specifically,
not `state.globalFrameId` (the *child* frame `Zak.Runtime.bindGlobal`
targets for `Delores`/`Diner`-style ordinary globals) -- see
`currentActorId`'s own doc for why a parent frame's own natives can never
see into a child frame, which is exactly why this can't reuse
`Zak.Runtime.bindGlobal` as-is.
-}
bindReservedGlobal : String -> Value -> State -> State
bindReservedGlobal name value state =
    { state | heap = Dict.update 0 (Maybe.map (Dict.insert name value)) state.heap }


{-| The `VerbId` a left-click on `target` should run when nothing is
currently armed (see `Main.elm`'s `armedUseWith`) -- matches the real
engine's own two-tier resolution (`VerbHelpers.dinky`'s `registerVerbs`/
generic fallback, `design/Engine Implementation.md`): (1) no
`zakBehavior` at all -> `Verb.look_at`; (2) the table itself names a
`default_verb` field (an author override, e.g. `radio`'s `verb_use`) ->
that string, used directly, no validation needed since it's already a
plain `VerbId`; (3) otherwise, the narrow generic chain the real engine
uses when no `default_verb` is set -- `Verb.look_at` if the table defines
it, else `Verb.walk_to` if it defines that, else `Verb.look_at` regardless
(so a plain, undefined actor/object still gets a sensible click response).
-}
defaultVerb : Actor -> State -> VerbId
defaultVerb actor state =
    case actor.zakBehavior of
        Nothing ->
            Verb.look_at

        Just selfValue ->
            case Load.readField state selfValue "default_verb" of
                Just (VString verbId) ->
                    verbId

                _ ->
                    if Load.readField state selfValue Verb.look_at /= Nothing then
                        Verb.look_at

                    else if Load.readField state selfValue Verb.walk_to /= Nothing then
                        Verb.walk_to

                    else
                        Verb.look_at


{-| Calls an already-resolved Zak verb function and drains whatever
effects it queued immediately — not on the next `tickZak` frame, since
the whole point of dispatching a verb is for its own visible effect to
show up the same click it fires. A `RuntimeError` (including
`SuspendedNotAllowed`, if the verb body tries to suspend directly instead
of wrapping itself in `Thread.start(...)`) becomes a `ScriptError`,
leaving `zakState` as it was *before* this call — `Result Error ( Value,
State )` carries no `State` at all on its `Err` arm, so any effects
queued before the failure are lost the same way any other
`Zak.Interpreter.runIncremental` caller already loses them; not a new
gap this introduces.
-}
callVerb : State -> Value -> List Value -> ( List WorldChange, State )
callVerb state fnValue args =
    case Interpreter.call state fnValue args of
        Ok ( _, state1 ) ->
            let
                ( effects, state2 ) =
                    Interpreter.drainEffects state1
            in
            ( List.filterMap Load.toWorldChange effects, state2 )

        Err error ->
            ( [ ScriptError (Debug.toString error) ], state )


-- RENDERING


{-| `sceneScaling` is the current room's own pixels-per-unit factor
(`Main.elm`'s `sceneScalingFor`, derived from `Engine.Scene.Scene.roomScale`)
-- a parameter, not a hardcoded constant, since it varies per room
(Diner's is `4`, MainStreet/AStreet's `3`) and this balloon has to land
at the same screen position the room's own art/actors are scaled to.

`selectedActorId` (`Main.elm`'s own `model.currentActorId`, the live
selection `Actor.select` established) replaces what used to be a
hardcoded `heroId` comparison -- still just a name-suppression check
(the selected actor's own dialogue balloon never shows their name, same
as the real reference), now driven by whoever is actually selected
rather than a compile-time constant.
-}
renderBalloon : Float -> Maybe ActorId -> Actor -> Vec2 -> Html msg
renderBalloon sceneScaling selectedActorId actor translation =
    case getTalking actor of
        Just data ->
            let
                actorName =
                    if Just actor.id == selectedActorId then
                        ""

                    else
                        actor.name ++ ": "

                position =
                    -- Put balloon a bit higher than actor
                    Vector2.add actor.position (vec2 (actor.hotspot.width / 2) -8)

                p =
                    Vector2.sub position translation
                        |> Vector2.scale sceneScaling
            in
            H.div
                [ A.class "balloon"
                , A.style "top" (String.fromFloat p.y ++ "px")
                , A.style "left" (String.fromFloat p.x ++ "px")
                ]
                [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
                ]

        Nothing ->
            H.text ""



-- COSTUME


{-| An actor's own costume name -- `actor.currentCostume` (an explicit
runtime override, set by `Actor.set_costume`/`setCostume`, the exact same
override-shape `playingAnimation` already is for animation names) if one
is set, else `defaultCostumeName`'s own static, Zak-identity-derived
read. A second actor needing a costume needs no new Elm code at all, just
its own real `default_costume` field plus a real costume JSON asset --
see `Main.elm`'s `costumeEntity`/`tryStartPlaying`, which both consume
this generically.
-}
costumeName : State -> Actor -> Maybe String
costumeName zakState actor =
    case actor.currentCostume of
        Just name ->
            Just name

        Nothing ->
            defaultCostumeName zakState actor


{-| `actor.zakBehavior`'s `default_costume` field (`Delores`/`Coroner`'s
own real `define_actor(..., { default_costume = "..." })` in `Boot.zak`)
-- rather than any hardcoded per-actor name. `Nothing` for any actor with
no `zakBehavior` at all, or none whose table defines this field (every
scene-object actor, e.g. `MainStreetDoor`) -- same as "no costume" today.
What `costumeName` (above) falls back to once `currentCostume` has
nothing to say.
-}
defaultCostumeName : State -> Actor -> Maybe String
defaultCostumeName zakState actor =
    actor.zakBehavior
        |> Maybe.andThen (\value -> Load.readField zakState value "default_costume")
        |> Maybe.andThen
            (\value ->
                case value of
                    VString name ->
                        Just name

                    _ ->
                        Nothing
            )


{-| Sets `actor.currentCostume` -- `Actor.set_costume`'s own effect
application (`Main.elm`'s `applyChangesHelp`, `ActorSetCostume`), mirrors
`setPlayingAnimation`'s shape.
-}
setCostume : String -> Actor -> Actor
setCostume name actor =
    { actor | currentCostume = Just name }


{-| Sets `actor.zOrder` -- `objectActor`'s own use (from an object's
authored `ObjectEntry.zOrder`, scaled through `objectZOrder`) sets it
once, at promotion, for a static object-actor. A costumed actor's own
value is kept fresh a different way -- refreshed every frame from its
current position (`actorZOrder`), by `Main.elm`'s `playingUpdate`
(`AnimationFrame` branch), not through this setter.
-}
setZOrder : Int -> Actor -> Actor
setZOrder zOrder actor =
    { actor | zOrder = zOrder }


{-| Maps `Actor.direction` (`Engine.Direction`, `Front/Right/Back/Left`
-- the same vocabulary `Engine.Scene.ObjectEntry.useDirection` already
used, and the only `Direction` type left in this codebase now that
`Actor.direction` itself was migrated onto it) onto DeloresDev's own
real animation-name suffix and whether it needs mirroring. `Front`
(moving toward camera)/`Back` (away) line up directly; `Right` is
`"right"`. **`Left` has no real art at all** -- checked directly against
every one of the 98 real entries in `Animation/DeloresAnimation.json`:
exactly three directional suffixes exist per verb (`_front`/`_back`/
`_right`), never `_left` -- so `Left` reuses the real `_right` frame
with `flip = True` (`spriteEntity`'s own `flip` parameter mirrors
it in place).
-}
poseSuffix : Direction -> ( String, Bool )
poseSuffix direction =
    case direction of
        Front ->
            ( "front", False )

        Back ->
            ( "back", False )

        Right ->
            ( "right", False )

        Left ->
            ( "right", True )


{-| Any costumed actor's *default* animation name -- a real function of
its own live `Actor` state (`.direction`/`isWalking`), not a hardcoded
constant, and not specific to any one actor. Only the default: an actor
with a `playingAnimation` override active (`Actor.play_animation`) should
resolve through `resolveAnimationName` instead, using this only as what a
real walk (`walkTo`, which clears any override) falls back to.
-}
animationName : Actor -> String
animationName actor =
    let
        ( suffix, _ ) =
            poseSuffix actor.direction

        prefix =
            if isWalking actor then
                "walk"

            else
                "stand"
    in
    prefix ++ "_" ++ suffix


{-| Resolves a `play_animation`-requested name against a
costume's own real animation list, exactly matching the real reference
engine's own two-step rule (`engines/twp/object.cpp`'s `Object::play`/
`suffix()`, checked directly against the real ScummVM source): try `name`
as a **literal exact match first** (covers a full name like `"kick_back"`);
only if no such `Animation.name` exists does it append the actor's
current-direction suffix (`poseSuffix`) and use that instead (covers a
bare convenience name like `"kick"`/`"stand"`/`"reach_med"`). Doesn't
itself guarantee the suffixed fallback exists either -- `layerFrame`
already fails soft on an unresolvable name, same as any other missing
animation/layer.
-}
resolveAnimationName : List Animation -> Direction -> String -> String
resolveAnimationName animations direction name =
    if List.any (\animation -> animation.name == name) animations then
        name

    else
        let
            ( suffix, _ ) =
                poseSuffix direction
        in
        name ++ "_" ++ suffix


{-| The torso/limbs rig layer, always drawn when it resolves, for any
costumed actor -- shared rig-layer-naming convention across this asset
pipeline, checked against both `DeloresAnimation.json` and
`CoronerAnimation.json`, not something specific to Delores's own body.
Not coded anywhere in the Dinky/JSON data itself -- a real, load-bearing
engine-side convention, so it's hardcoded here rather than left implicit.
**Does not include the head at all** -- discovered live, not assumed:
`body`'s own trimmed content only occupies roughly the lower half of the
shared per-animation canvas (checked directly against real screen
coordinates while debugging `blink`'s own positioning below), leaving the
upper half -- where a head belongs -- genuinely empty unless
`headLayerName` is composited alongside it. `head1`-`head6`'s other 5
lip-sync visemes, `eyes_left`/`eyes_right`, hats are still out of scope
(see this codebase's own plan history).
-}
bodyLayerName : String
bodyLayerName =
    "body"


{-| The base head layer -- every real Delores animation checked
(`stand_front`/`stand_back`/`stand_right`/`walk_front`) has exactly one
`head1` entry, always present, always 1 frame for `stand_*` (multi-frame
matching `body`'s own frame count for `walk_*`); the Coroner's own real
`CoronerAnimation.json` follows the identical `head1`-`head6` convention.
This is the *neutral* head pose (closed/resting mouth) -- `head2`-`head6`
are the other 5 lip-sync viseme mouth-shapes, swapped in during dialogue
in the real engine; still out of scope here (no talk-driven anything
yet). Composited directly on top of `body` (the actor's own zsort base
`+ 1`) -- discovered live that `body` alone leaves this whole region empty (see
`bodyLayerName`'s own doc), so this is a required companion to `body`,
not an optional extra.
-}
headLayerName : String
headLayerName =
    "head1"


{-| The one additional layer composited on top of `headLayerName` --
DeloresDev's own idle "blink" behavior (`watchBlink` in the real engine: a
scripted layer-visibility toggle, not baked into any animation's frame
data). **Not universal** -- checked directly against
`Animation/DeloresAnimation.json`: present for `stand_front`/`stand_right`,
absent for `stand_back` (no eyes visible from behind) and every `walk_*`
(never authored for walking) -- `layerFrame` naturally resolves to
`Nothing` wherever it doesn't exist, same as any other missing layer.
-}
blinkLayerName : String
blinkLayerName =
    "blink"


{-| How often a blink starts, and how long the closed-eyes frame stays
up -- picked, not measured: no real timing data exists for this (it's a
runtime script behavior in the original engine, not animation data).
Both are plain milliseconds so `isBlinking` can stay a pure function of
the wall clock, matching `layerFrame`'s own frame-cycling style -- no
stored timer, no `Msg`, no subscription.
-}
blinkPeriodMs : Int
blinkPeriodMs =
    4000


blinkDurationMs : Int
blinkDurationMs =
    120


{-| Whether the wall clock currently falls inside a blink's brief
"eyes closed" window -- a pure, stateless read of the current time, not a
stored per-actor timer. Deliberately not randomized and not gated on
`isTalking` -- both real refinements, both separate, later work.
-}
isBlinking : Posix -> Bool
isBlinking time =
    modBy blinkPeriodMs (Time.posixToMillis time) < blinkDurationMs


{-| Playback rate when neither the layer nor the animation itself sets
`fps` -- same fallback, and same value, `Tools/AnimationStudio.elm`'s own
`defaultFps` already uses for the identical gap.
-}
defaultAnimationFps : Float
defaultAnimationFps =
    8


{-| The shared "given a plain frame-name list, an fps, the wall clock, an
optional start time, and an already-resolved loop decision, which frame
name is current" arithmetic -- shared by `rigEntities` (a costumed
actor's own resolved-layer frames) and `flatAnimationFrame` (an object's
own flat animation, no named-layer nesting) so both reuse the exact same
timing/looping rules instead of two separate copies of them.

`maybeStartTime`/`loop` are deliberately independent, not one bundled
override -- conflating "no live `play_animation` override is active"
with "so it must loop" was wrong for flat/object animations once their
own authored `Animation.loop` needed consulting (see `flatAnimationFrame`'s
own doc): the caller now resolves the *effective* loop decision itself,
from whichever source(s) apply, and this function just acts on it.

`Nothing, loop = True` (every idle/walk/blink call today, for a costumed
actor's rig) keeps the original, eternally-looping-from-the-wall-clock
behavior (a plain `Time.posixToMillis time // frameDuration` modulo) --
correct for ambient animation that never "finishes." `Nothing, loop =
False` (a flat/object animation, ambient, not authored to loop) shows
its first frame statically -- there's no live playback to measure
elapsed time against, and indexing a raw, ever-growing wall-clock offset
into a short frame list would have `clamp` immediately bottom out on the
*last* frame instead, not animate through it at all. `Just startTime`
(a `play_animation` override, `PlayingAnimation`) measures elapsed time
*since that specific playback started*, and only wraps back to frame 0
(`modBy`) when `loop` -- otherwise it clamps to the last frame once
played through once, i.e. freezes there, per this project's own "freeze
on last frame, no auto-revert" decision.
-}
frameNameAt : Posix -> Maybe Posix -> Bool -> Maybe Int -> List String -> Maybe String
frameNameAt time maybeStartTime loop fps frames =
    case frames of
        [] ->
            Nothing

        _ ->
            let
                fpsValue =
                    fps
                        |> Maybe.map toFloat
                        |> Maybe.withDefault defaultAnimationFps

                frameDuration =
                    round (1000 / fpsValue)

                frameCount =
                    List.length frames

                index =
                    case maybeStartTime of
                        Nothing ->
                            if loop then
                                modBy frameCount (Time.posixToMillis time // frameDuration)

                            else
                                0

                        Just startTime ->
                            let
                                rawIndex =
                                    (Time.posixToMillis time - Time.posixToMillis startTime) // frameDuration
                            in
                            if loop then
                                modBy frameCount rawIndex

                            else
                                clamp 0 (frameCount - 1) rawIndex
            in
            frames |> List.drop index |> List.head


{-| Which of a resolved animation's own real `.layers` should draw this
frame, paired with each one's own original index (needed for z-order --
`rigEntities` -- and stable regardless of how many layers end up
filtered out here). A layer draws unless it's named in `actor.
hiddenLayers` -- `Actor.hide_layer`/`Actor.show_layer`'s whole reason to
exist -- with one surviving special case: `blinkLayerName` additionally
needs its own existing timing gate (a real, scripted idle behavior in
DeloresDev, `watchBlink` -- not something author-controlled visibility
alone should govern), the same condition `rigEntities` already checked
inline before this was factored out. Every other layer only ever depends
on `hiddenLayers`.

Pure and `SpriteSheet`/WebGL-free on purpose, unlike `rigEntities`
itself -- direct unit tests can hand this a hand-built `Animation`/
`Actor` without needing a real texture/sprite sheet at all.
-}
visibleLayers : Posix -> Actor -> Animation -> List ( Int, Layer )
visibleLayers time actor animation =
    animation.layers
        |> List.indexedMap Tuple.pair
        |> List.filter
            (\( _, layer ) ->
                not (Set.member layer.name actor.hiddenLayers)
                    && (layer.name /= blinkLayerName || (isBlinking time && not (isWalking actor) && actor.playingAnimation == Nothing))
            )


{-| A named *flat* animation's current frame -- the object-sourced
counterpart to a costumed actor's own rig frames (`rigEntities`), for a
costume whose animations are flat
(`frames` populated, `layers` empty, confirmed true of every real
per-object entry checked -- see `Engine.Animation`'s own doc) rather than
a rig. No named-layer lookup at all: the animation's own `frames` list
*is* what gets cycled through, via the same `frameNameAt` arithmetic
`layerFrame` uses.

**The one place `Animation.loop` (the authored JSON flag, real evidence:
11 real occurrences across `hotDog1`-`4`/`fireball`/`fireball1`-`6` in
`Game/Diner.json`) actually gets consulted**: the effective loop
decision is `requestedLoop || animation.loop` -- matching the real
reference engine's own formula exactly (`engines/twp/scenegraph.cpp:344`,
`Anim::setAnim`: `_loop = loop || anim->loop;`). An explicit
`Actor.play_animation(actor, name, true)` always loops regardless of
authored data; an explicit `..., false)` (or omitted, same default)
still loops if the animation's own data says it should -- nothing here
ever *suppresses* an authored loop, only ever adds to it.
-}
flatAnimationFrame : Posix -> Maybe Posix -> Bool -> SpriteSheet -> String -> List Animation -> Maybe SpriteSheet.FrameGeometry
flatAnimationFrame time maybeStartTime requestedLoop sheet animationName_ animations =
    animations
        |> List.filter (\animation -> animation.name == animationName_)
        |> List.head
        |> Maybe.andThen (\animation -> frameNameAt time maybeStartTime (requestedLoop || animation.loop) animation.fps animation.frames)
        |> Maybe.andThen (\frameName -> SpriteSheet.frame frameName sheet)


{-| An actor's own costume bundle for this frame: the resolved animation
list (rig-layered for a real costumed actor, flat for an object -- see
`toEntity`'s own doc for how that's told apart), and the sprite
sheet/texture its frames crop from. `Main.elm`'s job is resolving which
of the two sources (a fetched `Animation/<Name>.json` costume, or a
room's own `ObjectEntry.animations`) applies for a given actor; this
type is deliberately source-agnostic, just "whatever ended up resolving."
-}
type alias CostumeAssets =
    { animations : List Animation
    , spriteSheet : SpriteSheet
    , texture : Texture
    }


{-| Whether `animations` is a costumed actor's real rig (composited
layers -- `body`/`head1`/`blink`) or an object's own flat animation list
(a plain frame sequence, no named layers at all) -- confirmed true of
every real per-object entry checked (`Engine.Animation`'s own doc).
Structural, not a stored flag: an empty `animations` list (shouldn't
happen -- `Main.elm`'s own resolution step only builds a `CostumeAssets`
once it has at least one) falls through to the flat path, same as any
other animation that happens to have no layers.
-}
isRigCostume : List Animation -> Bool
isRigCostume animations =
    List.any (\animation -> not (List.isEmpty animation.layers)) animations


{-| An actor's own entities for this frame -- `body`/`head1`, plus
conditionally `blink` (0-3 total, a real costumed actor's rig), or a
single flat frame (an object's own animation) -- whichever `costumeAssets`
turns out to be. `[]` only if the resolved animation name itself doesn't
resolve to a real frame (an unauthored name, or the sheet doesn't have
it) -- `costumeAssets` itself is assumed already-resolved by the caller
(`Main.elm`), the same "only called once something real is known to
exist" contract `spriteEntity` already follows.

Called once per actor in the current room (`Main.elm`'s `sceneView`), so
any actor with a real costume -- fetched (`default_costume`/
`Actor.set_costume`) or its own room-embedded `ObjectEntry.animations`
-- gets full rendering "for free": this used to be `Main.elm`'s own
`costumeEntity`, actor-only (an object always fell through to a
completely separate, static-only path, `Engine.Scene.objectEntity`/
`renderableFrame`, since deleted) -- see `design/Engine Implementation.md`'s
"Costume" section for the full unification this closes.

`scale` (1.0 = no change) is resolved by the caller (`Main.elm`'s
`actorEntities`, from the current room's real `scaling:` Y-curve --
`Engine.Scene.scaleAt`/`parseScaling`) and only actually reaches
`rigEntities` -- `flatEntity` (static room objects) never scales,
matching the real engine's own behavior: DeloresDev/`engines/twp`'s
automatic room-driven scale curve is specific to real, moving actors
(`ActorNode`), not static room geometry.

`pivot` is the world-space point `scale` itself pivots around --
`Main.elm`'s `actorEntities` already computes this as `Actor.absAnchor
size actor` (the same anchor-adjusted "feet" point the scale curve's own
Y lookup already uses), a *different* point from `actor.position` (the
sprite's own geometric center) for any actor whose anchor ratio isn't
literally `(0.5, 0.5)`. Confirmed live this session that passing
`actor.position` here instead (the bug this parameter fixes) visibly
detaches a scaled actor's feet from the ground/doorway she's standing
on -- see `spriteEntity`'s own doc for the exact math. Passed
through to `rigEntities` only; irrelevant to `flatEntity`, which never
scales.
-}
toEntity : Mat4 -> Vec2 -> Color -> Posix -> CostumeAssets -> Float -> Vec2 -> Actor -> List ( Int, Entity )
toEntity projectionMatrix camera ambientColor time costumeAssets scale pivot actor =
    if isRigCostume costumeAssets.animations then
        rigEntities projectionMatrix camera ambientColor time costumeAssets scale pivot actor

    else
        flatEntity projectionMatrix camera ambientColor time costumeAssets actor


{-| The composited rig -- every layer the resolved animation defines,
minus whatever `actor.hiddenLayers` says to skip (`visibleLayers`) --
the direct move of what used to be `Main.elm`'s own `costumeEntity`,
generalized first in reading `actor.zOrder` directly (real and
trustworthy again since `Main.elm`'s `playingUpdate` keeps it refreshed
every frame from the actor's own current position -- `Engine.Scene.
actorZOrder` -- rather than a fixed constant, the old `costumeZOrder`
this replaced), then in drawing an actual, data-driven set of layers instead
of three hardcoded names (`body`/`head1`/`blink`) -- see
`Actor.hide_layer`/`Actor.show_layer` and `_base_actor.
hide_default_layers` (`Engine.Natives`) for why a real costume rig needs
this at all: every layer a costume defines (all 6 head visemes, both
hats, both eyes, `splash`, `blink`) exists in the resolved `Animation`
and would otherwise all draw at once. Now also the one costume-rendering
path that actually applies `scale` (`spriteEntity`'s own
parameter) -- see `toEntity`'s own doc for why.
-}
rigEntities : Mat4 -> Vec2 -> Color -> Posix -> CostumeAssets -> Float -> Vec2 -> Actor -> List ( Int, Entity )
rigEntities projectionMatrix camera ambientColor time costumeAssets scale pivot actor =
    let
        ( _, flip ) =
            poseSuffix actor.direction

        -- A `play_animation` override takes priority over the
        -- direction/`isWalking`-derived default, resolved against this
        -- actor's own real costume data (exact name first, else
        -- direction-suffixed -- `resolveAnimationName`).
        animationName_ =
            case actor.playingAnimation of
                Just playing ->
                    resolveAnimationName costumeAssets.animations actor.direction playing.name

                Nothing ->
                    animationName actor

        -- No live playback -> no start time to measure elapsed time
        -- against (`frameNameAt`'s own doc). Loop: a costumed actor's rig
        -- has no authored `loop` data of its own to consult (real rig
        -- JSON never carries it), so idle/walk/blink always loop
        -- (`True`) unless a live override says otherwise.
        maybeStartTime =
            actor.playingAnimation |> Maybe.map .startTime

        loop =
            actor.playingAnimation |> Maybe.map .loop |> Maybe.withDefault True

        buildEntity zOrder geometry =
            ( zOrder, spriteEntity projectionMatrix camera ambientColor costumeAssets.texture actor.position pivot scale flip geometry )

        layerEntity ( index, layer ) =
            frameNameAt time maybeStartTime loop layer.fps layer.frames
                |> Maybe.andThen (\frameName -> SpriteSheet.frame frameName costumeAssets.spriteSheet)
                |> Maybe.map (buildEntity (actor.zOrder + index))
    in
    costumeAssets.animations
        |> List.filter (\animation -> animation.name == animationName_)
        |> List.head
        |> Maybe.map (visibleLayers time actor >> List.filterMap layerEntity)
        |> Maybe.withDefault []


{-| A single flat frame -- an object's own animation, no rig layers, no
direction/walking-derived default (a static object has neither): whatever
`actor.playingAnimation` names (`Actor.play_animation`, already fully
generic over any actor, object included), else `defaultFlatAnimationName`'s
own fallback.
-}
flatEntity : Mat4 -> Vec2 -> Color -> Posix -> CostumeAssets -> Actor -> List ( Int, Entity )
flatEntity projectionMatrix camera ambientColor time costumeAssets actor =
    let
        animationName_ =
            case actor.playingAnimation of
                Just playing ->
                    playing.name

                Nothing ->
                    defaultFlatAnimationName costumeAssets.animations

        maybeStartTime =
            actor.playingAnimation |> Maybe.map .startTime

        -- Unlike a rig's own idle default (always `True`), a flat/object
        -- animation with no live override defaults to `False` here --
        -- same default `Actor.play_animation` itself uses when its own
        -- third argument is omitted -- and `flatAnimationFrame` ORs this
        -- with the resolved animation's own authored `loop`, so an
        -- object authored to loop still does, with no override active.
        requestedLoop =
            actor.playingAnimation |> Maybe.map .loop |> Maybe.withDefault False
    in
    flatAnimationFrame time maybeStartTime requestedLoop costumeAssets.spriteSheet animationName_ costumeAssets.animations
        |> Maybe.map (\geometry -> ( actor.zOrder, spriteEntity projectionMatrix camera ambientColor costumeAssets.texture actor.position actor.position 1.0 False geometry ))
        |> Maybe.map List.singleton
        |> Maybe.withDefault []



-- RENDERING (sprites)
--
-- Every actor/object frame draws the same `unitQuad` mesh, placed and
-- cropped entirely by uniforms (`SpriteUniforms`). The mesh never changes,
-- so `elm-explorations/webgl` uploads it to the GPU once: its buffer cache
-- is keyed by mesh *identity* (a `WeakMap`, `Elm/Kernel/WebGL.js`), and a
-- mesh built fresh per frame -- what this replaced -- misses that cache
-- every time and re-uploads. Lives here, not in `Engine.Shaders`: actors
-- are its only users; `Engine.Shaders` keeps the shared tile/quad
-- plumbing `Engine.Scene` also needs.


{-| One corner of the unit quad, `(0,0)` top-left to `(1,1)` bottom-right.
A record even with one field: `elm-explorations/webgl` binds mesh data to
GLSL `attribute`s by field name (`corner` here), so a bare `Vec2` can't be
a vertex.
-}
type alias SpriteVertex =
    { corner : V2.Vec2 }


{-| Must stay a top-level constant -- evaluated once, one JS object for
the program's whole lifetime. Built inside a `let` or a function instead,
it would be a new mesh every frame again, defeating the whole point.
-}
unitQuad : Mesh SpriteVertex
unitQuad =
    let
        at x y =
            SpriteVertex (V2.vec2 x y)
    in
    WebGL.triangles
        [ ( at 0 0, at 1 0, at 1 1 )
        , ( at 0 0, at 1 1, at 0 1 )
        ]


{-| `Shaders.Uniforms`' five fields (same names and types, so
`Shaders.fragmentShader` pairs with `spriteVertexShader` unchanged) plus
the per-sprite placement: `destRect` (left, top, width, height -- room
px, unscaled), `uvRect` (u/v at the top-left corner, then u/v at the
bottom-right -- flip already applied), and the `scale` + `pivot` it
grows/shrinks around.
-}
type alias SpriteUniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : Float
    , atlas : Texture
    , ambientColor : Vec3
    , destRect : Vec4
    , uvRect : Vec4
    , pivot : V2.Vec2
    , scale : Float
    }


spriteVertexShader : Shader SpriteVertex SpriteUniforms { vUv : V2.Vec2 }
spriteVertexShader =
    [glsl|

attribute vec2 corner;
uniform mat4 projection;
uniform vec2 cameraOffset;
uniform float parallax;
uniform vec4 destRect;
uniform vec4 uvRect;
uniform vec2 pivot;
uniform float scale;
varying vec2 vUv;

void main () {
    vec2 local = destRect.xy + corner * destRect.zw;
    vec2 world = pivot + (local - pivot) * scale;
    gl_Position = projection * vec4(world - cameraOffset * parallax, 0.0, 1.0);
    vUv = mix(uvRect.xy, uvRect.zw, corner);
}

|]


{-| Where a frame lands (`destRect`) and which atlas pixels it samples
(`uvRect`) -- the CPU half of `spriteEntity`, pure so it can be tested.

`destRect`: the frame's own `sourceSize` box is centered on `center`, and
the packed (trimmed) `frame` sits at `offset` inside it -- see
`Engine.SpriteSheet.FrameGeometry`'s own doc.

`uvRect`: an atlas pixel `(px, py)` (top-left origin, Y-down) becomes
`(px / atlasWidth, 1 - py / atlasHeight)` -- the `1 -` matches
`Engine.Assets.fetchTexture`'s own `flipY = True` (same math as
`Shaders.quad`). `flip` swaps which edge's `u` the left and right corners
sample, mirroring the pixels without moving the quad. **Known
simplification**: `offset` itself isn't mirrored, so an asymmetrically
trimmed frame mirrors with its trim on the "wrong" side too (see
`poseSuffix`'s own doc for why flipping exists at all -- DeloresDev has
no real `_left` art, only a runtime mirror of `_right`).
-}
spriteRects : Float -> Float -> Vec2 -> Bool -> FrameGeometry -> { destRect : Vec4, uvRect : Vec4 }
spriteRects atlasWidth atlasHeight center flip geometry =
    let
        left =
            center.x - geometry.sourceSize.x / 2 + geometry.offset.x

        top =
            center.y - geometry.sourceSize.y / 2 + geometry.offset.y

        uLeftEdge =
            geometry.frame.x / atlasWidth

        uRightEdge =
            (geometry.frame.x + geometry.frame.width) / atlasWidth

        ( uAtLeft, uAtRight ) =
            if flip then
                ( uRightEdge, uLeftEdge )

            else
                ( uLeftEdge, uRightEdge )
    in
    { destRect = V4.vec4 left top geometry.frame.width geometry.frame.height
    , uvRect =
        V4.vec4 uAtLeft
            (1 - geometry.frame.y / atlasHeight)
            uAtRight
            (1 - (geometry.frame.y + geometry.frame.height) / atlasHeight)
    }


{-| One entity for a single frame, its `sourceSize` box centered on
`center` (the sprite's geometric center, `actor.position`).

`scale` (1.0 = no change) grows/shrinks the sprite around `pivot`, not
`center` -- for a real actor `pivot` is its anchor (`absAnchor`, the
"feet", `sourceSize.y / 2` below `center` for the default bottom-center
ratio). Scaling around `center` instead drags the feet up by
`(sourceSize.y / 2) * (1 - scale)` pixels, visibly detaching a scaled
actor from the floor/doorway she's standing on -- confirmed live.
`flatEntity` (never scales) passes `actor.position` for both, a no-op at
`scale = 1.0`. The transform itself runs in `spriteVertexShader`.
-}
spriteEntity : Mat4 -> Vec2 -> Color -> Texture -> Vec2 -> Vec2 -> Float -> Bool -> FrameGeometry -> Entity
spriteEntity projection camera ambientColor atlas center pivot scale flip geometry =
    let
        ( atlasWidth, atlasHeight ) =
            Shaders.atlasSize atlas

        rects =
            spriteRects atlasWidth atlasHeight center flip geometry
    in
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        spriteVertexShader
        Shaders.fragmentShader
        unitQuad
        { projection = projection
        , cameraOffset = Shaders.toGL camera
        , parallax = 1
        , atlas = atlas
        , ambientColor = Shaders.ambientVec3 ambientColor
        , destRect = rects.destRect
        , uvRect = rects.uvRect
        , pivot = Shaders.toGL pivot
        , scale = scale
        }


{-| Which animation an object shows before anything ever plays one for it
-- real `objectState`'s own words: "If state is null, it plays the
'default' animation." An animation literally named `"default"` if one
exists, else the first one in the list -- preserves the exact fallback
every object had before any of this existed (`Engine.Scene`'s old
`renderableFrame` always took `List.head`).
-}
defaultFlatAnimationName : List Animation -> String
defaultFlatAnimationName animations =
    if List.any (\animation -> animation.name == "default") animations then
        "default"

    else
        animations |> List.head |> Maybe.map .name |> Maybe.withDefault ""



-- QUERY/GET


findAt : Vec2 -> List Actor -> List Actor
findAt point actors =
    List.foldl
        (\actor found ->
            if actor.interactive && Geometry.isPointInside point (absHotspot actor) then
                actor :: found

            else
                found
        )
        []
        actors


get : ActorId -> Dict ActorId Actor -> Maybe Actor
get id actors =
    Dict.get id actors


{-| TODO Remove me. use Api.get instead
-}
getSafe : ActorId -> Dict ActorId Actor -> Actor
getSafe id actors =
    case Dict.get id actors of
        Just actor ->
            actor

        Nothing ->
            make "$actor-not-found" "Actor not found"


{-| Check if actor is close enough to target -- `sourceSize` is the
actor's own rendered costume size (pixels), see `anchorOffset`'s own doc.
-}
isCloseTo : Vec2 -> Vec2 -> Actor -> Bool
isCloseTo sourceSize target actor =
    Vector2.distance (absAnchor sourceSize actor) target < 2.0


{-| Pixels/sec.
-}
walkSpeed : Vec2
walkSpeed =
    vec2 110 110


{-| Start moving actor toward `target` (a room-space anchor/floor point --
the same "where should this actor's feet end up" point every caller
already passes, e.g. a click position or `Actor.walk_to`'s own argument),
routed through `walkboxes` via `Engine.Pathfinding.findPath` rather than a
raw straight line -- unless `actor.ignoresWalkboxes` (`Actor.
use_walkbox_set(actor, false)`), which skips pathfinding entirely and
walks directly, matching every real DeloresDev call to
`actorUseWalkboxSet` (100% "disable"). `walkboxes` is empty for a room
with none authored yet -- `Engine.Pathfinding.findPath`'s own "no
data, no pathfinding" rule then degenerates to today's exact pre-
pathfinding behaviour, a real regression risk this rule avoids.

Clears any `playingAnimation` override once a real walk actually starts --
a real walk always wins back over a played gesture, matching how "walk"
already implicitly takes priority over "stand" (`animationName`'s own
`isWalking` check). `sourceSize` is the actor's own rendered costume size
(pixels), see `anchorOffset`'s own doc -- needed both for the anchor point
pathfinding itself is queried with, and to convert each returned anchor-
space waypoint back into `actor.position`-space (what `WalkingData.target`/
`remaining` are actually compared against every tick, same convention
this function always used).

Already exactly at the (possibly walkbox-clamped) target -- `findPath`
returns `[]` -- stops any in-progress walk rather than leaving a stale one
running (a fresh `walkTo` call always asserts control over movement, even
a degenerate one), and touches nothing else.
-}
walkTo : Vec2 -> List Walkbox -> Vec2 -> Actor -> Actor
walkTo sourceSize walkboxes target actor =
    let
        usableWalkboxes =
            if actor.ignoresWalkboxes then
                []

            else
                walkboxes

        anchorPath =
            Pathfinding.findPath usableWalkboxes (absAnchor sourceSize actor) target

        toPosition anchorPoint =
            Vector2.sub anchorPoint (anchorOffset sourceSize actor)
    in
    case List.map toPosition anchorPath of
        [] ->
            stopWalking actor

        firstLeg :: remaining ->
            let
                d =
                    Vector2.direction firstLeg actor.position

                data =
                    { startingDir = d
                    , target = firstLeg
                    , remaining = remaining
                    }
            in
            { actor
                | direction = Vector2.toDirection d
                , playingAnimation = Nothing
            }
                |> replaceMotor (Walking data)


{-| Advances every time-based motor by `dt`. The returned `Bool` is `True`
exactly on the tick a `Walking` motor completes -- `Main.elm`'s per-tick
actor-update loop uses it to know when to call the Zak-side
`_on_actor_arrived` (`Game/SystemHelpers.zak`, via `Actor.callGlobal`),
which is what actually resolves whatever verb call this actor might have
deferred until arriving (`self._exec`, entirely Zak-side state now --
see that function's own doc). `Talking`'s own completion needs no
equivalent signal -- nothing external depends on it; waiting on a
balloon's own duration is a script's explicit choice (`Thread.wait_for`
plus a `talking?` poll), not something this engine derives from actor
motors itself.
-}
update : Float -> Actor -> ( Bool, Actor )
update dt actor =
    let
        ( arrived, actor1 ) =
            updateWalking dt actor
    in
    ( arrived, updateTalking dt actor1 )


{-| This leg's own overshoot-stop condition (`Vector2.dot data.startingDir
d <= 0`, unchanged from before multi-leg paths existed) no longer always
stops the actor outright -- with a walkbox-pathfound `remaining` queue,
arriving at this leg's own `target` instead starts the *next* leg
(re-aiming `startingDir`/`target` at `remaining`'s head, actor's own
`direction` turning to face it, same as `walkTo` itself does when a walk
first starts). Only once `remaining` is genuinely empty does arriving
actually stop the walk and report `True` -- `update`'s own doc.
-}
updateWalking : Float -> Actor -> ( Bool, Actor )
updateWalking dt actor =
    case getWalking actor of
        Just data ->
            let
                d =
                    Vector2.direction data.target actor.position
            in
            if Vector2.dot data.startingDir d > 0 then
                -- Keep moving
                ( False, moveTo dt data.startingDir actor )

            else
                case data.remaining of
                    next :: rest ->
                        let
                            nextDir =
                                Vector2.direction next actor.position
                        in
                        ( False
                        , { actor | direction = Vector2.toDirection nextDir }
                            |> replaceMotor (Walking { startingDir = nextDir, target = next, remaining = rest })
                        )

                    [] ->
                        -- Arrived
                        ( True, removeMotor (Walking data) actor )

        Nothing ->
            ( False, actor )


updateTalking : Float -> Actor -> Actor
updateTalking dt actor =
    case getTalking actor of
        Just data ->
            if data.timeout > 0 then
                replaceMotor (Talking { data | timeout = data.timeout - dt }) actor

            else
                removeMotor (Talking data) actor

        Nothing ->
            actor


{-| True if `a` and `b` are the same `Motor` constructor, regardless of
payload — used to enforce "at most one motor of a given kind" wherever a
motor is started or stopped, without making it a type-level invariant (see
the "motors" refactor plan, section 2).
-}
sameKind : Motor -> Motor -> Bool
sameKind a b =
    case ( a, b ) of
        ( Walking _, Walking _ ) ->
            True

        ( Talking _, Talking _ ) ->
            True

        _ ->
            False


{-| Starts (or replaces) a motor, dropping any existing motor of the same
kind first.
-}
replaceMotor : Motor -> Actor -> Actor
replaceMotor motor actor =
    { actor | motors = motor :: List.filter (not << sameKind motor) actor.motors }


{-| Stops a motor of the same kind as `motor` (the payload itself is only
used to identify the kind, not compared).
-}
removeMotor : Motor -> Actor -> Actor
removeMotor motor actor =
    { actor | motors = List.filter (not << sameKind motor) actor.motors }


getWalking : Actor -> Maybe Engine.WalkingData
getWalking actor =
    List.filterMap
        (\motor ->
            case motor of
                Walking data ->
                    Just data

                _ ->
                    Nothing
        )
        actor.motors
        |> List.head


getTalking : Actor -> Maybe Engine.TalkingData
getTalking actor =
    List.filterMap
        (\motor ->
            case motor of
                Talking data ->
                    Just data

                _ ->
                    Nothing
        )
        actor.motors
        |> List.head


isWalking : Actor -> Bool
isWalking actor =
    getWalking actor /= Nothing


isTalking : Actor -> Bool
isTalking actor =
    getTalking actor /= Nothing


{-| Move actor along direction at walkSpeed
-}
moveTo : Float -> Vec2 -> Actor -> Actor
moveTo dt direction actor =
    let
        v =
            Vector2.mul walkSpeed direction
    in
    { actor
        | position = Vector2.add actor.position (Vector2.scale dt v)
    }



-- ZAK NATIVES ("Actor.*" verb-execution)


{-| `Actor.say_line`/`Actor.shut_up`/`Actor.walk_to` — the verb-execution
natives `design/Engine Implementation.md`'s "Actor verb-execution natives"
section tentatively designed. Kept in its own section here, not merged
into `Engine.Natives`'s own `_create_actor`/`_register_global` dict (or,
now, `define_actor`/`define_scene`, real Zak source in `Game/
ActorHelpers.zak`/`SystemHelpers.zak`) purely for organizational reasons,
not an enforced access boundary — there isn't one. Traced directly:
verb dispatch (`runScript`/`dispatchVerb`/`zakDispatch` above) runs
against the same live, shared `zakState` boot already populated, via
`Zak.Interpreter.call`, which takes no natives argument at all — it just
resolves names against whatever's already in `state.heap`, and every
`Main.elm`-wired game already unions `Engine.Natives.natives`/
`Engine.Actor.natives`/`Engine.Boot.natives` into the very same
`initialWorld` call (`Main.elm`'s `initPlaying`). So `define_actor` is
already an ordinary, reachable global from any verb script today, exactly
like any other top-level definition — nothing *calls* it from a verb
script in this project's own content, but nothing prevents it either.
(An earlier version of this doc claimed the split was itself the
enforcement mechanism; checked against the actual call path and that
wasn't true even before `define_actor`/`define_scene` moved out of this
module into real `.zak` files — corrected here rather than repeated.)
Named to match the `Thread` ↔ `Zak.Thread` naming precedent: `natives`
mirrors the Zak-visible namespaces it feeds, 1:1 — this used to be its
own separate Elm module (`Engine.Actor`, before this file absorbed the
actor-record helpers above) for exactly that reason; kept as its own
clearly separate section now instead, same reasoning, one file. `Scene.*`
(`enter_from`/`current`/`transition`) used to live here too — moved out
to `Engine.Scene` once `pushEffect`/`currentActorId` (the only things
those natives actually needed, both fully generic `Zak.Runtime.State`
helpers with no `Actor` type involved) were generalized into
`Engine.Load`, the one module both `Engine.Actor` and `Engine.Scene`
already import without a cycle (`Engine.Actor` imports `Engine.Scene`,
not the reverse) — see `Engine.Scene`'s own `natives` doc.

Unlike `define_actor`/`define_scene`, these *do* need a channel to an
already-running game — a verb calling `say_line` has to make an actor
really talk, not just build and return a table. That channel is
`Zak.Runtime.State.pendingEffects` (see that module's own `Effect` doc):
each native's entire job is appending one `Effect` and returning, still
fully pure, the same shape `Zak.Debug`'s logging natives already use for
`pendingLogs`. Turning a queued `Effect` into a real `Engine.WorldChange`
is `Engine.Load.toWorldChange`'s job, and applying it to a live game is
`Main.elm`'s — never this module's.

Reuses `Engine.Load.readField`/`actorId` to pull plain data out of the
Zak tables a script passes in, rather than reinventing that decode step —
that module's own doc explicitly invites this ("added as something real
needs them").
-}
natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "Actor"
          , NativeNamespace
                (Dict.fromList
                    [ ( "say_line", NativeFunction sayLine )
                    , ( "shut_up", NativeFunction shutUp )
                    , ( "walk_to", NativeFunction walkToNative )
                    , ( "play_animation", NativeFunction playAnimation )
                    , ( "actor_at", NativeFunction actorAtNative )
                    , ( "set_costume", NativeFunction setCostumeNative )
                    , ( "face", NativeFunction faceNative )
                    , ( "set_use_position", NativeFunction setUsePositionNative )
                    , ( "use_position", NativeZakExpr "function(actor): return { x = actor._position.x + actor._use_position.x, y = actor._position.y + actor._use_position.y, direction = actor._use_direction } end" )
                    , ( "stop_walking", NativeFunction stopWalkingNative )
                    , ( "walk_forward", NativeFunction walkForwardNative )
                    , ( "set_hotspot", NativeFunction setHotspotNative )
                    , ( "hide_layer", NativeFunction hideLayerNative )
                    , ( "show_layer", NativeFunction showLayerNative )
                    , ( "use_walkbox_set", NativeFunction useWalkboxSetNative )
                    , ( "walking?", NativeZakExpr "function(actor): return actor._walking? end" )
                    , ( "talking?", NativeZakExpr "function(actor): return actor._talking? end" )
                    , ( "position", NativeZakExpr "function(actor): return actor._position end" )
                    , ( "facing", NativeZakExpr "function(actor): return actor._direction end" )
                    , ( "in_room?", NativeZakExpr "function(actor, room): return actor._room == room._id end" )
                    , ( "select", NativeFunction selectNative )
                    , ( "current", NativeZakExpr "function(): return _current_actor end" )
                    ]
                )
          )
        ]


{-| `Actor.say_line(actor, text)` — queues a `"say_line"` effect naming
`actor`'s id and `text`. `actor` must already be a table with an `id`
field (i.e. one `define_actor` produced) — `Engine.Load.actorId` is what
actually checks this; nothing here inspects the table's shape beyond
that one field. Actor first, matching `Array`/`Table`'s own "structure
first" convention (`Array.get(array, index)`, `Table.set(table, key,
value)`) — this used to cite `String.replace`'s own argument order as
its precedent instead, back when that was `(pattern, replacement, str)`;
`String.replace` itself has since moved to `(string, needle,
replacement)`, so this follows the same, now-consistent reasoning rather
than the string it originally borrowed.
-}
sayLine : State -> List Value -> Result RuntimeError ( Value, State )
sayLine state args =
    case args of
        [ actorValue, VString text ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "say_line" [ VString actorId, VString text ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.shut_up()` — queues a `"shut_up"` effect with no arguments;
stops every actor talking, matching the reference engine's own no-arg
`sayLine()` overload. Not a case of a missing default argument (Zak does
have real default-argument support now, `function(a, b=1): ... end`) —
there's simply no "current actor" concept for a defaulted argument to
resolve to (see `sayLine(text)`'s own gap, below), so this stays its own
function regardless.
-}
shutUp : State -> List Value -> Result RuntimeError ( Value, State )
shutUp state args =
    case args of
        [] ->
            Ok ( VNil, Load.pushEffect "shut_up" [] state )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Actor.walk_to(actor, target)` — queues a `"walk_to"` effect naming
`actor`'s id and the `x`/`y` read off `target`. `target` is a position
table (`{ x = ..., y = ... }`) only for now — `target` as an object or
another actor is designed but not implemented yet (see
`design/Engine Implementation.md`'s own open point on this).

Named `walkToNative`, not `walkTo` — this module's own public
`walkTo : Vec2 -> Vec2 -> Actor -> Actor` (actor movement, above) already
owns that name; the two used to live in separate, same-named-by-coincidence
modules, and merging them into one surfaced the clash. This is the one
rename it took to resolve it, rather than touching the public API's own
name (used throughout the codebase) for an internal Zak-native handler
referenced only once, right below.
-}
walkToNative : State -> List Value -> Result RuntimeError ( Value, State )
walkToNative state args =
    case args of
        [ actorValue, targetValue ] ->
            case ( Load.actorId state actorValue, Load.readField state targetValue "x", Load.readField state targetValue "y" ) of
                ( Just actorId, Just (VNumber x), Just (VNumber y) ) ->
                    Ok ( VNil, Load.pushEffect "walk_to" [ VString actorId, VNumber x, VNumber y ] state )

                _ ->
                    Err (TypeError { expected = "an actor table and a { x, y } table", got = targetValue })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.play_animation(actor, animation, loop=false)` — queues a
`"play_animation"` effect naming `actor`'s id, the raw `animation` name
as given, and whether it loops. Not resolved here -- `animation` is only
matched against the actor's own real costume data (exact name first,
else direction-suffixed, see `resolveAnimationName`) once it's actually
applied, at render time (`Actor.toEntity`), since that's the only place
the costume's own animation list is in scope.

**Unifies what used to be two separate functions**, `play_animation`/
`loop_animation` — `loop` used to have no way to default, since Zak had
no default-argument mechanism at all when this was first split; now
that it does (`function(a, b=1): ... end`, `Zak.Interpreter.
evalDefaultArgs`), one function with an omittable trailing argument is
the natural shape, matching the real reference signature directly
(`playAnimation(actor,animation[,loop])`, `design/Actor Functions.md`).
That said, `loop=false` here isn't literally Zak's own default-argument
syntax — that mechanism only applies to `function(...)` closures
(`VFunction`), evaluated via `evalDefaultArgs` against the closure's own
captured scope. A `NativeFunction` like this one gets no such help from
the interpreter (`Zak.Interpreter.resolveNative`'s `NativeFunction fn ->
( VNative fn, state )` does no arity handling at all before calling
`fn`) — so the *same calling convention* (omit the trailing argument, get
a sensible default) is implemented here by simply accepting both a
2- and 3-element argument list directly, in Elm.
-}
playAnimation : State -> List Value -> Result RuntimeError ( Value, State )
playAnimation state args =
    case args of
        [ actorValue, VString name ] ->
            playAnimationEffect state actorValue name False

        [ actorValue, VString name, VBool loop ] ->
            playAnimationEffect state actorValue name loop

        [ _, VString _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


playAnimationEffect : State -> Value -> String -> Bool -> Result RuntimeError ( Value, State )
playAnimationEffect state actorValue name loop =
    case Load.actorId state actorValue of
        Just actorId ->
            Ok ( VNil, Load.pushEffect "play_animation" [ VString actorId, VString name, VBool loop ] state )

        Nothing ->
            Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })


{-| `Actor.set_costume(actor, costume)` — queues a `"set_costume"` effect
naming `actor`'s id and the new costume name, mirroring `playAnimation`'s
own shape (actor first — a live, verb-execution-time call, matching real
`actorCostume`'s own 3 call sites: swap to a special costume for a
scripted sequence, swap back afterward, both via this same native).
`Main.elm`'s `applyChangesHelp` (`ActorSetCostume`) is what actually sets
`actor.currentCostume`, the same "queue an effect, never touch the game
directly" shape every other native in this section follows.
-}
setCostumeNative : State -> List Value -> Result RuntimeError ( Value, State )
setCostumeNative state args =
    case args of
        [ actorValue, VString name ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "set_costume" [ VString actorId, VString name ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.face(actor, direction)` — queues a `"face"` effect naming
`actor`'s id and the direction name, decoded via `Engine.Direction.
fromString` (see this module's own doc on the real, reusable Direction
encoding this reuses). An instant facing change -- folds together what
DeloresDev's real API splits into two functions, `actorFace` (instant)
and `actorTurnTo` (the same change animated "over 2 frames"): not worth
a new tweening motor for a ~33ms difference, and both are otherwise
identical (see `design/Actor Functions.md`). Also stands in for both
functions' real `pos|object|actor` target forms -- genuinely used in
real content (`actorTurnTo(delores, lenore)`, another actor;
`actorFace(actor, objectUseDir(...))`, an object) but blocked on the
same "how does a native resolve a polymorphic pos\|object\|actor target"
question `walk_to`'s own `target` already has open -- direction-only for
now, the same "smallest real slice" scope `walk_to` itself already
follows.

`Main.elm`'s `applyChangesHelp` (`ActorSetDirection`) is what actually
sets `actor.direction` -- reusing a `WorldChange` that already exists and
is already fully wired, since `Engine.Actor.runScript`'s own "face the
target before running a verb" logic already produces one today; this
native is the first thing that lets a script produce one *directly*.
-}
faceNative : State -> List Value -> Result RuntimeError ( Value, State )
faceNative state args =
    case args of
        [ actorValue, VString dirString ] ->
            case ( Load.actorId state actorValue, Direction.fromString dirString ) of
                ( Just actorId, Just _ ) ->
                    Ok ( VNil, Load.pushEffect "face" [ VString actorId, VString dirString ] state )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = VString dirString })

        [ _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.set_use_position(actor, position, direction)` — queues a
`"use_position"` effect naming `actor`'s id and the real `usePosition`/
`useDirection` pair to set. Both arguments are always required, unlike
the real reference's own `actorUsePos(actor,pos[,facing])` (an optional
trailing `facing`) -- every real call site checked is a 2-arg setter
form, exclusively inside actor-*definition* blocks (`DefineActors.dinky`'s
own `actorUsePos(willie, MainStreet.willieTalkSpot)`-style calls, the
same definition-time-adjacent category `actor_at` already is), and
`design/Actor Functions.md`'s own note settles requiring both: no real
call site ever needed a position-without-a-direction update, and reading
back "whatever direction the actor already has" to fill in an omitted
one needs live actor state a native can't read today (the same
query-function gap `is_actor_in_room`/`actor_position`/etc. are blocked
on) -- sidestepped entirely by not needing it.

`Actor.usePosition`/`.useDirection` are already real `Actor` fields
(`setUsePosition`/`setUseDirection`, used today by `objectActor`'s own
JSON-driven promotion) -- this is the first thing that lets a *costumed*
actor (Delores/Coroner) set them via Zak at all; both stay at `Actor.
make`'s defaults (`Vector2.zero`/`Right`) forever otherwise.

Named with the `set_` prefix (unlike its own original name, bare
`use_position`) to leave that name free for the separate read-only
getter (`natives`, above) -- getter and setter are always two separate
natives in this table, never a single one branching on arg count,
matching `set_costume`/`set_hotspot`/`set_ignores_walkboxes`'s own
already-established naming.
-}
setUsePositionNative : State -> List Value -> Result RuntimeError ( Value, State )
setUsePositionNative state args =
    case args of
        [ actorValue, posValue, VString dirString ] ->
            let
                resolved =
                    Maybe.map3 (\actorId x y -> { actorId = actorId, x = x, y = y })
                        (Load.actorId state actorValue)
                        (numberField state posValue "x")
                        (numberField state posValue "y")
            in
            case ( resolved, Direction.fromString dirString ) of
                ( Just { actorId, x, y }, Just _ ) ->
                    Ok ( VNil, Load.pushEffect "use_position" [ VString actorId, VNumber x, VNumber y, VString dirString ] state )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table and a { x, y } table", got = posValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = VString dirString })

        [ _, _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.stop_walking(actor)` — queues a `"stop_walking"` effect naming
`actor`'s id. `Main.elm`'s own handler just removes the actor's current
`Walking` motor (`stopWalking`, above), the exact mirror of how
`SilenceAllActors` already stops talking via `silence`.
-}
stopWalkingNative : State -> List Value -> Result RuntimeError ( Value, State )
stopWalkingNative state args =
    case args of
        [ actorValue ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "stop_walking" [ VString actorId ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.select(actor)` — establishes `actor` as the live "current
actor" selection, the Zak-settable replacement for what used to be a
hardcoded `heroId` Elm constant. Dual-write, matching
`Engine.Natives.createActor`'s own established shape: (a) binds the whole
table into the reserved `_current_actor` global (`bindReservedGlobal`,
the same heap-frame-`0` write `stampCurrentScene` already does for
`_current_scene` -- so `Actor.current()`/`Actor.current().name`/etc.
resolve immediately, same "whole table, not just an id" convention), and
(b) pushes a `"select_actor"` effect, decoded by
`Engine.Load.toWorldChange` into a `SelectActor` `WorldChange` --
`Main.elm`'s `applyChangesHelp` is what actually lands this onto
`PlayingModel.currentActorId`.
-}
selectNative : State -> List Value -> Result RuntimeError ( Value, State )
selectNative state args =
    case args of
        [ actorValue ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok
                        ( VNil
                        , state
                            |> bindReservedGlobal "_current_actor" actorValue
                            |> Load.pushEffect "select_actor" [ VString actorId ]
                        )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.walk_forward(actor, distance)` — queues a `"walk_forward"`
effect naming `actor`'s id and `distance`. Deliberately carries no
position/direction of its own -- this native only ever sees `actor`'s
static, author-time Zak table (never a live snapshot; see this module's
own doc on the query-state gap), so resolving *where* "forward" actually
points only happens where live actor state genuinely is in scope:
`Main.elm`'s own `ActorWalkForward` case, which reads the actor's current
anchor position and direction, then delegates into the existing
`ActorWalkTo` case to avoid duplicating any walk-start logic.
-}
walkForwardNative : State -> List Value -> Result RuntimeError ( Value, State )
walkForwardNative state args =
    case args of
        [ actorValue, VNumber distance ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "walk_forward" [ VString actorId, VNumber distance ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.actor_at(actor, room, position)` — queues an `"actor_at"`
effect placing `actor` into `room` at `position` (a `{ x = ..., y = ... }`
table, same shape `walk_to`'s own target already uses). Actor-first,
consistent with every other native in this section (`say_line`/
`walk_to`/`play_animation`/`set_costume`) -- this mirrors real
`actorAt(actor, room, x, y)` directly (DeloresDev/TWP both put the actor
first here too), and is a definition-time-adjacent native like
`define_actor`/`create_actor`, not a verb-execution one.

Deliberately just this one real shape -- not the full, polymorphic
`actorAt` both reference engines have (spot lookups, a 2-arg
"reposition within the current room" form, live in-game NPC placement).
This is only what's needed to place a freshly-`create_actor`'d actor
during boot (see `Engine.Boot.attachBehaviors`'s own new drain-and-apply
step) -- the fuller version is separate, deferred work.
-}
actorAtNative : State -> List Value -> Result RuntimeError ( Value, State )
actorAtNative state args =
    case args of
        [ actorValue, roomValue, posValue ] ->
            let
                resolved =
                    Maybe.map4 (\actorId roomId x y -> { actorId = actorId, roomId = roomId, x = x, y = y })
                        (Load.actorId state actorValue)
                        (Load.actorId state roomValue)
                        (numberField state posValue "x")
                        (numberField state posValue "y")
            in
            case resolved of
                Just { actorId, roomId, x, y } ->
                    Ok ( VNil, Load.pushEffect "actor_at" [ VString actorId, VString roomId, VNumber x, VNumber y ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table, a room table, and a { x, y } position table", got = actorValue })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.set_hotspot(actor, top_left, bottom_right)` — queues a
`"set_hotspot"` effect naming `actor`'s id and its clickable region as two
corners (matching the real reference's own `actorHotspot(actor,
point(-18,0), point(18,70))`). Closes a real, live gap: `Actor.hotspot`/
`setHotspot`/`absHotspot` already exist and are load-bearing for click
detection, but only JSON-driven objects (`objectActor`'s own promotion)
ever get a real hotspot stamped -- a Zak-`define_actor`'d actor is stuck
at `Actor.make`'s `hotspot = Geometry.rectZero` (i.e. unclickable)
forever without this. `Engine.Load.toWorldChange` is what actually turns
the two corners into a `Rect`; this native just validates and forwards
them, the same "decode, don't compute" shape `use_position` already
follows for its own position argument.
-}
setHotspotNative : State -> List Value -> Result RuntimeError ( Value, State )
setHotspotNative state args =
    case args of
        [ actorValue, topLeft, bottomRight ] ->
            let
                resolved =
                    Maybe.map5 (\actorId x1 y1 x2 y2 -> { actorId = actorId, x1 = x1, y1 = y1, x2 = x2, y2 = y2 })
                        (Load.actorId state actorValue)
                        (numberField state topLeft "x")
                        (numberField state topLeft "y")
                        (numberField state bottomRight "x")
                        (numberField state bottomRight "y")
            in
            case resolved of
                Just { actorId, x1, y1, x2, y2 } ->
                    Ok ( VNil, Load.pushEffect "set_hotspot" [ VString actorId, VNumber x1, VNumber y1, VNumber x2, VNumber y2 ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table and two { x, y } corner tables", got = topLeft })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.hide_layer(actor, layer, state=true)` / `Actor.show_layer(actor,
layer, state=true)` — real DeloresDev source confirms these are the same
underlying "set this layer's visibility" primitive under two names, not
independent operations: `IdleHelpers.dinky`'s `actorEyesLook` toggles
`eyes_left`/`eyes_right` by flipping the same boolean (`YES`/`NO`) on the
exact same `actorShowLayer(actor, layer, state)` call shape. `whenStateTrue`
is what `state = true` (the default, when the third argument is omitted)
means for *this* native — `True` for `show_layer` (omitted/`true` ->
visible), `False` for `hide_layer` (omitted/`true` -> hidden); an explicit
`state = false` always inverts it. One shared implementation rather than
duplicating the 2-vs-3-argument dispatch twice; `hideLayerNative`/
`showLayerNative` below just partially apply it.

Same `[actor, layer]` / `[actor, layer, state]` dispatch shape
`Actor.play_animation` already established, including its exact
`WrongArgCount { expected = 3, ... }` fallback (the max arity) --
`playAnimation`'s own doc explains why a `NativeFunction` needs this
Elm-side arity handling instead of literal Zak default-argument syntax.

Pushes a `"set_layer_visible"` effect naming `actor`'s id, `layer`, and
the *resolved* `visible` boolean -- `Engine.Load.toWorldChange` and
everything downstream only ever needs the final outcome, not which name
or which direction of `state` produced it.
-}
layerVisibilityNative : Bool -> State -> List Value -> Result RuntimeError ( Value, State )
layerVisibilityNative whenStateTrue state args =
    case args of
        [ actorValue, VString layer ] ->
            layerVisibilityEffect state actorValue layer whenStateTrue

        [ actorValue, VString layer, VBool stateArg ] ->
            layerVisibilityEffect state actorValue layer (stateArg == whenStateTrue)

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, VString _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


layerVisibilityEffect : State -> Value -> String -> Bool -> Result RuntimeError ( Value, State )
layerVisibilityEffect state actorValue layer visible =
    case Load.actorId state actorValue of
        Just actorId ->
            Ok ( VNil, Load.pushEffect "set_layer_visible" [ VString actorId, VString layer, VBool visible ] state )

        Nothing ->
            Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })


hideLayerNative : State -> List Value -> Result RuntimeError ( Value, State )
hideLayerNative =
    layerVisibilityNative False


showLayerNative : State -> List Value -> Result RuntimeError ( Value, State )
showLayerNative =
    layerVisibilityNative True


{-| `Actor.use_walkbox_set(actor, useWalkboxes)` -- real DeloresDev source
is `actorUseWalkboxSet(actor, set)` ("assigns which walkbox set an actor
uses; `0` disables walkboxes"), but every one of its 4 real call sites
(`DefineActors.dinky`) is `actorUseWalkboxSet(actor, NO)` -- no named-set
form appears anywhere in the real corpus. Ships as the plain boolean
real usage actually needs (`useWalkboxes = false` -> `actor.
ignoresWalkboxes = true`) rather than a named-walkbox-set system nothing
calls for -- same "build the shape real usage has, not the shape the
ranking table's own signature implies" precedent every other native this
session shipped already follows.

Pushes the *resolved* `ignoresWalkboxes` boolean, not the raw argument --
`Engine.Load.toWorldChange`/`Engine.Boot.applyBootChange`/`Main.elm` only
ever need the final outcome, same shape `layerVisibilityEffect` already
establishes for `hide_layer`/`show_layer`.
-}
useWalkboxSetNative : State -> List Value -> Result RuntimeError ( Value, State )
useWalkboxSetNative state args =
    case args of
        [ actorValue, VBool useWalkboxes ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "set_ignores_walkboxes" [ VString actorId, VBool (not useWalkboxes) ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


numberField : State -> Value -> String -> Maybe Float
numberField state value fieldName =
    case Load.readField state value fieldName of
        Just (VNumber n) ->
            Just n

        _ ->
            Nothing
