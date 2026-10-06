module Engine exposing
    ( Actor
    , ActorId
    , Motor(..)
    , CurrentAnimation
    , Playback(..)
    , Scale
    , SceneId
    , TalkingData
    , WalkingData
    , WorldChange(..)
    , actorId
    , actorsInRoom
    , currentActorId
    , firstCharacterId
    , firstObjectId
    , idValue
    , isCharacter
    , isObject
    , reservedGlobal
    , sceneId
    , toWorldChange
    , updateActor
    )

{-| Core game engine types, and how they meet Zak: the ids stamped on
Zak tables, the reserved globals, and the effects natives queue
(`toWorldChange`). Everything here so every other engine module can
import it without circular imports. See `Engine.Actor`/`Engine.Scene` for
helper functions that work with these types.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Direction as Direction exposing (Direction)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Geometry exposing (Rect)
import Set exposing (Set)
import Time exposing (Posix)
import Zak exposing (Effect(..), LogLevel, Problem(..), Value(..), World)



-- ACTOR


{-| An actor's engine id: a number, allocated by the engine, never a name
(the name is `Actor.name`, `_key` on the Zak side). Partitioned by kind,
as in TWP (`engines/twp/resmanager.h`): characters from
`firstCharacterId`, room objects from `firstObjectId`, so `isCharacter`/
`isObject` are plain range checks. Room objects' names repeat across rooms
(`star1`, `streetLight1`, ...); their ids never do.
-}
type alias ActorId =
    Int


{-| Characters (`define_actor`, allocated by `_create_actor`): 1000–2999.
-}
firstCharacterId : ActorId
firstCharacterId =
    1000


{-| Room objects (every entry in a room's JSON, allocated when the rooms
load): 3000 and up.
-}
firstObjectId : ActorId
firstObjectId =
    3000


isCharacter : ActorId -> Bool
isCharacter id =
    id >= firstCharacterId && id < firstObjectId


isObject : ActorId -> Bool
isObject id =
    id >= firstObjectId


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


-- SCENE


{-| A room's engine id: a number, allocated when the rooms load (1, 2, …
in name order). Its own namespace, apart from `ActorId`. The room's name
(`Scene.name`) is its asset key and its global name in Zak.
-}
type alias SceneId =
    Int


{-| A room's scaling curve: its calibration points, sorted by `y` (room
pixels, top-down). `Engine.Scene.parseScaling` builds it,
`Engine.Scene.scaleAt` reads it.
-}
type alias Scale =
    List { y : Float, scale : Float }


-- IDS IN ZAK


{-| The engine id stamped onto a table as `_id` -- an actor's or an
object's (stamped by `_create_actor` and `define_scene`). Leading
underscore so it doesn't collide with a game-authored `id` field.
`Nothing` if `value` isn't a table, or has no numeric `_id`.
-}
actorId : World -> Value -> Maybe ActorId
actorId =
    numericId


{-| A room table's engine id, stamped as `_id` by `define_scene` -- the
same field as `actorId`, in the rooms' own namespace.
-}
sceneId : World -> Value -> Maybe SceneId
sceneId =
    numericId


numericId : World -> Value -> Maybe Int
numericId world value =
    case Zak.getField "_id" value world of
        Just (Number id) ->
            Just (round id)

        _ ->
            Nothing


{-| An engine id as the value an effect carries it in (Zak numbers are
`Float`s).
-}
idValue : Int -> Value
idValue id =
    Number (toFloat id)


{-| The selected actor (`_current_actor`, set by `Actor.select` with
`Zak.setGlobal`), or `Nothing` before anything is selected.
-}
currentActorId : World -> Maybe ActorId
currentActorId world =
    Zak.getGlobal "_current_actor" world
        |> Maybe.andThen (actorId world)


{-| A native giving back the reserved global `name` (`_current_actor`,
`_current_scene`), which the game sets with `Zak.setGlobal`. Before
anything sets it, it fails with `UndefinedName`, like any other
undefined name. An Elm native rather than a `Zak.nativeExpression`: a
native expression only sees natives, not the globals the game sets.
-}
reservedGlobal : String -> List Value -> World -> Result Problem ( Value, World )
reservedGlobal name args world =
    case args of
        [] ->
            case Zak.getGlobal name world of
                Just value ->
                    Ok ( value, world )

                Nothing ->
                    Err (UndefinedName name)

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })



-- WORLD


{-| A rendering or world change triggered by actor verb logic.
-}
type WorldChange
    = ActorSay ActorId String (List String)
    | ActorWalkToPosition ActorId Vec2 (Maybe Direction)
    | ActorWalkToObject ActorId ActorId
    | ActorSetDirection ActorId Direction
    | ActorLockFacing ActorId (Maybe Direction)
    | ActorPlayAnimation ActorId String Bool
    | ActorSetState ActorId String Bool
    | ChangeRoom ActorId ActorId
    | CreateActor ActorId String Value
    | SelectActor ActorId
    | ActorPlaceAtPosition ActorId SceneId Vec2 (Maybe Direction)
    | ActorPlaceAtObject ActorId SceneId ActorId
    | ActorSetCostume ActorId String
    | ActorSetUsePosition ActorId Vec2 Direction
    | ActorStopWalking ActorId
    | ActorWalkForward ActorId Float
    | ActorSetHotspot ActorId Rect
    | ActorSetLayerVisible ActorId String Bool
    | ActorSetIgnoresWalkboxes ActorId Bool
    | ActorSetInteractive ActorId Bool
    | ActorSetOffset ActorId Vec2
    | ScriptError String
    | ScriptLog LogLevel String
    | StartFx SceneFx
    | SilenceAllActors


{-| The `WorldChange` an `Effect` describes, once taken out of the world
(`Zak.takeEffects`): a native's effect (`Zak.emitEffect`, from
`Engine.Actor`/`Engine.Scene`/`Engine.Natives`) by its name and
arguments, or a script's `Debug.log*` line as a `ScriptLog`, so it reaches
the console in order with everything else the script asked for.

`Nothing` for an effect this game doesn't recognize (wrong name or
argument shape) rather than an error: by now it's inert data, with no
script left running to raise a `Problem` against.

Nothing here blocks: starting a walk or a line is fire-and-continue, as
in TWP's own natives. A script that wants to wait uses `Thread.wait_for`
with an `is_walking`/`is_talking` poll.
-}
toWorldChange : Effect -> Maybe WorldChange
toWorldChange effect =
    case effect of
        Log level message ->
            Just (ScriptLog level message)

        Effect effectName args ->
            hostChange effectName args


{-| `toWorldChange` for an effect one of this game's own natives queued:
its name and `args`.
-}
hostChange : String -> List Value -> Maybe WorldChange
hostChange effectName args =
    case ( effectName, args ) of
        ( "say_line", (Number id) :: (String text) :: queued ) ->
            Maybe.map (ActorSay (round id) text) (strings queued)

        ( "walk_to_position", [ Number id, Number x, Number y ] ) ->
            Just (ActorWalkToPosition (round id) (Vector2.vec2 x y) Nothing)

        ( "walk_to_position", [ Number id, Number x, Number y, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorWalkToPosition (round id) (Vector2.vec2 x y))

        ( "walk_to_object", [ Number id, Number targetId ] ) ->
            Just (ActorWalkToObject (round id) (round targetId))

        ( "shut_up", [] ) ->
            Just SilenceAllActors

        ( "play_animation", [ Number id, String name, Bool loop ] ) ->
            Just (ActorPlayAnimation (round id) name loop)

        ( "set_state", [ Number id, String state, Bool instant ] ) ->
            Just (ActorSetState (round id) state instant)

        ( "create_actor", [ Number id, String name, table ] ) ->
            Just (CreateActor (round id) name table)

        ( "select_actor", [ Number id ] ) ->
            Just (SelectActor (round id))

        ( "place_at_position", [ Number subjectId, Number roomId, Number x, Number y ] ) ->
            Just (ActorPlaceAtPosition (round subjectId) (round roomId) (Vector2.vec2 x y) Nothing)

        ( "place_at_object", [ Number subjectId, Number roomId, Number targetId ] ) ->
            Just (ActorPlaceAtObject (round subjectId) (round roomId) (round targetId))

        ( "set_costume", [ Number id, String name ] ) ->
            Just (ActorSetCostume (round id) name)

        ( "lock_facing", [ Number id, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorLockFacing (round id))

        ( "unlock_facing", [ Number id ] ) ->
            Just (ActorLockFacing (round id) Nothing)

        ( "face", [ Number id, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetDirection (round id))

        ( "use_position", [ Number id, Number x, Number y, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetUsePosition (round id) (Vector2.vec2 x y))

        ( "stop_walking", [ Number id ] ) ->
            Just (ActorStopWalking (round id))

        ( "walk_forward", [ Number id, Number distance ] ) ->
            Just (ActorWalkForward (round id) distance)

        ( "set_hotspot", [ Number id, Number x1, Number y1, Number x2, Number y2 ] ) ->
            Just (ActorSetHotspot (round id) { x = x1, y = y1, width = x2 - x1, height = y2 - y1 })

        ( "set_layer_visible", [ Number id, String layer, Bool visible ] ) ->
            Just (ActorSetLayerVisible (round id) layer visible)

        ( "set_ignores_walkboxes", [ Number id, Bool ignoresWalkboxes ] ) ->
            Just (ActorSetIgnoresWalkboxes (round id) ignoresWalkboxes)

        ( "set_interactive", [ Number id, Bool interactive ] ) ->
            Just (ActorSetInteractive (round id) interactive)

        ( "set_offset", [ Number id, Number x, Number y ] ) ->
            Just (ActorSetOffset (round id) (Vector2.vec2 x y))

        ( "enter_scene", [ Number subjectId, Number doorId ] ) ->
            Just (ChangeRoom (round subjectId) (round doorId))

        ( "start_fx", [ String name, Number time ] ) ->
            SceneFx.fromName name time |> Maybe.map StartFx

        _ ->
            Nothing


{-| `Just` the texts if every value is a string.
-}
strings : List Value -> Maybe (List String)
strings values =
    List.foldr
        (\value result ->
            case value of
                String text ->
                    Maybe.map ((::) text) result

                _ ->
                    Nothing
        )
        (Just [])
        values


-- HELPERS


actorsInRoom : Maybe SceneId -> Dict ActorId Actor -> List Actor
actorsInRoom maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.roomId == maybeId
        )
        actors
        |> Dict.values


updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor id fn actors =
    Dict.update id
        (\maybeActor -> Maybe.map fn maybeActor)
        actors


