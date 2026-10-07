module Engine.Actor exposing
    ( Actor
    , CostumeAssets
    , CurrentAnimation
    , Motor(..)
    , Playback(..)
    , TalkingData
    , WalkingData
    , actorsInScene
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
    , setFacingLock
    , setHotspot
    , setInteractive
    , setLayerVisible
    , setIgnoresWalkboxes
    , setOffset
    , settleIfFinished
    , isAnimating
    , setCostume
    , setAnimation
    , setPosition
    , setRoom
    , setState
    , setUseDirection
    , setUsePosition
    , setZakBehavior
    , silence
    , shownDirection
    , stopWalking
    , toEntity
    , update
    , visibleLayers
    , walkTo
    )

{-| The `Actor` type -- characters and room objects alike -- and
everything about it: its parts (`Motor`, `CurrentAnimation`, `Playback`),
what it does over time (`update`, walking, talking, animations), where it
is and how it's drawn (`toEntity`), the actors in a scene
(`actorsInScene`), and its side of Zak: the live state stamped on its
table (`refreshLiveState`) and the `Actor.*` natives (`natives`).

The ids it's keyed by, and the effects its natives queue, are `Engine`'s.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.Animation exposing (Animation, Content(..), Layer)
import Engine.Direction as Direction exposing (Direction(..))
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
import Zak exposing (Error, Problem(..), Value(..), World)



-- TYPES


{-| Actor state and definition at runtime.
-}
type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2

    {- A normalized 0..1 ratio (not pixels) describing where on the
       actor's own rendered costume `position` is anchored -- default
       `(0.5, 1.0)` is bottom-center ("feet"). Mirrors TWP's own
       `Node::_anchorNorm` (DeloresDev's `actorOffset`/TWP's
       `actorRenderOffset` is a different, dynamic render-nudge concept,
       not this). Resolved against the costume's actual pixel size
       (`Engine.Actor.anchorOffset`/`absAnchor`) only where that size is
       known (`Main.elm`'s `actorSize`) -- an actor with no costume at all
       resolves a `(0,0)` size, making the anchor a no-op, same as today.
    -}
    , anchor : Vec2
    , direction : Direction
    , hotspot : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , interactive : Bool
    , roomId : Maybe SceneId
    , motors : List Motor
    , zakBehavior : Maybe Value

    {- What this actor shows right now (`CurrentAnimation`). `Nothing`
       means it has no render data at all: a trigger, a spot, or a
       hotspot-only object like a street exit (`Engine.Actor.objectActor`).
       Everything else always has one: a character starts on `"stand"`, an
       object on its default or `initial_state` animation.
    -}
    , animation : Maybe CurrentAnimation

    {- The object's current state label, DeloresDev's `objectState`
       (`Actor.set_state`/`Actor.state`). Usually also the name of the
       animation shown, but kept separately: it survives a later
       `play_animation`, and an object with no render data can still
       have one.
    -}
    , state : Maybe String

    {- Which costume this actor is *currently* wearing, overriding the
       static `default_costume` read off `zakBehavior` (`Engine.Actor.
       costumeName`). `Nothing` (the default) means
       "whatever `default_costume` says, same as before this field
       existed." Set by `Actor.set_costume` (`Engine.Actor.setCostume`).
    -}
    , currentCostume : Maybe String

    {- A costumed actor's own current costume pixel size, refreshed every
       frame (`Main.elm`'s `playingUpdate`, `AnimationFrame` branch, the
       same fold that already refreshes `zOrder` below, from the exact
       same `actorSize` call) -- not something `Engine.Actor` can resolve
       itself, needs `PlayingModel`'s own loaded asset dicts. `Nothing`
       for an object-actor (never has a costume, so never has a costume
       size either -- not "zero size") -- the same idiom `currentCostume`
       above already uses for "this might genuinely not exist," not an
       implicit `vec2 0 0`-means-none sentinel. Consumed by
       `Engine.Actor.stampActor`, composed with `absAnchor` there, to
       give Zak's own `Actor.position`/`_position` the actor's real,
       anchor-adjusted "feet" point instead of the raw sprite-center
       `actor.position` itself is -- confirmed live this session that
       skipping this broke every `verb_use`-style proximity check
       (`Game/SystemHelpers.zak`'s `_on_actor_arrived`) by roughly half a
       costume's height. `Actor.make`'s own default (`Nothing`) is a
       safe placeholder only, overwritten before anything meaningful
       reads it, same framing `zOrder`'s own doc below already uses.
    -}
    , costumeSize : Maybe Vec2

    {- This actor's own WebGL draw-order sort key -- reintroduced
       deliberately (a same-session earlier cleanup removed it as
       confirmed-dead, since nothing read it at the time) once
       `Engine.Actor.toEntity` needed a real per-actor value to draw with,
       rather than either a hardcoded costume constant or a value
       recomputed from a scene object it might not even have access to.
       Two different lifecycles depending on kind, matching the real
       engine's own actor-vs-object convention (`design/Engine
       Implementation.md`'s "Costume" section, confirmed against real
       `engines/twp` source): a static object-actor's is set once, at
       promotion (`Engine.Actor.objectActor`, from the object's own
       authored `ObjectEntry.zOrder` scaled through `Engine.Actor.
       objectZOrder`) and never touched again; a costumed actor's is
       refreshed every frame from its own current position (`Engine.Actor.
       actorZOrder`, by `Main.elm`'s `playingUpdate`, `AnimationFrame`
       branch) instead of sitting at a fixed constant, so it genuinely
       interleaves with real objects' own depth -- an actor standing
       behind a counter/glass prop now actually draws behind it.
       `Actor.make`'s own default (`Engine.Actor.objectZOrder 0`, the
       front-most key in this same numeric band) is a safe placeholder
       only, overwritten by one of the two paths above before anything
       meaningful ever reads it.
    -}
    , zOrder : Int

    {- Named layers this actor's own costume rig should *not* draw this
       frame, even though its resolved animation defines them -- every
       layer draws by default unless named here (`Engine.Actor.
       visibleLayers`, read only for a `Layers` animation). Mirrors DeloresDev's real
       `actorHideLayer`/`actorShowLayer` pair directly: a costume rig
       always carries every layer it was authored with (all head visemes,
       hats, eyes, `blink`, ...), and nothing renders by default in the
       real engine either -- `base_actor.hide_default_layers()` establishes
       the actual baseline, once per actor at definition time. `Actor.make`'s
       own default (`Set.empty`) would draw every layer at once if nothing
       ever populated this -- `define_actor`'s own Zak source is what
       actually keeps that from happening for a real, costumed actor. Set
       by `Actor.hide_layer`/`Actor.show_layer` (`Engine.Actor.
       setLayerVisible`).
    -}
    , hiddenLayers : Set String

    {- `True` disables walkbox-constrained pathfinding for this actor --
       `Engine.Actor.walkTo` falls back to a direct, unconstrained straight
       line instead of routing through `Engine.Pathfinding.findPath`.
       Mirrors DeloresDev's real `actorUseWalkboxSet(actor, set)` directly:
       every one of its 4 real call sites is `actorUseWalkboxSet(actor,
       NO)` ("disable walkboxes for this actor") -- no named-set form is
       used anywhere in the real corpus, so this ships as the boolean
       real usage actually needs, not a named-walkbox-set system nothing
       calls for. `Actor.make`'s own default (`False`) matches every
       actor being walkbox-constrained unless told otherwise, same as the
       real engine's own default.
    -}
    , ignoresWalkboxes : Bool

    {- A direction the actor is always shown facing, whatever it does
       (`Actor.lock_facing`), DeloresDev's `actorLockFacing`. `direction`
       keeps changing underneath as the actor walks or turns, so unlocking
       shows the latest one, as TWP's `Object::getFacing` does. Read through
       `Engine.Actor.shownDirection`.
    -}
    , facingLock : Maybe Direction

    {- Whether the room's lights and ambient color light this actor
       (`Engine.Lighting`), DeloresDev's `actorUseLighting`/
       `objectUseLighting`. `Actor.make` turns it on for characters and
       off for objects: `actorUseLighting` is never called in DeloresDev's
       scripts while `objectUseLighting(obj, YES)` is, so characters
       presumably start lit and objects opt in. No native sets it yet.
    -}
    , useLighting : Bool

    {- How far the actor is shifted from `position` (`Actor.set_offset`),
       DeloresDev's `objectOffset`, TWP's `Node::_offset`. It moves what's
       drawn, the hotspot and the use position (`Engine.Actor.toEntity`/
       `absHotspot`/`usePlace`), but not `position` itself: scripts still
       read the unshifted position (`Actor.position`), and the shift is
       worked out from it (the Diner's fireball). Nor z-order or
       pathfinding. Not `anchor` either, which is where on the costume
       `position` sits. Back to zero when the actor changes room
       (`Engine.Actor.placeIntoRoom`), as TWP's `Object::setRoom` does.
    -}
    , offset : Vec2
    }


{-| The animation an actor is showing: its name (a bare `"stand"`/`"walk"`
gets the facing suffix at draw time, `Engine.Actor.resolveAnimationName`)
and how it plays.

Set by the engine when a walk starts and ends (`"walk"`/`"stand"`), by
`Actor.play_animation`, and by `Actor.set_state`. Not a `Motor`: an
animation blocks nothing and needs no per-tick advancement, the frame is
computed from `playback` at draw time (`Engine.Actor.frameNameAt`).
-}
type alias CurrentAnimation =
    { name : String
    , playback : Playback
    }


{-| How a `CurrentAnimation` plays.

  - `Playing` runs from `startTime`. With `loop = False` it holds the
    last frame once played through, no revert to idle, until `Main`
    settles it (`Engine.Actor.settleIfFinished`). Looping idles
    (`"stand"`/`"walk"`) start at the epoch (`Engine.Actor.sharedClock`),
    so every actor's cycle runs on the same wall clock, as before.
  - `Settled` shows the last frame, and is done: nothing plays any more
    (`Engine.Actor.isAnimating`). Where a non-looping animation ends up
    once played through (TWP's `Anim::disable()`), and where
    DeloresDev's `INSTANT` starts one: an object's resting state
    (`Actor.set_state(obj, s, true)`, `initial_state`, and objects at
    load).

-}
type Playback
    = Playing { startTime : Posix, loop : Bool }
    | Settled


{-| Something an actor is currently doing that plays out over time. An actor
can have several motors active at once (e.g. walking and talking
simultaneously) — at most one of each kind, enforced by whoever starts one
(see `Actor.replaceMotor`), not by this type itself.
-}
type Motor
    = Walking WalkingData
    | Talking TalkingData


type alias WalkingData =
    { target : Vec2

    {- The rest of a walkbox-pathfound route still left to walk after
       `target`, in order -- `[]` for an ordinary, single-leg walk (an open
       room, or `ignoresWalkboxes`). `Engine.Actor.updateWalking` pops the
       next waypoint here (starting a fresh leg towards it) instead of
       stopping outright, once the actor lands on this leg's `target` --
       see that function's own doc.
    -}
    , remaining : List Vec2

    {- The direction the actor turns to once the walk ends, if any
       (`Actor.walk_to`'s optional direction, or an object's use
       direction) -- TWP's `WalkTo._facing`.
    -}
    , facing : Maybe Direction
    }


type alias TalkingData =
    { text : String
    , timeout : Float

    {- The lines still to say after `text`, in order -- `[]` for a single
       line. `Engine.Actor.updateTalking` starts the next one as soon as
       `text` times out -- TWP's `Talking._texts`.
    -}
    , queued : List String

    {- The balloon's text color, the actor's `talk_color` when the line
       started (`Engine.Actor.talkColor`).
    -}
    , color : Color
    }


actorsInScene : Maybe SceneId -> Dict ActorId Actor -> List Actor
actorsInScene maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.roomId == maybeId
        )
        actors
        |> Dict.values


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


{-| Replaces the actor's `offset` (not added to it), `Actor.set_offset`.
-}
setOffset : Vec2 -> Actor -> Actor
setOffset offset actor =
    { actor | offset = offset }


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


talkingData : Color -> String -> List String -> TalkingData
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
talkColor : World -> Actor -> Color
talkColor state actor =
    case actor.zakBehavior |> Maybe.andThen (\table -> Zak.getField "talk_color" table state) of
        Just (String color) ->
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

Going into a different room clears `offset`, as TWP's `Object::setRoom`
does (`stopObjectMotors`); placing it again in the same room keeps it.
-}
placeIntoRoom : Vec2 -> Vec2 -> Direction -> SceneId -> Actor -> Actor
placeIntoRoom sourceSize position direction roomId actor =
    { actor
        | roomId = Just roomId
        , direction = direction
        , offset =
            if actor.roomId == Just roomId then
                actor.offset

            else
                Vector2.zero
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
    { rect | x = actor.position.x + actor.offset.x + rect.x, y = actor.position.y + actor.offset.y + rect.y }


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


{-| A door's use position in the room: its position plus its offset and
use position, as `usePlace`.
-}
absUsePosition : Actor -> Vec2
absUsePosition actor =
    Vector2.add actor.position (Vector2.add actor.offset actor.usePosition)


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
    , facingLock = Nothing
    , useLighting = Engine.isCharacter id
    , offset = Vector2.zero
    }


{-| Locks the direction the actor is shown facing (`Just`), or unlocks it
(`Nothing`). See the `facingLock` field of `Engine.Actor`.
-}
setFacingLock : Maybe Direction -> Actor -> Actor
setFacingLock lock actor =
    { actor | facingLock = lock }


{-| The direction the actor is shown facing: its lock if it has one
(`Actor.lock_facing`), else its real `direction` -- TWP's
`Object::getFacing`. What it's drawn with, and what `Actor.facing` reads.
-}
shownDirection : Actor -> Direction
shownDirection actor =
    Maybe.withDefault actor.direction actor.facingLock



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
might read live actor/room state a `Zak.nativeFunction` otherwise has no
access to at all.
Looks `name` up as a global (`Zak.getGlobal`) -- a top-level definition
of an included file, matching exactly what
`_on_object_clicked`/`_on_actor_arrived` are. A missing name (e.g.
`Game/SystemHelpers.zak` not wired into `Boot.zak`'s own imports)
surfaces as an ordinary `ScriptError` `WorldChange`, the same
loud-not-silent precedent every other boot/import gap in this project
already follows, rather than a crash.
-}
callGlobal : String -> List Value -> { a | actors : Dict ActorId Actor, zakState : World, rooms : Zipper Scene } -> ( List WorldChange, World )
callGlobal name args model =
    let
        freshState =
            refreshLiveState model.actors model.zakState
                |> stampCurrentScene (Zipper.current model.rooms)
    in
    case Zak.getGlobal name freshState of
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
queryGlobal : String -> List Value -> World -> Result String ( Value, World )
queryGlobal name args state =
    case Zak.getGlobal name state of
        Just fnValue ->
            Zak.call fnValue args state
                |> Result.mapError (\error -> "Zak error in " ++ name ++ ": " ++ Zak.errorToString "" error)

        Nothing ->
            Err ("Undefined Zak global: " ++ name)


{-| Stamps a live snapshot of every actor's own position/room/motor/
direction state directly onto its `zakBehavior` table -- the "query
gap" fix: a `Zak.nativeFunction` only ever receives `Zak.World`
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

`_is_walking`/`_is_talking`/`_is_animating` are also set between
refreshes by the natives that start or stop a walk, a line or an
animation (`expectLiveState`), so a script sees
them change in the same tick it asked for it; this overwrites that guess
with the real value.

`_position`/`_use_position` are real `{x=,y=}` tables, not a pair of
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
refreshLiveState : Dict ActorId Actor -> World -> World
refreshLiveState actors state =
    Dict.foldl (\_ actor state_ -> stampActor actor state_) state actors


{-| Sets one of `stampActor`'s flags (`_is_walking`, `_is_talking`,
`_is_animating`) on
`actorValue` right away, to what the effect a native just queued will
make it.

Effects are applied at the start of the next frame, and the flags are
only refreshed after that, so without this a script reading
`Actor.is_walking(actor)` right after `Actor.walk_to(actor, ...)` would
still see `false`, and `Thread.wait_while_walking(actor)` would return
at once. The next `refreshLiveState` overwrites the guess with the real
value: a walk that turns out not to happen (no path, already there)
reads `true` for that one frame.

-}
expectLiveState : String -> Bool -> Value -> World -> World
expectLiveState field flag actorValue state =
    Zak.setField field (Bool flag) actorValue state


{-| Writes a `{x=,y=}` point, reusing `existing`'s own table in place if
it's already a `Table` (this field's value from the
*previous* stamp) rather than always allocating a fresh one -- shared by
`stampActor`'s own `_position`/`_use_position` fields, so a live-state
refresh doesn't duplicate the same two-field-table construction twice.

**Reuse, not always-fresh, is deliberate**: `stampActor` (below) is now
called every animation frame (`Main.elm`'s `tickZak`), not just at
click/arrival-dispatch time -- always allocating a fresh cell here (the
original behavior) would mean two new, never-reclaimed heap entries per
actor per *frame*, forever, since Zak has no garbage collection at all.
Reusing the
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
independent fresh `{x,y}` table from `_position.x`/`.y`'s plain `Number`
values on every call, so it's unaffected either way -- numbers have no
identity to alias. Nothing else in `Game/*.zak` or the test suite holds a
`_position`/`_use_position` reference across more than one statement.
-}
buildPointTable : Value -> Vec2 -> World -> ( Value, World )
buildPointTable existing point state =
    case existing of
        Table _ ->
            ( existing
            , state
                |> Zak.setField "x" (Number point.x) existing
                |> Zak.setField "y" (Number point.y) existing
            )

        _ ->
            Zak.newTable [ ( "x", Number point.x ), ( "y", Number point.y ) ] state


stampActor : Actor -> World -> World
stampActor actor state =
    case actor.zakBehavior of
        Just ((Table _) as table) ->
            let
                field name =
                    Zak.getField name table state |> Maybe.withDefault Nil

                ( positionValue, state1 ) =
                    buildPointTable (field "_position") (absAnchor (Maybe.withDefault (vec2 0 0) actor.costumeSize) actor) state

                ( useValue, state2 ) =
                    buildPointTable (field "_use_position") actor.usePosition state1
            in
            state2
                |> Zak.setField "_position" positionValue table
                |> Zak.setField "_scene" (actor.roomId |> Maybe.map Engine.idValue |> Maybe.withDefault Nil) table
                |> Zak.setField "_is_walking" (Bool (isWalking actor)) table
                |> Zak.setField "_is_talking" (Bool (isTalking actor)) table
                |> Zak.setField "_is_animating" (Bool (isAnimating actor)) table
                |> Zak.setField "_direction" (String (Direction.name (shownDirection actor))) table
                |> Zak.setField "_use_position" useValue table
                |> Zak.setField "_use_direction" (String (Direction.name actor.useDirection)) table
                |> Zak.setField "_is_interactive" (Bool actor.interactive) table
                |> Zak.setField "_state" (actor.state |> Maybe.map String |> Maybe.withDefault Nil) table

        _ ->
            state


{-| Stamps `scene`'s own `zakBehavior` value onto a reserved global name,
`_current_scene` -- the same "live snapshot a `Zak.nativeFunction` otherwise
has no access to" fix `stampActor`/`refreshLiveState` already are, one
level up: a scene isn't an actor's own table, it's the *current room
itself*, so this writes a global (`bindReservedGlobal`) rather than a
field of some specific table. `Nil` for a scene with no `zakBehavior` at all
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
stampCurrentScene : Scene -> World -> World
stampCurrentScene scene state =
    bindReservedGlobal "_current_scene" (Maybe.withDefault Nil scene.zakBehavior) state


{-| Sets a reserved global (`Zak.setGlobal`) -- shared by
`stampCurrentScene` and `selectNative`, the two reserved-global writers.
`Scene.current()`/`Actor.current()` read them back through
`Engine.reservedGlobal`, an Elm native: a `Zak.nativeExpression`
getter couldn't, since a native expression only sees natives, not the
globals the game sets.
-}
bindReservedGlobal : String -> Value -> World -> World
bindReservedGlobal name value state =
    Zak.setGlobal name value state


{-| Calls an already-resolved Zak verb function and drains whatever
effects it queued immediately — not on the next `tickZak` frame, since
the whole point of dispatching a verb is for its own visible effect to
show up the same click it fires. An error (including a wait, if the verb
body tries to suspend directly instead of wrapping itself in
`Thread.start(...)`) becomes a `ScriptError`,
leaving `zakState` as it was *before* this call — `Result Error ( Value,
State )` carries no `State` at all on its `Err` arm, so any effects
queued before the failure are lost the same way any other
`Zak.run` caller already loses them; not a new
gap this introduces.
-}
callVerb : World -> Value -> List Value -> ( List WorldChange, World )
callVerb state fnValue args =
    case Zak.call fnValue args state of
        Ok ( _, state1 ) ->
            let
                ( effects, state2 ) =
                    Zak.takeEffects state1
            in
            ( List.filterMap Engine.toWorldChange effects, state2 )

        Err error ->
            ( [ ScriptError (Zak.errorToString "" error) ], state )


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
costumeName : World -> Actor -> Maybe String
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
defaultCostumeName : World -> Actor -> Maybe String
defaultCostumeName zakState actor =
    actor.zakBehavior
        |> Maybe.andThen (\value -> Zak.getField "default_costume" value zakState)
        |> Maybe.andThen
            (\value ->
                case value of
                    String name ->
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


{-| How long one frame stays up, in milliseconds, at `fps` (or
`defaultAnimationFps` when it's not set).
-}
frameDurationMs : Maybe Int -> Int
frameDurationMs fps =
    round (1000 / (fps |> Maybe.map toFloat |> Maybe.withDefault defaultAnimationFps))


{-| How long `animation` takes to play through once, in milliseconds: its
frames, or its slowest layer, each at its own fps.
-}
playDurationMs : Animation -> Int
playDurationMs animation =
    case animation.content of
        Frames frames ->
            List.length frames * frameDurationMs animation.fps

        Layers layers ->
            layers
                |> List.map (\layer -> List.length layer.frames * frameDurationMs layer.fps)
                |> List.maximum
                |> Maybe.withDefault 0


{-| Turns a non-looping animation that has played through into `Settled`,
TWP's `Anim::disable()` (`engines/twp/scenegraph.cpp`). What's drawn
doesn't change, the last frame either way; what changes is that the actor
is no longer animating (`isAnimating`). `animations` are the actor's own
(its costume's, or its room object's); a name that isn't one of them
settles too, as TWP has no animation to play then.

Looping ones (asked to, or authored to) never settle.
-}
settleIfFinished : Posix -> List Animation -> Actor -> Actor
settleIfFinished time animations actor =
    case actor.animation of
        Just ({ playback } as current) ->
            case playback of
                Playing { startTime, loop } ->
                    let
                        name =
                            resolveAnimationName animations (shownDirection actor) current.name

                        finished =
                            case List.filter (\animation -> animation.name == name) animations of
                                animation :: _ ->
                                    not (loop || animation.loop)
                                        && (Time.posixToMillis time - Time.posixToMillis startTime >= playDurationMs animation)

                                [] ->
                                    True
                    in
                    if finished then
                        { actor | animation = Just { current | playback = Settled } }

                    else
                        actor

                Settled ->
                    actor

        Nothing ->
            actor


{-| Whether the actor is playing an animation, TWP's `isAnimating`
(`engines/twp/syslib.cpp`, what `breakwhileanimating` waits on): one
that hasn't settled (`settleIfFinished`), other than `"stand"`. A looping
one, `"walk"` included, plays until replaced.
-}
isAnimating : Actor -> Bool
isAnimating actor =
    case actor.animation of
        Just { name, playback } ->
            case playback of
                Playing _ ->
                    name /= "stand"

                Settled ->
                    False

        Nothing ->
            False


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
            frameDuration =
                frameDurationMs fps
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
                    poseSuffix (shownDirection actor)

                animationName_ =
                    resolveAnimationName costumeAssets.animations (shownDirection actor) current.name

                -- `offset` moves the whole sprite, the pivot it scales
                -- around included.
                sprite zOrder position frameName =
                    SpriteSheet.frame frameName costumeAssets.spriteSheet
                        |> Maybe.map
                            (\geometry ->
                                ( zOrder
                                , Sprite.toEntity projectionMatrix camera ambientColor costumeAssets.texture (Vector2.add position actor.offset) (Vector2.add pivot actor.offset) (renderScale scale actor) flip geometry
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
anchor plus its offset and use position, and its use direction (TWP's
`Object::getUsePos`). Where `walk_to`
takes an actor to an object, and where `place_at` puts one at a spot
(TWP's `actorAt(actor, spot)`: the spot's position plus its use position,
facing its use direction).
-}
usePlace : Vec2 -> Actor -> { position : Vec2, facing : Direction }
usePlace targetSize target =
    { position = Vector2.add (absAnchor targetSize target) (Vector2.add target.offset target.usePosition)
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


getWalking : Actor -> Maybe WalkingData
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


getTalking : Actor -> Maybe TalkingData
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
`Zak.call`, which takes no natives argument at all — it just
resolves names against whatever's already in the world, and every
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
Named after the Zak table it feeds: `natives`
mirrors the Zak-visible tables it feeds, 1:1 — this used to be its
own separate Elm module (`Engine.Actor`, before this file absorbed the
actor-record helpers above) for exactly that reason; kept as its own
clearly separate section now instead, same reasoning, one file. `Scene.*`
(`enter_from`/`current`/`transition`) live in `Engine.Scene` — see its
own `natives` doc.

Unlike `define_actor`/`define_scene`, these *do* need a channel to an
already-running game — a verb calling `say_line` has to make an actor
really talk, not just build and return a table. That channel is
the world's effect queue (`Zak.emitEffect`):
each native's entire job is queuing one `Effect` and returning, still
fully pure, the same queue Zak's own `Debug.log*` natives queue their
`Log`s in. Turning a queued `Effect` into a real `Engine.WorldChange`
is `Engine.toWorldChange`'s job, and applying it to a live game is
`Main.elm`'s — never this module's.

The tables a script passes in are read with `Zak.getField` and
`Engine.actorId`.
-}
natives : List ( String, Zak.Native )
natives =
    [ ( "Actor"
      , Zak.nativeTable
            [ ( "say_line", Zak.nativeFunction sayLine )
            , ( "shut_up", Zak.nativeFunction shutUp )
            , ( "walk_to", Zak.nativeFunction walkToNative )
            , ( "play_animation", Zak.nativeFunction playAnimation )
            , ( "set_state", Zak.nativeFunction setStateNative )
            , ( "state", Zak.nativeExpression "function(object): return Table.get_default(object, \"_state\", nil) end" )
            , ( "place_at", Zak.nativeFunction placeAtNative )
            , ( "set_costume", Zak.nativeFunction setCostumeNative )
            , ( "face", Zak.nativeFunction faceNative )
            , ( "lock_facing", Zak.nativeFunction lockFacingNative )
            , ( "unlock_facing", Zak.nativeFunction unlockFacingNative )
            , ( "set_use_position", Zak.nativeFunction setUsePositionNative )
            , ( "use_position", Zak.nativeExpression "function(actor): return { x = actor._position.x + actor._use_position.x, y = actor._position.y + actor._use_position.y, direction = actor._use_direction } end" )
            , ( "stop_walking", Zak.nativeFunction stopWalkingNative )
            , ( "walk_forward", Zak.nativeFunction walkForwardNative )
            , ( "set_hotspot", Zak.nativeFunction setHotspotNative )
            , ( "hide_layer", Zak.nativeFunction hideLayerNative )
            , ( "show_layer", Zak.nativeFunction showLayerNative )
            , ( "use_walkbox_set", Zak.nativeFunction useWalkboxSetNative )
            , ( "set_interactive", Zak.nativeFunction setInteractiveNative )
            , ( "set_offset", Zak.nativeFunction setOffsetNative )
            , ( "is_interactive", Zak.nativeExpression "function(object): return object._is_interactive end" )
            , ( "is_walking", Zak.nativeExpression "function(actor): return actor._is_walking end" )
            , ( "is_talking", Zak.nativeExpression "function(actor): return actor._is_talking end" )
            , ( "is_animating", Zak.nativeExpression "function(actor): return actor._is_animating end" )
            , ( "position", Zak.nativeExpression "function(actor): return actor._position end" )
            , ( "facing", Zak.nativeExpression "function(actor): return actor._direction end" )
            , ( "is_in_scene", Zak.nativeExpression "function(actor, room): return actor._scene == room._id end" )
            , ( "select", Zak.nativeFunction selectNative )
            , ( "current", Zak.nativeFunction (Engine.reservedGlobal "_current_actor") )
            ]
      )
    ]


{-| `Actor.say_line(actor, line, ...)` — queues a `"say_line"` effect naming
`actor`'s id and its lines, said one after the other (TWP's
`sayLine(actor, text, ...)`). A `nil` line is skipped, as DeloresDev's
`sayLine` does, and with no lines left nothing is queued. When something
is queued, `actor._is_talking` turns `true` at once (`expectLiveState`).
`actor` must
already be a table with an `id` field (i.e. one `define_actor` produced) —
`Engine.actorId` is what actually checks this; nothing here inspects
the table's shape beyond that one field. Actor first, matching
`Array`/`Table`'s own "structure first" convention (`Array.get(array,
index)`, `Table.set(table, key, value)`).
-}
sayLine : List Value -> World -> Result Problem ( Value, World )
sayLine args world =
    case args of
        actorValue :: ((_ :: _) as lineValues) ->
            case ( Engine.actorId world actorValue, sayLineTexts lineValues ) of
                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( Just _, Err other ) ->
                    Err (TypeError { expected = "String or nil", got = other })

                ( Just _, Ok [] ) ->
                    Ok ( Nil, world )

                ( Just actorId, Ok texts ) ->
                    Ok
                        ( Nil
                        , world
                            |> Zak.emitEffect "say_line" (Engine.idValue actorId :: List.map String texts)
                            |> expectLiveState "_is_talking" True actorValue
                        )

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
                String text ->
                    Result.map ((::) text) result

                Nil ->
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
shutUp : List Value -> World -> Result Problem ( Value, World )
shutUp args world =
    case args of
        [] ->
            Ok ( Nil, Zak.emitEffect "shut_up" [] world )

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

Either way, `actor._is_walking` turns `true` at once (`expectLiveState`).

Named `walkToNative`, not `walkTo` -- this module's `walkTo` (actor
movement, above) already owns that name.
-}
walkToNative : List Value -> World -> Result Problem ( Value, World )
walkToNative args world =
    case args of
        [ actorValue, targetValue ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    case Engine.actorId world targetValue of
                        Just targetId ->
                            Ok
                                ( Nil
                                , world
                                    |> Zak.emitEffect "walk_to_object" [ Engine.idValue actorId, Engine.idValue targetId ]
                                    |> expectLiveState "_is_walking" True actorValue
                                )

                        Nothing ->
                            walkToPositionEffect world actorValue actorId targetValue []

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ actorValue, targetValue, String dirString ] ->
            case ( Engine.actorId world actorValue, Direction.fromString dirString ) of
                ( Just actorId, Just _ ) ->
                    walkToPositionEffect world actorValue actorId targetValue [ String dirString ]

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = String dirString })

        [ _, _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `"walk_to_position"` for a `{ x, y }` `target`, with `extra` (the
direction, if any) after the position.
-}
walkToPositionEffect : World -> Value -> ActorId -> Value -> List Value -> Result Problem ( Value, World )
walkToPositionEffect state actorValue actorId targetValue extra =
    case ( Engine.actorId state targetValue, Zak.getField "x" targetValue state, Zak.getField "y" targetValue state ) of
        ( Nothing, Just (Number x), Just (Number y) ) ->
            Ok
                ( Nil
                , state
                    |> Zak.emitEffect "walk_to_position" ([ Engine.idValue actorId, Number x, Number y ] ++ extra)
                    |> expectLiveState "_is_walking" True actorValue
                )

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
that it does (`function(a, b=1): ... end`), one function with an
omittable trailing argument is
the natural shape, matching the real reference signature directly
(`playAnimation(actor,animation[,loop])`, `design/Actor Functions.md`).
That said, `loop=false` here isn't literally Zak's own default-argument
syntax — that mechanism only applies to functions written in Zak. A
`Zak.nativeFunction` like this one gets no such help: it receives
exactly the arguments the script passed — so the *same calling convention* (omit the trailing argument, get
a sensible default) is implemented here by simply accepting both a
2- and 3-element argument list directly, in Elm.
-}
playAnimation : List Value -> World -> Result Problem ( Value, World )
playAnimation args world =
    case args of
        [ actorValue, String name ] ->
            playAnimationEffect world actorValue name False

        [ actorValue, String name, Bool loop ] ->
            playAnimationEffect world actorValue name loop

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


playAnimationEffect : World -> Value -> String -> Bool -> Result Problem ( Value, World )
playAnimationEffect state actorValue name loop =
    case Engine.actorId state actorValue of
        Just actorId ->
            Ok
                ( Nil
                , state
                    |> Zak.emitEffect "play_animation" [ Engine.idValue actorId, String name, Bool loop ]
                    |> expectLiveState "_is_animating" (name /= "stand") actorValue
                )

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
setCostumeNative : List Value -> World -> Result Problem ( Value, World )
setCostumeNative args world =
    case args of
        [ actorValue, String name ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok ( Nil, Zak.emitEffect "set_costume" [ Engine.idValue actorId, String name ] world )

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
faceNative : List Value -> World -> Result Problem ( Value, World )
faceNative args world =
    case args of
        [ actorValue, String dirString ] ->
            case ( Engine.actorId world actorValue, Direction.fromString dirString ) of
                ( Just actorId, Just _ ) ->
                    Ok ( Nil, Zak.emitEffect "face" [ Engine.idValue actorId, String dirString ] world )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = String dirString })

        [ _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.lock_facing(actor, direction)`, DeloresDev's
`actorLockFacing(actor, dir)`: from now on the actor is shown facing
`direction` (`"Front"`/`"Right"`/`"Back"`/`"Left"`, as `Actor.face`
takes), whatever it does, until `Actor.unlock_facing`. Its real direction
keeps changing underneath (`shownDirection`). DeloresDev's set of
directions (`ok_dirs` bits) isn't ported: every script locks to one.
-}
lockFacingNative : List Value -> World -> Result Problem ( Value, World )
lockFacingNative args world =
    case args of
        [ actorValue, String dirString ] ->
            case ( Engine.actorId world actorValue, Direction.fromString dirString ) of
                ( Just actorId, Just _ ) ->
                    Ok ( Nil, Zak.emitEffect "lock_facing" [ Engine.idValue actorId, String dirString ] world )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = String dirString })

        [ _, other ] ->
            Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.unlock_facing(actor)`, DeloresDev's `actorLockFacing(actor, NO)`:
the actor is shown facing its real direction again.
-}
unlockFacingNative : List Value -> World -> Result Problem ( Value, World )
unlockFacingNative args world =
    case args of
        [ actorValue ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok ( Nil, Zak.emitEffect "unlock_facing" [ Engine.idValue actorId ] world )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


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
setUsePositionNative : List Value -> World -> Result Problem ( Value, World )
setUsePositionNative args world =
    case args of
        [ actorValue, posValue, String dirString ] ->
            let
                resolved =
                    Maybe.map3 (\actorId x y -> { actorId = actorId, x = x, y = y })
                        (Engine.actorId world actorValue)
                        (numberField world posValue "x")
                        (numberField world posValue "y")
            in
            case ( resolved, Direction.fromString dirString ) of
                ( Just { actorId, x, y }, Just _ ) ->
                    Ok ( Nil, Zak.emitEffect "use_position" [ Engine.idValue actorId, Number x, Number y, String dirString ] world )

                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table and a { x, y } table", got = posValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = String dirString })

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
setStateNative : List Value -> World -> Result Problem ( Value, World )
setStateNative args world =
    case args of
        [ objectValue, String name ] ->
            setStateEffect world objectValue name False

        [ objectValue, String name, Bool instant ] ->
            setStateEffect world objectValue name instant

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


setStateEffect : World -> Value -> String -> Bool -> Result Problem ( Value, World )
setStateEffect state objectValue name instant =
    case Engine.actorId state objectValue of
        Just actorId ->
            Ok
                ( Nil
                , state
                    |> Zak.emitEffect "set_state" [ Engine.idValue actorId, String name, Bool instant ]
                    |> expectLiveState "_is_animating" (not instant) objectValue
                )

        Nothing ->
            Err (TypeError { expected = "an actor table (with an id field)", got = objectValue })


{-| `Actor.stop_walking(actor)` — queues a `"stop_walking"` effect naming
`actor`'s id. `Main.elm`'s own handler just removes the actor's current
`Walking` motor (`stopWalking`, above), the exact mirror of how
`SilenceAllActors` already stops talking via `silence`.
`actor._is_walking` turns `false` at once (`expectLiveState`).
-}
stopWalkingNative : List Value -> World -> Result Problem ( Value, World )
stopWalkingNative args world =
    case args of
        [ actorValue ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok
                        ( Nil
                        , world
                            |> Zak.emitEffect "stop_walking" [ Engine.idValue actorId ]
                            |> expectLiveState "_is_walking" False actorValue
                        )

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
`Engine.toWorldChange` into a `SelectActor` `WorldChange` --
`Main.elm`'s `applyChangesHelp` is what actually lands this onto
`PlayingModel.currentActorId`.
-}
selectNative : List Value -> World -> Result Problem ( Value, World )
selectNative args world =
    case args of
        [ actorValue ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok
                        ( Nil
                        , world
                            |> bindReservedGlobal "_current_actor" actorValue
                            |> Zak.emitEffect "select_actor" [ Engine.idValue actorId ]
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
`actor._is_walking` turns `true` at once (`expectLiveState`).
-}
walkForwardNative : List Value -> World -> Result Problem ( Value, World )
walkForwardNative args world =
    case args of
        [ actorValue, Number distance ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok
                        ( Nil
                        , world
                            |> Zak.emitEffect "walk_forward" [ Engine.idValue actorId, Number distance ]
                            |> expectLiveState "_is_walking" True actorValue
                        )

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
placeAtNative : List Value -> World -> Result Problem ( Value, World )
placeAtNative args world =
    case args of
        [ actorValue, roomValue, targetValue ] ->
            case ( Engine.actorId world actorValue, Engine.sceneId world roomValue ) of
                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "a scene table (with an id field)", got = roomValue })

                ( Just actorId, Just roomId ) ->
                    case Engine.actorId world targetValue of
                        Just targetId ->
                            case numberField world targetValue "_scene_id" of
                                Just targetRoomId ->
                                    if round targetRoomId == roomId then
                                        Ok ( Nil, Zak.emitEffect "place_at_object" [ Engine.idValue actorId, Engine.idValue roomId, Engine.idValue targetId ] world )

                                    else
                                        Err (TypeError { expected = "an object or spot of that same scene", got = targetValue })

                                Nothing ->
                                    Ok ( Nil, Zak.emitEffect "place_at_object" [ Engine.idValue actorId, Engine.idValue roomId, Engine.idValue targetId ] world )

                        Nothing ->
                            case ( numberField world targetValue "x", numberField world targetValue "y" ) of
                                ( Just x, Just y ) ->
                                    Ok ( Nil, Zak.emitEffect "place_at_position" [ Engine.idValue actorId, Engine.idValue roomId, Number x, Number y ] world )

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
forever without this. `Engine.toWorldChange` is what actually turns
the two corners into a `Rect`; this native just validates and forwards
them, the same "decode, don't compute" shape `use_position` already
follows for its own position argument.
-}
setHotspotNative : List Value -> World -> Result Problem ( Value, World )
setHotspotNative args world =
    case args of
        [ actorValue, topLeft, bottomRight ] ->
            let
                resolved =
                    Maybe.map5 (\actorId x1 y1 x2 y2 -> { actorId = actorId, x1 = x1, y1 = y1, x2 = x2, y2 = y2 })
                        (Engine.actorId world actorValue)
                        (numberField world topLeft "x")
                        (numberField world topLeft "y")
                        (numberField world bottomRight "x")
                        (numberField world bottomRight "y")
            in
            case resolved of
                Just { actorId, x1, y1, x2, y2 } ->
                    Ok ( Nil, Zak.emitEffect "set_hotspot" [ Engine.idValue actorId, Number x1, Number y1, Number x2, Number y2 ] world )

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
`playAnimation`'s own doc explains why a `Zak.nativeFunction` needs this
Elm-side arity handling instead of literal Zak default-argument syntax.

Pushes a `"set_layer_visible"` effect naming `actor`'s id, `layer`, and
the *resolved* `visible` boolean -- `Engine.toWorldChange` and
everything downstream only ever needs the final outcome, not which name
or which direction of `state` produced it.
-}
layerVisibilityNative : Bool -> List Value -> World -> Result Problem ( Value, World )
layerVisibilityNative whenStateTrue args world =
    case args of
        [ actorValue, String layer ] ->
            layerVisibilityEffect world actorValue layer whenStateTrue

        [ actorValue, String layer, Bool stateArg ] ->
            layerVisibilityEffect world actorValue layer (stateArg == whenStateTrue)

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


layerVisibilityEffect : World -> Value -> String -> Bool -> Result Problem ( Value, World )
layerVisibilityEffect state actorValue layer visible =
    case Engine.actorId state actorValue of
        Just actorId ->
            Ok ( Nil, Zak.emitEffect "set_layer_visible" [ Engine.idValue actorId, String layer, Bool visible ] state )

        Nothing ->
            Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })


hideLayerNative : List Value -> World -> Result Problem ( Value, World )
hideLayerNative =
    layerVisibilityNative False


showLayerNative : List Value -> World -> Result Problem ( Value, World )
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
`Engine.toWorldChange`/`Engine.Boot.applyBootChange`/`Main.elm` only
ever need the final outcome, same shape `layerVisibilityEffect` already
establishes for `hide_layer`/`show_layer`.
-}
useWalkboxSetNative : List Value -> World -> Result Problem ( Value, World )
useWalkboxSetNative args world =
    case args of
        [ actorValue, Bool useWalkboxes ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok ( Nil, Zak.emitEffect "set_ignores_walkboxes" [ Engine.idValue actorId, Bool (not useWalkboxes) ] world )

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
setInteractiveNative : List Value -> World -> Result Problem ( Value, World )
setInteractiveNative args world =
    case args of
        [ objectValue, Bool interactive ] ->
            case Engine.actorId world objectValue of
                Just actorId ->
                    Ok ( Nil, Zak.emitEffect "set_interactive" [ Engine.idValue actorId, Bool interactive ] world )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = objectValue })

        [ _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.set_offset(object, { x, y })`, DeloresDev's `objectOffset(object,
point)`: shifts what's drawn of the object, its hotspot and its use
position by `{ x, y }` from its position, which itself stays put (the
`offset` field of `Engine.Actor`). Replaces any earlier offset; `{ x = 0,
y = 0 }` puts it back. Works on characters too, as in TWP.
-}
setOffsetNative : List Value -> World -> Result Problem ( Value, World )
setOffsetNative args world =
    case args of
        [ objectValue, pointValue ] ->
            case ( Engine.actorId world objectValue, numberField world pointValue "x", numberField world pointValue "y" ) of
                ( Nothing, _, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = objectValue })

                ( Just actorId, Just x, Just y ) ->
                    Ok ( Nil, Zak.emitEffect "set_offset" [ Engine.idValue actorId, Number x, Number y ] world )

                _ ->
                    Err (TypeError { expected = "an { x, y } offset", got = pointValue })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


numberField : World -> Value -> String -> Maybe Float
numberField state value fieldName =
    case Zak.getField fieldName value state of
        Just (Number n) ->
            Just n

        _ ->
            Nothing
