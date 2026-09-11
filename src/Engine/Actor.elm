module Engine.Actor exposing
    ( absHotspot
    , absPivot
    , absUsePosition
    , dimensions
    , findAt
    , get
    , getSafe
    , getTalking
    , getWalking
    , heroId
    , isCloseTo
    , isTalking
    , isWalking
    , make
    , natives
    , objectActor
    , objectActors
    , placeIntoRoom
    , removeFromRoom
    , render
    , renderBalloon
    , runScript
    , setAllowsScaling
    , setAtlas
    , setBalloon
    , setCloseScript
    , setDirection
    , setHotspot
    , setInteractive
    , setLookAtScript
    , setName
    , setOpenScript
    , setPivot
    , setPosition
    , setRoom
    , setScript
    , setSprites
    , setUseDirection
    , setUsePosition
    , setUseScript
    , setVisible
    , setWalkScript
    , setZakBehavior
    , silence
    , spriteIndex
    , template
    , update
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
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Motor(..), RoomId, Script(..), ScriptContext, Verb(..), WorldChange(..))
import Engine.Direction
import Engine.Load as Load
import Engine.Scene as Scene exposing (ObjectEntry, Scene)
import Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A
import List.Zipper as Zipper exposing (Zipper)
import Room
import Sprite exposing (Atlas(..), Sprite(..))
import Time exposing (Posix)
import Verb
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


{-| The real hero's real name, per the actual game's own
`DEFINE_ACTOR("delores", { name = TEXT(11028,"Delores"), ... })` -- was
the placeholder `"$Hero"` until Delores's own Zak identity landed
(`src/Game/Boot.zak`). Every real call site already goes through this
constant rather than a literal, so this is the only place that needed to
change.
-}
heroId =
    "Delores"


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


setPivot : Vec2 -> Actor -> Actor
setPivot pivot actor =
    { actor | pivot = pivot }


setAllowsScaling : Bool -> Actor -> Actor
setAllowsScaling value actor =
    { actor | allowsScaling = value }


setDirection : Direction -> Actor -> Actor
setDirection direction actor =
    { actor | direction = direction }


setHotspot : Rect -> Actor -> Actor
setHotspot rect actor =
    { actor | hotspot = rect }


setRoom : RoomId -> Actor -> Actor
setRoom roomId actor =
    { actor | roomId = Just roomId }


setSprites : Zipper ( Int, Sprite ) -> Actor -> Actor
setSprites sprites actor =
    { actor | sprites = sprites }


setAtlas : Atlas -> Actor -> Actor
setAtlas value actor =
    { actor | atlas = value }


setInteractive : Bool -> Actor -> Actor
setInteractive value actor =
    { actor | interactive = value }


setVisible : Bool -> Actor -> Actor
setVisible value actor =
    { actor | visible = value }


setScript : Script -> Actor -> Actor
setScript value actor =
    { actor | scripts = value }


{-| Attaches the Zak table `define_actor` returned for this actor —
`runScript` reads verb fields off it (via `Verb.zakField`) before ever
falling back to `scripts`' own Elm closures. `Nothing` (every actor's
default, see `make`/`fromDef`) means "no Zak behavior at all, use the
Elm closures" — there is no third state.
-}
setZakBehavior : Value -> Actor -> Actor
setZakBehavior value actor =
    { actor | zakBehavior = Just value }


textSpeed =
    0.075


setBalloon : String -> Bool -> Actor -> Actor
setBalloon text wait actor =
    let
        timeout =
            max 0.7 (toFloat (String.length text) * textSpeed)

        -- color =
        --     -- @@TODO use Actor.textColor
        --     if actor.id == heroId then
        --         Color.white
        --     else
        --         Color.yellow
        data =
            { text = text
            , timeout = timeout
            , wait = wait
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


spriteIndex actor =
    Zipper.current actor.sprites
        |> Tuple.first


removeFromRoom actor =
    { actor | roomId = Nothing }


placeIntoRoom : Vec2 -> Direction -> RoomId -> Actor -> Actor
placeIntoRoom position direction roomId actor =
    let
        index =
            Direction.toInt direction

        newSprites =
            Zipper.findFirst (\( idx, _ ) -> idx == index) actor.sprites
                |> Maybe.withDefault actor.sprites
    in
    { actor
        | roomId = Just roomId
        , sprites = newSprites
        , direction = direction
    }
        |> setPosition (Vector2.sub position actor.pivot)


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
objectActors : RoomId -> Scene -> Dict ActorId Actor
objectActors roomId scene =
    scene.objects
        |> List.map (objectActor roomId scene.size.y)
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList


{-| Visually, this actor is inert: it stays `visible = False` since the
object it represents is already drawn by `Engine.Scene`'s own WebGL
rendering (driven by `ObjectEntry`'s own geometry/animations, not
`Actor.atlas`/`sprites` at all -- the same split Delores's own real
costume already established). `pivot`/`allowsScaling`/`zOrder`/`atlas`/
`sprites`/`direction`/`textColor`/`motors` are left at `make`'s own
defaults on purpose -- confirmed dead reads for any actor that never
goes through the Canvas `renderActors` path (`visible = False` skips it
entirely).

Only fields that matter to the *logic* layer are actually mapped:
`position`, `hotspot`/`interactive` (from `object.hotspot`, `Nothing` for
`Prop`/`Spot` kinds -- gates `findAt`'s click hit-test for the first
time with real, authored geometry instead of an always-empty rect), and
`usePosition`/`useDirection` (from `object.usePosition`/`.useDirection`,
for `runScript`'s own walk-up-to-use approach). Never branches on
`object.kind` itself -- every mapped field already comes from data
presence, matching how `Engine.Scene`'s own rendering logic never reads
`kind` either.

`roomHeight` (the scene's own `size.y`) is needed for more than just the
anchor: `object.position.y` is authored "height above the floor," not
plain top-down room-space Y the way `Actor.position` is everywhere else
(matching Delores's own `Actor.position`, camera/WebGL space) --
`Scene.objectPositionY` is the same floor-up-to-top-down flip
`Engine.Scene`'s own object rendering already applies before anchoring a
frame.

`hotspot.position`/`usePosition` are floor-up *local offsets* too --
confirmed directly against `Tools/SceneStudio.elm`'s own
`localYToCssY`/`viewHotspotMarker`/`usePositionCss` (the tool the user
confirmed draws these correctly), which computes each marker's top-down
Y as `objectPositionY roomHeight object - localY` (`hotspot` additionally
subtracts its own `height`, since its local Y is measured from the
rect's *bottom* edge upward). `Actor.hotspot`/`Actor.usePosition`,
though, are plain top-down-additive offsets everywhere else in this
module (`absHotspot`/`absUsePosition` just add them to `actor.position`
directly -- the same convention every hand-authored actor, e.g.
Delores's own, already relies on) -- so the flip has to happen once,
here, at construction, converting into that additive convention, rather
than reworking `absHotspot`/`absUsePosition` themselves and risking
those already-correct hand-authored actors.
-}
objectActor : RoomId -> Float -> ObjectEntry -> Actor
objectActor roomId roomHeight object =
    make object.name object.name
        |> setPosition (Vector2.vec2 object.position.x (Scene.objectPositionY roomHeight object))
        |> setRoom roomId
        |> setVisible False
        |> setInteractive (object.hotspot /= Nothing)
        |> setHotspot (toAdditiveHotspot (Maybe.withDefault Geometry.rectZero object.hotspot))
        |> setUsePosition (toAdditiveOffset (Maybe.withDefault Vector2.zero object.usePosition))
        |> setUseDirection (object.useDirection |> Maybe.map toOldDirection |> Maybe.withDefault East)


{-| Converts a floor-up local `hotspot` rect (`position.y` measured
upward from the rect's own bottom edge, per `ObjectEntry`/`Scene.json`)
into the plain top-down-additive rect `Actor.hotspot`/`absHotspot`
expect: `x` is untouched (never flipped), and `y` becomes
`-(position.y + height)` so that `actor.position.y + y` (the generic,
unchanged `absHotspot` formula) lands exactly where
`SceneStudio.localYToCssY roomHeight object (position.y + height)`
already proves correct.
-}
toAdditiveHotspot : Rect -> Rect
toAdditiveHotspot rect =
    { rect | position = vec2 rect.position.x -(rect.position.y + rect.height) }


{-| Converts a floor-up local offset (`usePosition`) into the plain
top-down-additive offset `Actor.usePosition`/`absUsePosition` expect:
`x` untouched, `y` negated -- mirrors `SceneStudio.usePositionCss`'s own
`localYToCssY roomHeight object usePosition.y`.
-}
toAdditiveOffset : Vec2 -> Vec2
toAdditiveOffset offset =
    vec2 offset.x -offset.y


{-| `ObjectEntry.useDirection` is authored in DeloresDev's own
`Front/Right/Back/Left` vocabulary (`Engine.Direction`) -- `Actor`
itself still carries the *old* `North/East/South/West` vocabulary
(`Direction`, this module's own `direction`/`useDirection` fields),
deliberately not migrated (a real, separate, deferred piece of work --
see this codebase's own plan history). This is the narrow, one-off
conversion needed at the point of construction here, not a reopening of
that migration -- the exact inverse of `Main.elm`'s own `poseSuffix`,
which maps the old vocabulary onto DeloresDev's for picking her
animation pose.
-}
toOldDirection : Engine.Direction.Direction -> Direction
toOldDirection direction =
    case direction of
        Engine.Direction.Front ->
            South

        Engine.Direction.Back ->
            North

        Engine.Direction.Right ->
            East

        Engine.Direction.Left ->
            West


absHotspot : Actor -> Rect
absHotspot actor =
    let
        rect =
            actor.hotspot
    in
    { rect | position = vec2 (actor.position.x + rect.position.x) (actor.position.y + rect.position.y) }


absPivot : Actor -> Vec2
absPivot actor =
    let
        p =
            actor.pivot
    in
    vec2 (actor.position.x + p.x) (actor.position.y + p.y)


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
    , zOrder = 1
    , pivot = Vector2.zero
    , allowsScaling = False
    , direction = East
    , hotspot = Geometry.rectZero
    , usePosition = Vector2.zero
    , useDirection = East
    , visible = True
    , interactive = True
    , roomId = Nothing
    , atlas = Sprite.defaultAtlas
    , sprites = Sprite.default
    , scripts = defaultScripts
    , motors = []
    , textColor = Color.white
    , zakBehavior = Nothing
    }


{-| Builds an actor "blueprint": an id-named actor carrying its atlas,
sprites and script, with every other field at `make`'s own runtime
defaults (position zero, no room, etc.) — real per-instance values (position,
room, direction, ...) get overlaid later by `SaveGame.applyState`. `name`
defaults to `id`, same as `make`; real per-instance names come from the save
data too.
-}
template : ActorId -> Atlas -> Zipper ( Int, Sprite ) -> Script -> Actor
template id atlas sprites script =
    make id id
        |> setAtlas atlas
        |> setSprites sprites
        |> setScript script



-- SCRIPT


defaultScripts : Script
defaultScripts =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \_ _ -> [ say "Nothing special." ]
        , use = \_ _ -> [ say "It doesn't seem to work." ]
        , useWith = \_ _ _ -> [ say "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp = \_ _ -> [ say "I cannot pick that up." ]
        , open = \_ _ -> [ say "It doesn't seem to open." ]
        , close = \_ _ -> [ say "I cannot close that." ]
        }


setLookAtScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setLookAtScript fn (Script script) =
    Script { script | lookAt = fn }


setUseScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setUseScript fn (Script script) =
    Script { script | use = fn }


setWalkScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setWalkScript fn (Script script) =
    Script { script | walkTo = fn }


setOpenScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setOpenScript fn (Script script) =
    Script { script | open = fn }


setCloseScript : (Actor -> ScriptContext -> List WorldChange) -> Script -> Script
setCloseScript fn (Script script) =
    Script { script | close = fn }



-- SCRIPT


{-| Runs `verb` against `target`. Zak-first: if `target.zakBehavior` is
set and its table defines the field `Verb.zakField verb` names, that Zak
function runs instead of `target.scripts`' own Elm closures — see
`zakDispatch`'s own doc for exactly when that applies and when it falls
through. The room-approach wrapping below (walk the hero to `target`
first, unless it's an inventory item) applies to *either* source
uniformly, which is exactly why the branch lives inside this function
rather than as a separate wrapper `Main.elm` would need to call around
both paths in the right order.

Widened to `zakState` (not just `actors`) and to return the resulting
`State` alongside `changes`, since a Zak-dispatched verb can mutate its
own table (Zak `Table`s mutate in place, same heap cell) and can queue
`pendingEffects` a caller needs to drain — `Main.elm`'s own call site
already has `zakState` on `PlayingModel`, this was just never threaded
through before.
-}
runScript : Verb -> Actor -> { a | actors : Dict ActorId Actor, zakState : State } -> ( List WorldChange, State )
runScript verb target model =
    let
        ( changes, zakState ) =
            case zakDispatch verb target model of
                Just result ->
                    result

                Nothing ->
                    ( elmDispatch verb target model, model.zakState )
    in
    case target.roomId of
        Just roomId ->
            if roomId == Room.inventoryId then
                -- Do not approach an inventory item
                ( changes, zakState )

            else
                -- Try to reach target and then consume verb changes
                ( ActorWalkTo heroId (absUsePosition target) True :: ActorSetDirection heroId target.useDirection :: changes, zakState )

        Nothing ->
            ( changes, zakState )


elmDispatch : Verb -> Actor -> { a | actors : Dict ActorId Actor } -> List WorldChange
elmDispatch verb target model =
    let
        context =
            { actors = model.actors
            }

        scripts =
            case target.scripts of
                Script scripts_ ->
                    scripts_
    in
    case verb of
        Look ->
            scripts.lookAt target context

        Use ->
            scripts.use target context

        UseWith otherId ->
            let
                other =
                    getSafe otherId model.actors
            in
            scripts.useWith target other context

        Talk ->
            scripts.talkTo target context

        Walk ->
            scripts.walkTo target context

        PickUp ->
            scripts.pickUp target context

        Open ->
            scripts.open target context

        Close ->
            scripts.close target context


{-| `Nothing` means "not Zak-dispatchable, use `elmDispatch` instead" —
three separate ways that can happen: `target` has no `zakBehavior` at
all; it's a `UseWith` and the *other* actor has no `zakBehavior`; or its
table simply doesn't define `Verb.zakField verb` (legal — Zak's own
"structural presence" model, `design/Engine Implementation.md`'s "Verbs"
section — an actor can define only some verbs and fall back to
`defaultScripts`' generic replies for the rest). Only once a real Zak
function value is actually found does this call it.
-}
zakDispatch : Verb -> Actor -> { a | actors : Dict ActorId Actor, zakState : State } -> Maybe ( List WorldChange, State )
zakDispatch verb target model =
    target.zakBehavior
        |> Maybe.andThen
            (\selfValue ->
                verbArgs verb selfValue model.actors
                    |> Maybe.andThen
                        (\args ->
                            Load.readField model.zakState selfValue (Verb.zakField verb)
                                |> Maybe.map (\fnValue -> callVerb model.zakState fnValue args)
                        )
            )


{-| The arguments a Zak verb function gets: `self` always, plus (for
`UseWith` only) the other actor's own table too, self first — matching
`elmDispatch`'s existing `scripts.useWith target other context` argument
order. `Nothing` if `UseWith`'s other actor has no `zakBehavior` of its
own — inferred, not confirmed against any real two-actor verb example in
this repo yet.
-}
verbArgs : Verb -> Value -> Dict ActorId Actor -> Maybe (List Value)
verbArgs verb selfValue actors =
    case verb of
        UseWith otherId ->
            (getSafe otherId actors).zakBehavior
                |> Maybe.map (\otherValue -> [ selfValue, otherValue ])

        _ ->
            Just [ selfValue ]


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


say : String -> WorldChange
say text =
    sayWithActor heroId text


sayWithActor : ActorId -> String -> WorldChange
sayWithActor actorId text =
    ActorSay actorId text True



-- RENDERING


render : Posix -> Float -> Actor -> Renderable
render time scaleFactor actor =
    let
        ( _, sprite ) =
            Zipper.current actor.sprites
    in
    case actor.atlas of
        Loaded texture ->
            Sprite.render actor.direction time scaleFactor actor.position actor.pivot sprite texture

        _ ->
            let
                position =
                    Vector2.toPoint actor.position
            in
            -- Display a fallback purple block when missing texture
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect position actor.hotspot.width actor.hotspot.height ]
                , renderLabel actor.id position
                ]


renderLabel : String -> Point -> Renderable
renderLabel text ( x, y ) =
    Canvas.text
        [ Text.font { size = 8, family = "system-ui, sans-serif" }
        , Settings.fill Color.darkBlue
        ]
        ( x, y - 4 )
        text


{-| `sceneScaling` is the current room's own pixels-per-unit factor
(`Main.elm`'s `sceneScalingFor`, derived from `Engine.Scene.Scene.roomScale`)
-- a parameter, not a hardcoded constant, since it varies per room
(Diner's is `4`, MainStreet/AStreet's `3`) and this balloon has to land
at the same screen position the room's own art/actors are scaled to.
-}
renderBalloon : Float -> Actor -> Vec2 -> Html msg
renderBalloon sceneScaling actor translation =
    case getTalking actor of
        Just data ->
            let
                actorName =
                    if actor.id == heroId then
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
                , A.style "color" (Color.toCssString actor.textColor)
                ]
                [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
                ]

        Nothing ->
            H.text ""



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


{-| Actor width and height using current sprite.
-}
dimensions : Actor -> { width : Float, height : Float }
dimensions actor =
    case actor.atlas of
        Loaded texture ->
            let
                ( _, sprite ) =
                    Zipper.current actor.sprites
            in
            case sprite of
                Animated anim ->
                    Texture.sprite (Tuple.first anim.frames) texture
                        |> Texture.dimensions

                Still frame _ ->
                    Texture.sprite frame texture
                        |> Texture.dimensions

        _ ->
            { width = 0, height = 0 }


{-| Check if actor is close enough to target
-}
isCloseTo : Vec2 -> Actor -> Bool
isCloseTo target actor =
    Vector2.distance (absPivot actor) target < 2.0


{-| Pixels/sec.
-}
walkSpeed : Vec2
walkSpeed =
    vec2 110 110


{-| Start moving actor to target position.
-}
walkTo : Vec2 -> Actor -> Actor
walkTo target actor =
    let
        -- Honor actor's pivot
        p =
            Vector2.sub target actor.pivot

        d =
            Vector2.direction p actor.position

        newIndex =
            Sprite.indexFromVector d + Sprite.walkIndex

        newSprites =
            Zipper.findFirst (\( index, _ ) -> index == newIndex) actor.sprites
                |> Maybe.withDefault actor.sprites

        data =
            { startingDir = d
            , target = p
            }
    in
    { actor
        | sprites = newSprites
        , direction = Vector2.toDirection d
    }
        |> replaceMotor (Walking data)


{-| Note: `runLock` is intentionally still hand-balanced (`Main.elm`'s
`applyChangesHelp` on `wait = True` WorldChanges, decremented here when a
motor naturally completes), not derived from `motors` — see the "motors"
refactor plan, section 3.
-}
update : Float -> Actor -> ( Int, Actor )
update dt actor =
    let
        ( runlock1, actor1 ) =
            updateWalking dt actor

        ( runlock2, actor2 ) =
            updateTalking dt actor1
    in
    ( runlock1 + runlock2, actor2 )


updateWalking : Float -> Actor -> ( Int, Actor )
updateWalking dt actor =
    case getWalking actor of
        Just data ->
            let
                d =
                    Vector2.direction data.target actor.position
            in
            if Vector2.dot data.startingDir d > 0 then
                -- Keep moving
                ( 0, moveTo dt data.startingDir actor )

            else
                -- Stop and figure out idle direction
                let
                    newIndex =
                        Sprite.indexFromVector data.startingDir

                    newSprites =
                        Zipper.findFirst (\( index, _ ) -> index == newIndex) actor.sprites
                            |> Maybe.withDefault actor.sprites
                in
                ( -1
                , removeMotor (Walking data) { actor | sprites = newSprites }
                )

        Nothing ->
            ( 0, actor )


updateTalking : Float -> Actor -> ( Int, Actor )
updateTalking dt actor =
    case getTalking actor of
        Just data ->
            if data.timeout > 0 then
                ( 0, replaceMotor (Talking { data | timeout = data.timeout - dt }) actor )

            else
                ( -1, removeMotor (Talking data) actor )

        Nothing ->
            ( 0, actor )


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
into `Engine.Natives`'s own `define_actor`/`define_scene` dict, on
purpose: that module's own doc is explicit those two must never be
reachable from a runtime verb script, enforced structurally by that dict
never being merged into whatever natives set a live game actually wires
into `runIncremental` — putting these three in the same dict would break
that guarantee the moment this module's own `natives` value *is* wired
in. Named to match the `Thread` ↔ `Zak.Thread` naming precedent: `natives`
mirrors the Zak-visible namespace (`Actor.*`) it feeds, 1:1 — this used
to be its own separate Elm module (`Engine.Actor`, before this file
absorbed the actor-record helpers above) for exactly that reason; kept as
its own clearly separate section now instead, same reasoning, one file.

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
    Dict.singleton "Actor"
        (NativeNamespace
            (Dict.fromList
                [ ( "say_line", NativeFunction sayLine )
                , ( "shut_up", NativeFunction shutUp )
                , ( "walk_to", NativeFunction walkToNative )
                ]
            )
        )


{-| Appends one `Effect` to `state.pendingEffects` — the one place every
native below actually touches `State`, matching `Zak.Debug.logNative`'s
own inline-append style (no dedicated push abstraction for a handful of
call sites).
-}
pushEffect : String -> List Value -> State -> State
pushEffect name args state =
    { state | pendingEffects = state.pendingEffects ++ [ { name = name, args = args } ] }


{-| `Actor.say_line(text, actor)` — queues a `"say_line"` effect naming
`actor`'s id and `text`. `actor` must already be a table with an `id`
field (i.e. one `define_actor` produced) — `Engine.Load.actorId` is what
actually checks this; nothing here inspects the table's shape beyond
that one field. Operand first, `actor` last — matches `String.replace`'s
own argument-order precedent (`design/Zak Built-in Functions.md`).
-}
sayLine : State -> List Value -> Result RuntimeError ( Value, State )
sayLine state args =
    case args of
        [ VString text, actorValue ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, pushEffect "say_line" [ VString actorId, VString text ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.shut_up()` — queues a `"shut_up"` effect with no arguments;
stops every actor talking, matching the reference engine's own no-arg
`sayLine()` overload (Zak has no optional arguments, so this got its own
function rather than trying to overload `say_line`'s arity).
-}
shutUp : State -> List Value -> Result RuntimeError ( Value, State )
shutUp state args =
    case args of
        [] ->
            Ok ( VNil, pushEffect "shut_up" [] state )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Actor.walk_to(target, actor)` — queues a `"walk_to"` effect naming
`actor`'s id and the `x`/`y` read off `target`. `target` is a position
table (`{ x = ..., y = ... }`) only for now — `target` as an object or
another actor is designed but not implemented yet (see
`design/Engine Implementation.md`'s own open point on this).

Named `walkToNative`, not `walkTo` — this module's own public
`walkTo : Vec2 -> Actor -> Actor` (actor movement, above) already owns
that name; the two used to live in separate, same-named-by-coincidence
modules, and merging them into one surfaced the clash. This is the one
rename it took to resolve it, rather than touching the public API's own
name (used throughout the codebase) for an internal Zak-native handler
referenced only once, right below.
-}
walkToNative : State -> List Value -> Result RuntimeError ( Value, State )
walkToNative state args =
    case args of
        [ targetValue, actorValue ] ->
            case ( Load.readField state targetValue "x", Load.readField state targetValue "y", Load.actorId state actorValue ) of
                ( Just (VNumber x), Just (VNumber y), Just actorId ) ->
                    Ok ( VNil, pushEffect "walk_to" [ VNumber x, VNumber y, VString actorId ] state )

                _ ->
                    Err (TypeError { expected = "a { x, y } table and an actor table", got = targetValue })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
