module Engine.Actor exposing
    ( Actor
    , CostumeAssets
    , Place
    , UsePlace(..)
    , actorsInScene
    , absAnchor
    , approach
    , absHotspot
    , actorZOrder
    , costumeName
    , findAt
    , get
    , isCloseTo
    , make
    , actionNatives
    , objectActors
    , objectZOrder
    , placeIntoScene
    , refreshLiveState
    , renderScale
    , resolveUsePlace
    , talkColor
    , setDirection
    , setFacingLock
    , setFastWalk
    , setHotspot
    , setInteractive
    , setVisible
    , setLayerVisible
    , setIgnoresWalkboxes
    , settleIfFinished
    , isAnimating
    , setCostume
    , objectAnimations
    , setAnimation
    , setPosition
    , setScene
    , setState
    , stateWarning
    , setUsePlace
    , setZakBehavior
    , shownDirection
    , toEntity
    , triggersReached
    , visibleLayers
    , walkTo
    )

{-| The `Actor` type -- characters and scene objects alike -- and
everything about it: its parts (its `Engine.Motor.Motors`, the
`Engine.Animation.Current` it shows), where it walks to (`walkTo`,
`approach`; walking and talking themselves are `Engine.Motor`'s), where it
is and how it's drawn (`toEntity`), the actors in a scene
(`actorsInScene`), and its side of Zak: the live state stamped on its
table (`refreshLiveState`) and the `Actor.*` natives that act
(`actionNatives`).

The ids it's keyed by, and the effects its natives queue, are `Engine`'s.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color exposing (Color)
import Color.Extra
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId)
import Engine.Animation as Animation exposing (Animation, Layer, Playback(..))
import Engine.Curve as Curve
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Motor as Motor
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (ObjectEntry, Scene)
import Engine.Sprite as Sprite
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Engine.Rect as Rect exposing (Rect)
import List.Extra
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 exposing (Mat4)
import Random
import Set exposing (Set)
import Time exposing (Posix)
import WebGL exposing (Entity)
import WebGL.Texture exposing (Texture)
import Zak exposing (Problem(..), Value(..), World)


-- CONSTANTS


{-| Where a character's feet are on its costume, as a ratio of the frame
size: centered horizontally, on the art's ground line. Every character's
frames are 64x100 and drawn standing on row 95, with 5 empty rows below
the shoes (`Game/SpriteSheets/Delores.json`, `Dave.json`, `Sandy.json`,
`Coroner.json`: the lowest drawn row of every stand/walk frame is 94, 95
for a right-facing stand). That's 45px below the frame's center, where
DeloresDev draws the feet (measured against an in-game screenshot, to
within a pixel). DeloresDev keeps this inside its engine; TWP leaves it
to the game's scripts (`actorRenderOffset`).

A ratio, so it's the ground line only for a 100px-tall frame: a costume
of a different height would need its own.

-}
defaultAnchor : Vec2
defaultAnchor =
    vec2 0.5 0.95


{-| How far short of a character `approach` stops: TWP's `minDistX` and
`minDistY`.
-}
approachDistance : Vec2
approachDistance =
    vec2 30 15


{-| The one additional layer composited on top of the base head layer
(`head1`) --
DeloresDev's own idle "blink" behavior (`watchBlink` in the real engine: a
scripted layer-visibility toggle, not baked into any animation's frame
data). **Not universal** -- checked directly against
`Costumes/DeloresAnimation.json`: present for `stand_front`/`stand_right`,
absent for `stand_back` (no eyes visible from behind) and every `walk_*`
(never authored for walking) -- where it doesn't exist there's simply
no such layer to draw.
-}
blinkLayerName : String
blinkLayerName =
    "blink"


{-| How often a blink starts, and how long the closed-eyes frame stays
up -- picked, not measured: no real timing data exists for this (it's a
runtime script behavior in the original engine, not animation data).
Both are plain milliseconds so `isBlinking` can stay a pure function of
the wall clock, as frames are (`Engine.Animation.frameAt`) -- no
stored timer, no `Msg`, no subscription.
-}
blinkPeriodMs : Int
blinkPeriodMs =
    4000


blinkDurationMs : Int
blinkDurationMs =
    120


{-| A character's alternative heads, one mouth shape each: DeloresDev's
`hideDefaultLayers` (`ActorHelpers.dinky`) shows `head1`, the closed
mouth, and hides the rest. `head1` comes first.
-}
headLayerNames : List String
headLayerNames =
    [ "head1", "head2", "head3", "head4", "head5", "head6" ]


{-| The heads a talking character's mouth picks from, and how long each
pick lasts. DeloresDev has no lip-sync data, and makes the mouth up:
measured from two recordings of its characters talking (Natalie, and
Leonard under the QuickiePal's changing light; `design/Talking.md`),
every 6 or 7 frames, about 0.11 s, it shows one of `head1` to `head5`,
evenly at random, repeats allowed. `head6` never shows.
-}
talkingHeads : ( String, List String )
talkingHeads =
    ( "head1", [ "head2", "head3", "head4", "head5" ] )


mouthBeatMs : Int
mouthBeatMs =
    110


-- TYPES


{-| Actor state and definition at runtime.
-}
type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2

    {- A normalized 0..1 ratio (not pixels) describing where on the
       actor's own rendered costume `position` is anchored -- default
       `defaultAnchor`, the feet. Mirrors TWP's own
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

    {- Where another actor stands to use this one, and which way it faces
       there: what `resolveUsePlace` resolves, and `Actor.use_position`
       reads.
    -}
    , usePlace : UsePlace
    , interactive : Bool

    {- Whether the actor is drawn, TWP's node visibility (`setVisible`), set
       by `Actor.set_visible`. An actor that isn't visible can't be touched
       either (`findAt`), whatever `interactive` says, as in TWP, where
       `isTouchable` is false for an invisible node.
    -}
    , visible : Bool
    , sceneId : Maybe SceneId
    , motors : Motor.Motors
    , zakBehavior : Maybe Value

    {- What this actor shows right now (`Engine.Animation.Current`). A
       character starts on `"stand"`; an object on its `"default"`
       animation, or the `initial_state` its definition gives
       (`Engine.Animation.resting`). `Nothing` when it shows nothing: a
       trigger, a spot, a hotspot-only object like a street exit, or an
       object with neither, until a script gives it a state.
    -}
    , animation : Maybe Animation.Current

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

    {- Whether the scene's lights and ambient color light this actor
       (`Engine.Lighting`), DeloresDev's `actorUseLighting`/
       `objectUseLighting`. `Actor.make` turns it on for characters and
       off for objects: `actorUseLighting` is never called in DeloresDev's
       scripts while `objectUseLighting(obj, YES)` is, so characters
       presumably start lit and objects opt in. No native sets it yet.
    -}
    , useLighting : Bool

    {- How far the actor is shifted from `position` (`Actor.set_offset`),
       DeloresDev's `objectOffset`/`objectOffsetTo`, TWP's `Node::_offset`:
       set at once, or slid over time (`Engine.Motor.slide`). It moves what's
       drawn, the hotspot and the use position (`Engine.Actor.toEntity`/
       `absHotspot`/`resolveUsePlace`), but not `position` itself: scripts still
       read the unshifted position (`Actor.position`), and the shift is
       worked out from it (the Diner's fireball). Nor z-order or
       pathfinding. Not `anchor` either, which is where on the costume
       `position` sits. Back to zero, and any slide stopped, when the actor
       changes scene (`Engine.Actor.placeIntoScene`), as TWP's
       `Object::setRoom` does.
    -}
    , offset : Vec2

    {- Whether the actor walks faster (`Engine.Motor`), DeloresDev's
       `actorFastWalk` (`Engine.Actor.setFastWalk`). It lasts until the
       actor stops: arriving, or `Motor.stopWalking`. A new destination mid-walk
       doesn't stop it, so it keeps going fast.
    -}
    , fastWalk : Bool
    }


{-| A point in the scene and the direction to face there: what a spot is.
-}
type alias Place =
    { position : Vec2, facing : Direction }


{-| Where another actor stands to use an actor, and which way it faces.

  - `Relative`: an offset from the actor, so it moves with it. An
    object's comes from its scene file (`usePosition`/`useDirection`); a
    character's is zero by default, its feet.
  - `Fixed`: a place in the scene, copied from a spot or an object by
    `Actor.set_use_position` (DeloresDev's `actorUsePos(actor, spot)`).
    It stays put while the actor walks: Dave moves around behind the
    counter, but he's always talked to from `daveTalkSpot`.

-}
type UsePlace
    = Relative { offset : Vec2, facing : Direction }
    | Fixed Place


actorsInScene : Maybe SceneId -> Dict ActorId Actor -> List Actor
actorsInScene maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.sceneId == maybeId
        )
        actors
        |> Dict.values


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    { actor | position = position }


setUsePlace : UsePlace -> Actor -> Actor
setUsePlace value actor =
    { actor | usePlace = value }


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


setScene : SceneId -> Actor -> Actor
setScene sceneId actor =
    { actor | sceneId = Just sceneId }


setInteractive : Bool -> Actor -> Actor
setInteractive value actor =
    { actor | interactive = value }


setVisible : Bool -> Actor -> Actor
setVisible value actor =
    { actor | visible = value }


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


{-| Replaces what the actor shows. A name its art doesn't have draws
nothing (`toEntity`).
-}
setAnimation : String -> Playback -> Actor -> Actor
setAnimation =
    Animation.set


{-| DeloresDev's `objectState`: records `state` and shows the animation
of the same name (`setAnimation`). `Settled` for its `INSTANT` form.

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


{-| A warning for giving `actor` the state `state` when its art has no
animation of that name, so it would show nothing: likely a typo, since a
state is the name of the animation shown (`design/Objects.md`). `Nothing`
when the art has it, and for an object with no art at all (a spot, a
hotspot-only street exit), whose state is plain data.
-}
stateWarning : Zipper Scene -> String -> Actor -> Maybe String
stateWarning scenes state actor =
    let
        animations =
            objectAnimations scenes actor
    in
    if List.isEmpty animations || Animation.find state animations /= Nothing then
        Nothing

    else
        Just
            (actor.name
                ++ " has no \""
                ++ state
                ++ "\" animation, so it shows nothing (its art has: "
                ++ String.join ", " (List.map .name animations)
                ++ ")"
            )


{-| The animations `actor` has as an object of its scene, from the scene's
file: none for a character.
-}
objectAnimations : Zipper Scene -> Actor -> List Animation
objectAnimations scenes actor =
    Zipper.toList scenes
        |> List.filter (\scene -> Just scene.id == actor.sceneId)
        |> List.concatMap .objects
        |> List.filter (\object -> object.name == actor.name)
        |> List.concatMap .animations


{-| The color an actor's lines are drawn in: its table's `talk_color`, a
`"#rrggbb"` or `"#rrggbbaa"` string, or white without one -- DeloresDev's
`base_actor.talkColor()` (`ActorHelpers.dinky`), which `_startSayline`
asks each time a line starts.
-}
talkColor : World game -> Actor -> Color
talkColor state actor =
    case actor.zakBehavior |> Maybe.andThen (\table -> Zak.getField "talk_color" table state) of
        Just (String color) ->
            Color.Extra.fromString color

        _ ->
            Color.white


{-| Turns fast walking on or off (see the `fastWalk` field). Turned on,
it also speeds up a walk already under way.
-}
setFastWalk : Bool -> Actor -> Actor
setFastWalk on actor =
    { actor | fastWalk = on }


{-| `sourceSize` is the actor's own rendered costume size (pixels), used to
resolve `actor.anchor`'s normalized ratio -- see `anchorOffset`'s own doc.
`vec2 0 0` for an actor with no costume, a no-op (matches this function's
own pre-anchor behavior).

Going into a different scene clears `offset` and stops any slide of it,
as TWP's `Object::setRoom` does (`stopObjectMotors`); placing it again in
the same scene keeps both.
-}
placeIntoScene : Vec2 -> Vec2 -> Direction -> SceneId -> Actor -> Actor
placeIntoScene sourceSize position direction sceneId actor =
    let
        offsetReset =
            if actor.sceneId == Just sceneId then
                actor

            else
                Motor.setOffset Vector2.zero actor
    in
    { offsetReset | sceneId = Just sceneId, direction = direction }
        |> setPosition (Vector2.sub position (anchorOffset sourceSize actor))


{-| One real `Actor` per `scene.objects[]` entry, keyed by id -- closes
the gap where Diner's 49 scene objects (hot dogs, cash register, doors,
walk-to spots, ...) were rendered by `Engine.Scene`'s own WebGL pipeline
but didn't exist as `Actor`s at all: not clickable (`findAt` only ever
sees `model.actors`), not walkable-to, not Zak-scriptable. Once these are
in the game *before* the boot scripts run, `define_scene` attaches each
`define_object` it holds to its object by id (`Engine.Script.System`'s
`_attach_scene`). Replaces the old, never-wired-in `Engine.Scene.BoundObject`/`bind`
design with a real `Actor` directly, rather than a separate bridge type.

Allocates the objects' ids: `nextId` onward, in file order, returning the
next free id so the caller can number every scene's objects in one run
(from `Engine.firstObjectId`, as TWP's `newObjId`). Names repeat across
scenes (`star1`, `streetLight1`, ...); ids don't.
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
authored from scene JSON, actors defaulting to *"a sort order of their Y
position"* (`objectSort`'s own doc comment, `objlib.cpp:810-823`).

Reuses `objectZOrder`'s own formula/offset unchanged, rather than
inventing a second one -- an actor's Y is turned into a "virtual"
authored `zOrder` by inverting it against the scene's own height (bigger
`y` = closer to the camera = smaller virtual `zOrder` = bigger key =
drawn later/in front, the same direction `engines/twp`'s own convention
implies), then run through the exact same function real objects already
use. Two boundary properties fall out for free, for any scene: an actor
at the very back (`y = 0`) keys under every object whose own authored
`zOrder` is less than that scene's height (real data never approaches
this -- `Diner`'s own real range is `44-168`, well under its `180`
height); an actor at the very front (`y = sceneHeight`) keys at `1000`,
at or above every real (positive-`zOrder`) object, with no such bound.
Verified against `Game/Diner.json`'s own real numbers (`sceneHeight =
180`): `kitchen`'s `zOrder = 74` (key `926`) -- an actor at `y = 104`
(Dave's own authored spot) keys `924`, under it (occluded, correct
against the real game's own reference rendering); an actor at `y = 150`
keys `970`, over it (drawn in front, correct).

Called once per frame per costumed actor, not cached -- see `Main.elm`'s
`playingUpdate`, `AnimationFrame` branch, the same place `actor.position`
itself already gets recomputed every frame. `y` is expected to already
be anchor-resolved (`absAnchor`'s "feet" point, not the raw sprite-center
`actor.position`) -- the same Y source `Engine.Scene.scaleAt`'s own
scene-driven scale curve already uses, for the same reason (a real,
non-trivial difference for the default anchor, at the feet).
-}
actorZOrder : Float -> Float -> Int
actorZOrder sceneHeight y =
    objectZOrder (round (sceneHeight - y))


{-| **No longer visually inert** -- this actor's own costume resolution
(`Actor.costumeName`) still resolves `Nothing` (an object-actor has no
`default_costume` field), but `Main.elm`'s own costume-resolution step
falls back to this object's `ObjectEntry.animations` (its own scene's
already-loaded sheet/texture) once `costumeName` comes up empty, so it
renders through the exact same `Actor.toEntity` every costumed actor
does -- see `design/Engine Implementation.md`'s "Costume" section.
`anchor`/`direction`/`motors` are still left at `make`'s own defaults --
confirmed dead reads for any actor whose resolved costume has no
`layers` (every object-sourced one): a `vec2 0 0` `sourceSize` makes
`anchor` a no-op regardless (see `anchorOffset`'s own doc), and there's
no rig-layer walk/direction pose to select for a flat animation either.

Fields that matter to the *logic* layer are mapped: `position`, `hotspot`
(from `object.hotspot`, `Rect.zero` when absent), `interactive`
(from `object.kind` -- see below), `usePlace` (a `Relative` one, from
`object.usePosition`/`.useDirection`, where a click walks to), and
`zOrder` (from `object.zOrder`, scaled through `objectZOrder` -- the one field that *is* now about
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
not plain top-down scene-space Y the way `Actor.position` is everywhere
else) -- `objectActor` used to flip all three itself, at construction
(`Scene.objectPositionY` for `position`, `toAdditiveHotspot`/
`toAdditiveOffset` for the other two, converting `hotspot`/`usePosition`
into the plain top-down-additive offsets `absHotspot`/`resolveUsePlace`
expect). `scripts/convert_wimpy.py` now bakes all three flips in once, at
conversion time, the same way it already does for `walkboxes[].polygon`
-- so `object.position`/`.hotspot`/`.usePosition` are already exactly
the values this function needs, no `sceneHeight` parameter required
anymore (see this feature's own plan doc, "Normalize Y-coordinates at
the source for every remaining game entity", and `Tools/SceneStudio.elm`'s
own matching update).
-}
objectActor : ActorId -> SceneId -> ObjectEntry -> Actor
objectActor id sceneId object =
    make id object.name
        |> setPosition object.position
        |> setScene sceneId
        |> setInteractive (object.kind == Scene.Default)
        |> setHotspot (Maybe.withDefault Rect.zero object.hotspot)
        |> setUsePlace
            (Relative
                { offset = Maybe.withDefault Vector2.zero object.usePosition
                , facing = Maybe.withDefault Right object.useDirection
                }
            )
        |> setZOrder (Maybe.withDefault (objectZOrder 0) (Maybe.map objectZOrder object.zOrder))
        |> (\actor -> { actor | animation = Animation.resting "default" object.animations })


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
`sourceSize * anchor - sourceSize / 2` -- e.g. `defaultAnchor` on a 64x100
costume works out to `(0, 45)`, the feet 45px *below* `position` in this
engine's Y-down scene space. Written that way round rather than as
`sourceSize * (anchor - 0.5)`: `0.95 - 0.5` isn't exact in floating point,
and would put the feet at `44.99999999999999`. `vec2 0 0`
for `sourceSize` (no costume) always resolves to `(0,0)` regardless of
`anchor`, matching this function's pre-anchor no-op behavior exactly.
-}
anchorOffset : Vec2 -> Actor -> Vec2
anchorOffset sourceSize actor =
    vec2 (sourceSize.x * actor.anchor.x - sourceSize.x / 2) (sourceSize.y * actor.anchor.y - sourceSize.y / 2)


{-| Where `actor.anchor` currently sits in scene space -- see
`anchorOffset`'s own doc for what `sourceSize` needs to be and why.
-}
absAnchor : Vec2 -> Actor -> Vec2
absAnchor sourceSize actor =
    Vector2.add actor.position (anchorOffset sourceSize actor)


make : ActorId -> String -> Actor
make id name =
    { id = id
    , name = name
    , position = Vector2.zero
    , anchor = defaultAnchor
    , direction = Right
    , hotspot = Rect.zero
    , usePlace = Relative { offset = Vector2.zero, facing = Right }
    , interactive = True
    , visible = True
    , sceneId = Nothing
    , motors = Motor.none
    , zakBehavior = Nothing
    , animation = Just { name = "stand", playback = Animation.looping }
    , state = Nothing
    , currentCostume = Nothing
    , zOrder = objectZOrder 0
    , hiddenLayers = Set.empty
    , ignoresWalkboxes = False
    , facingLock = Nothing
    , useLighting = Engine.isCharacter id
    , offset = Vector2.zero
    , fastWalk = False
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


{-| Stamps on every actor's table the flag `Actor.is_walking` reads,
`_is_walking`. An actor with no table is skipped.

It stays stamped while the walks still queue an effect (`actionNatives`):
a walk writes the flag it will produce right away (`expectLiveState`), so
a script sees its own walk at once, before the effect is applied. It goes
once the walks change the game directly (`design/TWP-like Model.md`,
B.4). The other questions read the game (`Engine.Script.Actor`).
-}
refreshLiveState : Dict ActorId Actor -> World game -> World game
refreshLiveState actors state =
    Dict.foldl (\_ actor state_ -> stampActor actor state_) state actors


{-| Sets `stampActor`'s flag (`_is_walking`) on `actorValue` right away, to
what the effect a walk native just queued will make it.

Effects are applied at the start of the next frame, and the flags are
only refreshed after that, so without this a script reading
`Actor.is_walking(actor)` right after `Actor.walk_to(actor, ...)` would
still see `false`. (The waits, `Thread.wait_while_walking` and its
siblings, don't need it: they read the actors in the game, from the next
frame on, `Engine.Script.Thread`.) The next `refreshLiveState` overwrites
the guess with the real value: a walk that turns out not to happen (no
path, already there) reads `true` for that one frame.
-}
expectLiveState : String -> Bool -> Value -> World game -> World game
expectLiveState field flag actorValue state =
    Zak.setField field (Bool flag) actorValue state


stampActor : Actor -> World game -> World game
stampActor actor state =
    case actor.zakBehavior of
        Just ((Table _) as table) ->
            state
                |> Zak.setField "_is_walking" (Bool (Motor.isWalking actor)) table

        _ ->
            state


-- COSTUME


{-| An actor's own costume name -- `actor.currentCostume` (an explicit
runtime override, set by `Actor.set_costume`/`setCostume`) if one
is set, else `defaultCostumeName`'s own static, Zak-identity-derived
read. A second actor needing a costume needs no new Elm code at all, just
its own real `default_costume` field plus a real costume JSON asset --
see `Main.elm`'s `costumeEntity`/`tryStartPlaying`, which both consume
this generically.
-}
costumeName : World game -> Actor -> Maybe String
costumeName world actor =
    case actor.currentCostume of
        Just name ->
            Just name

        Nothing ->
            defaultCostumeName world actor


{-| `actor.zakBehavior`'s `default_costume` field (`Delores`/`Coroner`'s
own real `define_actor(..., { default_costume = "..." })` in `Boot.zak`)
-- rather than any hardcoded per-actor name. `Nothing` for any actor with
no `zakBehavior` at all, or none whose table defines this field (every
scene-object actor, e.g. `MainStreetDoor`) -- same as "no costume" today.
What `costumeName` (above) falls back to once `currentCostume` has
nothing to say.
-}
defaultCostumeName : World game -> Actor -> Maybe String
defaultCostumeName world actor =
    actor.zakBehavior
        |> Maybe.andThen (\value -> Zak.getField "default_costume" value world)
        |> Maybe.andThen
            (\value ->
                case value of
                    String name ->
                        Just name

                    _ ->
                        Nothing
            )


{-| Sets `actor.currentCostume` (`Actor.set_costume`).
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


{-| Whether the wall clock currently falls inside a blink's brief
"eyes closed" window -- a pure, stateless read of the current time, not a
stored per-actor timer. Deliberately not randomized and not gated on
`isTalking` -- both real refinements, both separate, later work.
-}
isBlinking : Posix -> Bool
isBlinking time =
    modBy blinkPeriodMs (Time.posixToMillis time) < blinkDurationMs


{-| The head layer a talking actor shows at `time`, out of `layerNames`
(the current animation's): one of `talkingHeads`, picked again every
`mouthBeatMs`, or `head1` when the animation doesn't have the one
picked.

The pick is seeded from the actor's id and the `mouthBeatMs`-long slot
`time` falls in, so it's a function of the time alone, like a frame
(`Engine.Animation.frameAt`), and two actors talking at once don't move
their mouths together. Ids stay well under 65536, so no two actors share
a seed.

-}
talkingHead : Posix -> Actor -> List String -> String
talkingHead time actor layerNames =
    let
        slot =
            Time.posixToMillis time // mouthBeatMs

        ( first, rest ) =
            talkingHeads

        ( picked, _ ) =
            Random.step (Random.uniform first rest) (Random.initialSeed (slot * 65536 + actor.id))
    in
    if List.member picked layerNames then
        picked

    else
        first


{-| Turns a non-looping animation that has played through into `Settled`,
TWP's `Anim::disable()` (`Engine.Animation.isFinished`). What's drawn
doesn't change, the last frame either way; what changes is that the actor
is no longer animating (`isAnimating`). `animations` are the actor's own
(its costume's, or its scene object's); a name that isn't one of them
settles too, as TWP has no animation to play then.
-}
settleIfFinished : Posix -> List Animation -> Actor -> Actor
settleIfFinished time animations actor =
    case actor.animation of
        Just current ->
            let
                finished =
                    case Animation.resolve (shownDirection actor) current.name animations of
                        Just animation ->
                            Animation.isFinished time current.playback animation

                        Nothing ->
                            True
            in
            if finished then
                { actor | animation = Just { current | playback = Settled } }

            else
                actor

        Nothing ->
            actor


{-| The animation triggers the actor reaches between the frame shown at
`before` and the one at `now` (`Animation.triggersReached`), `previous`
being the animation it showed at `before`. `animations` are its own, as
for `settleIfFinished`.

An animation that replaced another since `before` fires as a fresh
start, never on the first frame it shows: one just played starts at the
time of the frame that played it (`Actor.play_animation`, from
`lastFrameTime`), no earlier than `before`, so it counts from its own
start; the stand and walk loops run on the shared clock
(`Animation.looping`), long started, so one that just came in fires from
its next frame on.

-}
triggersReached : Posix -> Posix -> Maybe Animation.Current -> List Animation -> Actor -> List String
triggersReached before now previous animations actor =
    case actor.animation of
        Just current ->
            let
                from =
                    case current.playback of
                        Playing { startTime } ->
                            if previous /= Just current && Time.posixToMillis startTime < Time.posixToMillis before then
                                now

                            else
                                before

                        Settled ->
                            now
            in
            case Animation.resolve (shownDirection actor) current.name animations of
                Just animation ->
                    Animation.triggersReached from now current.playback animation

                Nothing ->
                    []

        Nothing ->
            []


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


{-| Which of a layered animation's own layers should draw this frame,
paired with each one's own original index (needed for z-order --
`toEntity` -- and stable regardless of how many layers end up
filtered out here). A layer draws unless it's named in `actor.
hiddenLayers` -- `Actor.hide_layer`/`Actor.show_layer`'s whole reason to
exist -- with one surviving special case: `blinkLayerName` additionally
needs its own existing timing gate (a real, scripted idle behavior in
DeloresDev, `watchBlink` -- not something author-controlled visibility
alone should govern). And while the actor talks, the mouth: of the
head layers (`headLayerNames`), only `talkingHead`'s draws, whatever
`hiddenLayers` says, since the scripts hide every head but `head1`.
Unless the scripts hid `head1` itself: that actor rests on another head
set (Ransome's `head_nm`), so its heads keep following `hiddenLayers`.
Every other layer only ever depends on `hiddenLayers`.

Pure and `SpriteSheet`/WebGL-free on purpose, unlike `toEntity`
itself -- direct unit tests can hand this hand-built layers and an
`Actor` without needing a real texture/sprite sheet at all.
-}
visibleLayers : Posix -> Actor -> List Layer -> List ( Int, Layer )
visibleLayers time actor layers =
    let
        shownByScripts layer =
            not (Set.member layer.name actor.hiddenLayers)
                && (layer.name /= blinkLayerName || (isBlinking time && Maybe.map .name actor.animation == Just "stand"))

        draws =
            if Motor.isTalking actor && not (Set.member (Tuple.first talkingHeads) actor.hiddenLayers) then
                let
                    head =
                        talkingHead time actor (List.map .name layers)
                in
                \layer ->
                    if List.member layer.name headLayerNames then
                        layer.name == head

                    else
                        shownByScripts layer

            else
                shownByScripts
    in
    layers
        |> List.indexedMap Tuple.pair
        |> List.filter (\( _, layer ) -> draws layer)


{-| An actor's own animation bundle for this frame: the animation list it
draws from, and the sprite sheet/texture its frames crop from.
`Main.elm`'s job is resolving which of the two sources (a character's
costume, `Costumes/<Name>.json`, or a scene object's own
`ObjectEntry.animations`) applies for a given actor; this type is
deliberately source-agnostic, just "whatever ended up resolving."
-}
type alias CostumeAssets =
    { animations : List Animation
    , spriteSheet : SpriteSheet
    , texture : Texture
    }


{-| The scale an actor is drawn at, given the scene's scale curve at its
feet (`scale`, resolved by `Main.elm`'s `actorEntities`): only characters
follow the curve, as in TWP, where the scaling belongs to the actor's own
node (`ActorNode::getScale`, `engines/twp/scenegraph.cpp`). Scene objects
always draw at 1, whatever their animations look like.
-}
renderScale : Float -> Actor -> Float
renderScale scale actor =
    if Engine.isCharacter actor.id then
        scale

    else
        1


{-| An actor's own entities for this frame, one path for every actor:

  - `actor.animation` is looked up in `costumeAssets.animations` for the
    direction the actor is shown facing (`Engine.Animation.resolve`);
  - each of its visible layers (`Engine.Animation.layers`, `visibleLayers`:
    `actor.hiddenLayers`, the blink) is a sprite of its current frame
    (`Engine.Animation.frameAt`), at `actor.zOrder + index`, moved by the
    frame's own offset (`Engine.Animation.offsetAt`);
  - every sprite shares the same placement: mirrored when the actor faces
    left (scene objects always face right), and scaled by `renderScale`
    around `pivot`.

`[]` for an actor showing nothing (`actor.animation` is `Nothing`), or
when the name doesn't resolve to one of its animations.

`scale` is the scene's scale curve at the actor's feet (`Main.elm`'s
`actorEntities`, `Engine.Scene.scaleAt`), and `pivot` the point it scales
around: the anchor-adjusted "feet" (`Actor.absAnchor`), not
`actor.position`, the sprite's own center, or a scaled actor's feet
visibly detach from the ground (see `Engine.Sprite.toEntity`).
-}
toEntity : Mat4 -> Vec2 -> Color -> Posix -> CostumeAssets -> Float -> Vec2 -> Actor -> List ( Int, Entity )
toEntity projectionMatrix camera ambientColor time costumeAssets scale pivot actor =
    case actor.animation of
        Nothing ->
            -- Nothing to show: a trigger, a spot, a hotspot-only object, or
            -- an object with no `default` art and no state yet.
            []

        Just current ->
            let
                direction =
                    shownDirection actor

                -- There's no left-facing art (`Engine.Animation.suffix`).
                flipped =
                    direction == Left

                -- `offset` moves the whole sprite, the pivot it scales
                -- around included.
                sprite zOrder position frameName =
                    SpriteSheet.frame frameName costumeAssets.spriteSheet
                        |> Maybe.map
                            (\geometry ->
                                ( zOrder
                                , Sprite.toEntity projectionMatrix camera ambientColor costumeAssets.texture (Vector2.add position actor.offset) (Vector2.add pivot actor.offset) (renderScale scale actor) flipped geometry
                                )
                            )

                layerSprite animation ( index, layer ) =
                    Animation.frameAt time current.playback animation layer
                        |> Maybe.andThen
                            (\frame ->
                                sprite (actor.zOrder + index) (Vector2.add actor.position (Animation.offsetAt flipped frame.index layer)) frame.name
                            )
            in
            Animation.resolve direction current.name costumeAssets.animations
                |> Maybe.map (\animation -> visibleLayers time actor (Animation.layers animation) |> List.filterMap (layerSprite animation))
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
follow the scene JSON's order.

Hotspots genuinely overlap in real scenes (Diner's `hotDog1` over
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
                    && actor.visible
                    && Rect.isPointInside point (absHotspot actor)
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


{-| Start moving actor toward `target` (a scene-space anchor/floor point --
the same "where should this actor's feet end up" point every caller
already passes, e.g. a click position or `Actor.walk_to`'s own argument),
routed through the scene's walk `regions` (`Engine.Scene`'s `walkRegions`)
via `Engine.Pathfinding.findPath` rather than a raw straight line --
unless `actor.ignoresWalkboxes` (`Actor.use_walkbox_set(actor, false)`),
which skips pathfinding entirely and walks directly, matching every real
DeloresDev call to `actorUseWalkboxSet` (100% "disable"). `regions` is
empty for a scene with no walkboxes authored yet --
`Engine.Pathfinding.findPath`'s own "no data, no pathfinding" rule then
degenerates to today's exact pre-pathfinding behavior, a real regression
risk this rule avoids.

The route then goes to `Engine.Motor.walk`, which plays `"walk"` and,
at the end, `"stand"`. `sourceSize` is the actor's own rendered costume
size (pixels), see `anchorOffset`'s own doc -- needed both for the anchor
point pathfinding itself is queried with, and to convert each returned
anchor-space waypoint back into `actor.position`-space, which is what a
walk moves.

Already at the (possibly walkbox-clamped) target, there's no walk to
make: any walk under way stops, and the actor turns to `facing`, if any,
right away. Otherwise it turns to `facing` once the walk ends.
-}
walkTo : Vec2 -> List Pathfinding.Region -> Vec2 -> Maybe Direction -> Actor -> Actor
walkTo sourceSize regions target facing actor =
    let
        usableRegions =
            if actor.ignoresWalkboxes then
                []

            else
                regions

        anchorPath =
            Pathfinding.findPath usableRegions (absAnchor sourceSize actor) target

        toPosition anchorPoint =
            Vector2.sub anchorPoint (anchorOffset sourceSize actor)
    in
    Motor.walk (List.map toPosition anchorPath) facing actor


{-| Where an actor whose feet are at `walkerFeet` walks to reach `target`
(whose costume is `targetSize`), and which way it then faces -- TWP's
`Object::walk(actor, obj)` (`engines/twp/object.cpp`):

  - an object (or spot): its use place (`resolveUsePlace`, what
    `Actor.use_position` reads);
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
                resolveUsePlace targetSize target
        in
        { position = use.position, facing = Just use.facing }


{-| Where an actor goes to use `target`, and which way it then faces
(`target.usePlace`, resolved into the scene):

  - `Relative`: `target`'s anchor plus its offset and the use offset, and
    the use direction (TWP's `Object::getUsePos`);
  - `Fixed`: the place as it is, wherever `target` has walked to.

Where `walk_to` takes an actor to an object, where `place_at` puts one
at a spot (TWP's `actorAt(actor, spot)`), where a door puts the actor
coming through it, and what `Actor.use_position` reads
(`Engine.Script.Actor`).
-}
resolveUsePlace : Vec2 -> Actor -> Place
resolveUsePlace targetSize target =
    case target.usePlace of
        Relative { offset, facing } ->
            { position = Vector2.add (absAnchor targetSize target) (Vector2.add target.offset offset)
            , facing = facing
            }

        Fixed place ->
            place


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


-- ZAK NATIVES ("Actor.*" actions)


{-| The `Actor.*` natives that still queue an effect (`Zak.emitEffect`):
the walks and `place_at`, which `Main` applies at the start of the next
frame (`Engine.toWorldChange`, `applyChanges`), and the questions that
read what they stamp (`is_walking`) or set (`current`).
`Engine.Script.Actor` puts them in the `Actor` table, next to the natives
that act on the game, until they move up there too
(`design/TWP-like Model.md`, B.4).

The tables a script passes in are read with `Zak.getField` and
`Engine.actorId`.
-}
actionNatives : List ( String, Zak.Native game )
actionNatives =
    [ ( "walk_to", Zak.nativeFunction walkToNative )
    , ( "place_at", Zak.nativeFunction placeAtNative )
    , ( "stop_walking", Zak.nativeFunction stopWalkingNative )
    , ( "walk_forward", Zak.nativeFunction walkForwardNative )
    , ( "is_walking", Zak.nativeExpression "function(actor): return actor._is_walking end" )
    , ( "current", Zak.nativeFunction (Engine.reservedGlobal "_current_actor") )
    ]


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
walkToNative : List Value -> World game -> Result Problem ( Value, World game )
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
walkToPositionEffect : World game -> Value -> ActorId -> Value -> List Value -> Result Problem ( Value, World game )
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


{-| `Actor.stop_walking(actor)` — queues a `"stop_walking"` effect naming
`actor`'s id. `Main.elm`'s own handler ends its walk
(`Engine.Motor.stopWalking`), the mirror of how `Actor.shut_up` stops
talking (`Engine.Motor.silence`).
`actor._is_walking` turns `false` at once (`expectLiveState`).
-}
stopWalkingNative : List Value -> World game -> Result Problem ( Value, World game )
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
walkForwardNative : List Value -> World game -> Result Problem ( Value, World game )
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


{-| `Actor.place_at(actor, scene, target)`, DeloresDev's
`actorAt(actor, room, pos|object|actor)`: puts `actor` into `scene`, and
stops it walking.

  - `target` an object, a spot or another actor (any table with an
    `_id`): queues `"place_at_object"` with the three ids. The actor goes
    to the target's use position, facing its use direction (`resolveUsePlace`),
    worked out when it's applied, from the live actors. A target that
    belongs to a scene (`_scene_id`, stamped by `define_scene`) must
    belong to `scene`.
  - `target` a position (`{ x, y }`): queues `"place_at_position"`.

The scene is always given. DeloresDev also has `actorAt(actor, spot)`,
taking the scene from the spot, which hides a scene change in the call; it
isn't ported.
-}
placeAtNative : List Value -> World game -> Result Problem ( Value, World game )
placeAtNative args world =
    case args of
        [ actorValue, sceneValue, targetValue ] ->
            case ( Engine.actorId world actorValue, Engine.sceneId world sceneValue ) of
                ( Nothing, _ ) ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

                ( _, Nothing ) ->
                    Err (TypeError { expected = "a scene table (with an id field)", got = sceneValue })

                ( Just actorId, Just sceneId ) ->
                    case Engine.actorId world targetValue of
                        Just targetId ->
                            case numberField world targetValue "_scene_id" of
                                Just targetSceneId ->
                                    if round targetSceneId == sceneId then
                                        Ok ( Nil, Zak.emitEffect "place_at_object" [ Engine.idValue actorId, Engine.idValue sceneId, Engine.idValue targetId ] world )

                                    else
                                        Err (TypeError { expected = "an object or spot of that same scene", got = targetValue })

                                Nothing ->
                                    Ok ( Nil, Zak.emitEffect "place_at_object" [ Engine.idValue actorId, Engine.idValue sceneId, Engine.idValue targetId ] world )

                        Nothing ->
                            case ( numberField world targetValue "x", numberField world targetValue "y" ) of
                                ( Just x, Just y ) ->
                                    Ok ( Nil, Zak.emitEffect "place_at_position" [ Engine.idValue actorId, Engine.idValue sceneId, Number x, Number y ] world )

                                _ ->
                                    Err (TypeError { expected = "a { x, y } position, or an object, spot or actor table", got = targetValue })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


numberField : World game -> Value -> String -> Maybe Float
numberField state value fieldName =
    case Zak.getField fieldName value state of
        Just (Number n) ->
            Just n

        _ ->
            Nothing
