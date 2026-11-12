module Engine.Actor exposing
    ( Actor
    , ActorId
    , Kind
    , Place
    , Saved
    , SheetAssets
    , UsePlace(..)
    , absAnchor
    , absHotspot
    , actionThreadsOwner
    , actorZOrder
    , actorsInScene
    , animation
    , approach
    , character
    , closestReachablePoint
    , crossTrigger
    , findAt
    , firstCharacterId
    , firstObjectId
    , get
    , hasState
    , idOf
    , ignoreWalkboxes
    , inspect
    , inspectHandlers
    , isAnimating
    , isCharacter
    , isClickable
    , isCloseTo
    , isDrawn
    , isInteractive
    , isTalking
    , isTemporary
    , isTrigger
    , isTriggerEnabled
    , isVisible
    , isWalking
    , object
    , objectZOrder
    , placeIntoScene
    , prop
    , renderScale
    , resetTrigger
    , resolveAnimation
    , resolveUsePlace
    , restore
    , runEnter
    , save
    , say
    , sayLine
    , sceneLayerOf
    , sceneObject
    , setAnimation
    , setAnimationRemap
    , setCostume
    , setDirection
    , setFacingLock
    , setFastWalking
    , setHotspot
    , setInteractive
    , setLayerVisible
    , setOffset
    , setPosition
    , setScene
    , setState
    , setStateAtRest
    , setTriggerEnabled
    , setUsePlace
    , setVisible
    , setZOrder
    , setZakBehavior
    , settleIfFinished
    , sheet
    , shownDirection
    , shutUp
    , skipLine
    , slideOffset
    , spot
    , state
    , stateWarning
    , stopWalking
    , talkColor
    , temporaryObject
    , toEntity
    , trigger
    , triggersReached
    , update
    , usesLighting
    , visibleLayers
    , walkRoute
    , walkSpeed
    , walkTo
    )

{-| The `Actor` type -- characters and scene objects alike -- and
everything about it: its parts (its `Engine.Motor.Motors`, the
`Engine.Animation.Current` it shows), where it walks to (`walkTo`,
`approach`; walking and talking themselves are `Engine.Motor`'s), where it
is and how it's drawn (`toEntity`), and the actors in a scene
(`actorsInScene`). Its `Actor.*` natives are `Engine.Natives.Actor`'s.

Every actor has an engine id (`ActorId`), stamped on its Zak table as
`_id` (`idOf`).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color exposing (Color)
import Color.Extra
import Dict exposing (Dict)
import Ease exposing (Easing)
import Engine.Animation as Animation exposing (Animation, Costume, Layer, Playback(..))
import Engine.Callback as Callback
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Motor as Motor
import Engine.Pathfinding as Pathfinding
import Engine.Rect as Rect exposing (Rect)
import Engine.Scene as Scene exposing (ObjectEntry, Scene, SceneId)
import Engine.Sprite as Sprite
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import List.Extra
import Math.Matrix4 exposing (Mat4)
import Random
import Set exposing (Set)
import Time exposing (Posix)
import WebGL exposing (Entity)
import WebGL.Texture exposing (Texture)
import Zak exposing (Problem(..), Value(..), World)


{-| The hooks the debug inspector lists when an actor's table has them
(`inspectHandlers`): a character's `init`, which `define_actor` runs
(`shared/ActorHelpers.zak`), and a trigger's `trigger_enter` and
`trigger_leave` (`Engine.Trigger`).
-}
inspectedHooks : List String
inspectedHooks =
    [ "init", "trigger_enter", "trigger_leave" ]



-- IDS


{-| An actor's engine id: a number, allocated by the engine, never a name
(the name is `Actor.name`, `_key` on the Zak side). Numbered in two
ranges, as in TWP (`engines/twp/resmanager.h`): characters from
`firstCharacterId`, scene objects from `firstObjectId`. What an actor is
is its `kind`, not its range. Scene objects' names repeat across scenes
(`star1`, `streetLight1`, ...); their ids never do.
-}
type alias ActorId =
    Int


{-| Characters (`define_actor`, allocated by `Actor.define`): 1000–2999.
-}
firstCharacterId : ActorId
firstCharacterId =
    1000


{-| Scene objects (every entry in a scene's JSON, allocated when the scenes
load): 3000 and up.
-}
firstObjectId : ActorId
firstObjectId =
    3000



-- CONSTANTS


{-| Where a character's feet are on its costume, as a ratio of the frame
size: centered horizontally, on the art's ground line. Every character's
frames are 64x100 and drawn standing on row 95, with 5 empty rows below
the shoes (`delores/SpriteSheets/Delores.json`, `Dave.json`, `Sandy.json`,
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


{-| A character's heads, one mouth shape each, which a talking character's
mouth picks from, and how long each pick lasts. `head1`, first, is the
closed mouth, the one DeloresDev's `hideDefaultLayers`
(`ActorHelpers.dinky`) leaves shown. DeloresDev has no lip-sync data, and
makes the mouth up: measured from two recordings of its characters
talking (Natalie, and Leonard under the QuickiePal's changing light;
`design/Talking.md`), every 6 or 7 frames, about 0.11 s, it shows one of
`head1` to `head5`, evenly at random, repeats allowed.

The costumes also have a `head6` (TWP's lip-sync letter F), which
DeloresDev never shows. It isn't a head here: an ordinary layer, which
the scripts keep hidden.

-}
talkingHeads : ( String, List String )
talkingHeads =
    ( "head1", [ "head2", "head3", "head4", "head5" ] )


mouthBeatMs : Int
mouthBeatMs =
    110



-- KIND


{-| What an actor is, as TWP keeps an `_objType` on every object: a
character a script defines (`Actor.define`), or one of a scene's objects,
of the kind its scene's file gives it (`Engine.Scene.ObjectKind`):

  - `Object`: something to click, DeloresDev's default kind. `temporary`
    when a script made it (`Scene.create_object`), TWP's `_temporary`: gone when
    its scene is left, and never saved.
  - `Prop`: scenery that's drawn, never clicked.
  - `Spot`: a place to stand, facing a given way.
  - `Trigger`: a zone that runs script code when the selected actor walks
    in or out of it.

-}
type Kind
    = Character CharacterData
    | Object ObjectData
    | Prop PropData
    | Spot SpotData
    | Trigger TriggerData


{-| A character's own. The fields every drawn kind has, a character, an
object and a prop:

  - `costume`: the animations it can show and the sprite sheet their
    frames are cut from. A character's is a costume file (`Actor.define`,
    `Actor.set_costume`); a scene object's is its own animations in the
    scene's file, cut from the scene's sheet (`sceneObject`). One with no
    animations shows nothing: a hotspot-only object, a character not
    given a costume.
  - `animation`: what it shows now (`Engine.Animation.Current`). A
    character starts on `"stand"`; an object on its `"default"`
    animation, or the `initial_state` its definition gives
    (`Engine.Animation.resting`). `Nothing` when it shows nothing, until
    a script gives it a state.
  - `zOrder`: its draw-order key, highest drawn last, which `findAt` also
    picks the front-most by. An object's is set once from its scene's
    file (`objectZOrder`); a character's is refreshed every frame from
    where it stands (`actorZOrder`, by `Main`), so it interleaves with
    the objects: an actor behind a counter is drawn behind it.
  - `visible`: whether it's drawn, TWP's node visibility, set by
    `Actor.hide`, `Actor.show` and `Actor.set_visible`. An actor that
    isn't visible can't be touched either (`findAt`), whatever
    `interactive` says, as in TWP, where `isTouchable` is false for an
    invisible node.
  - `useLighting`: whether the scene's lights and ambient color light it
    (`Engine.Lighting`), DeloresDev's `actorUseLighting`/
    `objectUseLighting`. On for characters and off for objects and
    props: `actorUseLighting` is never called in DeloresDev's scripts
    while `objectUseLighting(obj, YES)` is, so characters presumably
    start lit and objects opt in. No native sets it yet.
  - `offset`: how far what's drawn is shifted from `position`
    (`Actor.set_offset`), DeloresDev's `objectOffset`/`objectOffsetTo`,
    TWP's `Node::_offset`: set at once (`setOffset`), or slid over time
    by the slide motor (`slideOffset`). It moves what's drawn, the
    hotspot and the use position (`toEntity`, `absHotspot`,
    `resolveUsePlace`), but not `position` itself: scripts still read
    the unshifted position (`Actor.position`), and the shift is worked
    out from it (the Diner's fireball). Nor z-order or pathfinding. Back
    to zero, and any slide stopped, when the actor changes scene
    (`placeIntoScene`), as TWP's `Object::setRoom` does.
  - `motors`: its walk, its line and its slide (`Engine.Motor`). An
    object or a prop only ever slides.

The fields every clicked kind has, a character and an object. TWP keeps
them on every object, but only its `otNone` ones are ever touched
(`Object::isTouchable`).

  - `hotspot`: the clickable region, relative to the actor's position,
    moved by its offset (`absHotspot`). An object's comes from its scene
    file, a character's from `Actor.set_hotspot`.
  - `usePlace`: where another actor stands to use it, and which way it
    faces there (`resolveUsePlace`). A character has none until
    `Actor.set_use_position` gives it one: it's then walked up to instead
    (`approach`).
  - `interactive`: whether it can be hovered and clicked (`findAt`),
    DeloresDev's `objectTouchable`, set by `Actor.set_interactive`, and
    off once an object's state is `"gone"` (`setState`).

And what only a character has, everything about how it walks, faces and
talks:

  - `direction`: the way it faces, which walking and `Actor.face` change.
  - `facingLock`: a direction it's always shown facing, whatever it does
    (`Actor.lock_facing`), DeloresDev's `actorLockFacing`. `direction`
    keeps changing underneath as it walks or turns, so unlocking shows
    the latest one, as TWP's `Object::getFacing` does (`shownDirection`).
  - `animationRemap`: animation names it shows other animations for,
    DeloresDev's `actorRemapAnimation` (`Actor.remap_animations`): on the
    BookStore's ladders, `"walk"` shows `"climb_walk"`. Applied when the
    name is looked up (`resolveAnimation`), before the facing suffix, so
    `animation` keeps the name asked for, and an emptied remap shows the
    usual animations from the next frame on, mid-walk included. One
    level only: a remapped name isn't remapped again.
  - `hiddenLayers`: the layers of its costume not drawn (`visibleLayers`),
    DeloresDev's `actorHideLayer`/`actorShowLayer` (`Actor.hide_layer`,
    `Actor.show_layer`, `Actor.set_layer_visible`). A costume carries
    every layer it was authored with (every head, hats, eyes, `blink`),
    and all of them draw unless hidden: `define_actor` hides the default
    ones, as DeloresDev's `hide_default_layers()` does.
  - `isFastWalking`: whether its walk goes faster (`Engine.Motor`),
    DeloresDev's `actorFastWalk` (`setFastWalking`). Only ever on during
    a walk: arriving or stopping turns it off, and a new destination
    mid-walk keeps it.
  - `ignoresWalkboxes`: whether it walks straight to where it's sent,
    instead of through the scene's walkboxes (`walkTo`), DeloresDev's
    `actorUseWalkboxSet(actor, NO)`, its only use (`Actor.ignore_walkboxes`).

-}
type alias CharacterData =
    { costume : Costume
    , animation : Maybe Animation.Current
    , zOrder : Int
    , visible : Bool
    , useLighting : Bool
    , offset : Vec2
    , motors : Motor.Motors
    , hotspot : Rect
    , usePlace : Maybe UsePlace
    , interactive : Bool
    , direction : Direction
    , facingLock : Maybe Direction
    , animationRemap : Dict String String
    , hiddenLayers : Set String
    , isFastWalking : Bool
    , ignoresWalkboxes : Bool
    }


{-| An object's own: the drawn and clicked fields, as a character's, its
state (`state`), whether a script made it (`temporaryObject`), and the
scene layer it's on (`sceneLayer`, `sceneLayerOf`).
-}
type alias ObjectData =
    { costume : Costume
    , animation : Maybe Animation.Current
    , zOrder : Int
    , visible : Bool
    , useLighting : Bool
    , offset : Vec2
    , motors : Motor.Motors
    , hotspot : Rect
    , usePlace : UsePlace
    , interactive : Bool
    , state : Maybe String
    , temporary : Bool
    , sceneLayer : Int
    }


{-| A prop's own: the drawn fields, as a character's, its state
(`state`), and the scene layer it's on (`sceneLayer`, `sceneLayerOf`).
-}
type alias PropData =
    { costume : Costume
    , animation : Maybe Animation.Current
    , zOrder : Int
    , visible : Bool
    , useLighting : Bool
    , offset : Vec2
    , motors : Motor.Motors
    , state : Maybe String
    , sceneLayer : Int
    }


{-| A spot's own: which way an actor put there faces (`resolveUsePlace`),
its scene file's `useDirection`. Where it stands is the spot's position.
-}
type alias SpotData =
    { facing : Direction }


{-| A trigger's own: its zone, relative to its position, which the
selected actor walks into and out of (`crossTrigger`, `Engine.Trigger.cross`); `enabled` until a
script disables it (`Scene.disable_trigger`), across visits and saves;
`inside`, whether the selected actor is inside it, TWP's
`_triggerActive`.
-}
type alias TriggerData =
    { hotspot : Rect
    , enabled : Bool
    , inside : Bool
    }


{-| Where an actor stands to use another, and which way it faces.

  - `Relative`: an offset from the actor, so it moves with it. An
    object's comes from its scene file (`usePosition`/`useDirection`).
  - `Fixed`: a place in the scene, copied from a spot or an object by
    `Actor.set_use_position` (DeloresDev's `actorUsePos(actor, spot)`).
    It stays put while the actor walks: Dave moves around behind the
    counter, but he's always talked to from `daveTalkSpot`.

-}
type UsePlace
    = Relative { offset : Vec2, facing : Direction }
    | Fixed Place


{-| Where a new object is used from: its own position, facing right.
-}
noUsePlace : UsePlace
noUsePlace =
    Relative { offset = Vector2.zero, facing = Right }


{-| A character numbered `id`, named `name`, in no scene, with nothing
set yet (`Actor.define`): no costume, standing, in front of the scene's
objects, visible, lit by the scene's lights, not shifted, with no
hotspot and no use position.
-}
character : ActorId -> String -> Actor
character id name =
    make id
        name
        (Character
            { costume = Animation.noCostume
            , animation = standing
            , zOrder = objectZOrder 0
            , visible = True
            , useLighting = True
            , offset = Vector2.zero
            , motors = Motor.none
            , hotspot = Rect.zero
            , usePlace = Nothing
            , interactive = True
            , direction = Right
            , facingLock = Nothing
            , animationRemap = Dict.empty
            , hiddenLayers = Set.empty
            , isFastWalking = False
            , ignoresWalkboxes = False
            }
        )


{-| An object numbered `id`, named `name`, in no scene, with nothing set
yet: no art, no state, unlit, clickable but with no hotspot, used from
its position.
-}
object : ActorId -> String -> Actor
object id name =
    make id name (Object (objectData False))


{-| A prop numbered `id`, named `name`, in no scene, with no art yet,
unlit.
-}
prop : ActorId -> String -> Actor
prop id name =
    make id
        name
        (Prop
            { costume = Animation.noCostume
            , animation = standing
            , zOrder = objectZOrder 0
            , visible = True
            , useLighting = False
            , offset = Vector2.zero
            , motors = Motor.none
            , state = Nothing
            , sceneLayer = 0
            }
        )


{-| A spot numbered `id`, named `name`, in no scene: an actor put there
faces `facing`.
-}
spot : ActorId -> String -> Direction -> Actor
spot id name facing =
    make id name (Spot { facing = facing })


{-| A trigger numbered `id`, named `name`, in no scene, whose zone is
`zone`, relative to its position: enabled, with the selected actor
outside it.
-}
trigger : ActorId -> String -> Rect -> Actor
trigger id name zone =
    make id name (Trigger { hotspot = zone, enabled = True, inside = False })


{-| An object's own, with nothing set yet, `temporary` if a script made
it: `object`'s and `temporaryObject`'s.
-}
objectData : Bool -> ObjectData
objectData temporary =
    { costume = Animation.noCostume
    , animation = standing
    , zOrder = objectZOrder 0
    , visible = True
    , useLighting = False
    , offset = Vector2.zero
    , motors = Motor.none
    , hotspot = Rect.zero
    , usePlace = noUsePlace
    , interactive = True
    , state = Nothing
    , temporary = temporary
    , sceneLayer = 0
    }


{-| What a new drawn actor shows: its `"stand"` animation, looping.
-}
standing : Maybe Animation.Current
standing =
    Just { name = "stand", playback = Animation.looping }


{-| The core every actor has, numbered `id`, named `name`, in no scene,
with what only its kind has: what the constructors build on.
-}
make : ActorId -> String -> Kind -> Actor
make id name kind =
    { id = id
    , name = name
    , position = Vector2.zero
    , sceneId = Nothing
    , zakBehavior = Nothing
    , kind = kind
    }


isCharacter : Actor -> Bool
isCharacter actor =
    case actor.kind of
        Character _ ->
            True

        _ ->
            False


isTrigger : Actor -> Bool
isTrigger actor =
    case actor.kind of
        Trigger _ ->
            True

        _ ->
            False


{-| Whether the actor is a trigger that's enabled
(`Scene.set_trigger_enabled`).
-}
isTriggerEnabled : Actor -> Bool
isTriggerEnabled actor =
    case actor.kind of
        Trigger trigger_ ->
            trigger_.enabled

        _ ->
            False


{-| An object a script made (`Scene.create_object`): gone when its scene is
left, and never saved.
-}
isTemporary : Actor -> Bool
isTemporary actor =
    case actor.kind of
        Object data ->
            data.temporary

        _ ->
            False


{-| Whether the actor is drawn: a character, an object or a prop. A spot
or a trigger isn't.
-}
isDrawn : Actor -> Bool
isDrawn actor =
    readDrawn (always ()) (always ()) (always ()) actor /= Nothing


{-| Whether the actor can be clicked: a character or an object, as TWP
touches only its `otNone` objects. A prop, a spot or a trigger can't,
whatever happens to it.
-}
isClickable : Actor -> Bool
isClickable actor =
    readClickable (always ()) (always ()) actor /= Nothing


{-| Whether the actor is drawn and shown (`Actor.hide`, `Actor.show`):
`False` for a spot or a trigger, never drawn.
-}
isVisible : Actor -> Bool
isVisible actor =
    readDrawn .visible .visible .visible actor |> Maybe.withDefault False


{-| What the actor shows now, if it's drawn and shows anything.
-}
animation : Actor -> Maybe Animation.Current
animation actor =
    readDrawn .animation .animation .animation actor |> Maybe.andThen identity


{-| The sprite sheet the actor's art is cut from (its costume's), if it's
drawn: what `Main` finds the loaded sheet by.
-}
sheet : Actor -> Maybe String
sheet actor =
    costumeOf actor |> Maybe.map .sheet


{-| Whether the actor is lit by the scene's lights (its `useLighting`):
`False` for a spot or a trigger, never drawn.
-}
usesLighting : Actor -> Bool
usesLighting actor =
    readDrawn .useLighting .useLighting .useLighting actor |> Maybe.withDefault False


{-| What the debug inspector shows of the actor (`Engine.Ui.Inspector`):
a label and a value per row, the ones its kind has.
-}
inspect : Actor -> List ( String, String )
inspect actor =
    let
        point p =
            String.fromInt (round p.x) ++ ", " ++ String.fromInt (round p.y)

        rect r =
            point (vec2 r.x r.y) ++ " · " ++ String.fromInt (round r.width) ++ "×" ++ String.fromInt (round r.height)

        yesNo flag =
            if flag then
                "yes"

            else
                "no"

        usePlace place =
            case place of
                Relative { offset, facing } ->
                    "+" ++ point offset ++ " · " ++ Direction.name facing

                Fixed fixed ->
                    point fixed.position ++ " · " ++ Direction.name fixed.facing

        common kindName =
            [ ( "Name", actor.name )
            , ( "Id", String.fromInt actor.id )
            , ( "Kind", kindName )
            , ( "Position", point actor.position )
            ]

        drawn : { a | costume : Costume, animation : Maybe Animation.Current, zOrder : Int, visible : Bool, offset : Vec2, useLighting : Bool } -> List ( String, String )
        drawn data =
            [ ( "Sheet", data.costume.sheet )
            , ( "Animation", data.animation |> Maybe.map .name |> Maybe.withDefault "—" )
            , ( "Z-order", String.fromInt data.zOrder )
            , ( "Visible", yesNo data.visible )
            , ( "Offset", point data.offset )
            , ( "Lit", yesNo data.useLighting )
            ]

        clickable : { a | interactive : Bool, hotspot : Rect } -> String -> List ( String, String )
        clickable data usedFrom =
            [ ( "Interactive", yesNo data.interactive )
            , ( "Hotspot", rect data.hotspot )
            , ( "Use place", usedFrom )
            ]
    in
    case actor.kind of
        Character data ->
            common "Character"
                ++ [ ( "Facing", Direction.name (shownDirection actor) )
                   , ( "Walking", yesNo (isWalking actor) )
                   , ( "Talking", yesNo (isTalking actor) )
                   ]
                ++ drawn data
                ++ clickable data (data.usePlace |> Maybe.map usePlace |> Maybe.withDefault "none")

        Object data ->
            common "Object"
                ++ ( "State", Maybe.withDefault "—" data.state )
                :: drawn data
                ++ clickable data (usePlace data.usePlace)
                ++ [ ( "Temporary", yesNo data.temporary ) ]

        Prop data ->
            common "Prop"
                ++ ( "State", Maybe.withDefault "—" data.state )
                :: drawn data

        Spot data ->
            common "Spot" ++ [ ( "Facing", Direction.name data.facing ) ]

        Trigger data ->
            common "Trigger"
                ++ [ ( "Zone", rect data.hotspot )
                   , ( "Enabled", yesNo data.enabled )
                   , ( "Inside", yesNo data.inside )
                   ]


{-| The actor's costume, if it's drawn.
-}
costumeOf : Actor -> Maybe Costume
costumeOf =
    readDrawn .costume .costume .costume


{-| The actor's size in pixels, its costume's (`Costume.size`): a
character's costume file's frame size, zero for one with no costume yet.
An object's is always zero, since its frames are drawn centered on its
position: that makes the anchor math (`absAnchor`) a no-op. Zero too for
a spot or a trigger, never drawn.
-}
size : Actor -> Vec2
size actor =
    costumeOf actor |> Maybe.map .size |> Maybe.withDefault Vector2.zero


{-| The actor's draw-order key, if it's drawn.
-}
zOrderOf : Actor -> Maybe Int
zOrderOf =
    readDrawn .zOrder .zOrder .zOrder


{-| The scene layer the actor is drawn on, by its `zOrder` (the scene
file's `layer`, `Engine.Scene.ObjectEntry`): an object or a prop on the
sky or the Vista's valley scrolls with it and is drawn in its band
(`Engine.Scene.DrawOrder`). Everything else is on the background, 0.
-}
sceneLayerOf : Actor -> Int
sceneLayerOf actor =
    case actor.kind of
        Object data ->
            data.sceneLayer

        Prop data ->
            data.sceneLayer

        _ ->
            0


{-| Where the actor is drawn among everything else in its scene
(`Engine.Scene.DrawOrder`), if it's drawn: its layer's band, then its
`zOrder`.
-}
drawOrderOf : Actor -> Maybe Scene.DrawOrder
drawOrderOf actor =
    zOrderOf actor |> Maybe.map (Tuple.pair (Scene.layerBand (sceneLayerOf actor)))


{-| What only a character has, if the actor is one.
-}
characterData : Actor -> Maybe CharacterData
characterData actor =
    case actor.kind of
        Character data ->
            Just data

        _ ->
            Nothing


{-| Changes what only a character has; any other kind stays as it is.
-}
updateCharacter : (CharacterData -> CharacterData) -> Actor -> Actor
updateCharacter change actor =
    case actor.kind of
        Character data ->
            { actor | kind = Character (change data) }

        _ ->
            actor


{-| Whether the actor is walking (`Engine.Motor.isWalking`), a walk to
where it already stands included, until it arrives. Only a character
walks.
-}
isWalking : Actor -> Bool
isWalking actor =
    characterData actor |> Maybe.map Motor.isWalking |> Maybe.withDefault False


{-| Whether the actor is saying a line, its queued ones included
(`Engine.Motor.isTalking`). Only a character talks.
-}
isTalking : Actor -> Bool
isTalking actor =
    characterData actor |> Maybe.map Motor.isTalking |> Maybe.withDefault False


{-| Whether the player can hover and click the actor (its `interactive`):
never a prop, a spot or a trigger, as TWP's `isTouchable` is false for any
object that isn't `otNone`.
-}
isInteractive : Actor -> Bool
isInteractive actor =
    readClickable .interactive .interactive actor |> Maybe.withDefault False


{-| How far what's drawn of the actor is shifted from its position (its
`offset`): none for a spot or a trigger.
-}
offsetOf : Actor -> Vec2
offsetOf actor =
    readDrawn .offset .offset .offset actor |> Maybe.withDefault Vector2.zero


{-| Sets how far what's drawn of the actor is shifted from its position,
at once (`Actor.set_offset` with no time), stopping a slide under way, as
TWP's `objectOffset` does. A spot or a trigger stays as it is.
-}
setOffset : Vec2 -> Actor -> Actor
setOffset offset =
    let
        shift drawn =
            Motor.setOffset offset drawn
    in
    mapDrawn shift shift shift


{-| Slides what's drawn of the actor from where it's shifted now to
`offset`, over `duration` seconds, along `ease` (`Actor.set_offset` with
a time), TWP's `OffsetTo` (`Engine.Motor.slide`); a `duration` of 0 or
less is `setOffset`. A spot or a trigger stays as it is.
-}
slideOffset : Vec2 -> Float -> Easing -> Actor -> Actor
slideOffset offset duration ease =
    let
        slide drawn =
            Motor.slide offset duration ease drawn
    in
    mapDrawn slide slide slide


{-| Changes a drawn actor, with the change for each kind that's drawn:
a character, an object, a prop. A spot or a trigger stays as it is. Elm
can't take one change that works on three record types as a single
argument, but a let-bound change works on each kind's record, so it's
given once per kind: `mapDrawn show show show`.
-}
mapDrawn : (CharacterData -> CharacterData) -> (ObjectData -> ObjectData) -> (PropData -> PropData) -> Actor -> Actor
mapDrawn forCharacter forObject forProp actor =
    case actor.kind of
        Character data ->
            { actor | kind = Character (forCharacter data) }

        Object data ->
            { actor | kind = Object (forObject data) }

        Prop data ->
            { actor | kind = Prop (forProp data) }

        _ ->
            actor


{-| Reads a drawn actor, with the reading for each kind that's drawn
(`readDrawn .visible .visible .visible`); `Nothing` for a spot or a
trigger.
-}
readDrawn : (CharacterData -> a) -> (ObjectData -> a) -> (PropData -> a) -> Actor -> Maybe a
readDrawn fromCharacter fromObject fromProp actor =
    case actor.kind of
        Character data ->
            Just (fromCharacter data)

        Object data ->
            Just (fromObject data)

        Prop data ->
            Just (fromProp data)

        _ ->
            Nothing


{-| Changes a clicked actor, a character or an object, as `mapDrawn`
does; anything else stays as it is.
-}
mapClickable : (CharacterData -> CharacterData) -> (ObjectData -> ObjectData) -> Actor -> Actor
mapClickable forCharacter forObject actor =
    case actor.kind of
        Character data ->
            { actor | kind = Character (forCharacter data) }

        Object data ->
            { actor | kind = Object (forObject data) }

        _ ->
            actor


{-| Reads a clicked actor, a character or an object, as `readDrawn`
does; `Nothing` for anything else.
-}
readClickable : (CharacterData -> a) -> (ObjectData -> a) -> Actor -> Maybe a
readClickable fromCharacter fromObject actor =
    case actor.kind of
        Character data ->
            Just (fromCharacter data)

        Object data ->
            Just (fromObject data)

        _ ->
            Nothing


{-| The engine id stamped onto an actor's or an object's Zak table as
`_id` (by `Actor.define` and `Scene.define`). Leading underscore so it
doesn't collide with a game-authored `id` field. `Nothing` if `value`
isn't a table, or has no numeric `_id`.
-}
idOf : World game -> Value -> Maybe ActorId
idOf world value =
    case Zak.getField "_id" value world of
        Just (Number id) ->
            Just (round id)

        _ ->
            Nothing



-- TYPES


{-| Actor state and definition at runtime.
-}
type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2
    , sceneId : Maybe SceneId
    , zakBehavior : Maybe Value

    -- What the actor is (`Kind`), and what only that kind has.
    , kind : Kind
    }


{-| A point in the scene and the direction to face there: what a spot is.
-}
type alias Place =
    { position : Vec2, facing : Direction }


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


{-| Where another actor stands to use this one, a character or an object
(its `usePlace`); anything else stays as it is.
-}
setUsePlace : UsePlace -> Actor -> Actor
setUsePlace value =
    mapClickable
        (\character_ -> { character_ | usePlace = Just value })
        (\object_ -> { object_ | usePlace = value })


{-| Turns a character to `direction`; any other kind stays as it is.
-}
setDirection : Direction -> Actor -> Actor
setDirection direction =
    updateCharacter (\character_ -> { character_ | direction = direction })


{-| The clickable region of a character or an object (its `hotspot`), or the
zone of a trigger (`TriggerData`), relative to its position. A prop or a
spot stays as it is.
-}
setHotspot : Rect -> Actor -> Actor
setHotspot rect actor =
    case actor.kind of
        Trigger trigger_ ->
            { actor | kind = Trigger { trigger_ | hotspot = rect } }

        _ ->
            let
                region clicked =
                    { clicked | hotspot = rect }
            in
            mapClickable region region actor


{-| Backs `Actor.set_layer_visible`, `Actor.show_layer` and
`Actor.hide_layer`: `visible = False` hides a character's `layer` (adds
it to `hiddenLayers`), `visible = True` shows it (removes it).
-}
setLayerVisible : String -> Bool -> Actor -> Actor
setLayerVisible layer visible =
    updateCharacter
        (\character_ ->
            if visible then
                { character_ | hiddenLayers = Set.remove layer character_.hiddenLayers }

            else
                { character_ | hiddenLayers = Set.insert layer character_.hiddenLayers }
        )


{-| From now on the character walks straight to wherever it's sent,
through the scene's walkboxes (`walkTo`): `Actor.ignore_walkboxes`.
-}
ignoreWalkboxes : Actor -> Actor
ignoreWalkboxes =
    updateCharacter (\character_ -> { character_ | ignoresWalkboxes = True })


setScene : SceneId -> Actor -> Actor
setScene sceneId actor =
    { actor | sceneId = Just sceneId }


{-| Whether the player can click a character or an object (its
`interactive`); anything else stays as it is.
-}
setInteractive : Bool -> Actor -> Actor
setInteractive value =
    let
        touchable clicked =
            { clicked | interactive = value }
    in
    mapClickable touchable touchable


setVisible : Bool -> Actor -> Actor
setVisible value =
    let
        shown drawn =
            { drawn | visible = value }
    in
    mapDrawn shown shown shown


{-| Attaches the Zak table `define_actor`/`define_object` returned for
this actor -- what a click hands to `Input.on_click` and the verb
pop-up, and what hover text is built from. `Nothing` (every actor's
default, as every constructor makes it) means no Zak behavior at all: no hover text, no
pop-up, and a click does nothing (`Main.clickedOutsideMenu`).
-}
setZakBehavior : Value -> Actor -> Actor
setZakBehavior value actor =
    { actor | zakBehavior = Just value }


{-| An actor's current action: the sentence it's carrying out (a click on
an object, then the verb once it arrives), and what that starts. A new
sentence, or a walk, replaces it, stopping the old one; a scene change
doesn't, so a door's verb survives the change it causes.
-}
actionThreadsOwner : ActorId -> Zak.ThreadOwner
actionThreadsOwner id =
    "action:" ++ String.fromInt id


{-| A character entering the scene `sceneId`, the current one: calls the
game's `Game.on_actor_entered(self)`, if it set one (DeloresDev's
`_enterActor`, TWP's `actorEnter`); Delores's starts the actor blinking.
It runs as a thread the scene owns (`Scene.sceneThreadsOwner`), so what it starts stops when the scene
is left, and starts again on the next entry. Objects belong to their
scene and don't enter, and an actor with no Zak table changes nothing.

`Scene.enter_from` calls it for each character in the scene it enters,
`Actor.place` for one put into the current scene from elsewhere. An
error is logged, and the world is left as it was.

-}
runEnter : SceneId -> Actor -> World game -> World game
runEnter sceneId actor world =
    case actor.zakBehavior of
        Just selfValue ->
            if isCharacter actor then
                Callback.run (Scene.sceneThreadsOwner sceneId) (Callback.Game "on_actor_entered") [ selfValue ] world

            else
                world

        Nothing ->
            world


{-| Replaces what the actor shows. A name its art doesn't have draws
nothing (`toEntity`).
-}
setAnimation : String -> Playback -> Actor -> Actor
setAnimation name playback =
    let
        shows drawn =
            Animation.set name playback drawn
    in
    mapDrawn shows shows shows


{-| DeloresDev's `objectState`: an object or a prop records `state_`
(`state`) and shows the animation of the same name (`setAnimation`).
`Settled` for its `INSTANT` form. Any other kind stays as it is.

`"gone"` (`GONE` in `shared/Helpers.zak`) also makes the object
non-interactive, as in DeloresDev and TWP ("Once an object is set to
GONE, if you want to make it visible and touchable again, you have to
set both", `engines/twp/objlib.cpp`). One-way: another state doesn't
make it interactive again, `Actor.set_interactive` does.

-}
setState : String -> Playback -> Actor -> Actor
setState state_ playback actor =
    case actor.kind of
        Object data ->
            { actor | kind = Object { data | state = Just state_, interactive = data.interactive && state_ /= "gone" } }
                |> setAnimation state_ playback

        Prop data ->
            { actor | kind = Prop { data | state = Just state_ } }
                |> setAnimation state_ playback

        _ ->
            actor


{-| `setState`, with the state's animation shown at rest
(`Engine.Animation.resting`): settled on its last frame, as
`Actor.set_state(obj, s, true)` leaves it, or looping when it's authored
to loop (the Diner's hot dogs). What a definition's `initial_state` sets.
-}
setStateAtRest : String -> Actor -> Actor
setStateAtRest state_ actor =
    let
        playback =
            costumeOf actor
                |> Maybe.andThen (.animations >> Animation.resting state_)
                |> Maybe.map .playback
                |> Maybe.withDefault Animation.Settled
    in
    setState state_ playback actor


{-| Whether the actor has a state (`state`): an object or a prop.
-}
hasState : Actor -> Bool
hasState actor =
    case actor.kind of
        Object _ ->
            True

        Prop _ ->
            True

        _ ->
            False


{-| The state label of an object or a prop, DeloresDev's `objectState`
(`Actor.set_state`/`Actor.state`): usually also the name of the
animation shown, but kept separately, so it survives a later
`play_animation`, and an object with no animations can still have one.
`Nothing` until something sets it, and for a character, a spot or a
trigger, which have none.
-}
state : Actor -> Maybe String
state actor =
    case actor.kind of
        Object data ->
            data.state

        Prop data ->
            data.state

        _ ->
            Nothing


{-| A warning for giving `actor` the state `state_` when its costume has no
animation of that name, so it would show nothing: likely a typo, since a
state is the name of the animation shown (`design/Objects.md`). `Nothing`
when the costume has it, and for an object with no animations at all (a
hotspot-only street exit), whose state is plain data.
-}
stateWarning : String -> Actor -> Maybe String
stateWarning state_ actor =
    let
        animations =
            costumeOf actor |> Maybe.map .animations |> Maybe.withDefault []
    in
    if List.isEmpty animations || Animation.find state_ animations /= Nothing then
        Nothing

    else
        Just
            (actor.name
                ++ " has no \""
                ++ state_
                ++ "\" animation, so it shows nothing (its art has: "
                ++ String.join ", " (List.map .name animations)
                ++ ")"
            )


{-| The color an actor's lines are drawn in: its table's `talk_color`, a
`"#rrggbb"` or `"#rrggbbaa"` string, or white without one -- DeloresDev's
`base_actor.talkColor()` (`ActorHelpers.dinky`), which `_startSayline`
asks each time a line starts.
-}
talkColor : World game -> Actor -> Color
talkColor world actor =
    case actor.zakBehavior |> Maybe.andThen (\table -> Zak.getField "talk_color" table world) of
        Just (String color) ->
            Color.Extra.fromString color

        _ ->
            Color.white


{-| What the debug inspector shows of the actor's Zak table
(`Engine.Ui.Inspector`): the verbs it answers, its `verb_*` functions;
the verb a plain click does, its `default_verb`; and which of the hooks
in `inspectedHooks` it has. Names come sorted. A base's handlers count
too, since a door or an actor starts as a copy of its base table
(`shared/SystemHelpers.zak`). Empty for an actor with no Zak table.
-}
inspectHandlers : World game -> Actor -> { verbs : List String, defaultVerb : Maybe String, hooks : List String }
inspectHandlers world actor =
    let
        fields =
            actor.zakBehavior
                |> Maybe.andThen (\table -> Zak.fields table world)
                |> Maybe.withDefault Dict.empty

        functions =
            Dict.filter
                (\_ value ->
                    case value of
                        Function _ ->
                            True

                        _ ->
                            False
                )
                fields
                |> Dict.keys
    in
    { verbs = List.filter (String.startsWith "verb_") functions
    , defaultVerb =
        case Dict.get "default_verb" fields of
            Just (String verb) ->
                Just verb

            _ ->
                Nothing
    , hooks = List.filter (\field -> List.member field inspectedHooks) functions
    }


{-| How fast an actor walks, in scene pixels per second: its table's
`walk_speed`, or `Motor.defaultWalkSpeed` without one. Read when a walk
starts (`walkTo`'s callers), as `talkColor` is when a line starts; TWP
sets it with `actorWalkSpeed(actor, x, y)`, DeloresDev keeps one speed
for every actor.
-}
walkSpeed : World game -> Actor -> Float
walkSpeed world actor =
    case actor.zakBehavior |> Maybe.andThen (\table -> Zak.getField "walk_speed" table world) of
        Just (Number speed) ->
            speed

        _ ->
            Motor.defaultWalkSpeed


{-| Turns a character's fast walking on or off (`CharacterData`'s
`isFastWalking`). Turned on, it speeds up the walk under way.
-}
setFastWalking : Bool -> Actor -> Actor
setFastWalking on =
    updateCharacter (\character_ -> { character_ | isFastWalking = on })


{-| Puts the actor in the scene `sceneId`, its feet at `position`, and
turns a character to `turn`, if given (`anchorOffset`: an object's
position is where it is).

Going into a different scene clears `offset` and stops any slide of it,
as TWP's `Object::setRoom` does (`stopObjectMotors`); placing it again in
the same scene keeps both.

-}
placeIntoScene : Vec2 -> Maybe Direction -> SceneId -> Actor -> Actor
placeIntoScene position turn sceneId actor =
    let
        offsetReset =
            if actor.sceneId == Just sceneId then
                actor

            else
                setOffset Vector2.zero actor
    in
    { offsetReset | sceneId = Just sceneId }
        |> (turn |> Maybe.map setDirection |> Maybe.withDefault identity)
        |> setPosition (Vector2.sub position (anchorOffset actor))


{-| A scene object's own draw-order key within its layer's band
(`Engine.Scene.DrawOrder`). Objects negate their own `zOrder` (lower
`zOrder` = closer to the camera, the same direction as the layers'), offset
by a constant (`5000 - zOrder`) that keeps every real object's key
positive, so actors (`actorZOrder`) interleave with them. The BookStore's
top-shelf objects go up to `1555` (its upper ladder `1552`, the Fortran
book `1555`). See `Tools/SceneStudio.elm`'s own `objectZIndexFor` doc for
the live evidence (`Diner`'s `hotDog*`/`kitchen` pair) this scheme is
checked against. Applied once, at promotion time, by `sceneObject` below
(onto its appearance's `zOrder`).
-}
objectZOrder : Int -> Int
objectZOrder zOrder =
    5000 - zOrder


{-| A costumed actor's own dynamic draw-order key -- the real engine's
own actor default, confirmed against `engines/twp` (the real TWP/Delores
source): no separate actor-vs-object z-order scheme exists there at all,
one shared field (`Node::setZSort`, `scenegraph.h:97-98`), static objects
authored from scene JSON, actors defaulting to _"a sort order of their Y
position"_ (`objectSort`'s own doc comment, `objlib.cpp:810-823`).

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
height); an actor at the very front (`y = sceneHeight`) keys at `5000`,
at or above every real (positive-`zOrder`) object, with no such bound.
Verified against `delores/Diner.json`'s own real numbers (`sceneHeight =
180`): `kitchen`'s `zOrder = 74` (key `4926`) -- an actor at `y = 104`
(Dave's own authored spot) keys `4924`, under it (occluded, correct
against the real game's own reference rendering); an actor at `y = 150`
keys `4970`, over it (drawn in front, correct).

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


{-| An object of a scene's file (`ObjectEntry`), as the scenes load
(`Engine.Game.init` numbers them): in `scene`, where the file puts it,
of the kind it gives it, with what that kind keeps of the entry: an object's hotspot, use position and draw order
(`objectZOrder`), a trigger's hotspot, a prop's draw order. A drawn one
wears its own animations, cut from the scene's sheet, starting on its
`"default"` one; one with no animations (a hotspot-only street exit)
shows nothing. The file's positions are already top-down, as
`Actor.position` is (`scripts/convert_wimpy.py` flips them).

A trigger's `usePosition` in the file is dropped: nothing walks to a
trigger, in DeloresDev or here.

-}
sceneObject : ActorId -> Scene -> ObjectEntry -> Actor
sceneObject id scene entry =
    let
        dress art =
            { art
                | costume = { sheet = scene.sheet, animations = entry.animations, size = Vector2.zero }
                , animation = Animation.resting "default" entry.animations
            }

        drawn =
            setZOrder (Maybe.withDefault (objectZOrder 0) (Maybe.map objectZOrder entry.zOrder))
                >> mapDrawn dress dress dress

        made =
            case entry.kind of
                Scene.Default ->
                    object id entry.name
                        |> setHotspot (Maybe.withDefault Rect.zero entry.hotspot)
                        |> setUsePlace
                            (Relative
                                { offset = Maybe.withDefault Vector2.zero entry.usePosition
                                , facing = Maybe.withDefault Right entry.useDirection
                                }
                            )
                        |> drawn

                Scene.Prop ->
                    prop id entry.name |> drawn

                Scene.Spot ->
                    spot id entry.name (Maybe.withDefault Right entry.useDirection)

                Scene.Trigger ->
                    trigger id entry.name (Maybe.withDefault Rect.zero entry.hotspot)

        onLayer actor_ =
            case ( actor_.kind, entry.layer ) of
                ( Object data, Just layer ) ->
                    { actor_ | kind = Object { data | sceneLayer = layer } }

                ( Prop data, Just layer ) ->
                    { actor_ | kind = Prop { data | sceneLayer = layer } }

                _ ->
                    actor_
    in
    made
        |> onLayer
        |> setPosition entry.position
        |> setScene scene.id


{-| An object a script makes (`Scene.create_object`), TWP's `Room::createObject`:
in the scene `sceneId`, wearing the frame `frame` of the sprite sheet
`sheet` as its one `"default"` animation, at rest on it. It's drawn in
front of the scene's objects, as TWP's `setZSort(1)` puts it, and it's
`temporary`. It has no hotspot and no use position until the script
gives it them, as DeloresDev's `_create_dust` does.
-}
temporaryObject : ActorId -> String -> SceneId -> String -> String -> Actor
temporaryObject id name sceneId sheet_ frame =
    let
        default =
            { name = "default"
            , fps = Nothing
            , flags = Nothing
            , loop = False
            , content = Animation.Frames [ frame ]
            , layer = Nothing
            , triggers = []
            }

        dress art =
            { art
                | costume = { sheet = sheet_, animations = [ default ], size = Vector2.zero }
                , animation = Animation.resting "default" [ default ]
            }
    in
    make id name (Object (objectData True))
        |> setScene sceneId
        |> setZOrder (objectZOrder 1)
        |> mapDrawn dress dress dress


{-| Where the actor's hotspot is in the scene: a character's or an
object's clickable region (its `hotspot`), moved by its offset, or a trigger's
zone. `Nothing` for a prop or a spot, which have none.
-}
absHotspot : Actor -> Maybe Rect
absHotspot actor =
    let
        placed shift rect =
            { rect | x = actor.position.x + shift.x + rect.x, y = actor.position.y + shift.y + rect.y }
    in
    case actor.kind of
        Trigger trigger_ ->
            Just (placed Vector2.zero trigger_.hotspot)

        _ ->
            readClickable .hotspot .hotspot actor |> Maybe.map (placed (offsetOf actor))


{-| How far a character's feet (`defaultAnchor`, a 0..1 ratio of its
frame) are from its position, the center of its frame. Resolved against
its `size` (its costume's pixel dimensions, uniform across every frame of
a given costume -- confirmed against real `SpriteSheets/Delores.json`),
_not_ against `size / 2`: `Engine.Sprite.toEntity` already centers a
rendered frame on `actor.position`, so the offset from that center to the
ratio point is `size * defaultAnchor - size / 2` -- e.g. on a 64x100
costume works out to `(0, 45)`, the feet 45px _below_ `position` in this
engine's Y-down scene space. Written that way round rather than as
`size * (defaultAnchor - 0.5)`: `0.95 - 0.5` isn't exact in floating
point, and would put the feet at `44.99999999999999`. Anything but a
character has a zero size, so its offset is zero: its position is where
it stands.
-}
anchorOffset : Actor -> Vec2
anchorOffset actor =
    let
        costumeSize =
            size actor
    in
    vec2 (costumeSize.x * defaultAnchor.x - costumeSize.x / 2) (costumeSize.y * defaultAnchor.y - costumeSize.y / 2)


{-| Where the actor's feet are in the scene (`anchorOffset`).
-}
absAnchor : Actor -> Vec2
absAnchor actor =
    Vector2.add actor.position (anchorOffset actor)


{-| Replaces a character's animation remap (`Actor.remap_animations`); an
empty one clears it. See `CharacterData`'s `animationRemap`.
-}
setAnimationRemap : Dict String String -> Actor -> Actor
setAnimationRemap remap =
    updateCharacter (\character_ -> { character_ | animationRemap = remap })


{-| The animation the actor shows for `name`, from `animations` (its
costume's, or its scene object's): `name` through a character's remap
(`animationRemap`), then the facing it's shown with
(`Animation.resolve`).
-}
resolveAnimation : Actor -> String -> List Animation -> Maybe Animation
resolveAnimation actor name =
    let
        remapped =
            characterData actor
                |> Maybe.andThen (\character_ -> Dict.get name character_.animationRemap)
                |> Maybe.withDefault name
    in
    Animation.resolve (shownDirection actor) remapped


{-| Locks the direction a character is shown facing (`Just`), or unlocks
it (`Nothing`). See `CharacterData`'s `facingLock`.
-}
setFacingLock : Maybe Direction -> Actor -> Actor
setFacingLock lock =
    updateCharacter (\character_ -> { character_ | facingLock = lock })


{-| The direction the actor is shown facing: a character's lock if it has
one (`Actor.lock_facing`), else its real `direction` -- TWP's
`Object::getFacing`. What it's drawn with, and what `Actor.facing` reads.
Anything else is drawn as its art is, facing right.
-}
shownDirection : Actor -> Direction
shownDirection actor =
    case characterData actor of
        Just character_ ->
            Maybe.withDefault character_.direction character_.facingLock

        Nothing ->
            Right



-- COSTUME


{-| Dresses the actor in `costume` (`Actor.define`, `Actor.set_costume`),
and the actor stands, as TWP's `Object::setCostume` ends with `stand()`
(`engines/twp/object.cpp`): the animation it was playing belongs to the
old costume, and the new one may not have it, which would draw nothing.
-}
setCostume : Costume -> Actor -> Actor
setCostume costume actor =
    let
        dress drawn =
            { drawn | costume = costume }
    in
    actor
        |> mapDrawn dress dress dress
        |> setAnimation "stand" Animation.looping


{-| Sets the actor's `zOrder` -- `sceneObject`'s own use (from an object's
authored `ObjectEntry.zOrder`, scaled through `objectZOrder`) sets it
once, at promotion, for a static object-actor. A costumed actor's own
value is kept fresh a different way -- refreshed every frame from its
current position (`actorZOrder`), by `Main.elm`'s `playingUpdate`
(`AnimationFrame` branch), not through this setter.
-}
setZOrder : Int -> Actor -> Actor
setZOrder zOrder =
    let
        order drawn =
            { drawn | zOrder = zOrder }
    in
    mapDrawn order order order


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
is no longer animating (`isAnimating`). A name that isn't one of its
costume's animations settles too, as TWP has no animation to play then.
-}
settleIfFinished : Posix -> Actor -> Actor
settleIfFinished time actor =
    let
        settle drawn =
            case drawn.animation of
                Just current ->
                    let
                        finished =
                            case resolveAnimation actor current.name drawn.costume.animations of
                                Just shown ->
                                    Animation.isFinished time current.playback shown

                                Nothing ->
                                    True
                    in
                    if finished then
                        { drawn | animation = Just { current | playback = Settled } }

                    else
                        drawn

                Nothing ->
                    drawn
    in
    mapDrawn settle settle settle actor


{-| The animation triggers the actor reaches between the frame shown at
`before` and the one at `now` (`Animation.triggersReached`), `previous`
being the animation it showed at `before`.

An animation that replaced another since `before` fires as a fresh
start, never on the first frame it shows: one just played starts at the
time of the frame that played it (`Actor.play_animation`, from
`lastFrameTime`), no earlier than `before`, so it counts from its own
start; the stand and walk loops run on the shared clock
(`Animation.looping`), long started, so one that just came in fires from
its next frame on.

-}
triggersReached : Posix -> Posix -> Maybe Animation.Current -> Actor -> List String
triggersReached before now previous actor =
    case Maybe.map2 Tuple.pair (costumeOf actor) (animation actor) of
        Just ( costume, current ) ->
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
            case resolveAnimation actor current.name costume.animations of
                Just shown ->
                    Animation.triggersReached from now current.playback shown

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
    case animation actor of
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
exist, the `blink` layer included, which the scripts show and hide
(`start_blinking`, `shared/ActorHelpers.zak`). And while the actor talks,
the mouth: of the heads (`talkingHeads`), only `talkingHead`'s draws,
whatever `hiddenLayers` says, since the scripts hide every head but
`head1`.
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
        hiddenLayers =
            characterData actor |> Maybe.map .hiddenLayers |> Maybe.withDefault Set.empty

        shownByScripts layer =
            not (Set.member layer.name hiddenLayers)

        draws =
            if isTalking actor && not (Set.member (Tuple.first talkingHeads) hiddenLayers) then
                let
                    head =
                        talkingHead time actor (List.map .name layers)

                    ( firstHead, otherHeads ) =
                        talkingHeads
                in
                \layer ->
                    if layer.name == firstHead || List.member layer.name otherHeads then
                        layer.name == head

                    else
                        shownByScripts layer

            else
                shownByScripts
    in
    layers
        |> List.indexedMap Tuple.pair
        |> List.filter (\( _, layer ) -> draws layer)


{-| The loaded sprite sheet and texture an actor's costume cuts its frames
from (`costume.sheet`), found by `Main.elm`.
-}
type alias SheetAssets =
    { spriteSheet : SpriteSheet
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
    if isCharacter actor then
        scale

    else
        1


{-| An actor's own entities for this frame, one path for every actor:

  - the animation it shows (`animation`) is looked up in its costume's animations for the
    direction the actor is shown facing, through its remap
    (`resolveAnimation`);
  - each of its visible layers (`Engine.Animation.layers`, `visibleLayers`:
    `actor.hiddenLayers`, the talking head) is a sprite of its current frame
    (`Engine.Animation.frameAt`), at its `zOrder` plus `index`, moved by the
    frame's own offset (`Engine.Animation.offsetAt`);
  - every sprite shares the same placement: mirrored when the actor faces
    left (scene objects always face right), and scaled by `renderScale`
    around `anchor`.

`[]` for an actor showing nothing (no appearance, or no animation), or
when the name doesn't resolve to one of its animations.

Each sprite's draw order is the actor's layer band, then its `zOrder`
plus the layer's index (`Engine.Scene.DrawOrder`). `camera` is how far the
camera has moved the actor's layer (`Engine.Game.cameraOffsetFor`).

`scale` is the scene's scale curve at the actor's feet (`Main.elm`'s
`actorEntities`, `Engine.Scene.scaleAt`), and `anchor` the point it scales
around: the actor's anchor in the scene (`absAnchor`, its feet), not
`actor.position`, the sprite's own center, or a scaled actor's feet
visibly detach from the ground (see `Engine.Sprite.toEntity`).

-}
toEntity : Mat4 -> Vec2 -> Color -> Posix -> SheetAssets -> Float -> Vec2 -> Actor -> List ( Scene.DrawOrder, Entity )
toEntity projectionMatrix camera ambientColor time sheetAssets scale anchor actor =
    case Maybe.map3 (\costume ( band, zOrder ) current -> { costume = costume, band = band, zOrder = zOrder, current = current }) (costumeOf actor) (drawOrderOf actor) (animation actor) of
        Nothing ->
            -- Nothing to show: a trigger, a spot, a hotspot-only object, or
            -- an object with no `default` art and no state yet.
            []

        Just { costume, band, zOrder, current } ->
            let
                direction =
                    shownDirection actor

                -- There's no left-facing art (`Engine.Animation.suffix`).
                flipped =
                    direction == Left

                -- `offset` moves the whole sprite, the anchor it scales
                -- around included.
                offset =
                    offsetOf actor

                sprite order position frameName =
                    SpriteSheet.frame frameName sheetAssets.spriteSheet
                        |> Maybe.map
                            (\geometry ->
                                ( ( band, order )
                                , Sprite.toEntity projectionMatrix camera ambientColor sheetAssets.texture (Vector2.add position offset) (Vector2.add anchor offset) (renderScale scale actor) flipped geometry
                                )
                            )

                layerSprite shown ( index, layer ) =
                    Animation.frameAt time current.playback shown layer
                        |> Maybe.andThen
                            (\frame ->
                                sprite (zOrder + index) (Vector2.add actor.position (Animation.offsetAt flipped frame.index layer)) frame.name
                            )
            in
            resolveAnimation actor current.name costume.animations
                |> Maybe.map (\shown -> visibleLayers time actor (Animation.layers shown) |> List.filterMap (layerSprite shown))
                |> Maybe.withDefault []



-- QUERY/GET


{-| The frontmost interactive actor whose hotspot contains the point,
never `currentActorId` itself -- what the cursor hovers and a click
targets. Only characters and objects are clicked (`isClickable`): a
trigger's zone under the cursor isn't.

`pointFor` gives the point as each actor's layer sees it: the cursor,
moved by how much less than the background that layer has scrolled
(`Engine.Game.findActorAt`), so an object on the Vista's valley is
clicked where it's drawn. TWP tests the cursor as it is, ignoring
parallax (`Object::contains`), but its data never puts an object on a
parallax layer.

Ported from `engines/twp`'s `objsAt`/`GetByZOrder` (`twp.cpp`): skip the
current actor, keep the hits, pick the one drawn in front. "In front" is
the same key rendering sorts by (its layer's band, then its `zOrder`,
highest drawn last, see `Engine.Scene.DrawOrder`,
`objectZOrder`/`actorZOrder`), so a character standing in front of an
object wins over it, as with TWP's actor zsort being its y
(`ActorNode::getZSort`, `scenegraph.cpp`). On an equal `zOrder` the
higher id wins: TWP's `<=` keeps the later-iterated object, and ids
follow the scene JSON's order.

Hotspots genuinely overlap in real scenes (Diner's `hotDog1` over
`fireballsObject`, Bank's `bankKey` over `bankKeyHolder`), so the order
matters.

-}
findAt : Maybe ActorId -> (Actor -> Vec2) -> List Actor -> Maybe Actor
findAt currentActorId pointFor actors =
    actors
        |> List.filter
            (\actor ->
                (Just actor.id /= currentActorId)
                    && isInteractive actor
                    && isVisible actor
                    && (absHotspot actor |> Maybe.map (Rect.isPointInside (pointFor actor)) |> Maybe.withDefault False)
            )
        |> List.Extra.maximumBy (\actor -> ( drawOrderOf actor |> Maybe.withDefault ( 0, 0 ), actor.id ))


get : ActorId -> Dict ActorId Actor -> Maybe Actor
get id actors =
    Dict.get id actors


{-| Where a walk to `destination` would end (`walkTo`): the closest point
to it the character can reach from its feet, in their region of
`regions` (`Pathfinding.closestReachable`), or `destination` itself for
one that ignores walkboxes. `Nothing` for any other kind, which doesn't
walk.
-}
closestReachablePoint : List Pathfinding.Region -> Vec2 -> Actor -> Maybe Vec2
closestReachablePoint regions destination actor =
    case actor.kind of
        Character data ->
            if data.ignoresWalkboxes then
                Just destination

            else
                Just (Pathfinding.closestReachable regions (absAnchor actor) destination)

        _ ->
            Nothing


{-| Whether the actor's feet (`absAnchor`) are within 2 px of
`destination`.
-}
isCloseTo : Vec2 -> Actor -> Bool
isCloseTo destination actor =
    Vector2.distance (absAnchor actor) destination < 2.0


{-| Start moving actor toward `destination` (a scene-space anchor/floor point --
the same "where should this actor's feet end up" point every caller
already passes, e.g. a click position or `Actor.walk_to`'s own argument),
routed through the scene's walk `regions` (`Engine.Scene`'s `walkRegions`)
via `Engine.Pathfinding.findPath` rather than a raw straight line --
unless `actor.ignoresWalkboxes` (`Actor.ignore_walkboxes(actor)`),
which skips pathfinding entirely and walks directly, matching every real
DeloresDev call to `actorUseWalkboxSet` (100% "disable"). `regions` is
empty for a scene with no walkboxes authored yet --
`Engine.Pathfinding.findPath`'s own "no data, no pathfinding" rule then
degenerates to today's exact pre-pathfinding behavior, a real regression
risk this rule avoids.

The route then goes to `Engine.Motor.walk`, at `speed` scene pixels per
second (`walkSpeed`), which plays `"walk"` and, at the end, `"stand"`.
Pathfinding goes from the actor's feet (`absAnchor`), and each waypoint
it returns, a place for the feet, is turned back into a `position`
(`anchorOffset`), which is what a walk moves.

Already at the (possibly walkbox-clamped) target, there's no walk to
make: any walk under way stops, and the actor turns to `facing`, if any,
right away. Otherwise it turns to `facing` once the walk ends.

-}
walkTo : Float -> List Pathfinding.Region -> Vec2 -> Maybe Direction -> Actor -> Actor
walkTo speed regions destination facing actor =
    case actor.kind of
        Character data ->
            let
                usableRegions =
                    if data.ignoresWalkboxes then
                        []

                    else
                        regions

                anchorPath =
                    Pathfinding.findPath usableRegions (absAnchor actor) destination

                toPosition anchorPoint =
                    Vector2.sub anchorPoint (anchorOffset actor)

                ( moves, walking ) =
                    Motor.walk speed actor.position (List.map toPosition anchorPath) facing data

                walked =
                    { actor | kind = Character walking }
            in
            if moves then
                setAnimation "walk" Animation.looping walked

            else
                walked

        _ ->
            actor


{-| Ends a walk under way where the actor is, back to `"stand"` and
normal speed (`Actor.stop_walking`, `Engine.Motor.stopWalking`). Does
nothing when it isn't walking.
-}
stopWalking : Actor -> Actor
stopWalking actor =
    if isWalking actor then
        updateCharacter Motor.stopWalking actor |> setAnimation "stand" Animation.looping

    else
        actor


{-| One frame of the actor, `dt` seconds long: its motors move on
(`Engine.Motor`), a character's walk, line and slide, an object's or a
prop's slide. A walk that ends plays `"stand"`. The `Bool` is `True` on
the frame a walk ends.
-}
update : Float -> Actor -> ( Bool, Actor )
update dt actor =
    case actor.kind of
        Character data ->
            let
                step =
                    Motor.update dt actor.position data

                stepped =
                    { actor | position = step.position, kind = Character step.walker }
            in
            if step.arrived then
                ( True, setAnimation "stand" Animation.looping stepped )

            else
                ( False, stepped )

        _ ->
            let
                slid drawn =
                    Motor.updateSliding dt drawn
            in
            ( False, mapDrawn slid slid slid actor )


{-| The character starts saying `text`, then each of `queued`, in
`color`, each line lasting as `textSpeed` says (`Engine.Motor.say`),
replacing what it was saying. Any other kind stays as it is.
-}
say : Color -> Float -> String -> List String -> Actor -> Actor
say color textSpeed text queued =
    updateCharacter (Motor.say color textSpeed text queued)


{-| The character stops talking, its queued lines dropped
(`Engine.Motor.shutUp`).
-}
shutUp : Actor -> Actor
shutUp =
    updateCharacter Motor.shutUp


{-| The character moves on to its next queued line, or stops talking
(`Engine.Motor.skipLine`).
-}
skipLine : Actor -> Actor
skipLine =
    updateCharacter Motor.skipLine


{-| The line the character is saying, and its color; `Nothing` when it
isn't talking, and for anything but a character.
-}
sayLine : Actor -> Maybe { text : String, color : Color }
sayLine actor =
    characterData actor |> Maybe.andThen Motor.sayLine


{-| The points the character still has to walk through, the current
leg's target first; `[]` when it isn't walking (`Engine.Motor.walkRoute`).
-}
walkRoute : Actor -> List Vec2
walkRoute actor =
    characterData actor |> Maybe.map Motor.walkRoute |> Maybe.withDefault []


{-| Where an actor whose feet are at `walkerFeet` walks to reach `target`,
and which way it then faces -- TWP's
`Object::walk(actor, obj)` (`engines/twp/object.cpp`):

  - an object, a spot, or a character with a use position (its talk
    spot, `Actor.set_use_position`): its use place (`resolveUsePlace`,
    what `Actor.use_position` reads);
  - a character with none: its feet, but stopped short of them on the
    side the walker comes from -- 30 px sideways, 15 px above or below --
    facing it. The side comes from the angle between the two, in TWP's
    own sectors (`angleToFacing`). Already on top of it (within 1 px), the
    walker goes to its feet and keeps its own facing.

Two deliberate differences from TWP:

  - TWP stops short of a character's use position even when one is set.
    Here the walker stands on it: DeloresDev's talk spots are where
    Delores is meant to stand.
  - TWP stops short sideways but, by the sign of its y offset, goes
    15 px _past_ the character when approaching from above or below.
    Here it stops short on both axes.

`Nothing` for a prop or a trigger, which have no use place.

-}
approach : Vec2 -> Actor -> Maybe { position : Vec2, facing : Maybe Direction }
approach walkerFeet target_ =
    case resolveUsePlace target_ of
        Just use ->
            Just { position = use.position, facing = Just use.facing }

        Nothing ->
            if isCharacter target_ then
                Just (stopShortOf walkerFeet (absAnchor target_))

            else
                Nothing


{-| Where a walker whose feet are at `walkerFeet` stops when walking up to
a character whose feet are at `feet`, and which way it then faces
(`approach`).
-}
stopShortOf : Vec2 -> Vec2 -> { position : Vec2, facing : Maybe Direction }
stopShortOf walkerFeet feet =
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


{-| Where an actor goes to use `target_`, and which way it then faces.
For a character or an object, its use place (its `usePlace`),
resolved into the scene:

  - `Relative`: `target_`'s anchor plus its offset and the use offset, and
    the use direction (TWP's `Object::getUsePos`);
  - `Fixed`: the place as it is, wherever `target_` has walked to.

For a spot, the spot itself: its position, facing its `facing`. `Nothing`
for a character with none set, a prop or a trigger.

Where `walk_to` takes an actor to an object, where `place` puts one
at a spot (TWP's `actorAt(actor, spot)`), where a door puts the actor
coming through it, and what `Actor.use_position` reads
(`Engine.Natives.Actor`).

-}
resolveUsePlace : Actor -> Maybe Place
resolveUsePlace target_ =
    let
        resolve usePlace =
            case usePlace of
                Relative { offset, facing } ->
                    { position = Vector2.add (absAnchor target_) (Vector2.add (offsetOf target_) offset)
                    , facing = facing
                    }

                Fixed place ->
                    place
    in
    case target_.kind of
        Spot spot_ ->
            Just { position = target_.position, facing = spot_.facing }

        _ ->
            usePlaceOf target_ |> Maybe.map resolve


{-| A character's or an object's use place, if it has one: a character
has none until `Actor.set_use_position` gives it one.
-}
usePlaceOf : Actor -> Maybe UsePlace
usePlaceOf actor =
    readClickable .usePlace (.usePlace >> Just) actor |> Maybe.andThen identity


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



-- SAVES


{-| What a save keeps of an actor (`Engine.SaveGame`): the fields scripts
change, each only for the kinds that have it, so a load lays it over the
booted actor (`restore`) and whatever it doesn't mention keeps what the
boot gave it.

  - `position`, every kind's.
  - `visible`, `offset` and `useLighting`, a drawn actor's.
  - `costume`, a character's, by the name of its costume file
    (`Game.costumes`). An object's comes from its scene's file, so it
    isn't saved.
  - `interactive` and `hotspot`, a character's or an object's; `hotspot`
    is a trigger's zone too. `usePlace` only when it's `Fixed`: a
    `Relative` one comes from the scene's file, so an edit to the file
    still shows after a load.
  - `state`, an object's or a prop's.
  - `direction`, `facingLock`, `animationRemap` (only when it isn't
    empty), `hiddenLayers` and `ignoresWalkboxes`, a character's.
  - `triggerEnabled`, a trigger's.

-}
type alias Saved =
    { position : Vec2
    , direction : Maybe Direction
    , facingLock : Maybe Direction
    , animationRemap : Maybe (Dict String String)
    , visible : Maybe Bool
    , interactive : Maybe Bool
    , hotspot : Maybe Rect
    , state : Maybe String
    , costume : Maybe String
    , hiddenLayers : Maybe (Set String)
    , usePlace : Maybe Place
    , offset : Maybe Vec2
    , ignoresWalkboxes : Maybe Bool
    , useLighting : Maybe Bool
    , triggerEnabled : Maybe Bool
    }


{-| What a save keeps of `actor` (`Saved`). `costumes` are the game's
costume files by name, to name a character's.
-}
save : Dict String Costume -> Actor -> Saved
save costumes actor =
    let
        own =
            characterData actor

        fixed usePlace =
            case usePlace of
                Fixed place ->
                    Just place

                Relative _ ->
                    Nothing

        costumeName worn =
            costumes
                |> Dict.filter (\_ costume -> costume == worn)
                |> Dict.keys
                |> List.head
    in
    { position = actor.position
    , direction = own |> Maybe.map .direction
    , facingLock = own |> Maybe.andThen .facingLock
    , animationRemap =
        own
            |> Maybe.map .animationRemap
            |> Maybe.andThen
                (\remap ->
                    if Dict.isEmpty remap then
                        Nothing

                    else
                        Just remap
                )
    , visible = readDrawn .visible .visible .visible actor
    , interactive = readClickable .interactive .interactive actor
    , hotspot =
        case actor.kind of
            Trigger trigger_ ->
                Just trigger_.hotspot

            _ ->
                readClickable .hotspot .hotspot actor
    , state = state actor
    , costume = own |> Maybe.andThen (.costume >> costumeName)
    , hiddenLayers = own |> Maybe.map .hiddenLayers
    , usePlace = usePlaceOf actor |> Maybe.andThen fixed
    , offset = readDrawn .offset .offset .offset actor
    , ignoresWalkboxes = own |> Maybe.map .ignoresWalkboxes
    , useLighting = readDrawn .useLighting .useLighting .useLighting actor
    , triggerEnabled =
        case actor.kind of
            Trigger trigger_ ->
                Just trigger_.enabled

            _ ->
                Nothing
    }


{-| Lays `saved` over `actor`, as the boot made it: what `saved` has for
the actor's kind replaces the boot's, the rest stays. The state first, as
`Actor.set_state` would set it, then the rest, so a saved `interactive`
wins over what a `"gone"` state turns off. `costumes` are the game's
costume files by name, to find a character's.
-}
restore : Dict String Costume -> Saved -> Actor -> Actor
restore costumes saved actor =
    let
        withState =
            case saved.state of
                Just state_ ->
                    setState state_ Settled actor

                Nothing ->
                    actor

        looks drawn =
            { drawn
                | visible = Maybe.withDefault drawn.visible saved.visible
                , costume = saved.costume |> Maybe.andThen (\name -> Dict.get name costumes) |> Maybe.withDefault drawn.costume
                , useLighting = Maybe.withDefault drawn.useLighting saved.useLighting
            }

        clicked clickable =
            { clickable | interactive = Maybe.withDefault clickable.interactive saved.interactive }

        savedUsePlace =
            Maybe.map Fixed saved.usePlace

        own character_ =
            { character_
                | direction = Maybe.withDefault character_.direction saved.direction
                , facingLock = saved.facingLock
                , animationRemap = Maybe.withDefault Dict.empty saved.animationRemap
                , hiddenLayers = Maybe.withDefault character_.hiddenLayers saved.hiddenLayers
                , ignoresWalkboxes = Maybe.withDefault character_.ignoresWalkboxes saved.ignoresWalkboxes
            }
    in
    { withState | position = saved.position }
        |> updateCharacter own
        |> mapDrawn looks looks looks
        |> (saved.offset |> Maybe.map setOffset |> Maybe.withDefault identity)
        |> mapClickable
            (\character_ -> clicked { character_ | usePlace = Maybe.map Just savedUsePlace |> Maybe.withDefault character_.usePlace })
            (\object_ -> clicked { object_ | usePlace = Maybe.withDefault object_.usePlace savedUsePlace })
        |> (saved.hotspot |> Maybe.map setHotspot |> Maybe.withDefault identity)
        |> (saved.triggerEnabled |> Maybe.map setTriggerEnabled |> Maybe.withDefault identity)



-- TRIGGERS


{-| Enables or disables `actor`, a trigger (`Scene.set_trigger_enabled`);
any other actor is left as it is. Disabled, it reports nothing and
forgets the selected actor was inside, running no leave. Enabled again,
it starts with her outside, as on entering its scene (`resetTrigger`):
TWP's `enableTrigger` keeps the old inside state instead; ours is gone
with the disable. Enabling one that's
enabled changes nothing, so enabling it twice enters it once.
-}
setTriggerEnabled : Bool -> Actor -> Actor
setTriggerEnabled enabled actor =
    case actor.kind of
        Trigger trigger_ ->
            if trigger_.enabled == enabled then
                actor

            else
                { actor | kind = Trigger { trigger_ | enabled = enabled, inside = False } }

        _ ->
            actor


{-| The selected actor, her feet at `feet`, against `actor`, a trigger:
when it's enabled and she has just walked into it or out of it, whether
she's now inside, and the trigger knowing it (TWP's `_triggerActive`).
`Nothing` when she's still on the same side, when it's disabled, and for
anything but a trigger. `Engine.Trigger.cross` asks it of every trigger
of the scene.
-}
crossTrigger : Vec2 -> Actor -> Maybe ( Bool, Actor )
crossTrigger feet actor =
    case actor.kind of
        Trigger trigger_ ->
            let
                isInside =
                    absHotspot actor |> Maybe.map (Rect.isPointInside feet) |> Maybe.withDefault False
            in
            if trigger_.enabled && isInside /= trigger_.inside then
                Just ( isInside, { actor | kind = Trigger { trigger_ | inside = isInside } } )

            else
                Nothing

        _ ->
            Nothing


{-| The trigger with the selected actor outside it, as on entering its
scene, so one she's standing in is entered on the next crossing
(`Engine.Trigger.reset`). Whether it's enabled stays as it was; anything
but a trigger stays as it is.
-}
resetTrigger : Actor -> Actor
resetTrigger actor =
    case actor.kind of
        Trigger trigger_ ->
            { actor | kind = Trigger { trigger_ | inside = False } }

        _ ->
            actor
