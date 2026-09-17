module Engine exposing
    ( Actor
    , ActorId
    , Motor(..)
    , PendingVerb
    , PlayingAnimation
    , Scale
    , SceneId
    , SignalId
    , TalkingData
    , VerbId
    , WalkingData
    , WorldChange(..)
    , actorsInRoom
    , broadcast
    , inventory
    , inventoryId
    , lock
    , release
    , updateActor
    , updateRunLock
    )

{-| Core game engine types. We put everything here to avoid circular imports.
See `Engine.Actor`/`Engine.Scene` for helper functions that work with these types.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Direction exposing (Direction(..))
import Fx exposing (..)
import Engine.Geometry as Geometry exposing (Rect)
import Set exposing (Set)
import Time exposing (Posix)
import Zak.Runtime exposing (Value)


{-| Special room id for inventory.
-}
inventoryId =
    "$Inventory"



-- ACTOR


type alias ActorId =
    String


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
    , playingAnimation : Maybe PlayingAnimation

    {- Which costume this actor is *currently* wearing, overriding the
       static `default_costume` read off `zakBehavior` (`Engine.Actor.
       costumeName`) -- the exact same override-shape `playingAnimation`
       above already is for animation names. `Nothing` (the default) means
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
       `Actor.make`'s default is the real costumed-actor constant
       (`Engine.Actor.costumeZOrder`); `Engine.Actor.objectActor` sets it
       from the object's own authored `ObjectEntry.zOrder`, scaled through
       the existing `Engine.Scene.objectZOrder` -- the numeric-range
       scheme itself is unchanged, just relocated onto `Actor` instead of
       recomputed every render call. See `design/Engine Implementation.md`'s
       "Costume" section for the full reasoning.
    -}
    , zOrder : Int

    {- Named layers this actor's own costume rig should *not* draw this
       frame, even though its resolved animation defines them -- every
       layer draws by default unless named here (`Engine.Actor.
       rigEntities`/`visibleLayers`). Mirrors DeloresDev's real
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

    {- A verb call deferred until this actor finishes walking to reach its
       target -- mirrors DeloresDev's own `actor._exec` directly (see
       `Engine.Actor.runScript`'s own doc for the full mechanic this ports).
       Set by `runScript` instead of dispatching the verb immediately;
       resolved (dispatched for real, then cleared) by `Engine.Actor.
       resolvePendingVerb`, called either the moment `walkTo` turns out not
       to need a walk at all (already in reach) or once the `Walking` motor
       started for it actually completes.
    -}
    , pendingVerb : Maybe PendingVerb
    }


{-| A verb call queued on an actor, to run once it finishes walking to reach
`targetId` -- see `Actor.pendingVerb`'s own doc.
-}
type alias PendingVerb =
    { verb : VerbId
    , noun2 : Maybe ActorId
    , targetId : ActorId
    }


{-| An actor's own current, explicitly-requested animation override --
set by `Actor.play_animation` (`Engine.Actor.setPlayingAnimation`),
overriding the direction/`isWalking`-derived default (`Engine.Actor.
animationName`) until something else changes it: a new `play_animation`
call, or the actor starting to walk (`Engine.Actor.walkTo` clears it).
Not a `Motor` -- a played animation
blocks nothing and needs no per-tick `dt` advancement the way `Walking`/
`Talking` do (see `Motor`'s own doc); freeze-vs-loop is computed
statelessly from `startTime` at render time instead (`Engine.Actor.
frameNameAt`). `loop = False` freezes on the animation's own last frame
once it's played through once -- no auto-revert-to-idle, by design (see
this session's own plan history for why: no plumbing exists today to
know a costume's own frame-count/fps from inside `Actor.update`, and nothing
evidences the real engine needing it either).
-}
type alias PlayingAnimation =
    { name : String
    , loop : Bool
    , startTime : Posix
    }


{-| Something an actor is currently doing that plays out over time. An actor
can have several motors active at once (e.g. walking and talking
simultaneously) — at most one of each kind, enforced by whoever starts one
(see `Actor.replaceMotor`), not by this type itself.
-}
type Motor
    = Walking WalkingData
    | Talking TalkingData


type alias WalkingData =
    { startingDir : Vec2
    , target : Vec2

    {- The rest of a walkbox-pathfound route still left to walk after
       `target`, in order -- `[]` for an ordinary, single-leg walk (an open
       room, or `ignoresWalkboxes`). `Engine.Actor.updateWalking` pops the
       next waypoint here (starting a fresh leg towards it) instead of
       stopping outright, once this leg's own overshoot-stop condition
       fires -- see that function's own doc.
    -}
    , remaining : List Vec2
    }


type alias TalkingData =
    { text : String
    , timeout : Float
    }


-- SCENE


type alias SceneId =
    String


type alias Scale =
    { minScale : Float
    , minY : Float
    , maxScale : Float
    , maxY : Float
    }



-- VERBS


{-| A verb's identity is just its own Zak field name (`"verb_look_at"`,
`"verb_use"`, a custom object-specific `"verb_dial"`, ...) -- there is no
closed set of verbs, matching DeloresDev's own Dinky-side model
(`Scripts/Helpers/VerbHelpers.dinky`'s `registerVerbs`: a verb exists on
an object purely by structural presence of a `"verb_"`-prefixed field,
never a fixed dispatch type). See `Verb.elm` for the named constants and
display-name/line helpers built on top of this alias.
-}
type alias VerbId =
    String



-- WORLD


{-| A rendering or world change triggered by actor verb logic.
-}
type WorldChange
    = ActorSay ActorId String
    | ActorWalkTo ActorId Vec2
    | ActorPickUp ActorId
    | ActorSetDirection ActorId Direction
    | ActorPlayAnimation ActorId String Bool
    | ActorUpdate ActorId (Actor -> Actor)
    | ChangeRoom ActorId ActorId
    | CreateActor ActorId Value
    | SelectActor ActorId
    | ActorPlaceAt ActorId SceneId Vec2
    | ActorSetCostume ActorId String
    | ActorSetUsePosition ActorId Vec2 Direction
    | ActorStopWalking ActorId
    | ActorWalkForward ActorId Float
    | ActorSetHotspot ActorId Rect
    | ActorSetLayerVisible ActorId String Bool
    | ActorSetIgnoresWalkboxes ActorId Bool
    | ScriptError String
    | Wait Float
    | StartFx Fx
    | SilenceAllActors



-- | WaitFor SignalId


type alias SignalId =
    String


broadcast : SignalId -> { a | signals : Set SignalId } -> { a | signals : Set SignalId }
broadcast signalId model =
    { model | signals = Set.insert signalId model.signals }



-- HELPERS


actorsInRoom : Maybe SceneId -> Dict ActorId Actor -> List Actor
actorsInRoom maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.roomId == maybeId
        )
        actors
        |> Dict.values


inventory : Dict ActorId Actor -> List Actor
inventory actors =
    actorsInRoom (Just inventoryId) actors


updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor actorId fn actors =
    Dict.update actorId
        (\maybeActor -> Maybe.map fn maybeActor)
        actors


lock : { a | runLock : Int } -> { a | runLock : Int }
lock model =
    updateRunLock 1 model


release : { a | runLock : Int } -> { a | runLock : Int }
release model =
    updateRunLock -1 model


updateRunLock : Int -> { a | runLock : Int } -> { a | runLock : Int }
updateRunLock value model =
    { model | runLock = max 0 (model.runLock + value) }
