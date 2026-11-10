module Engine.Natives.Scene exposing (natives)

{-| The `Scene` namespace, as TWP's `roomlib.cpp`: what a script does to a
scene, and what it asks about the one the player is in, both on the scenes
in the game, the scene changes (`enter_from`, `show`) included.

A scene argument must be a scene the game has (`Shared.gameScene`).

-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Color.Extra
import Dict
import Engine.Actor as Actor exposing (Actor)
import Engine.Game as Game exposing (Game)
import Engine.Natives.Shared as Shared
import Engine.Scene as Scene exposing (Scene, SceneId)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.SceneText as SceneText exposing (SceneText)
import List.Zipper as Zipper exposing (Zipper)
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Scene"
      , Zak.nativeTable
            [ ( "define", Zak.nativeFunction define )
            , ( "enter_from", Zak.nativeFunction enterFrom )
            , ( "show", Zak.nativeFunction show )
            , ( "current", Zak.nativeFunction current )
            , ( "size", Zak.nativeFunction size )
            , ( "create_object", Zak.nativeFunction createObject )
            , ( "actor_at", Zak.nativeFunction actorAt )
            , ( "fade_out", Zak.nativeFunction (screenCover "Scene.fade_out" (SceneFx.cover SceneFx.Fade)) )
            , ( "fade_in", Zak.nativeFunction (screenCover "Scene.fade_in" (SceneFx.reveal SceneFx.Fade)) )
            , ( "blinds_down", Zak.nativeFunction (screenCover "Scene.blinds_down" (SceneFx.cover SceneFx.Blinds)) )
            , ( "blinds_up", Zak.nativeFunction (screenCover "Scene.blinds_up" (SceneFx.reveal SceneFx.Blinds)) )
            , ( "flash", Zak.nativeFunction flash )
            , ( "draw_text", Zak.nativeFunction drawText )
            , ( "set_trigger_enabled", Zak.nativeFunction (setTriggerEnabled "Scene.set_trigger_enabled") )
            , ( "enable_trigger", Zak.nativeFunction (withValue 1 True (setTriggerEnabled "Scene.enable_trigger")) )
            , ( "disable_trigger", Zak.nativeFunction (withValue 1 False (setTriggerEnabled "Scene.disable_trigger")) )
            , ( "set_ambient_light", Zak.nativeFunction setAmbientLight )
            , ( "set_light_enabled", Zak.nativeFunction (setLightEnabled "Scene.set_light_enabled") )
            , ( "enable_light", Zak.nativeFunction (withValue 2 True (setLightEnabled "Scene.enable_light")) )
            , ( "disable_light", Zak.nativeFunction (withValue 2 False (setLightEnabled "Scene.disable_light")) )
            , ( "set_layer_visible", Zak.nativeFunction (setLayerVisible "Scene.set_layer_visible") )
            , ( "show_layer", Zak.nativeFunction (withValue 2 True (setLayerVisible "Scene.show_layer")) )
            , ( "hide_layer", Zak.nativeFunction (withValue 2 False (setLayerVisible "Scene.hide_layer")) )
            , ( "set_walkbox_enabled", Zak.nativeFunction (enableWalkbox "Scene.set_walkbox_enabled") )
            , ( "enable_walkbox", Zak.nativeFunction (withValue 2 True (enableWalkbox "Scene.enable_walkbox")) )
            , ( "disable_walkbox", Zak.nativeFunction (withValue 2 False (enableWalkbox "Scene.disable_walkbox")) )
            , ( "start_thread", Zak.nativeFunction startThread )
            ]
      )
    ]


{-| The scene the player is in, or an error for `native` before the first
one is entered (`Scene.void`), as TWP's `currentRoom` is only set by
`enterRoom`.
-}
currentScene : String -> World Game -> Result Problem Scene
currentScene native world =
    let
        scene =
            Zipper.current (Zak.game world).scenes
    in
    if Scene.isVoid scene then
        Err (Problem (native ++ ": no scene has been entered yet"))

    else
        Ok scene


{-| `world` with `f` applied to the game's scenes.
-}
updateScenes : (Zipper Scene -> Zipper Scene) -> World Game -> World Game
updateScenes f =
    Zak.updateGame (\game -> { game | scenes = f game.scenes })


{-| `world` with `fx` playing over the whole screen.
-}
startFx : SceneFx -> World Game -> World Game
startFx fx =
    Zak.updateGame (\game -> { game | fx = fx })


{-| `Scene.define(name, table)`, the engine's half of TWP's `defineRoom`:
the scene named `name` takes `table` as its own. Gives the table back.

The scene itself, with its objects, comes from its file and is in the game
before any script runs; this gives it its script side:

  - the table gets the scene's id (`_id`), as in TWP, and its name
    (`_key`), as DeloresDev's rooms have one (its `_enterRoom` prints
    `room?._key`);
  - each object table among its fields (one with a `_key`) gets its
    object's id (`_id`) and the scene's (`_scene_id`), and becomes the
    object's own, in the state its `initial_state` gives;
  - each object of the scene the table doesn't define gets a table of its
    own, `{ _key, _id, _scene_id }`, and can't be clicked, so scripts
    still reach it as `Diner.star1`;
  - `name` becomes a global.

A scene the game has no file for, or an object table its scene has no
object for, is only warned about, as is an `initial_state` its art has no
animation for, or on a spot or a trigger, which have no state.

-}
define : List Value -> World Game -> Result Problem ( Value, World Game )
define args world =
    case args of
        [ String name, (Table _) as table ] ->
            let
                defined =
                    case Zipper.toList (Zak.game world).scenes |> List.filter (\scene -> scene.name == name) |> List.head of
                        Just scene ->
                            defineScene scene table world

                        Nothing ->
                            Zak.log LogWarning (name ++ " has no scene data") world
            in
            Ok ( table, Zak.setGlobal name table defined )

        [ String _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `define`'s work on a scene the game has: ids and the scene's name
stamped, objects the table doesn't define added, then everything
attached.
-}
defineScene : Scene -> Value -> World Game -> World Game
defineScene scene table world =
    let
        objects =
            Actor.actorsInScene (Just scene.id) (Zak.game world).actors
                |> List.filter (not << Actor.isCharacter)

        fields =
            Zak.fields table world |> Maybe.withDefault Dict.empty

        stamp _ value w =
            case Zak.getField "_key" value w of
                Just (String key) ->
                    case List.filter (\object -> object.name == key) objects |> List.head of
                        Just object ->
                            w
                                |> Zak.setField "_id" (Number (toFloat object.id)) value
                                |> Zak.setField "_scene_id" (Number (toFloat scene.id)) value

                        Nothing ->
                            Zak.log LogWarning (scene.name ++ "." ++ key ++ " has no object in the scene data") w

                _ ->
                    w

        addUndefined object w =
            if Dict.member object.name fields then
                w

            else
                let
                    ( placeholder, w1 ) =
                        Zak.newTable
                            [ ( "_key", String object.name )
                            , ( "_id", Number (toFloat object.id) )
                            , ( "_scene_id", Number (toFloat scene.id) )
                            ]
                            w
                in
                w1
                    |> Zak.setField object.name placeholder table
                    |> Zak.updateGame (Game.updateActor object.id (Actor.setInteractive False))
    in
    world
        |> Zak.setField "_id" (Number (toFloat scene.id)) table
        |> Zak.setField "_key" (String scene.name) table
        |> (\w -> Dict.foldl stamp w fields)
        |> (\w -> List.foldl addUndefined w objects)
        |> attach scene.id table


{-| Makes `table` the scene's own, and each object table among its fields
(the ones stamped with this scene's `_scene_id`) its object's own.
-}
attach : SceneId -> Value -> World Game -> World Game
attach sceneId table world =
    let
        objects =
            Zak.fields table world
                |> Maybe.withDefault Dict.empty
                |> Dict.values
                |> List.filter (\value -> Zak.getField "_scene_id" value world == Just (Number (toFloat sceneId)))

        attachObject value w =
            case Shared.actorArg w value |> Result.toMaybe |> Maybe.andThen (\id -> Game.findActor id (Zak.game w)) of
                Just actor ->
                    let
                        ( attached, warning ) =
                            actor
                                |> Actor.setZakBehavior value
                                |> initialState w value
                    in
                    w
                        |> Zak.updateGame (\game -> { game | actors = Dict.insert attached.id attached game.actors })
                        |> (warning |> Maybe.map (Zak.log LogWarning) |> Maybe.withDefault identity)

                Nothing ->
                    w
    in
    List.foldl attachObject world objects
        |> Zak.updateGame
            (\game ->
                { game
                    | scenes =
                        Zipper.map
                            (\scene ->
                                if scene.id == sceneId then
                                    Scene.setZakBehavior table scene

                                else
                                    scene
                            )
                            game.scenes
                }
            )


{-| A definition's authored `initial_state = "..."`: the object starts in
that state instead of on its `"default"` animation, at rest
(`Engine.Animation.resting`): settled on its last frame, as
`Actor.set_state(obj, s, true)` leaves it, or looping when it's authored
to loop (the Diner's hot dogs). With a warning when its costume has no such
animation (`Actor.stateWarning`), and instead of a state on a spot or a
trigger, which have none.
-}
initialState : World Game -> Value -> Actor -> ( Actor, Maybe String )
initialState world value actor =
    case Zak.getField "initial_state" value world of
        Just (String name) ->
            if Actor.hasState actor then
                ( Actor.setStateAtRest name actor
                , Actor.stateWarning name actor |> Maybe.map (\warning -> "initial_state: " ++ warning)
                )

            else
                ( actor, Just ("initial_state: " ++ actor.name ++ " has no state") )

        _ ->
            ( actor, Nothing )


{-| `Scene.enter_from(door)`: the selected actor (`Actor.select`) goes
through `door` into the door's scene, at its use position, facing away
from it. One argument only, not DeloresDev's broader
`enterRoom(room|object[,door])`: a door gives both the scene and where
the actor arrives. `Scene.show(scene)` is the other half of `enterRoom`,
a scene with nobody arriving.

It all happens before the script's next line, as in TWP's `enterRoom`
(`engines/twp/twp.cpp:1584`), in its order:

  - every sound not started as global stops, as DeloresDev's `_exitRoom`
    does before the old scene's `exit` (`stopLocalSounds()`);
  - the old scene's `exit` runs, then the game's `Game.on_exited_scene`, and
    the scene's threads stop, those the two started included
    (`Scene.runExit`);
  - the door's scene becomes the current one, the actor stands at the
    door, the camera snaps onto her and follows her, as TWP's `follow`
    does on a scene change, and the scene's triggers are armed, before its
    `enter`, as DeloresDev arms them: an `enter` that disables one wins.
    The old scene's go without a leave, as in TWP;
  - the new scene's `enter` starts, then the game's `Game.on_entered_scene`,
    as threads the scene owns (`Scene.runEnter`), then each of its characters enters, in id order,
    and starts blinking (`Actor.runEnter`), as DeloresDev's
    `_enterActor` runs after the room's `enter`.

An error in any of these is logged, and the change goes on. Nobody
selected, or a door the game doesn't have, that's in no scene, or that
has no use position (a prop, a trigger), is an error here.

The thread that called it carries on: a door's verb belongs to the actor's
action, not the scene (TWP has to spare the calling thread for that). If
it's one of the old scene's own threads, it carries on to its next wait
and ends there, as a running thread does when it's stopped.

-}
enterFrom : List Value -> World Game -> Result Problem ( Value, World Game )
enterFrom args world =
    case args of
        [ doorValue ] ->
            case (Zak.game world).currentActorId of
                Nothing ->
                    Err (Problem "Scene.enter_from: no actor is selected yet (Actor.select)")

                Just actorId ->
                    doorArg world doorValue
                        |> Result.andThen
                            (\door ->
                                case door.sceneId of
                                    Nothing ->
                                        Err (Problem ("Scene.enter_from: the door " ++ door.name ++ " is in no scene"))

                                    Just sceneId ->
                                        if Scene.find sceneId (Zak.game world).scenes == Nothing then
                                            Err (Problem ("the game has no scene with id " ++ String.fromInt sceneId))

                                        else
                                            Ok ( Nil, Game.enterSceneFrom actorId door sceneId world )
                            )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `enter_from`'s door: an object the game has, with a use position
(`Actor.resolveUsePlace`), where the actor arrives.
-}
doorArg : World Game -> Value -> Result Problem Actor
doorArg world value =
    case Actor.idOf world value of
        Just _ ->
            Shared.gameActor world value
                |> Result.andThen
                    (\door ->
                        if Actor.resolveUsePlace door == Nothing then
                            Err (Problem ("Scene.enter_from: " ++ door.name ++ " has no use position"))

                        else
                            Ok door
                    )

        Nothing ->
            Err (TypeError { expected = "a door table (with an id field)", got = value })


{-| `Scene.show(scene)`, DeloresDev's `enterRoom(room)` with no door:
`scene` becomes the one on screen, and nobody moves. For a scene nobody
walks into, such as the opening's title cards and the close-ups, and to
come back from one to the selected actor's own scene, as DeloresDev's
`cameraFollow(selectedActor)` does.

It's `enter_from`'s scene change without the actor: the old scene's
`exit`, then the new one's `enter` and its characters' (see
`enter_from`). Where the camera goes depends on the selected actor:

  - in `scene`: it snaps onto her and follows her, as TWP's `follow`
    does when the actor is in another scene (`twp.cpp:1796`);
  - elsewhere: it's parked at the scene's center, following nobody. She
    isn't drawn, and the player's input is off until she's in the scene
    on screen again (`Game.input`).

A cover (`Scene.fade_out`, `Scene.blinds_down`) holds across it. Not a scene the game has
is an error.

-}
show : List Value -> World Game -> Result Problem ( Value, World Game )
show args world =
    case args of
        [ sceneValue ] ->
            Shared.gameScene world sceneValue
                |> Result.map (\scene -> ( Nil, Game.showScene scene.id world ))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.current()`, TWP's `currentRoom`: the table of the scene the
player is in, or `nil` for a scene no script defined. An error before the
first scene is entered.
-}
current : List Value -> World Game -> Result Problem ( Value, World Game )
current args world =
    case args of
        [] ->
            currentScene "Scene.current" world
                |> Result.map (\scene -> ( Maybe.withDefault Nil scene.zakBehavior, world ))

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Scene.size(scene)`, DeloresDev's `roomSize(room)`: the whole scene's
size in pixels, as `{ x, y }`, its width and its height, not just the
part on screen. Not a scene the game has is an error.
-}
size : List Value -> World Game -> Result Problem ( Value, World Game )
size args world =
    case args of
        [ sceneValue ] ->
            Shared.gameScene world sceneValue
                |> Result.map (\scene -> Zak.newTable [ ( "x", Number scene.size.x ), ( "y", Number scene.size.y ) ] world)

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.create_object(table, sheet, frame)`, TWP's `createObject(sheet,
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
createObject : List Value -> World Game -> Result Problem ( Value, World Game )
createObject args world =
    case args of
        [ (Table _) as table, String sheet, String frame ] ->
            if Zak.getField "_id" table world /= Nothing then
                Err (Problem "Scene.create_object: the table is already an actor's (it has an _id)")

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


{-| `Scene.actor_at(point)`, TWP's `findObjectAt(x, y)`: the table of the
actor under `point` in the current scene, the one the cursor would point
at there (`Game.findActorAt`), or `nil` for none. Hidden and
non-interactive actors don't count, nor does the selected actor.
-}
actorAt : List Value -> World Game -> Result Problem ( Value, World Game )
actorAt args world =
    case args of
        [ value ] ->
            Shared.pointArg world value
                |> Result.fromMaybe (TypeError { expected = "a { x, y } point", got = value })
                |> Result.map
                    (\point ->
                        ( Game.findActorAt point (Zak.game world)
                            |> Maybe.andThen .zakBehavior
                            |> Maybe.withDefault Nil
                        , world
                        )
                    )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.start_thread(fn)`: starts `fn` as a thread owned by the scene
the player is in (`Scene.sceneThreadsOwner`), and gives back its id, as
`Thread.start` does. DeloresDev's `startthread`: its threads are the
room's, whoever starts them ("the thread will be killed when leaving the
current room", `debug_functions.html`). So leaving the scene stops it,
and the player's next click doesn't, even when a verb started it:
`Thread.start` there would give it the verb's owner, the actor's action.
An error before the first scene is entered.

Right after a `Scene.enter_from`, it's the scene just entered: the door
autoclose (`exit_scene_from_door`) is the new scene's.

-}
startThread : List Value -> World Game -> Result Problem ( Value, World Game )
startThread args world =
    case args of
        [ fn ] ->
            currentScene "Scene.start_thread" world
                |> Result.andThen
                    (\scene ->
                        Zak.startThread (Scene.sceneThreadsOwner scene.id) fn [] world
                            |> Result.mapError Zak.errorProblem
                    )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.fade_out([time])`, `Scene.fade_in([time])`,
`Scene.blinds_down([time])` and `Scene.blinds_up([time])`: cover the screen
in black (a fade, or blinds closing) or reveal it, over `time` seconds, or
at once with none (`Engine.SceneFx.cover`, `reveal`). A cover holds until
something reveals the screen, as DeloresDev's `overlayColor` does; a
negative time is an error. `name` is the native's, for its errors.

Fire-and-continue: it doesn't hold back a scene change or anything else
after it; a script waits out the effect itself, with
`Thread.wait_for(time)`, as DeloresDev scripts follow `overlayColorTo(...)`
with `breaktime(...)` and TWP's follow `roomFade(...)` with
`breaktime(...)`. Neither engine plays one on a scene change by itself.

-}
screenCover : String -> (Float -> SceneFx -> SceneFx) -> List Value -> World Game -> Result Problem ( Value, World Game )
screenCover name effect args world =
    let
        start time =
            if time < 0 then
                Err (Problem (name ++ ": the time can't be negative"))

            else
                Ok ( Nil, startFx (effect time (Zak.game world).fx) world )
    in
    case args of
        [] ->
            start 0

        [ Number time ] ->
            start time

        [ other ] ->
            Err (TypeError { expected = "a number (duration in seconds)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Scene.flash(color, time)`, DeloresDev's `overlayFlashColor`: the
screen flashes `color` and fades back in `time` seconds
(`SceneFx.flash`). `color` is a `"#rrggbb"` or `"#rrggbbaa"` string, like
an actor's `talk_color`. Fire-and-continue, like `Scene.fade_out`.
-}
flash : List Value -> World Game -> Result Problem ( Value, World Game )
flash args world =
    case args of
        [ String color, Number time ] ->
            case Color.Extra.parse color of
                Nothing ->
                    Err (Problem ("Scene.flash: not a #rrggbb or #rrggbbaa color: " ++ color))

                Just parsed ->
                    if time <= 0 then
                        Err (Problem "Scene.flash: the time must be more than 0")

                    else
                        Ok ( Nil, startFx (SceneFx.flash parsed time) world )

        [ String _, other ] ->
            Err (TypeError { expected = "a number (duration in seconds)", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "a color string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.draw_text(at, text, options)`: draws `text` over the scene on
screen until it's left, as DeloresDev's close-ups draw theirs with
`createTextImage` (`Engine.SceneText`).

  - `at` is an actor or an object, where it is when called, or a
    `{ x, y }` point.
  - `text` takes DeloresDev's markup (`SceneText.parse`).
  - `options` is its look. `font` (a font family the page knows) and
    `size` are required; `color` (`"#rrggbb"`, black by default), `align`
    (`"left"`, the default, `"center"` or `"right"`), `width` (where lines
    wrap; with none they don't) and `rotation` (degrees, 0 by default) are
    optional.

Positions and sizes are in scene pixels. An option it doesn't know is an
error, as a bad value is.

-}
drawText : List Value -> World Game -> Result Problem ( Value, World Game )
drawText args world =
    case args of
        [ atValue, String markup, options ] ->
            Result.map3
                (\scene at pieces -> ( scene, at, pieces ))
                (currentScene "Scene.draw_text" world)
                (textAt world atValue)
                (SceneText.parse markup |> Result.mapError (\message -> Problem ("Scene.draw_text: " ++ message)))
                |> Result.andThen
                    (\( scene, at, pieces ) ->
                        textLook world options (SceneText at pieces)
                            |> Result.map (\text -> ( Nil, updateScenes (Scene.addText scene.id text) world ))
                    )

        [ _, other, _ ] ->
            Err (TypeError { expected = "a text string", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `draw_text`'s `at`: an actor's or object's position (`Actor.absAnchor`,
as `Actor.position` gives it), or a point.
-}
textAt : World Game -> Value -> Result Problem Vec2
textAt world value =
    case Actor.idOf world value of
        Just _ ->
            Shared.gameActor world value
                |> Result.map (\actor -> Actor.absAnchor actor)

        Nothing ->
            Shared.pointArg world value
                |> Result.fromMaybe (TypeError { expected = "an actor, an object or a { x, y } point", got = value })


{-| `draw_text`'s `options`, given to `toText`.
-}
textLook : World Game -> Value -> (String -> Float -> Color -> SceneText.Align -> Maybe Float -> Float -> SceneText) -> Result Problem SceneText
textLook world options toText =
    case Zak.fields options world of
        Nothing ->
            Err (TypeError { expected = "an options table", got = options })

        Just fields ->
            let
                option name expected default read =
                    case Dict.get name fields of
                        Just value ->
                            read value |> Result.fromMaybe (TypeError { expected = expected ++ " (option " ++ name ++ ")", got = value })

                        Nothing ->
                            default |> Result.fromMaybe (Problem ("Scene.draw_text: the " ++ name ++ " option is required"))

                andMap =
                    Result.map2 (|>)
            in
            case List.filter (\name -> not (List.member name textOptions)) (Dict.keys fields) of
                unknown :: _ ->
                    Err (Problem ("Scene.draw_text: unknown option " ++ unknown ++ " (its options: " ++ String.join ", " textOptions ++ ")"))

                [] ->
                    Ok toText
                        |> andMap (option "font" "a font family" Nothing (stringValue >> Maybe.andThen nonEmpty))
                        |> andMap (option "size" "a number above 0" Nothing (numberValue >> Maybe.andThen positive))
                        |> andMap (option "color" "a #rrggbb color" (Just Color.black) (stringValue >> Maybe.andThen Color.Extra.parse))
                        |> andMap (option "align" "\"left\", \"center\" or \"right\"" (Just SceneText.Left) (stringValue >> Maybe.andThen alignment))
                        |> andMap (option "width" "a number above 0" (Just Nothing) (numberValue >> Maybe.andThen positive >> Maybe.map Just))
                        |> andMap (option "rotation" "a number (degrees)" (Just 0) numberValue)


textOptions : List String
textOptions =
    [ "font", "size", "color", "align", "width", "rotation" ]


stringValue : Value -> Maybe String
stringValue value =
    case value of
        String string ->
            Just string

        _ ->
            Nothing


numberValue : Value -> Maybe Float
numberValue value =
    case value of
        Number number ->
            Just number

        _ ->
            Nothing


nonEmpty : String -> Maybe String
nonEmpty string =
    if String.isEmpty string then
        Nothing

    else
        Just string


positive : Float -> Maybe Float
positive number =
    if number > 0 then
        Just number

    else
        Nothing


alignment : String -> Maybe SceneText.Align
alignment name =
    case name of
        "left" ->
            Just SceneText.Left

        "center" ->
            Just SceneText.Center

        "right" ->
            Just SceneText.Right

        _ ->
            Nothing


{-| `Scene.set_trigger_enabled(trigger, enabled)`, and
`Scene.enable_trigger(trigger)` and `Scene.disable_trigger(trigger)` with
`enabled` fixed: DeloresDev's `enableTrigger(trigger, state)`, with
`state` a boolean (`Engine.Actor.setTriggerEnabled`). `native` is the name
the script called, for its warnings.

A disabled trigger stays off until it's enabled, across visits and saves,
like a disabled walkbox: a trigger that fires once disables itself
(MainStreet's `WillieMeetTrigger`). DeloresDev and TWP forget a disable
on the next entry, since they arm every trigger again; DeloresDev's
`once` survives that only through the trigger's `trigger_on` field
(`SystemHelpers.dinky:435-438`). Enabling arms it again with the actor
outside, so one standing in it enters it on the next frame. The
BookStore's ladders switch theirs as they move. A trigger of another
scene is switched for the next time its scene is entered.

Anything but a trigger is a console warning, as an unknown walkbox is,
and changes nothing.

-}
setTriggerEnabled : String -> List Value -> World Game -> Result Problem ( Value, World Game )
setTriggerEnabled native args world =
    case args of
        [ triggerValue, Bool enabled ] ->
            Shared.gameActor world triggerValue
                |> Result.map
                    (\trigger ->
                        if Actor.isTrigger trigger then
                            ( Nil, Zak.updateGame (Game.updateActor trigger.id (Actor.setTriggerEnabled enabled)) world )

                        else
                            ( Nil, warn native (Just (trigger.name ++ " isn't a trigger")) world )
                    )

        [ _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.set_ambient_light(scene, color)`: DeloresDev's
`ambientLight(room, color)`, TWP's `setAmbientLight`
(`Scene.setAmbientLight`). `color` is a `"#rrggbb"` or `"#rrggbbaa"`
string, like an actor's `talk_color`.

`scene` is any scene, not only the current one: DeloresDev's Bathroom sets
its own while Delores is outside, when the door is opened from the
QuickiePalOutside side. DeloresDev's form without a room (the current one)
isn't offered; a script names its scene.

-}
setAmbientLight : List Value -> World Game -> Result Problem ( Value, World Game )
setAmbientLight args world =
    case args of
        [ sceneValue, String color ] ->
            Shared.gameScene world sceneValue
                |> Result.andThen
                    (\scene ->
                        case Color.Extra.parse color of
                            Just parsed ->
                                Ok ( Nil, updateScenes (Scene.setAmbientLight scene.id parsed) world )

                            Nothing ->
                                Err (Problem ("Scene.set_ambient_light: not a #rrggbb or #rrggbbaa color: " ++ color))
                    )

        [ _, other ] ->
            Err (TypeError { expected = "a color string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.set_light_enabled(scene, id, enabled)`, and
`Scene.enable_light(scene, id)` and `Scene.disable_light(scene, id)` with
`enabled` fixed: DeloresDev's `roomLightEnable(id, state)`, which turns
the light `id` from the scene's file on or off (`Scene.enableLight`).
`native` is the name the script called, for its errors.

The scene is named, as in `Scene.set_ambient_light`; DeloresDev's form
always acts on the current scene. An `id` the scene has no light for
changes nothing.

-}
setLightEnabled : String -> List Value -> World Game -> Result Problem ( Value, World Game )
setLightEnabled native args world =
    case args of
        [ sceneValue, Number lightId, Bool on ] ->
            Shared.gameScene world sceneValue
                |> Result.andThen
                    (\scene ->
                        if lightId < 0 || lightId /= toFloat (round lightId) then
                            Err (Problem (native ++ ": not a light id: " ++ String.fromFloat lightId))

                        else
                            Ok ( Nil, updateScenes (Scene.enableLight scene.id (round lightId) on) world )
                    )

        [ _, Number _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a light id (a number)", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Scene.set_layer_visible(scene, layer, visible)`, and
`Scene.show_layer(scene, layer)` and `Scene.hide_layer(scene, layer)`
with `visible` fixed: DeloresDev's `roomLayer(room, layer, state)`, TWP's
too, which shows or hides one of the scene's layers
(`Scene.setLayerVisible`). `native` is the name the script called, for
its errors and warnings. `layer` is its number in the
scene's file (`LayerEntry.zOrder`, DeloresDev's `zsort`), as in both
engines: the Bathroom swaps its foreground art with its lighting,
`Scene.show_layer(Bathroom, -1)`.

A number the scene has no layer for is most likely a typo: a console
warning (`Scene.layerWarning`).

-}
setLayerVisible : String -> List Value -> World Game -> Result Problem ( Value, World Game )
setLayerVisible native args world =
    case args of
        [ sceneValue, Number layer, Bool visible ] ->
            Shared.gameScene world sceneValue
                |> Result.andThen
                    (\scene ->
                        if layer /= toFloat (round layer) then
                            Err (Problem (native ++ ": not a layer number: " ++ String.fromFloat layer))

                        else
                            world
                                |> updateScenes (Scene.setLayerVisible scene.id (round layer) visible)
                                |> warn native (Scene.layerWarning (round layer) scene)
                                |> Tuple.pair Nil
                                |> Ok
                    )

        [ _, Number _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a layer number", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Scene.set_walkbox_enabled(scene, name, enabled)`, and
`Scene.enable_walkbox(scene, name)` and `Scene.disable_walkbox(scene, name)`
with `enabled` fixed: DeloresDev's `walkboxHidden(name, state)`, TWP's
too, with the scene named and the state turned around
(`Scene.enableWalkbox`). `native` is the name the script called, for
its warnings.
A disabled walkbox can't be walked into, nor can the walkboxes that only
connect through it: the SheriffsOffice disables the small `jail_door`
walkbox while the jail door is shut,
`Scene.disable_walkbox(SheriffsOffice, "jail_door")`.

DeloresDev's returns how many walkboxes changed, which no script reads;
this returns nil. A name the scene has no walkbox for is a console
warning, as a layer number is (`Scene.walkboxWarning`).

-}
enableWalkbox : String -> List Value -> World Game -> Result Problem ( Value, World Game )
enableWalkbox native args world =
    case args of
        [ sceneValue, String name, Bool enabled ] ->
            Shared.gameScene world sceneValue
                |> Result.map
                    (\scene ->
                        world
                            |> updateScenes (Scene.enableWalkbox scene.id name enabled)
                            |> warn native (Scene.walkboxWarning name scene)
                            |> Tuple.pair Nil
                    )

        [ _, String _, other ] ->
            Err (TypeError { expected = "a boolean", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "a walkbox name", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| A setter with its last argument, `value`, fixed: `Scene.show_layer`
is `Scene.set_layer_visible` with `true`. It takes the `arity` arguments
before it.
-}
withValue : Int -> Bool -> (List Value -> World Game -> Result Problem ( Value, World Game )) -> List Value -> World Game -> Result Problem ( Value, World Game )
withValue arity value setter args world =
    if List.length args == arity then
        setter (args ++ [ Bool value ]) world

    else
        Err (WrongArgCount { expected = arity, got = List.length args })


{-| `world` with `warning`, if any, logged as `native`'s.
-}
warn : String -> Maybe String -> World Game -> World Game
warn native warning world =
    case warning of
        Just message ->
            Zak.log LogWarning (native ++ ": " ++ message) world

        Nothing ->
            world
