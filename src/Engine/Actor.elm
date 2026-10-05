module Engine.Actor exposing
    ( CostumeAssets
    , absAnchor
    , approach
    , usePlace
    , absHotspot
    , absUsePosition
    , actorZOrder
    , callGlobal
    , costumeName
    , findAt
    , frameIndexAt
    , frameNameAt
    , get
    , getWalking
    , isCloseTo
    , isTalking
    , isWalking
    , layerOffset
    , make
    , natives
    , objectActors
    , objectZOrder
    , placeIntoRoom
    , queryGlobal
    , refreshLiveState
    , renderBalloon
    , renderScale
    , resolveAnimationName
    , restingAnimation
    , stampCurrentScene
    , say
    , talkColor
    , lineDuration
    , setDirection
    , setHotspot
    , setInteractive
    , setLayerVisible
    , setIgnoresWalkboxes
    , setCostume
    , setAnimation
    , setPosition
    , setRoom
    , setState
    , setUseDirection
    , setUsePosition
    , setZakBehavior
    , silence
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
import Engine exposing (Actor, ActorId, CurrentAnimation, Motor(..), Playback(..), SceneId, WorldChange(..))
import Engine.Animation exposing (Animation, Content(..), Layer)
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Load as Load
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (ObjectEntry, Scene)
import Engine.Walkbox as Walkbox exposing (Walkbox)
import Engine.Shaders as Shaders
import Engine.Sprite as Sprite
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Engine.Geometry as Geometry exposing (Rect)
import Engine.Helpers as Helpers
import Html as H exposing (..)
import Html.Attributes as A
import List.Extra
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 exposing (Mat4)
import Set exposing (Set)
import Time exposing (Posix)
import WebGL exposing (Entity)
import WebGL.Texture exposing (Texture)
import Zak.Helpers
import Zak.Internal.Interpreter as Interpreter
import Zak.Internal.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    { actor | position = position }


setUsePosition : Vec2 -> Actor -> Actor
setUsePosition value actor =
    { actor | usePosition = value }


setUseDirection : Direction -> Actor -> Actor
setUseDirection value actor =
    { actor | useDirection = value }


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


{-| Attaches the Zak table `define_actor`/`define_object` returned for
this actor -- what a click hands to `_on_object_clicked` and the verb
pop-up, and what hover text is built from. `Nothing` (every actor's
default, see `make`) means no Zak behavior at all: no hover text, no
pop-up, and a left click just gets "Nothing happens."
(`Main.clickedOutsideMenu`).
-}
setZakBehavior : Value -> Actor -> Actor
setZakBehavior value actor =
    { actor | zakBehavior = Just value }


{-| Replaces what the actor shows. An actor with no render data
(`animation = Nothing`: a trigger, a spot, a hotspot-only object) has
nothing to play it on, so it stays as it is.
-}
setAnimation : String -> Playback -> Actor -> Actor
setAnimation name playback actor =
    { actor | animation = Maybe.map (\_ -> { name = name, playback = playback }) actor.animation }


{-| DeloresDev's `objectState`: records `state` and shows the animation
of the same name (`setAnimation`, so an actor with no render data only
gets the label). `Settled` for its `INSTANT` form.

`"gone"` (`GONE` in `Game/Helpers.zak`) also makes the object
non-interactive, as in DeloresDev and TWP ("Once an object is set to
GONE, if you want to make it visible and touchable again, you have to
set both", `engines/twp/objlib.cpp`). One-way: another state doesn't
make it interactive again, `Actor.set_interactive` does.
-}
setState : String -> Playback -> Actor -> Actor
setState state playback actor =
    { actor
        | state = Just state
        , interactive = actor.interactive && state /= "gone"
    }
        |> setAnimation state playback


{-| A looping animation on the shared wall clock (the epoch), the way
idle and walk cycles have always run: every actor's cycle stays in step
with the frame time alone, whenever it started.
-}
looping : Playback
looping =
    Playing { startTime = Time.millisToPosix 0, loop = True }


{-| What an object shows before anything plays on it: DeloresDev's
"`default` animation, else the first one", held `Settled` (its resting
frame, the last one, as `objectState(obj, state, INSTANT)` does on room
entry), or `looping` when the animation is authored to loop (hot dogs,
fireballs). `Nothing` for an object with no animations at all.
-}
restingAnimation : List Animation -> Maybe CurrentAnimation
restingAnimation animations =
    let
        resting =
            case List.filter (\animation -> animation.name == "default") animations of
                animation :: _ ->
                    Just animation

                [] ->
                    List.head animations
    in
    resting
        |> Maybe.map
            (\animation ->
                { name = animation.name
                , playback =
                    if animation.loop then
                        looping

                    else
                        Settled
                }
            )


{-| How long a line stays up, in seconds: TWP's `TalkingBase::setDuration`,

    (sayLineBaseTime + sayLineCharTime * characters) / (0.2 + sayLineSpeed)

with its constants (1.5 s, 0.025 s, speed 0.5) and its 0.2 s minimum,
which the base time alone already exceeds. So a line takes about 2.1 s
plus 36 ms per character.

TWP also scales time by ScummVM's own `talkspeed` setting, (60 + 1) / 60
at its default, which is left out. It counts bytes, so a non-ASCII
character counts as more than one there; here every character counts as
one.

-}
lineDuration : String -> Float
lineDuration text =
    let
        sayLineBaseTime =
            1.5

        sayLineCharTime =
            0.025

        sayLineMinTime =
            0.2

        sayLineSpeed =
            0.5
    in
    max sayLineMinTime ((sayLineBaseTime + sayLineCharTime * toFloat (String.length text)) / (0.2 + sayLineSpeed))


{-| Starts the actor saying `text`, then each of `queued` in turn, in
`color` (`talkColor`), replacing whatever it was saying before, queued
lines included (TWP's `Talking::disable` clears them too).
-}
say : Color -> String -> List String -> Actor -> Actor
say color text queued actor =
    replaceMotor (Talking (talkingData color text queued)) actor


talkingData : Color -> String -> List String -> Engine.TalkingData
talkingData color text queued =
    { text = text
    , timeout = lineDuration text
    , queued = queued
    , color = color
    }


{-| The color an actor's lines are drawn in: its table's `talk_color`, a
`"#rrggbb"` or `"#rrggbbaa"` string, or white without one -- DeloresDev's
`base_actor.talkColor()` (`ActorHelpers.dinky`), which `_startSayline`
asks each time a line starts.
-}
talkColor : State -> Actor -> Color
talkColor state actor =
    case actor.zakBehavior |> Maybe.andThen (\table -> Load.readField state table "talk_color") of
        Just (VString color) ->
            Helpers.stringToColor color

        _ ->
            Color.white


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
    if isWalking actor then
        removeWalking actor |> setAnimation "stand" looping

    else
        actor


removeWalking : Actor -> Actor
removeWalking actor =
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

Allocates the objects' ids: `nextId` onward, in file order, returning the
next free id so the caller can number every room's objects in one run
(from `Engine.firstObjectId`, as TWP's `newObjId`). Names repeat across
rooms (`star1`, `streetLight1`, ...); ids don't.
-}
objectActors : ActorId -> Scene -> ( Dict ActorId Actor, ActorId )
objectActors nextId scene =
    ( scene.objects
        |> List.indexedMap (\index object -> objectActor (nextId + index) scene.id object)
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList
    , nextId + List.length scene.objects
    )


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
objectActor : ActorId -> SceneId -> ObjectEntry -> Actor
objectActor id roomId object =
    make id object.name
        |> setPosition object.position
        |> setRoom roomId
        |> setInteractive (object.kind == Scene.Default)
        |> setHotspot (Maybe.withDefault Geometry.rectZero object.hotspot)
        |> setUsePosition (Maybe.withDefault Vector2.zero object.usePosition)
        |> setUseDirection (Maybe.withDefault Right object.useDirection)
        |> setZOrder (Maybe.withDefault (objectZOrder 0) (Maybe.map objectZOrder object.zOrder))
        |> (\actor -> { actor | animation = restingAnimation object.animations })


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
against `sourceSize / 2`: `Engine.Sprite.toEntity` already centers a rendered frame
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
    , animation = Just { name = "stand", playback = looping }
    , state = Nothing
    , currentCostume = Nothing
    , costumeSize = Nothing
    , zOrder = objectZOrder 0
    , hiddenLayers = Set.empty
    , ignoresWalkboxes = False
    , useLighting = Engine.isCharacter id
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
ordinary top-level `let`s land in (`Zak.Internal.Interpreter.include`'s own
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


{-| `callGlobal`'s read-only sibling: calls a Zak global and hands back its
**return value** (which `callGlobal`/`callVerb` throw away), for queries
like `Game/SystemHelpers.zak`'s `_create_hover_name` -- whose answer is a
string, not a batch of `WorldChange`s. The caller decides what to keep
of the returned `State`; for hover, only the `Log`s it queued.

Unlike `callGlobal`, no `refreshLiveState`/`stampCurrentScene` first:
queries like hover run on every mouse move and only read script-owned
fields (`name`, `verb_*`, `*_desc`), not the engine-stamped `_position`/
`_scene`/... ones, so the stamping would be pure cost.
-}
queryGlobal : String -> List Value -> State -> Result String ( Value, State )
queryGlobal name args state =
    case Dict.get state.globalFrameId state.heap |> Maybe.andThen (Dict.get name) of
        Just fnValue ->
            Interpreter.call state fnValue args
                |> Result.mapError
                    (\error ->
                        case error of
                            Interpreter.RuntimeError runtimeError ->
                                "Zak error in " ++ name ++ ": " ++ Zak.Helpers.describeRuntimeErrorAt runtimeError

                            Interpreter.SyntaxError _ ->
                                "Zak error in " ++ name ++ ": " ++ Zak.Helpers.formatError "" error
                    )

        Nothing ->
            Err ("Undefined Zak global: " ++ name)


{-| Stamps a live snapshot of every actor's own position/room/motor/
direction state directly onto its `zakBehavior` table -- the "query
gap" fix: a `NativeFunction` only ever receives `Zak.Internal.Runtime.State`
(deliberately game-agnostic) and `args`, never this live `Dict ActorId
Actor`, so this is the one moment that live data can reach a table a
script can later just read with plain dot-access (`Actor.is_walking`/
`Actor.is_talking`/`Actor.position`/`Actor.facing`/`Actor.is_in_scene`,
`natives` below -- all pure Zak source once these fields exist, no new
native code needed for them at all).

Reserved, underscore-prefixed field names (`_position`/`_scene`/
`_is_walking`/`_is_talking`/`_direction`/`_use_position`/`_use_direction`/
`_is_interactive`), matching this module's own established "semi-private"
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
needing the same anchor correction. `_is_interactive` mirrors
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
actor per *frame*, forever, since neither `Zak.Internal.Runtime` nor
`Zak.Internal.Interpreter` has any heap garbage collection at all. Reusing the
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
                        |> Dict.insert "_scene" (actor.roomId |> Maybe.map Load.idValue |> Maybe.withDefault VNil)
                        |> Dict.insert "_is_walking" (VBool (isWalking actor))
                        |> Dict.insert "_is_talking" (VBool (isTalking actor))
                        |> Dict.insert "_direction" (VString (Direction.name actor.direction))
                        |> Dict.insert "_use_position" useValue
                        |> Dict.insert "_use_direction" (VString (Direction.name actor.useDirection))
                        |> Dict.insert "_is_interactive" (VBool actor.interactive)
                        |> Dict.insert "_state" (actor.state |> Maybe.map VString |> Maybe.withDefault VNil)
            in
            { state2 | heap = Dict.insert id stamped state2.heap }

        _ ->
            state


{-| Stamps `scene`'s own `zakBehavior` value onto a reserved global name,
`_current_scene` -- the same "live snapshot a `NativeFunction` otherwise
has no access to" fix `stampActor`/`refreshLiveState` already are, one
level up: a scene isn't an actor's own table, it's the *current room
itself*, so this writes into the global scope frame directly (heap id
`0` -- confirmed via `Zak.Internal.Runtime.Env`/`Heap`: a scope frame's own heap
id doubles as its key in `Heap = Dict Int (Dict String Value)`, and the
outermost/global scope is always frame `0`) rather than some specific
table's own cell. `VNil` for a scene with no `zakBehavior` at all
(shouldn't happen for any real, `define_scene`d room, but no different a
fallback than `stampActor`'s own implicit "nothing to stamp" case).

Leading-underscore name, not bare `current_scene` -- Zak code reads this
through `Scene.current()` (this module's own `natives`), not by naming
the reserved global directly, matching the same "semi-private" convention
`_id`/`_x`/`_is_walking`/`_current_actor` already use.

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
`Zak.Internal.Interpreter.initialWorld`'s own fixed root scope) -- shared by
`stampCurrentScene` and `selectNative`, the two reserved-global writers
that specifically need a `NativeZakExpr` getter (`Scene.current()`/
`Actor.current()`) to be able to read them back. Frame `0` specifically,
not `state.globalFrameId` (the *child* frame `Zak.Internal.Runtime.bindGlobal`
targets for `Delores`/`Diner`-style ordinary globals) -- see
`currentActorId`'s own doc for why a parent frame's own natives can never
see into a child frame, which is exactly why this can't reuse
`Zak.Internal.Runtime.bindGlobal` as-is.
-}
bindReservedGlobal : String -> Value -> State -> State
bindReservedGlobal name value state =
    { state | heap = Dict.update 0 (Maybe.map (Dict.insert name value)) state.heap }


{-| Calls an already-resolved Zak verb function and drains whatever
effects it queued immediately — not on the next `tickZak` frame, since
the whole point of dispatching a verb is for its own visible effect to
show up the same click it fires. A `RuntimeError` (including
`SuspendedNotAllowed`, if the verb body tries to suspend directly instead
of wrapping itself in `Thread.start(...)`) becomes a `ScriptError`,
leaving `zakState` as it was *before* this call — `Result Error ( Value,
State )` carries no `State` at all on its `Err` arm, so any effects
queued before the failure are lost the same way any other
`Zak.Internal.Interpreter.runIncremental` caller already loses them; not a new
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


{-| The actor's speech balloon, centered just above its hotspot
(`absHotspot`): this gives the middle of the hotspot's top edge, in screen
pixels, and `.balloon`'s CSS sits the balloon on that point.

`sceneScaling` is the current room's own pixels-per-unit factor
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

                hotspot =
                    absHotspot actor

                -- The middle of the hotspot's top edge: `.balloon` sits
                -- on it, centered.
                position =
                    vec2 (hotspot.x + hotspot.width / 2) hotspot.y

                p =
                    Vector2.sub position translation
                        |> Vector2.scale sceneScaling
            in
            H.div
                [ A.class "balloon"
                , A.style "top" (String.fromFloat p.y ++ "px")
                , A.style "left" (String.fromFloat p.x ++ "px")
                ]
                [ H.div
                    [ A.class "balloon__content"
                    , A.style "color" (Color.toCssString data.color)
                    ]
                    [ H.text (actorName ++ data.text) ]
                ]

        Nothing ->
            H.text ""



-- COSTUME


{-| An actor's own costume name -- `actor.currentCostume` (an explicit
runtime override, set by `Actor.set_costume`/`setCostume`) if one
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
application (`Main.elm`'s `applyChangesHelp`, `ActorSetCostume`).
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
with `flip = True` (`Engine.Sprite.toEntity`'s own `flip` parameter mirrors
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


{-| The one additional layer composited on top of the base head layer
(`head1`) --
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


{-| Which frame of `frames` is current: the arithmetic `toEntity` uses for
a `Frames` animation and for each layer of a `Layers` one. See
`frameIndexAt` for the rules.
-}
frameNameAt : Posix -> Playback -> Bool -> Maybe Int -> List String -> Maybe String
frameNameAt time playback authoredLoop fps frames =
    frameIndexAt time playback authoredLoop fps (List.length frames)
        |> Maybe.andThen (\index -> frames |> List.drop index |> List.head)


{-| The index of the current frame, out of `frameCount` (`Nothing` when
there are none). The index, not just the name, since a layer's per-frame
`offsets` line up with it (`layerOffset`).

  - `Settled` is the last frame (DeloresDev's `INSTANT`).
  - `Playing` counts frames from `startTime`. Looping wraps (`modBy`),
    otherwise it holds the last frame once played through. The effective
    loop is `loop || authoredLoop`, the TWP rule (`engines/twp/
    scenegraph.cpp:344`, `Anim::setAnim`: `_loop = loop || anim->loop;`):
    a script can add a loop, never suppress an authored one.

-}
frameIndexAt : Posix -> Playback -> Bool -> Maybe Int -> Int -> Maybe Int
frameIndexAt time playback authoredLoop fps frameCount =
    if frameCount <= 0 then
        Nothing

    else
        let
            fpsValue =
                fps
                    |> Maybe.map toFloat
                    |> Maybe.withDefault defaultAnimationFps

            frameDuration =
                round (1000 / fpsValue)
        in
        Just
            (case playback of
                Settled ->
                    frameCount - 1

                Playing { startTime, loop } ->
                    let
                        rawIndex =
                            (Time.posixToMillis time - Time.posixToMillis startTime) // frameDuration
                    in
                    if loop || authoredLoop then
                        modBy frameCount rawIndex

                    else
                        clamp 0 (frameCount - 1) rawIndex
            )


{-| How far a layer's frame `index` is moved from the actor's position, in
room space: its `offsets[index]` (none past the end of the list), as TWP's
`Anim::update` applies it (`engines/twp/scenegraph.cpp:387-392`), with the
x mirrored when the actor faces left, like the sprite itself. The data is
already top-down (`scripts/convert_animation.py` flips DeloresDev's y-up
offsets once). Applied before scaling, so the offset shrinks with the
actor.
-}
layerOffset : Direction -> Int -> Layer -> Vec2
layerOffset direction index layer =
    case layer.offsets |> List.drop index |> List.head of
        Just offset ->
            if direction == Left then
                vec2 -offset.x offset.y

            else
                offset

        Nothing ->
            Vector2.zero


{-| Which of a layered animation's own layers should draw this frame,
paired with each one's own original index (needed for z-order --
`toEntity` -- and stable regardless of how many layers end up
filtered out here). A layer draws unless it's named in `actor.
hiddenLayers` -- `Actor.hide_layer`/`Actor.show_layer`'s whole reason to
exist -- with one surviving special case: `blinkLayerName` additionally
needs its own existing timing gate (a real, scripted idle behavior in
DeloresDev, `watchBlink` -- not something author-controlled visibility
alone should govern). Every other layer only ever depends on
`hiddenLayers`.

Pure and `SpriteSheet`/WebGL-free on purpose, unlike `toEntity`
itself -- direct unit tests can hand this hand-built layers and an
`Actor` without needing a real texture/sprite sheet at all.
-}
visibleLayers : Posix -> Actor -> List Layer -> List ( Int, Layer )
visibleLayers time actor layers =
    layers
        |> List.indexedMap Tuple.pair
        |> List.filter
            (\( _, layer ) ->
                not (Set.member layer.name actor.hiddenLayers)
                    && (layer.name /= blinkLayerName || (isBlinking time && Maybe.map .name actor.animation == Just "stand"))
            )


{-| An actor's own animation bundle for this frame: the animation list it
draws from, and the sprite sheet/texture its frames crop from.
`Main.elm`'s job is resolving which of the two sources (a character's
costume, `Animation/<Name>.json`, or a room object's own
`ObjectEntry.animations`) applies for a given actor; this type is
deliberately source-agnostic, just "whatever ended up resolving."
-}
type alias CostumeAssets =
    { animations : List Animation
    , spriteSheet : SpriteSheet
    , texture : Texture
    }


{-| The scale an actor is drawn at, given the room's scale curve at its
feet (`scale`, resolved by `Main.elm`'s `actorEntities`): only characters
follow the curve, as in TWP, where the scaling belongs to the actor's own
node (`ActorNode::getScale`, `engines/twp/scenegraph.cpp`). Room objects
always draw at 1, whatever their animations look like.
-}
renderScale : Float -> Actor -> Float
renderScale scale actor =
    if Engine.isCharacter actor.id then
        scale

    else
        1


{-| An actor's own entities for this frame, one path for every actor:

  - the animation named by `actor.animation` is looked up in
    `costumeAssets.animations`, exact name first, else with the facing
    suffix (`resolveAnimationName`);
  - its `content` says which frames to draw: a `Frames` animation is one
    sprite at `actor.zOrder`; a `Layers` one is a sprite per visible layer
    (`visibleLayers`: `actor.hiddenLayers`, the blink), at
    `actor.zOrder + index`, each moved by its frame's own offset
    (`layerOffset`);
  - every sprite shares the same placement: flipped when the actor faces
    left (`poseSuffix`; room objects always face right), and scaled by
    `renderScale` around `pivot`.

`[]` for an actor with no render data (`actor.animation` is `Nothing`), or
when the resolved name doesn't match a real animation or frame.

`scale` is the room's scale curve at the actor's feet (`Main.elm`'s
`actorEntities`, `Engine.Scene.scaleAt`), and `pivot` the point it scales
around: the anchor-adjusted "feet" (`Actor.absAnchor`), not
`actor.position`, the sprite's own center, or a scaled actor's feet
visibly detach from the ground (see `Engine.Sprite.toEntity`).
-}
toEntity : Mat4 -> Vec2 -> Color -> Posix -> CostumeAssets -> Float -> Vec2 -> Actor -> List ( Int, Entity )
toEntity projectionMatrix camera ambientColor time costumeAssets scale pivot actor =
    case actor.animation of
        Nothing ->
            -- No render data (a trigger, a spot, a hotspot-only object).
            []

        Just current ->
            let
                ( _, flip ) =
                    poseSuffix actor.direction

                animationName_ =
                    resolveAnimationName costumeAssets.animations actor.direction current.name

                sprite zOrder position frameName =
                    SpriteSheet.frame frameName costumeAssets.spriteSheet
                        |> Maybe.map
                            (\geometry ->
                                ( zOrder
                                , Sprite.toEntity projectionMatrix camera ambientColor costumeAssets.texture position pivot (renderScale scale actor) flip geometry
                                )
                            )

                layerSprite animation ( index, layer ) =
                    frameIndexAt time current.playback animation.loop layer.fps (List.length layer.frames)
                        |> Maybe.andThen
                            (\frameIndex ->
                                layer.frames
                                    |> List.drop frameIndex
                                    |> List.head
                                    |> Maybe.andThen (sprite (actor.zOrder + index) (Vector2.add actor.position (layerOffset actor.direction frameIndex layer)))
                            )

                entities animation =
                    case animation.content of
                        Frames frames ->
                            frameNameAt time current.playback animation.loop animation.fps frames
                                |> Maybe.andThen (sprite actor.zOrder actor.position)
                                |> Maybe.map List.singleton
                                |> Maybe.withDefault []

                        Layers layers ->
                            visibleLayers time actor layers
                                |> List.filterMap (layerSprite animation)
            in
            costumeAssets.animations
                |> List.filter (\animation -> animation.name == animationName_)
                |> List.head
                |> Maybe.map entities
                |> Maybe.withDefault []



-- QUERY/GET


{-| The frontmost interactive actor whose hotspot contains `point`, never
`currentActorId` itself -- what the cursor hovers and a click targets.

Ported from `engines/twp`'s `objsAt`/`GetByZOrder` (`twp.cpp`): skip the
current actor, keep the hits, pick the one drawn in front. "In front" is
the same key rendering sorts by (`actor.zOrder`, highest drawn last, see
`objectZOrder`/`actorZOrder`), so a character standing in front of an
object wins over it, as with TWP's actor zsort being its y
(`ActorNode::getZSort`, `scenegraph.cpp`). On an equal `zOrder` the
higher id wins: TWP's `<=` keeps the later-iterated object, and ids
follow the room JSON's order.

Hotspots genuinely overlap in real rooms (Diner's `hotDog1` over
`fireballsObject`, Bank's `bankKey` over `bankKeyHolder`), so the order
matters.
-}
findAt : Maybe ActorId -> Vec2 -> List Actor -> Maybe Actor
findAt currentActorId point actors =
    actors
        |> List.filter
            (\actor ->
                (Just actor.id /= currentActorId)
                    && actor.interactive
                    && Geometry.isPointInside point (absHotspot actor)
            )
        |> List.Extra.maximumBy (\actor -> ( actor.zOrder, actor.id ))


get : ActorId -> Dict ActorId Actor -> Maybe Actor
get id actors =
    Dict.get id actors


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
pathfinding behavior, a real regression risk this rule avoids.

Plays `"walk"` once a real walk starts, replacing whatever was shown (a
real walk always wins over a played gesture); arriving plays `"stand"`
again (`updateWalking`, `stopWalking`). `sourceSize` is the actor's own rendered costume size
(pixels), see `anchorOffset`'s own doc -- needed both for the anchor point
pathfinding itself is queried with, and to convert each returned anchor-
space waypoint back into `actor.position`-space (what `WalkingData.target`/
`remaining` are actually compared against every tick, same convention
this function always used).

Already exactly at the (possibly walkbox-clamped) target -- `findPath`
returns `[]` -- stops any in-progress walk rather than leaving a stale one
running (a fresh `walkTo` call always asserts control over movement, even
a degenerate one), and touches nothing else but `facing`.

`facing`, if any, is the direction the actor turns to once the walk ends
(`updateWalking`) -- or right away, when there's no walk to make (TWP's
`WalkTo` applies its `_facing` on arrival either way).
-}
walkTo : Vec2 -> List Walkbox -> Vec2 -> Maybe Direction -> Actor -> Actor
walkTo sourceSize walkboxes target facing actor =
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
    case List.map toPosition anchorPath |> dropReached actor.position of
        [] ->
            stopWalking actor |> faceIfAny facing

        firstLeg :: remaining ->
            { actor | direction = Vector2.toDirection (Vector2.direction firstLeg actor.position) }
                |> setAnimation "walk" looping
                |> replaceMotor (Walking { target = firstLeg, remaining = remaining, facing = facing })


{-| Where an actor whose feet are at `walkerFeet` walks to reach `target`
(whose costume is `targetSize`), and which way it then faces -- TWP's
`Object::walk(actor, obj)` (`engines/twp/object.cpp`):

  - an object (or spot): its use position (`absAnchor` plus
    `usePosition`, what `Actor.use_position` reads), facing its use
    direction;
  - a character: its feet, but stopped short of them on the side the
    walker comes from -- 30 px sideways, 15 px above or below -- facing
    it. The side comes from the angle between the two, in TWP's own
    sectors (`angleToFacing`). Already on top of it (within 1 px), the
    walker goes to its feet and keeps its own facing.

One deliberate difference: TWP stops short sideways but, by the sign of
its y offset, goes 15 px *past* the character when approaching from
above or below. Here it stops short on both axes.
-}
approach : Vec2 -> Vec2 -> Actor -> { position : Vec2, facing : Maybe Direction }
approach walkerFeet targetSize target =
    let
        feet =
            absAnchor targetSize target
    in
    if Engine.isCharacter target.id then
        let
            dx =
                feet.x - walkerFeet.x

            -- TWP's y points up; ours points down.
            dyUp =
                walkerFeet.y - feet.y
        in
        if abs dx > 1 || abs dyUp > 1 then
            let
                degrees =
                    atan2 dyUp dx * 180 / pi

                side =
                    angleToFacing
                        (if degrees < 0 then
                            degrees + 360

                         else
                            degrees
                        )

                stopShort =
                    case side of
                        Right ->
                            vec2 -approachDistance.x 0

                        Left ->
                            vec2 approachDistance.x 0

                        Back ->
                            vec2 0 approachDistance.y

                        Front ->
                            vec2 0 -approachDistance.y
            in
            { position = Vector2.add feet stopShort, facing = Just side }

        else
            { position = feet, facing = Nothing }

    else
        let
            use =
                usePlace targetSize target
        in
        { position = use.position, facing = Just use.facing }


{-| Where an actor goes to use `target`, and which way it then faces: its
anchor plus its use position, and its use direction. Where `walk_to`
takes an actor to an object, and where `place_at` puts one at a spot
(TWP's `actorAt(actor, spot)`: the spot's position plus its use position,
facing its use direction).
-}
usePlace : Vec2 -> Actor -> { position : Vec2, facing : Direction }
usePlace targetSize target =
    { position = Vector2.add (absAnchor targetSize target) target.usePosition
    , facing = target.useDirection
    }


{-| How far short of a character `approach` stops: TWP's `minDistX` and
`minDistY`.
-}
approachDistance : Vec2
approachDistance =
    vec2 30 15


{-| TWP's `angleToFacing`: the direction of travel for an angle in degrees
(0 is right, counterclockwise, y up). Its sectors aren't quite even --
left is 135..215, front 215..305 -- kept as they are.
-}
angleToFacing : Float -> Direction
angleToFacing degrees =
    if degrees < 45 then
        Right

    else if degrees < 135 then
        Back

    else if degrees < 215 then
        Left

    else if degrees < 305 then
        Front

    else
        Right


{-| The waypoints left once those the actor already stands on (closer
than `arrivalDistance`) are dropped -- a walk to where it already is
makes no walk at all, rather than a zero-length leg turning it toward
nowhere for a frame.
-}
dropReached : Vec2 -> List Vec2 -> List Vec2
dropReached position waypoints =
    case waypoints of
        next :: rest ->
            if Vector2.distance next position < arrivalDistance then
                dropReached position rest

            else
                waypoints

        [] ->
            []


faceIfAny : Maybe Direction -> Actor -> Actor
faceIfAny facing actor =
    case facing of
        Just direction ->
            { actor | direction = direction }

        Nothing ->
            actor


{-| Advances every time-based motor by `dt`. The returned `Bool` is `True`
exactly on the tick a `Walking` motor completes -- `Main.elm`'s per-tick
actor-update loop uses it to know when to call the Zak-side
`_on_actor_arrived` (`Game/SystemHelpers.zak`, via `Actor.callGlobal`),
which is what actually resolves whatever verb call this actor might have
deferred until arriving (`self._exec`, entirely Zak-side state now --
see that function's own doc). `Talking`'s own completion needs no
equivalent signal -- nothing external depends on it; waiting on a
balloon's own duration is a script's explicit choice (`Thread.wait_for`
plus a `is_talking` poll), not something this engine derives from actor
motors itself.
-}
update : Float -> Actor -> ( Bool, Actor )
update dt actor =
    let
        ( arrived, actor1 ) =
            updateWalking dt actor
    in
    ( arrived, updateTalking dt actor1 )


{-| One frame of a walk, as TWP's `WalkTo::onUpdate` (`engines/twp/
motor.cpp`): the actor moves toward the leg's `target` at `walkSpeed`, but
never past it -- a step that would reach it lands exactly on it instead.
On the target, the next waypoint in `remaining` starts a new leg (the
actor turning toward it, as `walkTo` does for the first one); with none
left the walk ends, the actor turns to `facing` if there is one, and it
reports `True` (`update`'s own doc). So a walk
always ends exactly on its target, whatever the frame rate.
-}
updateWalking : Float -> Actor -> ( Bool, Actor )
updateWalking dt actor =
    case getWalking actor of
        Just data ->
            let
                toTarget =
                    Vector2.sub data.target actor.position

                distance =
                    Vector2.length toTarget

                step =
                    Vector2.length (Vector2.scale dt (Vector2.mul walkSpeed (Vector2.normalize toTarget)))
            in
            if distance <= step || distance < arrivalDistance then
                let
                    onTarget =
                        { actor | position = data.target }
                in
                case data.remaining of
                    next :: rest ->
                        ( False
                        , { onTarget | direction = Vector2.toDirection (Vector2.direction next data.target) }
                            |> replaceMotor (Walking { data | target = next, remaining = rest })
                        )

                    [] ->
                        ( True
                        , removeMotor (Walking data) onTarget
                            |> setAnimation "stand" looping
                            |> faceIfAny data.facing
                        )

            else
                ( False, { actor | position = Vector2.add actor.position (Vector2.scale (step / distance) toTarget) } )

        Nothing ->
            ( False, actor )


{-| Closer than this (room pixels) counts as on the target: TWP's own
`d < 1.0`.
-}
arrivalDistance : Float
arrivalDistance =
    1


updateTalking : Float -> Actor -> Actor
updateTalking dt actor =
    case getTalking actor of
        Just data ->
            if data.timeout > 0 then
                replaceMotor (Talking { data | timeout = data.timeout - dt }) actor

            else
                case data.queued of
                    next :: rest ->
                        replaceMotor (Talking (talkingData data.color next rest)) actor

                    [] ->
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
`Zak.Internal.Interpreter.call`, which takes no natives argument at all — it just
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
Named to match the `Thread` ↔ `Zak.Internal.Library.Thread` naming precedent: `natives`
mirrors the Zak-visible namespaces it feeds, 1:1 — this used to be its
own separate Elm module (`Engine.Actor`, before this file absorbed the
actor-record helpers above) for exactly that reason; kept as its own
clearly separate section now instead, same reasoning, one file. `Scene.*`
(`enter_from`/`current`/`transition`) used to live here too — moved out
to `Engine.Scene` once `pushEffect`/`currentActorId` (the only things
those natives actually needed, both fully generic `Zak.Internal.Runtime.State`
helpers with no `Actor` type involved) were generalized into
`Engine.Load`, the one module both `Engine.Actor` and `Engine.Scene`
already import without a cycle (`Engine.Actor` imports `Engine.Scene`,
not the reverse) — see `Engine.Scene`'s own `natives` doc.

Unlike `define_actor`/`define_scene`, these *do* need a channel to an
already-running game — a verb calling `say_line` has to make an actor
really talk, not just build and return a table. That channel is
`Zak.Internal.Runtime.State.pendingEffects` (see that module's own `Effect` doc):
each native's entire job is appending one `Effect` and returning, still
fully pure, the same queue `Zak.Internal.Library.Debug`'s logging natives append their
`Log`s to. Turning a queued `Effect` into a real `Engine.WorldChange`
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
                    , ( "set_state", NativeFunction setStateNative )
                    , ( "state", NativeZakExpr "function(object): return Table.get_default(object, \"_state\", nil) end" )
                    , ( "place_at", NativeFunction placeAtNative )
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
                    , ( "set_interactive", NativeFunction setInteractiveNative )
                    , ( "is_interactive", NativeZakExpr "function(object): return object._is_interactive end" )
                    , ( "is_walking", NativeZakExpr "function(actor): return actor._is_walking end" )
                    , ( "is_talking", NativeZakExpr "function(actor): return actor._is_talking end" )
                    , ( "position", NativeZakExpr "function(actor): return actor._position end" )
                    , ( "facing", NativeZakExpr "function(actor): return actor._direction end" )
                    , ( "is_in_scene", NativeZakExpr "function(actor, room): return actor._scene == room._id end" )
                    , ( "select", NativeFunction selectNative )
                    , ( "current", NativeZakExpr "function(): return _current_actor end" )
                    ]
                )
          )
        ]


{-| `Actor.say_line(actor, line, ...)` — queues a `"say_line"` effect naming
`actor`'s id and its lines, said one after the other (TWP's
`sayLine(actor, text, ...)`). A `nil` line is skipped, as DeloresDev's
`sayLine` does, and with no lines left nothing is queued. `actor` must
already be a table with an `id` field (i.e. one `define_actor` produced) —
`Engine.Load.actorId` is what actually checks this; nothing here inspects
the table's shape beyond that one field. Actor first, matching
`Array`/`Table`'s own "structure first" convention (`Array.get(array,
index)`, `Table.set(table, key, value)`).
-}
sayLine : State -> List Value -> Result RuntimeError ( Value, State )
sayLine state args =
    case args of
        actorValue :: ((_ :: _) as lineValues) ->
            case ( Load.actorId state actorValue, sayLineTexts lineValues ) of
                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( Just _, Err other ) ->
                    Err (TypeError { expected = "String or nil", got = other })

                ( Just _, Ok [] ) ->
                    Ok ( VNil, state )

                ( Just actorId, Ok texts ) ->
                    Ok ( VNil, Load.pushEffect "say_line" (Load.idValue actorId :: List.map VString texts) state )

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `say_line`'s lines with the `nil`s dropped, or the first value that is
neither a string nor `nil`.
-}
sayLineTexts : List Value -> Result Value (List String)
sayLineTexts values =
    List.foldr
        (\value result ->
            case value of
                VString text ->
                    Result.map ((::) text) result

                VNil ->
                    result

                other ->
                    Err other
        )
        (Ok [])
        values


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


{-| `Actor.walk_to(actor, target[, direction])`, DeloresDev's
`actorWalkTo(actor, pos|object|actor[, dir])`:

  - `target` an object or another actor (any table with an `_id`): queues
    `"walk_to_object"` with both ids. Where that is -- the object's use
    position, or just short of the actor -- is decided when it's applied,
    from the live actors (`approach`), not here: this only sees the
    scripts' copy of their state.
  - `target` a position (`{ x, y }`): queues `"walk_to_position"`, with
    `direction` (`"Front"`/`"Right"`/`"Back"`/`"Left"`, as `Actor.face`
    takes) for the actor to turn to on arrival, if given.

`direction` only goes with a position: walking to an object already ends
facing the way the object says (as in TWP, whose `actorWalkTo` takes no
direction with an object either).

Named `walkToNative`, not `walkTo` -- this module's `walkTo` (actor
movement, above) already owns that name.
-}
walkToNative : State -> List Value -> Result RuntimeError ( Value, State )
walkToNative state args =
    case args of
        [ actorValue, targetValue ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    case Load.actorId state targetValue of
                        Just targetId ->
                            Ok ( VNil, Load.pushEffect "walk_to_object" [ Load.idValue actorId, Load.idValue targetId ] state )

                        Nothing ->
                            walkToPositionEffect state actorId targetValue []

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ actorValue, targetValue, VString dirString ] ->
            case ( Load.actorId state actorValue, Direction.fromString dirString ) of
                ( Just actorId, Just _ ) ->
                    walkToPositionEffect state actorId targetValue [ VString dirString ]

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = VString dirString })

        [ _, _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `"walk_to_position"` for a `{ x, y }` `target`, with `extra` (the
direction, if any) after the position.
-}
walkToPositionEffect : State -> ActorId -> Value -> List Value -> Result RuntimeError ( Value, State )
walkToPositionEffect state actorId targetValue extra =
    case ( Load.actorId state targetValue, Load.readField state targetValue "x", Load.readField state targetValue "y" ) of
        ( Nothing, Just (VNumber x), Just (VNumber y) ) ->
            Ok ( VNil, Load.pushEffect "walk_to_position" ([ Load.idValue actorId, VNumber x, VNumber y ] ++ extra) state )

        _ ->
            Err (TypeError { expected = "a { x, y } position, or an object or actor table (a direction only goes with a position)", got = targetValue })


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
that it does (`function(a, b=1): ... end`, `Zak.Internal.Interpreter.
evalDefaultArgs`), one function with an omittable trailing argument is
the natural shape, matching the real reference signature directly
(`playAnimation(actor,animation[,loop])`, `design/Actor Functions.md`).
That said, `loop=false` here isn't literally Zak's own default-argument
syntax — that mechanism only applies to `function(...)` closures
(`VFunction`), evaluated via `evalDefaultArgs` against the closure's own
captured scope. A `NativeFunction` like this one gets no such help from
the interpreter (`Zak.Internal.Interpreter.resolveNative`'s `NativeFunction fn ->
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
            Ok ( VNil, Load.pushEffect "play_animation" [ Load.idValue actorId, VString name, VBool loop ] state )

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
                    Ok ( VNil, Load.pushEffect "set_costume" [ Load.idValue actorId, VString name ] state )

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
                    Ok ( VNil, Load.pushEffect "face" [ Load.idValue actorId, VString dirString ] state )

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
same definition-time-adjacent category `place_at` already is), and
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
                    Ok ( VNil, Load.pushEffect "use_position" [ Load.idValue actorId, VNumber x, VNumber y, VString dirString ] state )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table and a { x, y } table", got = posValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = VString dirString })

        [ _, _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.set_state(object, state, instant=false)`, DeloresDev's
`objectState(object, state[, INSTANT])`: queues a `"set_state"` effect.
Once applied (`Main.elm`, `ActorSetState`) the object's state label is
`state`, and it plays the animation of the same name, or, with `instant`,
shows that animation's last frame right away. An object with no render
data only gets the label.

Like `play_animation`, the name isn't checked against the object's
animations here: an unknown one draws nothing.

Read back with `Actor.state(object)`, a stamped field like
`Actor.position`: it reflects the set from the next engine call on, not
later in the same one.
-}
setStateNative : State -> List Value -> Result RuntimeError ( Value, State )
setStateNative state args =
    case args of
        [ objectValue, VString name ] ->
            setStateEffect state objectValue name False

        [ objectValue, VString name, VBool instant ] ->
            setStateEffect state objectValue name instant

        [ _, VString _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


setStateEffect : State -> Value -> String -> Bool -> Result RuntimeError ( Value, State )
setStateEffect state objectValue name instant =
    case Load.actorId state objectValue of
        Just actorId ->
            Ok ( VNil, Load.pushEffect "set_state" [ Load.idValue actorId, VString name, VBool instant ] state )

        Nothing ->
            Err (TypeError { expected = "an actor table (with an id field)", got = objectValue })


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
                    Ok ( VNil, Load.pushEffect "stop_walking" [ Load.idValue actorId ] state )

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
                            |> Load.pushEffect "select_actor" [ Load.idValue actorId ]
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
`ActorWalkToPosition` case to avoid duplicating any walk-start logic.
-}
walkForwardNative : State -> List Value -> Result RuntimeError ( Value, State )
walkForwardNative state args =
    case args of
        [ actorValue, VNumber distance ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "walk_forward" [ Load.idValue actorId, VNumber distance ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.place_at(actor, room, target)`, DeloresDev's
`actorAt(actor, room, pos|object|actor)`: puts `actor` into `room`, and
stops it walking.

  - `target` an object, a spot or another actor (any table with an
    `_id`): queues `"place_at_object"` with the three ids. The actor goes
    to the target's use position, facing its use direction (`usePlace`),
    worked out when it's applied, from the live actors. A target that
    belongs to a scene (`_scene_id`, stamped by `define_scene`) must
    belong to `room`.
  - `target` a position (`{ x, y }`): queues `"place_at_position"`.

The room is always given. DeloresDev also has `actorAt(actor, spot)`,
taking the room from the spot, which hides a room change in the call; it
isn't ported.
-}
placeAtNative : State -> List Value -> Result RuntimeError ( Value, State )
placeAtNative state args =
    case args of
        [ actorValue, roomValue, targetValue ] ->
            case ( Load.actorId state actorValue, Load.sceneId state roomValue ) of
                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "a scene table (with an id field)", got = roomValue })

                ( Just actorId, Just roomId ) ->
                    case Load.actorId state targetValue of
                        Just targetId ->
                            case numberField state targetValue "_scene_id" of
                                Just targetRoomId ->
                                    if round targetRoomId == roomId then
                                        Ok ( VNil, Load.pushEffect "place_at_object" [ Load.idValue actorId, Load.idValue roomId, Load.idValue targetId ] state )

                                    else
                                        Err (TypeError { expected = "an object or spot of that same scene", got = targetValue })

                                Nothing ->
                                    Ok ( VNil, Load.pushEffect "place_at_object" [ Load.idValue actorId, Load.idValue roomId, Load.idValue targetId ] state )

                        Nothing ->
                            case ( numberField state targetValue "x", numberField state targetValue "y" ) of
                                ( Just x, Just y ) ->
                                    Ok ( VNil, Load.pushEffect "place_at_position" [ Load.idValue actorId, Load.idValue roomId, VNumber x, VNumber y ] state )

                                _ ->
                                    Err (TypeError { expected = "a { x, y } position, or an object, spot or actor table", got = targetValue })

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
                    Ok ( VNil, Load.pushEffect "set_hotspot" [ Load.idValue actorId, VNumber x1, VNumber y1, VNumber x2, VNumber y2 ] state )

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
            Ok ( VNil, Load.pushEffect "set_layer_visible" [ Load.idValue actorId, VString layer, VBool visible ] state )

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
                    Ok ( VNil, Load.pushEffect "set_ignores_walkboxes" [ Load.idValue actorId, VBool (not useWalkboxes) ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.set_interactive(object, interactive)`, DeloresDev's
`objectTouchable(object, state)`: whether the player can hover and click
the object (`findAt` skips a non-interactive one). Read back with
`Actor.is_interactive(object)`, a stamped field like `Actor.position`.

Setting an object's state to `GONE` also makes it non-interactive
(`setState`); this is how to make it interactive again.
-}
setInteractiveNative : State -> List Value -> Result RuntimeError ( Value, State )
setInteractiveNative state args =
    case args of
        [ objectValue, VBool interactive ] ->
            case Load.actorId state objectValue of
                Just actorId ->
                    Ok ( VNil, Load.pushEffect "set_interactive" [ Load.idValue actorId, VBool interactive ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = objectValue })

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
