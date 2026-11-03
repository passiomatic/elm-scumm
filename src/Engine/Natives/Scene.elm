module Engine.Natives.Scene exposing (canLeaveCloseUp, leaveCloseUp, natives)

{-| The `Scene` namespace, as TWP's `roomlib.cpp`: what a script does to a
scene, and what it asks about the one the player is in, both on the scenes
in the game, the scene changes (`enter_from`, `show`) included.

A scene argument must be a scene the game has (`Shared.gameScene`).

-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Color.Extra
import Dict
import Engine exposing (ActorId, SceneId)
import Engine.Actor as Actor exposing (Actor)
import Engine.Animation as Animation
import Engine.Camera as Camera exposing (Camera)
import Engine.Direction as Direction
import Engine.Game as Game exposing (Game)
import Engine.Natives.Shared as Shared
import Engine.Scene as Scene exposing (Scene)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.SceneText as SceneText exposing (SceneText)
import Engine.Sound as Sound
import Engine.Trigger as Trigger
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
            , ( "transition", Zak.nativeFunction transition )
            , ( "flash", Zak.nativeFunction flash )
            , ( "draw_text", Zak.nativeFunction drawText )
            , ( "set_trigger_enabled", Zak.nativeFunction setTriggerEnabled )
            , ( "enable_trigger", Zak.nativeFunction (withValue 1 True setTriggerEnabled) )
            , ( "disable_trigger", Zak.nativeFunction (withValue 1 False setTriggerEnabled) )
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
animation for.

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
                |> List.filter (.id >> Engine.isObject)

        fields =
            Zak.fields table world |> Maybe.withDefault Dict.empty

        stamp _ value w =
            case Zak.getField "_key" value w of
                Just (String key) ->
                    case List.filter (\object -> object.name == key) objects |> List.head of
                        Just object ->
                            w
                                |> Zak.setField "_id" (Engine.idValue object.id) value
                                |> Zak.setField "_scene_id" (Engine.idValue scene.id) value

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
                            , ( "_id", Engine.idValue object.id )
                            , ( "_scene_id", Engine.idValue scene.id )
                            ]
                            w
                in
                w1
                    |> Zak.setField object.name placeholder table
                    |> Zak.updateGame (Game.updateActor object.id (Actor.setInteractive False))
    in
    world
        |> Zak.setField "_id" (Engine.idValue scene.id) table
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
                |> List.filter (\value -> Zak.getField "_scene_id" value world == Just (Engine.idValue sceneId))

        attachObject value w =
            case Shared.actorArg w value |> Result.toMaybe |> Maybe.andThen (\id -> Game.findActor id (Zak.game w)) of
                Just actor ->
                    let
                        ( attached, warning ) =
                            actor
                                |> Actor.setZakBehavior value
                                |> initialState w value (Zak.game w).scenes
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
to loop (the Diner's hot dogs). With a warning when its art has no such
animation (`Actor.stateWarning`).
-}
initialState : World Game -> Value -> Zipper Scene -> Actor -> ( Actor, Maybe String )
initialState world value scenes actor =
    case Zak.getField "initial_state" value world of
        Just (String name) ->
            let
                playback =
                    Animation.resting name (Actor.objectAnimations scenes actor)
                        |> Maybe.map .playback
                        |> Maybe.withDefault Animation.Settled
            in
            ( Actor.setState name playback actor
            , Actor.stateWarning scenes name actor |> Maybe.map (\warning -> "initial_state: " ++ warning)
            )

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
  - the old scene's `exit` runs, then the game's `_on_exit_scene`, and
    the scene's threads stop, those the two started included
    (`Scene.runExit`);
  - the door's scene becomes the current one, the actor stands at the
    door, the camera snaps onto her and follows her, as TWP's `follow`
    does on a scene change, and the scene's triggers are armed, before its
    `enter`, as DeloresDev arms them: an `enter` that disables one wins.
    The old scene's go without a leave, as in TWP;
  - the new scene's `enter` starts, then the game's `_on_enter_scene`,
    as threads the scene owns (`Scene.runEnter`), then each of its characters enters, in id order,
    and starts blinking (`Actor.runEnter`), as DeloresDev's
    `_enterActor` runs after the room's `enter`.

An error in any of these is logged, and the change goes on. Nobody
selected, or a door the game doesn't have or that's in no scene, is an
error here.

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
                                            Ok ( Nil, changeScene actorId door sceneId world )
                            )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `enter_from`'s door: an object the game has.
-}
doorArg : World Game -> Value -> Result Problem Actor
doorArg world value =
    case Engine.actorId world value of
        Just _ ->
            Shared.gameActor world value

        Nothing ->
            Err (TypeError { expected = "a door table (with an id field)", got = value })


{-| The scene change `enter_from` makes: `actorId` through `door` into the
scene `sceneId`. After `exit`, everything is read from the game as `exit`
left it.
-}
changeScene : ActorId -> Actor -> Int -> World Game -> World Game
changeScene actorId door sceneId world =
    let
        exited =
            leaveScene world

        game =
            Zak.game exited

        through =
            Game.findActor door.id game |> Maybe.withDefault door

        arrival =
            Actor.resolveUsePlace (Game.actorSize exited through) through

        place actor =
            Actor.placeIntoScene (Game.actorSize exited actor) arrival.position (Direction.opposite arrival.facing) sceneId actor
    in
    exited
        |> Zak.updateGame (\g -> { g | actors = Dict.update actorId (Maybe.map place) g.actors })
        |> enterScene sceneId (Camera.at arrival.position >> Camera.follow actorId)


{-| The first half of a scene change: every sound not started as global
stops, the current scene's texts go (`Scene.clearTexts`), then its `exit`
runs (`Scene.runExit`).
-}
leaveScene : World Game -> World Game
leaveScene world =
    let
        scene =
            Zipper.current (Zak.game world).scenes
    in
    world
        |> Zak.updateGame (\g -> { g | sounds = Sound.stopLocal g.sounds })
        |> updateScenes (Scene.clearTexts scene.id)
        |> Scene.runExit scene


{-| The second half: the scene `sceneId` becomes the current one, with
the camera `Camera.init` gives it, then `aim`ed, and its triggers armed,
then its `enter` runs (`Scene.runEnter`), then each of its characters
enters (`Actor.runEnter`).
-}
enterScene : SceneId -> (Camera -> Camera) -> World Game -> World Game
enterScene sceneId aim world =
    let
        game =
            Zak.game world
    in
    case Scene.find sceneId game.scenes of
        Just scenes ->
            let
                scene =
                    Zipper.current scenes

                entering =
                    Zak.updateGame
                        (\g ->
                            { g
                                | scenes = scenes
                                , camera = aim (Camera.init scene)
                                , triggers = Trigger.arm world scene g.actors
                            }
                        )
                        world
            in
            List.foldl (Actor.runEnter sceneId)
                (Scene.runEnter scene entering)
                (Actor.actorsInScene (Just sceneId) game.actors)

        Nothing ->
            world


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

A cover `Scene.transition` left holds across it. Not a scene the game has
is an error.

-}
show : List Value -> World Game -> Result Problem ( Value, World Game )
show args world =
    case args of
        [ sceneValue ] ->
            Shared.gameScene world sceneValue
                |> Result.map (\scene -> ( Nil, showScene scene.id world ))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `show`'s scene change. After `exit`, the selected actor is read from
the game as `exit` left it.
-}
showScene : SceneId -> World Game -> World Game
showScene sceneId world =
    let
        exited =
            leaveScene world

        aim =
            case selectedActor (Zak.game exited) of
                Just selected ->
                    if selected.sceneId == Just sceneId then
                        Camera.at selected.position >> Camera.follow selected.id

                    else
                        identity

                Nothing ->
                    identity
    in
    enterScene sceneId aim exited


{-| ESC, or the back button, on a close-up (`Scene.isCloseUp`): `Scene.show`
of the selected actor's own scene, as DeloresDev's close-ups do on
`IS_BACK_BUTTON` and from their exit button (`Book.dinky:66-81`). Only
when `canLeaveCloseUp`; anything else leaves the game as it is.
-}
leaveCloseUp : World Game -> World Game
leaveCloseUp world =
    case closeUpWayBack world of
        Just sceneId ->
            showScene sceneId world

        Nothing ->
            world


{-| Whether the scene on screen is a close-up the player can leave: the
selected actor is in another scene, and nothing but her being away holds
the player's input (`Game.input`). Not during a cutscene, which ESC skips
instead, a conversation or a `Thread.with_input_off` block. The back
button shows only while this holds.
-}
canLeaveCloseUp : World Game -> Bool
canLeaveCloseUp world =
    closeUpWayBack world /= Nothing


{-| The selected actor's scene, when `canLeaveCloseUp`.
-}
closeUpWayBack : World Game -> Maybe SceneId
closeUpWayBack world =
    let
        game =
            Zak.game world

        shown =
            Zipper.current game.scenes

        onlyAway =
            case Game.input world of
                Game.InputOff ->
                    not (Game.hasInputOffThreads world)

                _ ->
                    False
    in
    selectedActor game
        |> Maybe.andThen .sceneId
        |> Maybe.andThen
            (\sceneId ->
                if shown.isCloseUp && sceneId /= shown.id && onlyAway then
                    Just sceneId

                else
                    Nothing
            )


selectedActor : Game -> Maybe Actor
selectedActor game =
    game.currentActorId |> Maybe.andThen (\id -> Game.findActor id game)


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


{-| `Scene.start_thread(fn)`: starts `fn` as a thread owned by the scene
the player is in (`Scene.sceneThreadsOwner`), and gives back its id, as
`Thread.start` does. DeloresDev's `startthread`: its threads are the
room's, whoever starts them ("the thread will be killed when leaving the
current room", `debug_functions.html`). So leaving the scene stops it,
and the player's next click doesn't, even when a verb started it:
`Thread.start` there would give it the verb's owner, the actor's action
(`design/Cutscene.md`). An error before the first scene is entered.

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


{-| `Scene.transition(name, time)`: covers the screen (`"fade_out"`,
`"blinds_down"`) or reveals it (`"fade_in"`, `"blinds_up"`) over `time`
seconds, at once for 0 (`Engine.SceneFx.transition`). A cover holds until
something reveals the screen, as DeloresDev's `overlayColor` does; a
negative time is an error. Fire-and-continue:
it doesn't hold back a scene change or anything else after it; a script
waits out the effect itself, with `Thread.wait_for(time)`, as DeloresDev
scripts follow `overlayColorTo(...)` with `breaktime(...)` and TWP's
follow `roomFade(...)` with `breaktime(...)`. Neither engine plays one on
a scene change by itself.
-}
transition : List Value -> World Game -> Result Problem ( Value, World Game )
transition args world =
    case args of
        [ String name, Number time ] ->
            case SceneFx.transition name time (Zak.game world).fx of
                Just fx ->
                    if time < 0 then
                        Err (Problem "Scene.transition: the time can't be negative")

                    else
                        Ok ( Nil, startFx fx world )

                Nothing ->
                    Err (Problem ("Scene.transition: unknown effect name " ++ name))

        [ String _, other ] ->
            Err (TypeError { expected = "a number (duration in seconds)", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "an effect name string", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Scene.flash(color, time)`, DeloresDev's `overlayFlashColor`: the
screen flashes `color` and fades back in `time` seconds
(`SceneFx.flash`). `color` is a `"#rrggbb"` or `"#rrggbbaa"` string, like
an actor's `talk_color`. Fire-and-continue, like `Scene.transition`.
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
    case Engine.actorId world value of
        Just _ ->
            Shared.gameActor world value
                |> Result.map (\actor -> Actor.absAnchor (Game.actorSize world actor) actor)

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
`state` a boolean.

Disabling stops `trigger` reporting until it's enabled or the scene is
entered again (`Engine.Trigger.disable`); `_on_trigger` uses it for a
`once` trigger. Enabling arms it again with the actor outside, so one
standing in it enters it on the next frame (`Engine.Trigger.enable`).
The BookStore's ladders switch theirs as they move. Both act on the
scene the player is in: a trigger of another scene isn't armed, and
entering it arms its triggers afresh.

-}
setTriggerEnabled : List Value -> World Game -> Result Problem ( Value, World Game )
setTriggerEnabled args world =
    case args of
        [ triggerValue, Bool enabled ] ->
            Shared.gameActor world triggerValue
                |> Result.map
                    (\trigger ->
                        ( Nil
                        , Zak.updateGame
                            (\game ->
                                { game
                                    | triggers =
                                        if enabled then
                                            Trigger.enable world (Zipper.current game.scenes) trigger game.triggers

                                        else
                                            Trigger.disable trigger.id game.triggers
                                }
                            )
                            world
                        )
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
