module Engine.Natives.Actor exposing (natives)

{-| The `Actor` namespace, as TWP's `actorlib.cpp`: what a script does to
an actor, and what it asks about one, both on the actor in the game.

Every native takes the actor first, as `Array`/`Table` take the structure
first (`Array.get(array, index)`), and fails on anything but an actor the
game has (`Shared.gameActor`).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Dict
import Ease exposing (Easing)
import Engine.Actor as Actor exposing (Actor, ActorId, Place)
import Engine.Animation as Animation exposing (Costume)
import Engine.Direction as Direction exposing (Direction)
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Shared as Shared
import Engine.Rect as Rect
import Engine.Scene exposing (SceneId)
import List.Zipper as Zipper
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Actor"
      , Zak.nativeTable
            [ ( "define", Zak.nativeFunction define )
            , ( "create", Zak.nativeFunction create )
            , ( "walk_to", Zak.nativeFunction walkTo )
            , ( "walk_forward", Zak.nativeFunction walkForward )
            , ( "stop_walking", Zak.nativeFunction stopWalking )
            , ( "place_at", Zak.nativeFunction placeAt )
            , ( "remove", Zak.nativeFunction remove )
            , ( "say_line", Zak.nativeFunction sayLine )
            , ( "shut_up", Zak.nativeFunction shutUp )
            , ( "play_animation", Zak.nativeFunction playAnimation )
            , ( "set_state", Zak.nativeFunction setState )
            , ( "set_costume", Zak.nativeFunction setCostume )
            , ( "face", Zak.nativeFunction face )
            , ( "lock_facing", Zak.nativeFunction lockFacing )
            , ( "remap_animations", Zak.nativeFunction remapAnimations )
            , ( "unlock_facing", Zak.nativeFunction unlockFacing )
            , ( "set_use_position", Zak.nativeFunction setUsePosition )
            , ( "set_hotspot", Zak.nativeFunction setHotspot )
            , ( "set_layer_visible", Zak.nativeFunction setLayerVisible )
            , ( "show_layer", Zak.nativeFunction (setLayerVisibleTo True) )
            , ( "hide_layer", Zak.nativeFunction (setLayerVisibleTo False) )
            , ( "ignore_walkboxes", Zak.nativeFunction ignoreWalkboxes )
            , ( "set_interactive", Zak.nativeFunction setInteractive )
            , ( "set_visible", Zak.nativeFunction setVisible )
            , ( "show", Zak.nativeFunction (setVisibleTo True) )
            , ( "hide", Zak.nativeFunction (setVisibleTo False) )
            , ( "set_offset", Zak.nativeFunction setOffset )
            , ( "select", Zak.nativeFunction select )
            , ( "current", Zak.nativeFunction current )
            , ( "position", Zak.nativeFunction (onActor position) )
            , ( "facing", Zak.nativeFunction (onActor facing) )
            , ( "use_position", Zak.nativeFunction usePosition )
            , ( "is_interactive", Zak.nativeFunction (onActor isInteractive) )
            , ( "is_walking", Zak.nativeFunction (onActor isWalking) )
            , ( "is_talking", Zak.nativeFunction (onActor isTalking) )
            , ( "is_animating", Zak.nativeFunction (onActor isAnimating) )
            , ( "state", Zak.nativeFunction (onActor state) )
            , ( "in_scene", Zak.nativeFunction inScene )
            , ( "in_trigger", Zak.nativeFunction inTrigger )
            ]
      )
    ]



-- DEFINITION


{-| `Actor.define(name, table, costume)`, TWP's `createActor`: puts a new
character in the game, with `table` as its own, dressed in the costume
named `costume` (`Game.costumes`), stamps its id (`_id`) and name (`_key`)
on the table, and binds `name` as a global. Gives the table back.

`costume` can be nil or left out, as DeloresDev's `_defineActor` passes
`actor?.default_costume`: the character then shows nothing until
`Actor.set_costume` dresses it. A name the game has no costume for is an
error.

The character is in the game from then on, so whatever the script does to
it next acts on the game. Delores's `define_actor`
(`Shared/ActorHelpers.zak`) calls it before anything else it does to the
character.

-}
define : List Value -> World Game -> Result Problem ( Value, World Game )
define args world =
    case args of
        [ String name, (Table _) as table ] ->
            defineCharacter name table Animation.noCostume world

        [ String name, (Table _) as table, Nil ] ->
            defineCharacter name table Animation.noCostume world

        [ String name, (Table _) as table, costumeValue ] ->
            costumeArg world costumeValue
                |> Result.andThen (\costume -> defineCharacter name table costume world)

        [ String _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ String _, other, _ ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        [ other, _, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


defineCharacter : String -> Value -> Costume -> World Game -> Result Problem ( Value, World Game )
defineCharacter name table costume world =
    let
        id =
            nextCharacterId (Zak.game world)

        character =
            Actor.make Actor.characterKind id name
                |> Actor.setZakBehavior table
                |> Actor.setCostume costume
    in
    Ok
        ( table
        , world
            |> Zak.setField "_id" (Number (toFloat id)) table
            |> Zak.setField "_key" (String name) table
            |> Zak.setGlobal name table
            |> Zak.updateGame (\game -> { game | actors = Dict.insert id character game.actors })
        )


{-| `Actor.create(table, sheet, frame)`, TWP's `createObject(sheet,
frame)`: makes `table` a new object in the current scene, wearing the
frame `frame` of the sprite sheet `sheet`, and gives `table` back
(`Game.createObject`). The table gets the object's id (`_id`), its name
(`_key`) and its scene's id (`_scene_id`), as a scene's objects do. The
name is the table's own `_key` if it has one (a `define_object` table),
else the frame's, as TWP names a created object.

The object is clickable, in front of the scene's objects, at (0, 0), with
no hotspot and no use position, until the script sets them. It's gone
when the scene is left, and never saved.

A table that's already an actor's (one with an `_id`) is an error. A sheet
or frame the game doesn't have isn't checked: the object shows nothing.

-}
create : List Value -> World Game -> Result Problem ( Value, World Game )
create args world =
    case args of
        [ (Table _) as table, String sheet, String frame ] ->
            if Zak.getField "_id" table world /= Nothing then
                Err (Problem "Actor.create: the table is already an actor's (it has an _id)")

            else
                let
                    name =
                        case Zak.getField "_key" table world of
                            Just (String key) ->
                                key

                            _ ->
                                frame

                    ( object, game ) =
                        Game.createObject table name sheet frame (Zak.game world)
                in
                Ok
                    ( table
                    , world
                        |> Zak.updateGame (\_ -> game)
                        |> Zak.setField "_id" (Number (toFloat object.id)) table
                        |> Zak.setField "_key" (String name) table
                        |> Zak.setField "_scene_id" (Number (toFloat (Maybe.withDefault 0 object.sceneId))) table
                    )

        [ Table _, String _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ Table _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        [ other, _, _ ] ->
            Err (TypeError { expected = "a table", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| The costume a costume name stands for (`Game.costumes`).
-}
costumeArg : World Game -> Value -> Result Problem Costume
costumeArg world value =
    case value of
        String name ->
            Dict.get name (Zak.game world).costumes
                |> Result.fromMaybe (Problem ("the game has no costume " ++ name))

        other ->
            Err (TypeError { expected = "String", got = other })


{-| Characters are numbered from `Actor.firstCharacterId`, in the order
they're defined, as TWP's `newActorId` numbers them: the one after the
last character in the game.
-}
nextCharacterId : Game -> ActorId
nextCharacterId game =
    Dict.values game.actors
        |> List.filter Actor.isCharacter
        |> List.map .id
        |> List.maximum
        |> Maybe.map ((+) 1)
        |> Maybe.withDefault Actor.firstCharacterId



-- ACTIONS


{-| An action on the actor `value` stands for: `act` gives back the world
it changed, and the native gives back `nil`.
-}
actOn : World Game -> Value -> (Actor -> Result Problem (World Game)) -> Result Problem ( Value, World Game )
actOn world value act =
    Shared.gameActor world value
        |> Result.andThen act
        |> Result.map (Tuple.pair Nil)


{-| `actOn`, for a native that changes how the actor looks (`native`,
for the error): a spot or a trigger isn't drawn, so it's an error.
-}
actOnDrawn : String -> World Game -> Value -> (Actor -> Result Problem (World Game)) -> Result Problem ( Value, World Game )
actOnDrawn native world value act =
    actOn world
        value
        (\actor ->
            if Actor.appearance actor == Nothing then
                Err (Problem (native ++ ": " ++ actor.name ++ " isn't drawn"))

            else
                act actor
        )


{-| `actOn`, for a native that changes how the actor is clicked
(`native`, for the error): only a character or an object is
(`Actor.Target`), so anything else is an error.
-}
actOnTarget : String -> World Game -> Value -> (Actor -> Result Problem (World Game)) -> Result Problem ( Value, World Game )
actOnTarget native world value act =
    actOn world
        value
        (\actor ->
            if Actor.target actor == Nothing then
                Err (Problem (native ++ ": " ++ actor.name ++ " can't be clicked"))

            else
                act actor
        )


{-| `actOn`, for a native only a character does (`native`, for the
error): walking, talking, turning, its layers. Anything else is an error.
-}
actOnCharacter : String -> World Game -> Value -> (Actor -> Result Problem (World Game)) -> Result Problem ( Value, World Game )
actOnCharacter native world value act =
    actOn world
        value
        (\actor ->
            if Actor.isCharacter actor then
                act actor

            else
                Err (Problem (native ++ ": " ++ actor.name ++ " isn't a character"))
        )


{-| Where an actor stands to use `actor`, and which way it faces there
(`Actor.resolveUsePlace`). A prop or a trigger has no use position, so
it's an error (`native`, for it).
-}
usePlaceOf : String -> World Game -> Actor -> Result Problem Place
usePlaceOf native world actor =
    Actor.resolveUsePlace (Game.actorSize world actor) actor
        |> Result.fromMaybe (Problem (native ++ ": " ++ actor.name ++ " has no use position"))


{-| `world` with `f` applied to `actor` in the game.
-}
update : Actor -> (Actor -> Actor) -> World Game -> World Game
update actor f =
    Zak.updateGame (Game.updateActor actor.id f)


{-| `Actor.say_line(actor, line, ...)`, TWP's `sayLine(actor, text, ...)`:
the actor says the lines one after the other, in its own talk color,
replacing whatever it was saying. A `nil` line is skipped, as
DeloresDev's `sayLine` does, and with no lines left nothing changes. The
lines can also come as one array (`Actor.say_line(actor, ["One",
"Two"])`), as TWP's `sayOrMumbleLine` takes them (`actorlib.cpp`).
-}
sayLine : List Value -> World Game -> Result Problem ( Value, World Game )
sayLine args world =
    case args of
        actorValue :: ((_ :: _) as lineValues) ->
            actOnCharacter "Actor.say_line"
                world
                actorValue
                (\actor ->
                    case sayLineTexts (sayLineValues world lineValues) of
                        Err other ->
                            Err (TypeError { expected = "String or nil", got = other })

                        Ok [] ->
                            Ok world

                        Ok (text :: queued) ->
                            Ok (update actor (Actor.updateCharacter (Motor.say (Actor.talkColor world actor) (Zak.game world).textSpeed text queued)) world)
                )

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| The lines `say_line` was given: an array's items when the first one is
an array, as TWP reads them, otherwise the arguments themselves.
-}
sayLineValues : World Game -> List Value -> List Value
sayLineValues world values =
    case values of
        ((Array _) as lines) :: _ ->
            Zak.items lines world |> Maybe.withDefault []

        _ ->
            values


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


{-| `Actor.shut_up()`, the reference engine's no-argument `sayLine()`:
every actor stops talking, its queued lines dropped too
(`Engine.Motor.shutUp`).
-}
shutUp : List Value -> World Game -> Result Problem ( Value, World Game )
shutUp args world =
    case args of
        [] ->
            Ok ( Nil, Zak.updateGame Game.shutUpEveryone world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Actor.play_animation(actor, animation, loop=false)`, DeloresDev's
`playAnimation(actor, animation[, loop])`: the actor plays `animation`
from now on. The name is matched against the actor's costume when it's
drawn (through its remap, `Actor.remap_animations`, then exact name first,
else direction-suffixed, `Engine.Actor.resolveAnimation`),
since only then is the costume's animation list in scope. A native gets
exactly the arguments the script passed, so the omittable `loop` is two
argument lists here.

A spot or a trigger isn't drawn: it's an error (`actOnDrawn`).

-}
playAnimation : List Value -> World Game -> Result Problem ( Value, World Game )
playAnimation args world =
    case args of
        [ actorValue, String name ] ->
            playAnimationOf world actorValue name False

        [ actorValue, String name, Bool loop ] ->
            playAnimationOf world actorValue name loop

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


playAnimationOf : World Game -> Value -> String -> Bool -> Result Problem ( Value, World Game )
playAnimationOf world actorValue name loop =
    actOnDrawn "Actor.play_animation"
        world
        actorValue
        (\actor -> Ok (update actor (Actor.setAnimation name (Animation.Playing { startTime = (Zak.game world).lastFrameTime, loop = loop })) world))


{-| `Actor.set_state(object, state, instant=false)`, DeloresDev's
`objectState(object, state[, INSTANT])`: the object's state label is
`state` at once, and it plays the animation of the same name, or, with
`instant`, shows that animation's last frame right away. A state its art
has no animation for draws nothing, with a warning (`stateWarning`):
most likely a typo (`design/Objects.md`). Only an object or a prop has a
state: anything else is an error.
-}
setState : List Value -> World Game -> Result Problem ( Value, World Game )
setState args world =
    case args of
        [ objectValue, String name ] ->
            setStateOf world objectValue name False

        [ objectValue, String name, Bool instant ] ->
            setStateOf world objectValue name instant

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


setStateOf : World Game -> Value -> String -> Bool -> Result Problem ( Value, World Game )
setStateOf world objectValue name instant =
    actOn world
        objectValue
        (\object ->
            let
                game =
                    Zak.game world

                playback =
                    if instant then
                        Animation.Settled

                    else
                        Animation.Playing { startTime = game.lastFrameTime, loop = False }

                warn =
                    case Actor.stateWarning name object of
                        Just warning ->
                            Zak.log LogWarning ("Actor.set_state: " ++ warning)

                        Nothing ->
                            identity
            in
            if Actor.hasState object then
                Ok (update object (Actor.setState name playback) world |> warn)

            else
                Err (Problem ("Actor.set_state: " ++ object.name ++ " has no state"))
        )


{-| `Actor.set_costume(actor, costume)`, DeloresDev's `actorCostume`: the
actor wears the costume named `costume` (`Game.costumes`) from now on, its
size included (`Game.actorSize`), and stands (`Engine.Actor.setCostume`).
A name the game has no costume for is an error. Every real use swaps to a
special costume for a scripted sequence and back.

A spot or a trigger isn't drawn: it's an error (`actOnDrawn`).

-}
setCostume : List Value -> World Game -> Result Problem ( Value, World Game )
setCostume args world =
    case args of
        [ actorValue, costumeValue ] ->
            costumeArg world costumeValue
                |> Result.andThen (\costume -> actOnDrawn "Actor.set_costume" world actorValue (\actor -> Ok (update actor (Actor.setCostume costume) world)))

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.face(actor, direction)`: the actor turns to `direction`
(`"Front"`/`"Right"`/`"Back"`/`"Left"`) at once. It folds together what
DeloresDev splits in two, `actorFace` (instant) and `actorTurnTo` (the
same change over 2 frames), and takes only a direction for now, not their
`pos|object|actor` targets (`design/Actor Functions.md`).
-}
face : List Value -> World Game -> Result Problem ( Value, World Game )
face args world =
    case args of
        [ actorValue, directionValue ] ->
            actOnCharacter "Actor.face" world actorValue (\actor -> directionArg directionValue |> Result.map (\direction -> update actor (Actor.setDirection direction) world))

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.lock_facing(actor, direction)`, DeloresDev's
`actorLockFacing(actor, dir)`: from now on the actor is shown facing
`direction`, as `Actor.face` takes it, whatever it does, until
`Actor.unlock_facing`. Its real direction keeps changing underneath
(`Actor.shownDirection`). DeloresDev's set of directions (`ok_dirs` bits)
isn't ported: every script locks to one.
-}
lockFacing : List Value -> World Game -> Result Problem ( Value, World Game )
lockFacing args world =
    case args of
        [ actorValue, directionValue ] ->
            actOnCharacter "Actor.lock_facing" world actorValue (\actor -> directionArg directionValue |> Result.map (\direction -> update actor (Actor.setFacingLock (Just direction)) world))

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.unlock_facing(actor)`, DeloresDev's `actorLockFacing(actor, NO)`:
the actor is shown facing its real direction again.
-}
unlockFacing : List Value -> World Game -> Result Problem ( Value, World Game )
unlockFacing args world =
    case args of
        [ actorValue ] ->
            actOnCharacter "Actor.unlock_facing" world actorValue (\actor -> Ok (update actor (Actor.setFacingLock Nothing) world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.remap_animations(actor, remaps)`, DeloresDev's
`actorRemapAnimation(actor, remap_table)`: from now on, each animation
named in `remaps` shows the one it maps to instead, with the facing
suffix after, until the next call replaces the whole table, or `{}`
clears it (`Engine.Actor.setAnimationRemap`). On the BookStore's ladders,
`{ stand = "climb_stand", walk = "climb_walk" }`. The actor's animation
keeps its own name, so clearing the remap shows the usual one again at
once, mid-walk included. DeloresDev clears one name by mapping it to
`""`; here `{}` clears them all.
-}
remapAnimations : List Value -> World Game -> Result Problem ( Value, World Game )
remapAnimations args world =
    case args of
        [ actorValue, remapsValue ] ->
            let
                toName value =
                    case value of
                        String name ->
                            Ok name

                        other ->
                            Err (TypeError { expected = "an animation name", got = other })

                remaps =
                    case Zak.fields remapsValue world of
                        Just table ->
                            Dict.foldl (\from to result -> Result.map2 (Dict.insert from) (toName to) result) (Ok Dict.empty) table

                        Nothing ->
                            Err (TypeError { expected = "a table of animation names", got = remapsValue })
            in
            actOnCharacter "Actor.remap_animations" world actorValue (\actor -> remaps |> Result.map (\remap -> update actor (Actor.setAnimationRemap remap) world))

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


directionArg : Value -> Result Problem Direction
directionArg value =
    let
        wrong =
            TypeError { expected = "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"", got = value }
    in
    case value of
        String name ->
            Direction.fromString name |> Result.fromMaybe wrong

        _ ->
            Err wrong


{-| `Actor.set_use_position(actor, target)`, DeloresDev's
`actorUsePos(actor, spot)`: where another actor stands to talk to `actor`,
and which way it faces, copied from `target`'s own use place. `target` is
usually a spot (`Diner.spotPlayerSandyTalk`), sometimes an object
(PostOffice's `tape`). The copy is `Fixed`: it stays put while `actor`
walks, and a script sets it again when it puts `actor` in another scene,
as DeloresDev's do.

Only a character or an object is used from somewhere, and `target` must
have a use position: a prop or a trigger is an error.

DeloresDev's optional third argument, a facing, isn't ported: no script
passes it.

-}
setUsePosition : List Value -> World Game -> Result Problem ( Value, World Game )
setUsePosition args world =
    case args of
        [ actorValue, targetValue ] ->
            actOnTarget "Actor.set_use_position"
                world
                actorValue
                (\actor ->
                    case Shared.gameActor world targetValue of
                        Ok target ->
                            usePlaceOf "Actor.set_use_position" world target
                                |> Result.map (\place -> update actor (Actor.setUsePlace (Actor.Fixed place)) world)

                        Err (TypeError _) ->
                            Err (TypeError { expected = "a spot, an object or an actor (with an id field)", got = targetValue })

                        Err problem ->
                            Err problem
                )

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.set_hotspot(actor, top_left, bottom_right)`, DeloresDev's
`actorHotspot(actor, point(...), point(...))`: the actor's clickable
region, from its two corners, relative to its position. `define_actor`
gives every character a default one. A trigger's is its zone; a prop or a
spot has none, so it's an error.
-}
setHotspot : List Value -> World Game -> Result Problem ( Value, World Game )
setHotspot args world =
    case args of
        [ actorValue, topLeft, bottomRight ] ->
            actOn world
                actorValue
                (\actor ->
                    case ( Shared.pointArg world topLeft, Shared.pointArg world bottomRight ) of
                        ( Just from, Just to ) ->
                            if Actor.absHotspot actor == Nothing then
                                Err (Problem ("Actor.set_hotspot: " ++ actor.name ++ " has no hotspot"))

                            else
                                Ok (update actor (Actor.setHotspot { x = from.x, y = from.y, width = to.x - from.x, height = to.y - from.y }) world)

                        _ ->
                            Err (TypeError { expected = "two { x, y } corner tables", got = topLeft })
                )

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.set_layer_visible(actor, layer, visible)`: shows or hides one
of the actor's costume layers, such as its eyes or a hat
(`Actor.setLayerVisible`).
-}
setLayerVisible : List Value -> World Game -> Result Problem ( Value, World Game )
setLayerVisible args world =
    case args of
        [ actorValue, String layer, Bool visible ] ->
            actOnCharacter "Actor.set_layer_visible" world actorValue (\actor -> Ok (update actor (Actor.setLayerVisible layer visible) world))

        [ _, String _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.show_layer(actor, layer)` and `Actor.hide_layer(actor, layer)`,
DeloresDev's `actorShowLayer` and `actorHideLayer`: `set_layer_visible`
with `visible` fixed.
-}
setLayerVisibleTo : Bool -> List Value -> World Game -> Result Problem ( Value, World Game )
setLayerVisibleTo visible args world =
    case args of
        [ actorValue, String layer ] ->
            let
                native =
                    if visible then
                        "Actor.show_layer"

                    else
                        "Actor.hide_layer"
            in
            actOnCharacter native world actorValue (\actor -> Ok (update actor (Actor.setLayerVisible layer visible) world))

        [ _, other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.ignore_walkboxes(actor)`: from now on `actor` walks straight
to where it goes, through the scene's walkboxes (`Actor.ignoreWalkboxes`).
DeloresDev's `actorUseWalkboxSet(actor, NO)`, TWP's
`actorUseWalkboxes(actor, NO)`: every DeloresDev call
(`DefineActors.dinky`) turns them off, in a character's `init`, and none
turns them back on, so there's no way back.
-}
ignoreWalkboxes : List Value -> World Game -> Result Problem ( Value, World Game )
ignoreWalkboxes args world =
    case args of
        [ actorValue ] ->
            actOnCharacter "Actor.ignore_walkboxes" world actorValue (\actor -> Ok (update actor Actor.ignoreWalkboxes world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.set_interactive(object, interactive)`, DeloresDev's
`objectTouchable(object, state)`: whether the player can hover and click
the object (`Actor.findAt` skips one that isn't), read back with
`Actor.is_interactive`. Setting an object's state to `GONE` also makes it
non-interactive (`Actor.setState`); this is how to make it interactive
again. Only a character or an object is clicked: anything else is an
error.
-}
setInteractive : List Value -> World Game -> Result Problem ( Value, World Game )
setInteractive args world =
    case args of
        [ objectValue, Bool interactive ] ->
            actOnTarget "Actor.set_interactive" world objectValue (\object -> Ok (update object (Actor.setInteractive interactive) world))

        [ _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.set_visible(object, visible)`, TWP's node visibility, which
both DeloresDev's `actorHidden(actor, state)` and `objectHidden(object,
state)` set (`actorlib.cpp:286`, `objlib.cpp:401`), with the argument
flipped: an actor or object that isn't visible isn't drawn and can't be
touched (`Actor.findAt`). Its `interactive` flag stays as it was, so making
it visible again makes it touchable again if it was before.

Not ported: TWP's `actorHidden` also stops the camera following the actor
it hides; no script hides the actor the camera follows. Nor is
`objectHidden(object)`, the getter form: no script calls it.
A spot or a trigger isn't drawn: it's an error (`actOnDrawn`).

-}
setVisible : List Value -> World Game -> Result Problem ( Value, World Game )
setVisible args world =
    case args of
        [ objectValue, Bool visible ] ->
            actOnDrawn "Actor.set_visible" world objectValue (\object -> Ok (update object (Actor.setVisible visible) world))

        [ _, other ] ->
            Err (TypeError { expected = "Bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.show(object)` and `Actor.hide(object)`: `set_visible` with
`visible` fixed.
-}
setVisibleTo : Bool -> List Value -> World Game -> Result Problem ( Value, World Game )
setVisibleTo visible args world =
    case args of
        [ objectValue ] ->
            let
                native =
                    if visible then
                        "Actor.show"

                    else
                        "Actor.hide"
            in
            actOnDrawn native world objectValue (\object -> Ok (update object (Actor.setVisible visible) world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.set_offset(object, { x, y }, time = 0, curve = LINEAR)`,
DeloresDev's `objectOffset(object, point)` and `objectOffsetTo(object,
point, time[, curve])`: shifts what's drawn of the object, its hotspot and
its use position by `{ x, y }` from its position, which itself stays put
(its appearance's `offset`, `Engine.Actor.Appearance`). Replaces any earlier offset;
`{ x = 0, y = 0 }` puts it back. Works on characters too, as in TWP.

With no `time` (or 0) the shift is at once, and stops a slide under way.
With a `time` in seconds, the offset slides there from wherever it is,
along `curve`: `LINEAR`, `EASE_IN`, `EASE_OUT` or `EASE_INOUT`
(`Shared/Helpers.zak`, `easing`), `Engine.Motor.slide`. It doesn't
wait: a script that needs the slide over waits `time` itself, as
DeloresDev's scripts do with `breaktime`.
A spot or a trigger isn't drawn: it's an error (`actOnDrawn`).

-}
setOffset : List Value -> World Game -> Result Problem ( Value, World Game )
setOffset args world =
    case args of
        [ objectValue, pointValue ] ->
            offsetBy world objectValue pointValue 0 Ease.linear

        [ objectValue, pointValue, timeValue ] ->
            setOffset [ objectValue, pointValue, timeValue, String "linear" ] world

        [ objectValue, pointValue, Number time, String curveName ] ->
            if time < 0 then
                Err (Problem ("Actor.set_offset: a negative time: " ++ String.fromFloat time))

            else
                case easing curveName of
                    Just ease ->
                        offsetBy world objectValue pointValue time ease

                    Nothing ->
                        Err (Problem ("Actor.set_offset: not a curve: \"" ++ curveName ++ "\" (use LINEAR, EASE_IN, EASE_OUT or EASE_INOUT)"))

        [ _, _, Number _, other ] ->
            Err (TypeError { expected = "a curve (LINEAR, EASE_IN, EASE_OUT or EASE_INOUT)", got = other })

        [ _, _, other, _ ] ->
            Err (TypeError { expected = "a time in seconds", got = other })

        _ ->
            Err (WrongArgCount { expected = 4, got = List.length args })


{-| A slide's curve from its name in scripts (`LINEAR`, `EASE_IN`,
`EASE_OUT`, `EASE_INOUT` in `Shared/Helpers.zak`), or `Nothing` for any
other name. These are DeloresDev's interpolation constants
(`Defines.dinky`):

  - `LINEAR`: `t`;
  - `EASE_IN`: `t⁴`, slow to start;
  - `EASE_OUT`: `1 − (1 − t)⁴`, slow to end;
  - `EASE_INOUT`: `8t⁴` for the first half, mirrored for the second.

DeloresDev defines six curves, and its scripts use four of them:
`EASE_OUT` (15 times: the inventory's slide-in, the ending), `LINEAR` (7:
the BookStore's rats, the stars' twinkling, the credits), `EASE_IN` (5:
the jail door, the ending) and `EASE_INOUT` (2: the BookStore's ladders).
Left out:

  - `SLOW_EASE_IN` and `SLOW_EASE_OUT`: no script uses them, and in TWP
    they're the same functions as `EASE_IN` and `EASE_OUT` (`easing.h`);
  - the `SWING`, `LOOPING` and `STOP_LOOPING` flags combined with a
    curve: no script uses them on a curve.

The shapes are TWP's (`engines/twp/easing.h`), since DeloresDev's engine
isn't public: quartic, which `elm-community/easing-functions` has exactly.

-}
easing : String -> Maybe Easing
easing name =
    case name of
        "linear" ->
            Just Ease.linear

        "ease_in" ->
            Just Ease.inQuart

        "ease_out" ->
            Just Ease.outQuart

        "ease_inout" ->
            Just Ease.inOutQuart

        _ ->
            Nothing


offsetBy : World Game -> Value -> Value -> Float -> Easing -> Result Problem ( Value, World Game )
offsetBy world objectValue pointValue time ease =
    actOnDrawn "Actor.set_offset"
        world
        objectValue
        (\object ->
            Shared.pointArg world pointValue
                |> Result.fromMaybe (TypeError { expected = "an { x, y } offset", got = pointValue })
                |> Result.map (\offset -> update object (Actor.updateAppearance (Motor.slide offset time ease)) world)
        )


{-| `Actor.select(actor)`: makes `actor` the one the player controls
(`Game.currentActorId`), and the one `Actor.current()` gives back.
-}
select : List Value -> World Game -> Result Problem ( Value, World Game )
select args world =
    case args of
        [ actorValue ] ->
            actOnCharacter "Actor.select" world actorValue (\actor -> Ok (Zak.updateGame (\game -> { game | currentActorId = Just actor.id }) world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })



-- MOTION


{-| `Actor.walk_to(actor, target[, direction])`, DeloresDev's
`actorWalkTo(actor, pos|object|actor[, dir])`, through the walkboxes of the
walker's scene (`Actor.walkTo`, `Game.walkRegionsFor`):

  - `target` an object or another actor (any table with an `_id`, one the
    game has): to the object's use position, or just short of the actor,
    facing it (`Actor.approach`), as TWP's `Object::walk`. A prop or a
    trigger has no use position, so it's an error.
  - `target` a position (`{ x, y }`), with `direction` (`"Front"`/
    `"Right"`/`"Back"`/`"Left"`, as `Actor.face` takes) for the actor to
    turn to on arrival, if given.

`direction` only goes with a position: walking to an object already ends
facing the way the object says (as in TWP, whose `actorWalkTo` takes no
direction with an object either).

A walk to where the actor already stands is still a walk: `is_walking` is
`true` until it arrives, on the next frame (`Motor.walk`).

-}
walkTo : List Value -> World Game -> Result Problem ( Value, World Game )
walkTo args world =
    case args of
        [ actorValue, targetValue ] ->
            actOnCharacter "Actor.walk_to"
                world
                actorValue
                (\walker ->
                    case Actor.idOf world targetValue of
                        Just _ ->
                            Shared.gameActor world targetValue
                                |> Result.andThen
                                    (\target ->
                                        Actor.approach (feet world walker) (Game.actorSize world target) target
                                            |> Result.fromMaybe (Problem ("Actor.walk_to: " ++ target.name ++ " has no use position"))
                                    )
                                |> Result.map (\destination -> walk walker destination.position destination.facing world)

                        Nothing ->
                            positionArg world targetValue
                                |> Result.map (\point -> walk walker point Nothing world)
                )

        [ actorValue, targetValue, directionValue ] ->
            actOnCharacter "Actor.walk_to"
                world
                actorValue
                (\walker ->
                    directionArg directionValue
                        |> Result.andThen
                            (\direction ->
                                positionArg world targetValue
                                    |> Result.map (\point -> walk walker point (Just direction) world)
                            )
                )

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `walk_to`'s target as a position: a `{ x, y }` table, not an object's.
-}
positionArg : World Game -> Value -> Result Problem Vec2
positionArg world value =
    case ( Actor.idOf world value, Shared.pointArg world value ) of
        ( Nothing, Just point ) ->
            Ok point

        _ ->
            Err (TypeError { expected = "a { x, y } position, or an object or actor table (a direction only goes with a position)", got = value })


{-| `world` with `walker` walking to `destination`, where its feet end
up, then turning to `ending`, if any.
-}
walk : Actor -> Vec2 -> Maybe Direction -> World Game -> World Game
walk walker destination ending world =
    update walker (Actor.walkTo (Actor.walkSpeed world walker) (Game.actorSize world walker) (Game.walkRegionsFor (Zak.game world) walker) destination ending) world


{-| `Actor.walk_forward(actor, distance)`, DeloresDev's
`actorWalkForward`: walks `distance` pixels the way the actor faces
(`Actor.facing`).
-}
walkForward : List Value -> World Game -> Result Problem ( Value, World Game )
walkForward args world =
    case args of
        [ actorValue, Number distance ] ->
            actOnCharacter "Actor.walk_forward"
                world
                actorValue
                (\walker ->
                    let
                        target =
                            Vector2.add (feet world walker) (Vector2.scale distance (Vector2.fromDirection (Actor.shownDirection walker)))
                    in
                    Ok (walk walker target Nothing world)
                )

        [ _, other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.stop_walking(actor)`, DeloresDev's `actorStopWalking`: the
walk ends where the actor is (`Actor.stopWalking`), the mirror of how
`Actor.shut_up` stops talking.
-}
stopWalking : List Value -> World Game -> Result Problem ( Value, World Game )
stopWalking args world =
    case args of
        [ actorValue ] ->
            actOnCharacter "Actor.stop_walking" world actorValue (\walker -> Ok (update walker Actor.stopWalking world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.place_at(actor, scene, target)`, DeloresDev's
`actorAt(actor, room, pos|object|actor)`: puts `actor` into `scene`, and
stops it walking. A character put into the current scene from elsewhere
enters it (`enterIfArriving`).

  - `target` an object, a spot or another actor (any table with an `_id`,
    one the game has): at its use position, facing its use direction
    (`Actor.resolveUsePlace`); a prop or a trigger, with none, is an
    error. A target that belongs to a scene
    (`_scene_id`, stamped by `define_scene`) must belong to `scene`.
  - `target` a position (`{ x, y }`): there, facing as it did.

Any kind of actor can be placed, an object a script made
(`Actor.create`) included; only a character turns.

The scene is always given. DeloresDev also has `actorAt(actor, spot)`,
taking the scene from the spot, which hides a scene change in the call; it
isn't ported.

-}
placeAt : List Value -> World Game -> Result Problem ( Value, World Game )
placeAt args world =
    case args of
        [ actorValue, sceneValue, targetValue ] ->
            actOn world
                actorValue
                (\subject ->
                    Shared.sceneArg world sceneValue
                        |> Result.andThen
                            (\sceneId ->
                                placeTarget world sceneId targetValue
                                    |> Result.map
                                        (\( spot, turn ) ->
                                            update subject
                                                (\placed ->
                                                    Actor.stopWalking placed
                                                        |> Actor.placeIntoScene (Game.actorSize world placed) spot turn sceneId
                                                )
                                                world
                                                |> enterIfArriving subject sceneId
                                        )
                            )
                )

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Actor.remove(actor)`, DeloresDev's `actorAt(actor, Void, ...)`: takes
`actor` out of its scene, into none, where it is before anything places
it, and stops it walking. It's no longer drawn, clicked or `in_scene`,
until `Actor.place_at` puts it back. DeloresDev's `Void` is an empty room
it parks actors in; here there's no room to name.
-}
remove : List Value -> World Game -> Result Problem ( Value, World Game )
remove args world =
    case args of
        [ actorValue ] ->
            actOn world actorValue (\subject -> Ok (update subject (\removed -> { removed | sceneId = Nothing } |> Actor.stopWalking) world))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `place_at`'s actor entering the current scene from elsewhere
(`Actor.runEnter`), as DeloresDev's `actorAt` runs `_enterActor` for an
actor put into the current room. Moving within a scene isn't entering it.
-}
enterIfArriving : Actor -> SceneId -> World Game -> World Game
enterIfArriving subject sceneId world =
    if subject.sceneId /= Just sceneId && (Zipper.current (Zak.game world).scenes).id == sceneId then
        Actor.runEnter sceneId subject world

    else
        world


{-| Where `place_at` puts the actor for `value`, and which way it then
faces, if `value` says.
-}
placeTarget : World Game -> SceneId -> Value -> Result Problem ( Vec2, Maybe Direction )
placeTarget world sceneId value =
    case Actor.idOf world value of
        Just _ ->
            if (Shared.numberField world value "_scene_id" |> Maybe.map round |> Maybe.withDefault sceneId) /= sceneId then
                Err (TypeError { expected = "an object or spot of that same scene", got = value })

            else
                Shared.gameActor world value
                    |> Result.andThen (usePlaceOf "Actor.place_at" world)
                    |> Result.map (\use -> ( use.position, Just use.facing ))

        Nothing ->
            Shared.pointArg world value
                |> Maybe.map (\point -> ( point, Nothing ))
                |> Result.fromMaybe (TypeError { expected = "a { x, y } position, or an object, spot or actor table", got = value })



-- QUESTIONS


{-| A native on one actor, answered from the actor the game holds for it
(`Shared.gameActor`).
-}
onActor : (Actor -> World Game -> ( Value, World Game )) -> List Value -> World Game -> Result Problem ( Value, World Game )
onActor answer args world =
    case args of
        [ value ] ->
            Shared.gameActor world value
                |> Result.map (\actor -> answer actor world)

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.current()`, TWP's `currentActor`: the table of the actor the
player controls (`Actor.select`). An error before any actor is selected.
-}
current : List Value -> World Game -> Result Problem ( Value, World Game )
current args world =
    case args of
        [] ->
            (Zak.game world).currentActorId
                |> Maybe.andThen (\id -> Game.findActor id (Zak.game world))
                |> Maybe.map (\actor -> ( Maybe.withDefault Nil actor.zakBehavior, world ))
                |> Result.fromMaybe (Problem "Actor.current: no actor is selected yet (Actor.select)")

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Actor.position(actor)`: where the actor is in its scene, as a
`{ x, y }` table (`feet`). A new table on every call, so a script can keep
one while the actor moves on.
-}
position : Actor -> World Game -> ( Value, World Game )
position actor world =
    let
        point =
            feet world actor
    in
    Zak.newTable [ ( "x", Number point.x ), ( "y", Number point.y ) ] world


{-| `Actor.facing(actor)`: the direction a character is shown facing, its
lock if it has one (`Actor.shownDirection`); `nil` for anything else.
-}
facing : Actor -> World Game -> ( Value, World Game )
facing actor =
    if Actor.isCharacter actor then
        Tuple.pair (String (Direction.name (Actor.shownDirection actor)))

    else
        Tuple.pair Nil


{-| `Actor.use_position(actor)`: where another actor stands to use it, and
the direction it faces there, as a new `{ x, y, direction }` table
(`Actor.resolveUsePlace`): the point the engine itself uses for `place_at`
and doors, TWP's `objectUsePos` and `objectUseDir`. A prop or a trigger
has none, so it's an error.
-}
usePosition : List Value -> World Game -> Result Problem ( Value, World Game )
usePosition args world =
    case args of
        [ value ] ->
            Shared.gameActor world value
                |> Result.andThen (usePlaceOf "Actor.use_position" world)
                |> Result.map
                    (\use ->
                        Zak.newTable
                            [ ( "x", Number use.position.x )
                            , ( "y", Number use.position.y )
                            , ( "direction", String (Direction.name use.facing) )
                            ]
                            world
                    )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.is_interactive(object)`: whether the player can act on it, TWP's
`objectTouchable` (`Actor.isInteractive`): `false` for a prop, a spot or
a trigger, never clicked.
-}
isInteractive : Actor -> World Game -> ( Value, World Game )
isInteractive actor =
    Tuple.pair (Bool (Actor.isInteractive actor))


{-| `Actor.is_walking(actor)`: whether the actor is walking
(`Actor.isWalking`), a walk to where it already stands included, until it
arrives; `false` for anything but a character.
-}
isWalking : Actor -> World Game -> ( Value, World Game )
isWalking actor =
    Tuple.pair (Bool (Actor.isWalking actor))


{-| `Actor.is_talking(actor)`: whether the actor is saying a line, its
queued ones included (`Actor.isTalking`); `false` for anything but a
character.
-}
isTalking : Actor -> World Game -> ( Value, World Game )
isTalking actor =
    Tuple.pair (Bool (Actor.isTalking actor))


{-| `Actor.is_animating(actor)`: whether the actor plays an animation that
hasn't ended, `"stand"` aside (`Actor.isAnimating`).
-}
isAnimating : Actor -> World Game -> ( Value, World Game )
isAnimating actor =
    Tuple.pair (Bool (Actor.isAnimating actor))


{-| `Actor.state(object)`, DeloresDev's `objectState(object)`: its state
label, as `Actor.set_state` or its `initial_state` left it, or `nil`,
always `nil` for a character, a spot or a trigger (`Actor.state`).
-}
state : Actor -> World Game -> ( Value, World Game )
state actor =
    Tuple.pair (Actor.state actor |> Maybe.map String |> Maybe.withDefault Nil)


{-| `Actor.in_scene(actor, scene)`: whether the actor is in that scene.
-}
inScene : List Value -> World Game -> Result Problem ( Value, World Game )
inScene args world =
    case args of
        [ actorValue, sceneValue ] ->
            Result.map2 (\actor sceneId -> ( Bool (actor.sceneId == Just sceneId), world ))
                (Shared.gameActor world actorValue)
                (Shared.sceneArg world sceneValue)

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.in_trigger(actor, trigger)`, DeloresDev's `isActorInTrigger`:
whether the actor's feet are inside the trigger's hotspot, where it is in
the scene (`Actor.absHotspot`), as TWP's `actorInTrigger` tests them
(`actorlib.cpp:306`, `Object::contains`). By the same rule as the trigger
callbacks (`Engine.Actor.crossTriggers`, `Rect.isPointInside`), but for any
actor, and any trigger, armed or not, as in TWP. Anything but a trigger
is an error.

Unlike TWP, an actor in another scene than the trigger's, or in none, is
never in it: positions in two scenes can't be compared.

-}
inTrigger : List Value -> World Game -> Result Problem ( Value, World Game )
inTrigger args world =
    case args of
        [ actorValue, triggerValue ] ->
            Result.map2
                (\actor ( trigger, zone ) ->
                    let
                        sameScene =
                            actor.sceneId /= Nothing && actor.sceneId == trigger.sceneId
                    in
                    ( Bool (sameScene && Rect.isPointInside (feet world actor) zone), world )
                )
                (Shared.gameActor world actorValue)
                (Shared.gameActor world triggerValue
                    |> Result.andThen
                        (\trigger ->
                            case ( Actor.isTrigger trigger, Actor.absHotspot trigger ) of
                                ( True, Just zone ) ->
                                    Ok ( trigger, zone )

                                _ ->
                                    Err (Problem ("Actor.in_trigger: " ++ trigger.name ++ " isn't a trigger"))
                        )
                )

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Where an actor stands: a character's feet (`Actor.absAnchor`, with its
costume's size), an object's own position, since it has no costume.
-}
feet : World Game -> Actor -> Vec2
feet world actor =
    Actor.absAnchor (Game.actorSize world actor) actor
