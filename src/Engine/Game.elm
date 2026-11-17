module Engine.Game exposing
    ( Game
    , Input(..)
    , applyOptions
    , cameraOffsetFor
    , canLeaveCloseUp
    , canSave
    , chooseVerb
    , click
    , closestReachablePoint
    , conversationHost
    , createObject
    , cutsceneHost
    , drop
    , dropLabel
    , enterCurrentScene
    , enterSceneFrom
    , fastWalk
    , findActor
    , findActorAt
    , findActorUnderCursor
    , gameThreadsOwner
    , hasInputOffThreads
    , init
    , input
    , inputOffThreadsOwner
    , isInputOff
    , leaveCloseUp
    , options
    , pickChoice
    , showScene
    , shutUpEveryone
    , skipCutscene
    , skipLines
    , step
    , updateActor
    , walkPlayerTo
    , walkRegionsFor
    )

{-| The game the scripts act on: the actors, the scenes, the camera, the
effects and the sounds. Zak's world carries it (`Zak.World
Game`), so a native (`Engine.Natives.*`) can read and change it while a
script runs, and `Main` reads it to draw and play the game.

What scripts never touch stays in `Main`'s own model: the UI (hover text,
inventory row, verb menu, dragging), the console's logs, and the loaded
assets.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Animation exposing (Costume)
import Engine.Callback as Callback exposing (Callback)
import Engine.Camera as Camera exposing (Camera)
import Engine.Conversation as Conversation exposing (Conversations)
import Engine.Cutscene as Cutscene exposing (Cutscene)
import Engine.Direction as Direction
import Engine.Options exposing (Options)
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (Scene, SceneId)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Sound as Sound
import Engine.Trigger as Trigger
import List.Zipper as Zipper exposing (Zipper)
import Time exposing (Posix)
import Zak exposing (Value(..), World)


{-| The longest a frame can be, in seconds (`step`): a tab coming back
from the background would otherwise make one huge step, which blows
through a scene effect's whole duration at once (the blinds froze
closed this way) and sends every walk just as far.
-}
maxFrameSeconds : Float
maxFrameSeconds =
    1 / 15


{-| The game the scripts act on, which Zak's world carries (`Zak.World
Game`), so a native can read and change it while a script runs.

The scenes are a zipper whose current scene is the one the player is in.
`currentActorId` is `Nothing` until a script calls `Actor.select`.
`nextObjectId` is the id the next object a script makes gets
(`createObject`): the one after the scenes' objects, then counting on,
never reused, as TWP's `newObjId`.
`sounds` are what's playing
(`Engine.Sound`), pruned every frame and played by `Main`'s `audio`.
`soundLengths` are the sounds the game has, with their lengths
(`Manifest.sounds`). `gameTime` is the
seconds the game has been running, every frame's `dt`
added up, what `Game.time()` gives back; `lastFrameTime` is when this frame
started, the start time of an animation played now. `costumes` are the
game's costume files, by name, what `Actor.define` and `Actor.set_costume`
dress a character in, each with its size (`Costume.size`), known once
every costume and its sheet have loaded, before the game starts. `conversations` are the
game's yacks, compiled at boot, the conversation running, if any, and the
flags they've set (`Engine.Conversation`). `cutscene` is the cutscene
running, if any (`Engine.Cutscene`). `textSpeed` multiplies the time a
line stays up (`Engine.Motor.say`): 1 at normal, more is slower, one of
the player's options (`options`), DeloresDev's `sayLineSpeed`.

-}
type alias Game =
    { actors : Dict ActorId Actor
    , scenes : Zipper Scene
    , currentActorId : Maybe ActorId
    , nextObjectId : ActorId
    , camera : Camera
    , fx : SceneFx
    , sounds : Sound.Sounds
    , soundLengths : Sound.Lengths
    , gameTime : Float
    , lastFrameTime : Posix
    , costumes : Dict String Costume
    , conversations : Conversations
    , cutscene : Maybe Cutscene
    , textSpeed : Float
    , saveRequested : Bool
    }


{-| A game in these scenes, with their objects (`sceneObjects`) and no
characters yet, seen through this camera, with these costumes: nothing selected, the objects scripts make numbered after the
scenes' own, no trigger armed,
no effect, no sound playing and none to play, the time at 0, no
conversation, no cutscene, the text at normal speed, no save asked for.
-}
init : Zipper Scene -> Camera -> Dict String Costume -> Game
init scenes camera costumes =
    let
        ( objects, nextObjectId ) =
            sceneObjects scenes
    in
    { actors = objects
    , scenes = scenes
    , currentActorId = Nothing
    , nextObjectId = nextObjectId
    , camera = camera
    , fx = SceneFx.none
    , sounds = Sound.init
    , soundLengths = Dict.empty
    , gameTime = 0
    , lastFrameTime = Time.millisToPosix 0
    , costumes = costumes
    , conversations = Conversation.init Dict.empty
    , cutscene = Nothing
    , textSpeed = 1
    , saveRequested = False
    }


{-| The player's options (`Engine.Options`), as the game has them: the
music and effects mix volumes, and `textSpeed`.
-}
options : Game -> Options
options game =
    { musicVolume = Sound.mixVolume Sound.Music game.sounds
    , effectsVolume = Sound.mixVolume Sound.Effects game.sounds
    , textSpeed = game.textSpeed
    }


{-| The game with the player's options: the stored ones at the start,
then the options dialog's changes.
-}
applyOptions : Options -> Game -> Game
applyOptions newOptions game =
    { game
        | sounds =
            game.sounds
                |> Sound.setMixVolume Sound.Music newOptions.musicVolume
                |> Sound.setMixVolume Sound.Effects newOptions.effectsVolume
        , textSpeed = newOptions.textSpeed
    }


{-| Every scene's objects (`Actor.sceneObject`), keyed by id, numbered
from `Actor.firstObjectId` in scene order, then file order, as TWP's
`newObjId` numbers them, and the id after the last. Names repeat across
scenes (`star1`, `streetLight1`, ...); ids don't. They're in the game
before the boot scripts run, so `define_scene` attaches each
`define_object` to its object by id (`Scene.define`,
`Engine.Natives.Scene`).
-}
sceneObjects : Zipper Scene -> ( Dict ActorId Actor, ActorId )
sceneObjects scenes =
    Zipper.toList scenes
        |> List.concatMap (\scene -> List.map (Tuple.pair scene) scene.objects)
        |> List.foldl
            (\( scene, entry ) ( objects, id ) -> ( Dict.insert id (Actor.sceneObject id scene entry) objects, id + 1 ))
            ( Dict.empty, Actor.firstObjectId )


{-| How the game's conversations reach it (`Engine.Conversation.Host`):
they live in `conversations`, the actors in `actors`, the scene
`Game.on_yack_ended` runs in is the current one, and lines go at
`textSpeed`.
-}
conversationHost : Conversation.Host Game
conversationHost =
    { get = .conversations
    , set = \conversations game -> { game | conversations = conversations }
    , actors = .actors
    , updateActor = updateActor
    , sceneId = \game -> (Zipper.current game.scenes).id
    , textSpeed = .textSpeed
    }


{-| How the game's cutscene reaches it (`Engine.Cutscene.Host`): it
lives in `cutscene`, and skipping it ends the conversation that's
running, if one is (`Conversation.stop`), and everyone stops talking
(`shutUpEveryone`).
-}
cutsceneHost : Cutscene.Host Game
cutsceneHost =
    { get = .cutscene
    , set = \cutscene game -> { game | cutscene = cutscene }
    , isYacking = .conversations >> Conversation.isRunning
    , stopYack = Conversation.stop conversationHost
    , shutUpEveryone = shutUpEveryone
    }


{-| Everyone stops talking, queued lines included (`Actor.shutUp`):
`Actor.shut_up()`, and skipping a cutscene.
-}
shutUpEveryone : Game -> Game
shutUpEveryone game =
    { game | actors = Dict.map (\_ -> Actor.shutUp) game.actors }


{-| The player's skip of the lines on screen (the `.` key): each actor in
the current scene moves on to its next queued line, or stops talking
(`Actor.skipLine`). Only the current scene's, as TWP's skip text only
reaches its room's: a line elsewhere isn't on screen.
-}
skipLines : Game -> Game
skipLines game =
    let
        sceneId =
            Just (Zipper.current game.scenes).id
    in
    { game
        | actors =
            Dict.map
                (\_ a ->
                    if a.sceneId == sceneId then
                        Actor.skipLine a

                    else
                        a
                )
                game.actors
    }


{-| The actor with this id, if the game has it.
-}
findActor : ActorId -> Game -> Maybe Actor
findActor id game =
    Dict.get id game.actors


{-| The actor at `point` in the current scene, if any, as TWP's `objAt`:
the selected actor left out, and the one in front when several hotspots
hold the point (`Actor.findAt`). What `Scene.actor_at` answers: `point` is
in the background's coordinates for every actor, whatever layer it's on,
as TWP's `findObjectAt` ignores parallax.
-}
findActorAt : Vec2 -> Game -> Maybe Actor
findActorAt point game =
    Actor.findAt game.currentActorId (always point) (touchableActors game)


{-| The actor under the cursor, at `point` in the background's coordinates
(the camera's translation plus the screen point), as `findActorAt`, but
tested where each actor is drawn: an object on a layer that scrolls slower
than the background (the Vista's valley) is found under its art.
-}
findActorUnderCursor : Vec2 -> Game -> Maybe Actor
findActorUnderCursor point game =
    let
        -- The cursor as the actor's layer sees it: the screen point plus
        -- that layer's own camera offset.
        pointFor actor =
            Vector2.add (Vector2.sub point (Camera.translation game.camera)) (cameraOffsetFor actor game)
    in
    Actor.findAt game.currentActorId pointFor (touchableActors game)


{-| The current scene's actors that can be found under a point: all of
them but those on a hidden layer (`Scene.isLayerShown`), as hiding a TWP
layer node hides the objects on it.
-}
touchableActors : Game -> List Actor
touchableActors game =
    let
        scene =
            Zipper.current game.scenes
    in
    Actor.actorsInScene (Just scene.id) game.actors
        |> List.filter (\actor -> Scene.isLayerShown (Actor.sceneLayerOf actor) scene)


{-| How far the camera has moved `actor`'s layer: its translation
(`Camera.translation`), times that layer's parallax in the current scene
(`Scene.layerParallax`), per axis. What its sprites are drawn with
(`Actor.toEntity`), and where its hotspot is shown and clicked.
-}
cameraOffsetFor : Actor -> Game -> Vec2
cameraOffsetFor actor game =
    let
        translation =
            Camera.translation game.camera

        parallax =
            Scene.layerParallax (Actor.sceneLayerOf actor) (Zipper.current game.scenes)
    in
    vec2 (translation.x * parallax.x) (translation.y * parallax.y)


{-| The game with `f` applied to the actor with this id, if it has it.
-}
updateActor : ActorId -> (Actor -> Actor) -> Game -> Game
updateActor id f game =
    { game | actors = Dict.update id (Maybe.map f) game.actors }


{-| The walk regions `walker`'s walks go through: its scene's, or the
current scene's for an actor in none. Dave walking in the Diner while the
player is elsewhere paths through the Diner's.
-}
walkRegionsFor : Game -> Actor -> List Pathfinding.Region
walkRegionsFor game walker =
    walker.sceneId
        |> Maybe.andThen (\id -> Scene.find id game.scenes)
        |> Maybe.withDefault game.scenes
        |> Zipper.current
        |> .walkRegions


{-| Where a walk of `walker`'s to `point` would end, in its scene's walk
regions (`Actor.closestReachablePoint`). `Nothing` for an actor that
isn't a character.
-}
closestReachablePoint : Actor -> Vec2 -> Game -> Maybe Vec2
closestReachablePoint walker point game =
    Actor.closestReachablePoint (walkRegionsFor game walker) point walker


{-| Who a script thread belongs to (`Zak.ThreadOwner`), so it stops with
its owner. A thread a script starts gets the owner of the code that starts
it.

The game owns `boot()`, `new_game()` and whatever lives for the whole
game (`Engine.Boot`); it's also the owner of code run outside any thread,
set once at `Zak.init`, and of the player's actions before anyone is
selected (`selectedAction`).

-}
gameThreadsOwner : Zak.ThreadOwner
gameThreadsOwner =
    "game"


{-| A `Thread.with_input_off(body)` block: its body and what that starts. The
player's input is off while it has threads (`hasInputOffThreads`).
-}
inputOffThreadsOwner : Zak.ThreadOwner
inputOffThreadsOwner =
    "input_off"


{-| Whether a `Thread.with_input_off` block is running, one of the
reasons input is `InputOff` (`input`). Derived from its threads, not a
stack the scripts push and pop, so input comes back on when the block
ends, even when its body fails (Zak drops a failed thread).
-}
hasInputOffThreads : World game -> Bool
hasInputOffThreads =
    Zak.hasThreads inputOffThreadsOwner


{-| What the player's input does right now:

  - `InputOn`: the player plays, clicking the scene and the inventory;
  - `Yacking`: a conversation runs (`Yack.start`). Its menu takes its own
    clicks (`Engine.Ui.ChoiceMenu`), and the inventory is hidden, as
    DeloresDev's `_startYack` pushes its own key handler and hides it;
  - `Cutscene`: a cutscene runs (`Cutscene.run`). Clicks do nothing, and
    the inventory is hidden, as TWP hides its HUD (`twp.cpp:558-562`);
    ESC skips it;
  - `InputOff`: a `Thread.with_input_off` block runs
    (`hasInputOffThreads`), or the selected actor isn't in the scene on
    screen (`Scene.show`), where a click would walk her through a scene
    the player can't see. Clicks do nothing, and the inventory stays.

-}
type Input
    = InputOn
    | Yacking
    | Cutscene Cutscene
    | InputOff


{-| What the player's input does right now (`Input`), worked out from what
is running, never stored, so it can't be left stale when a thread fails or
is stopped. When more than one runs, a conversation wins, since its choices
take the clicks: one inside a cutscene (DeloresDev's opening) or a
`Thread.with_input_off` block is `Yacking`. Then a cutscene, which a
`Thread.with_input_off` block inside it doesn't change, as TWP's
`inputOff` does nothing during a cutscene (`syslib.cpp:600-623`).
-}
input : World Game -> Input
input world =
    let
        game =
            Zak.game world
    in
    case ( Conversation.isRunning game.conversations, game.cutscene ) of
        ( True, _ ) ->
            Yacking

        ( False, Just cutscene ) ->
            Cutscene cutscene

        ( False, Nothing ) ->
            if hasInputOffThreads world || isAway game then
                InputOff

            else
                InputOn


{-| Whether the selected actor is in a scene other than the one on screen
(`Scene.show`). Nobody selected isn't.
-}
isAway : Game -> Bool
isAway game =
    case selectedActor game of
        Just selected ->
            selected.sceneId /= Just (Zipper.current game.scenes).id

        Nothing ->
            False


{-| Whether a save may be taken now (`Engine.SaveGame.SaveGame.capture`): not
while a `Thread.with_input_off` block, a cutscene or a conversation runs,
since a save can't keep a script that's half run, and not before the game
is in a scene (`Scene.void`). A close-up is fine: a load shows it again.
A save a script asked for (`Game.save()`, `saveRequested`) waits for this.
-}
canSave : World Game -> Bool
canSave world =
    let
        game =
            Zak.game world

        inCutscene =
            case game.cutscene of
                Just _ ->
                    True

                Nothing ->
                    False
    in
    not (hasInputOffThreads world)
        && not inCutscene
        && not (Conversation.isRunning game.conversations)
        && not (Scene.isVoid (Zipper.current game.scenes))


{-| Whether the player's input is off (`input`), anything but `InputOn`.
`Main` ignores the player's clicks on the scene and the inventory then,
and scripts ask it with `Game.is_input_off()`.
-}
isInputOff : World Game -> Bool
isInputOff world =
    case input world of
        InputOn ->
            False

        _ ->
            True



-- OBJECTS SCRIPTS MAKE


{-| A new object in the current scene, TWP's `createObject`
(`Scene.create_object`): named `name`, wearing the frame `frame` of the sprite
sheet `sheet`, with `table` as its own (`Actor.temporaryObject`). It takes
`nextObjectId`, which moves on. Gives the object back.
-}
createObject : Value -> String -> String -> String -> Game -> ( Actor, Game )
createObject table name sheet frame game =
    let
        object =
            Actor.temporaryObject game.nextObjectId name (Zipper.current game.scenes).id sheet frame
                |> Actor.setZakBehavior table
    in
    ( object
    , { game
        | actors = Dict.insert object.id object game.actors
        , nextObjectId = game.nextObjectId + 1
      }
    )



-- SCENE CHANGES


{-| `actorId` goes through `door` into the scene `sceneId`, at the door's
use position, facing away from it: `Scene.enter_from`, which has checked
all three, and that the door has a use position. The old scene is left (`leaveScene`), then the new one entered
(`enterScene`), the camera snapping onto the actor and following her, as
TWP's `follow` does on a scene change. After the old scene's `exit`,
everything is read from the game as `exit` left it.
-}
enterSceneFrom : ActorId -> Actor -> SceneId -> World Game -> World Game
enterSceneFrom actorId door sceneId world =
    let
        exited =
            leaveScene world

        game =
            Zak.game exited

        through =
            findActor door.id game |> Maybe.withDefault door

        -- `enter_from` checked the door has one, and an actor's kind
        -- never changes.
        arrival =
            Actor.resolveUsePlace through
                |> Maybe.withDefault { position = through.position, facing = Direction.Front }

        place walker =
            Actor.placeIntoScene arrival.position (Just (Direction.opposite arrival.facing)) sceneId walker
    in
    exited
        |> Zak.updateGame (\g -> { g | actors = Dict.update actorId (Maybe.map place) g.actors })
        |> enterScene sceneId (Camera.at arrival.position >> Camera.follow actorId)


{-| The scene `sceneId` goes on screen and nobody moves: `Scene.show`, and
the way back from a close-up (`leaveCloseUp`). The camera snaps onto the
selected actor and follows her if she's in that scene, as TWP's `follow`
does; otherwise it's parked at the scene's center. After the old scene's
`exit`, the selected actor is read from the game as `exit` left it.
-}
showScene : SceneId -> World Game -> World Game
showScene sceneId world =
    let
        exited =
            leaveScene world
    in
    enterScene sceneId (aimAtSelected sceneId (Zak.game exited)) exited


{-| The current scene is entered without leaving another first: after a
load (`Engine.SaveGame.SaveGame.load`), the save has made it current, and the game
has never been in it, so its `exit` mustn't run. The camera is aimed as
`showScene` aims it.
-}
enterCurrentScene : World Game -> World Game
enterCurrentScene world =
    let
        game =
            Zak.game world

        sceneId =
            (Zipper.current game.scenes).id
    in
    enterScene sceneId (aimAtSelected sceneId game) world


{-| The camera onto the selected actor, following her, if she's in the
scene `sceneId`; otherwise where `Camera.init` puts it, the scene's
center.
-}
aimAtSelected : SceneId -> Game -> (Camera -> Camera)
aimAtSelected sceneId game =
    case selectedActor game of
        Just selected ->
            if selected.sceneId == Just sceneId then
                Camera.at selected.position >> Camera.follow selected.id

            else
                identity

        Nothing ->
            identity


{-| The first half of a scene change: every sound not started as global
stops, as DeloresDev's `_exitRoom` does (`stopLocalSounds()`), the current
scene's texts go (`Scene.clearTexts`), then its `exit` runs and its
threads stop (`Scene.runExit`), then the objects scripts made in it
(`createObject`) go, as TWP deletes its temporary objects on leaving a
room (`engines/twp/twp.cpp`). TWP deletes them between `exit` and
`exitedRoom`; here they go after both.
-}
leaveScene : World Game -> World Game
leaveScene world =
    let
        scene =
            Zipper.current (Zak.game world).scenes

        madeHere _ actor =
            Actor.isTemporary actor && actor.sceneId == Just scene.id
    in
    world
        |> Zak.updateGame
            (\g ->
                { g
                    | sounds = Sound.stopLocal g.sounds
                    , scenes = Scene.clearTexts scene.id g.scenes
                }
            )
        |> Scene.runExit scene
        |> Zak.updateGame (\g -> { g | actors = Dict.filter (\id actor -> not (madeHere id actor)) g.actors })


{-| The second half: the scene `sceneId` becomes the current one, with
the camera `Camera.init` gives it, then `aim`ed, and the selected actor
outside its triggers (`Engine.Trigger.reset`), before its `enter` runs (`Scene.runEnter`), then each of its characters
enters, in id order (`Actor.runEnter`), as DeloresDev's `_enterActor` runs
after the room's `enter`.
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
                                , actors = Trigger.reset sceneId g.actors
                            }
                        )
                        world
            in
            List.foldl (Actor.runEnter sceneId)
                (Scene.runEnter scene entering)
                (Actor.actorsInScene (Just sceneId) game.actors)

        Nothing ->
            world


{-| Each frame, after the actors' motors: the selected actor, if she's in
the current scene, crosses its triggers (`Engine.Trigger.cross`), and each
one she has just walked into or out of runs its `trigger_enter` or
`trigger_leave` (`Engine.Trigger.run`). Only the selected actor counts, as
in TWP.
-}
runTriggers : World Game -> World Game
runTriggers world =
    let
        game =
            Zak.game world

        sceneId =
            (Zipper.current game.scenes).id
    in
    case selectedActor game of
        Just actor ->
            if actor.sceneId == Just sceneId then
                let
                    ( crossings, actors ) =
                        Trigger.cross world (Actor.absAnchor actor) sceneId game.actors

                    crossed =
                        Zak.updateGame (\g -> { g | actors = actors }) world
                in
                List.foldl (\crossing w -> Trigger.run sceneId (Zak.game w).actors actor crossing w) crossed crossings

            else
                world

        Nothing ->
            world



-- THE FRAME


{-| One frame of the game, which starts at `time`: everything that moves
on its own moves on, then the scripts' threads run. In this order:

  - the game's clock (`gameTime`, `lastFrameTime`), so what a native
    starts during the frame starts now;
  - the current scene's actors, one by one (`advanceActor`);
  - the scene effect (`Engine.SceneFx`);
  - the selected actor's triggers (`runTriggers`);
  - the animation frame triggers (`fireAnimationTriggers`), then the
    animations that are over (`settleAnimations`);
  - the camera;
  - the cutscene that ended (`Engine.Cutscene.settle`), before the
    threads run, so `Cutscene.run`'s caller carries on this frame;
  - the threads (`Zak.tick`), which read the game as all this left it;
  - the conversation (`Engine.Conversation.update`);
  - the sounds that ended, which read as stopped from the next frame
    (`Sound.is_playing`).

The frame lasts from the last one's start to `time`, at most
`maxFrameSeconds`. Also gives back the errors of the threads that failed,
in the order they failed: Zak has dropped those threads.

-}
step : Posix -> World Game -> ( List Zak.Error, World Game )
step time world =
    let
        before =
            Zak.game world

        dt =
            min maxFrameSeconds (toFloat (Time.posixToMillis time - Time.posixToMillis before.lastFrameTime) / 1000)

        scene =
            Zipper.current before.scenes

        -- By id, each read from the game when its turn comes: an
        -- earlier actor's `Game.on_actor_arrived` can change it.
        actorIds =
            Actor.actorsInScene (Just scene.id) before.actors |> List.map .id

        ( threadErrors, ticked ) =
            world
                |> Zak.updateGame (\g -> { g | gameTime = g.gameTime + dt, lastFrameTime = time })
                |> (\clocked -> List.foldl (advanceActor dt scene.size.y) clocked actorIds)
                |> Zak.updateGame (SceneFx.update dt)
                |> runTriggers
                |> fireAnimationTriggers before.lastFrameTime time before.actors
                |> Zak.updateGame (settleAnimations time)
                |> Zak.updateGame (Camera.update dt)
                |> Cutscene.settle cutsceneHost
                |> Zak.tick dt
    in
    ( threadErrors
    , ticked
        |> Conversation.update conversationHost dt
        |> Zak.updateGame (\g -> { g | sounds = Sound.prune time g.sounds })
    )


{-| The actor with this id moves on by `dt` (`Actor.update`): its walk,
its line, its slide. A character's draw order follows its feet
(`Actor.actorZOrder`), in a scene `sceneHeight` pixels high; an object's
is set once, from the scene's data. A
walk that ends runs the game's `Game.on_actor_arrived(actor)`, as part of
the actor's action, as DeloresDev's `_actorArrived`: Delores's carries
out a verb waiting for the walk.
-}
advanceActor : Float -> Float -> ActorId -> World Game -> World Game
advanceActor dt sceneHeight id world =
    let
        game =
            Zak.game world
    in
    case findActor id game of
        Just actor ->
            let
                ( arrived, moved ) =
                    Actor.update dt actor

                sorted =
                    if Actor.isCharacter moved then
                        Actor.setZOrder (Actor.actorZOrder sceneHeight (Actor.absAnchor moved).y) moved

                    else
                        moved

                advanced =
                    Zak.updateGame (\g -> { g | actors = Dict.insert id sorted g.actors }) world
            in
            case ( arrived, sorted.zakBehavior ) of
                ( True, Just table ) ->
                    Callback.run (Actor.actionThreadsOwner id) (Callback.Game "on_actor_arrived") [ table ] advanced

                _ ->
                    advanced

        Nothing ->
            world


{-| Runs the game's `Game.on_animation_triggered(actor, name)` for every
animation frame trigger an actor in the current scene reaches between the
frame at `before` and this one at `now` (`Actor.triggersReached`),
DeloresDev's `_triggerSound` callback: footsteps and other sounds timed
to a frame. `previousActors` are the actors as they were at `before`, to
tell an animation that just replaced another. Each runs as a thread the
current scene owns.

Runs before `settleAnimations`, so a trigger on a non-looping
animation's last frame still fires. What the scripts ask for is applied
next frame, as for a trigger's `trigger_enter`.

-}
fireAnimationTriggers : Posix -> Posix -> Dict ActorId Actor -> World Game -> World Game
fireAnimationTriggers before now previousActors world =
    let
        game =
            Zak.game world

        sceneId =
            (Zipper.current game.scenes).id

        fire actor accum =
            case actor.zakBehavior of
                Just table ->
                    Actor.triggersReached before now (Dict.get actor.id previousActors |> Maybe.andThen Actor.animation) actor
                        |> List.foldl
                            (\name -> Callback.run (Scene.sceneThreadsOwner sceneId) (Callback.Game "on_animation_triggered") [ table, String name ])
                            accum

                Nothing ->
                    accum
    in
    List.foldl fire world (Actor.actorsInScene (Just sceneId) game.actors)


{-| Settles every actor's finished animation (`Actor.settleIfFinished`),
in any scene. Runs after the motors and the triggers, so an animation a
script just started is already there, and before the threads run, so the
scripts see it end (`Actor.is_animating`, `Thread.wait_while_animating`)
on the frame it does. An actor in no scene is left as it is.
-}
settleAnimations : Posix -> Game -> Game
settleAnimations time game =
    let
        settle _ actor =
            if actor.sceneId == Nothing then
                actor

            else
                Actor.settleIfFinished time actor
    in
    { game | actors = Dict.map settle game.actors }




-- THE PLAYER'S INPUT


{-| A click on the floor: the selected actor's action under way stops
(`cancelAction`), and it walks to `point`, through its scene's walkboxes,
unless it's already there. Nothing while input is off, or before anyone
is selected.
-}
walkPlayerTo : Vec2 -> World Game -> World Game
walkPlayerTo point world =
    case selectedActor (Zak.game world) of
        Just walker ->
            if isInputOff world then
                world

            else if Actor.isCloseTo point walker then
                cancelAction world

            else
                world
                    |> Zak.updateGame (updateActor walker.id (Actor.walkTo (Actor.walkSpeed world walker) (walkRegionsFor (Zak.game world) walker) point Nothing))
                    |> cancelAction

        Nothing ->
            world


{-| A double click: the selected actor's walk under way goes fast, until
it ends (`Actor.setFastWalking`), as DeloresDev's `_clickedDownAt`
(`SystemHelpers.dinky:982`). Nothing while input is off.
-}
fastWalk : World Game -> World Game
fastWalk world =
    case ( world |> Zak.game |> .currentActorId, isInputOff world ) of
        ( Just id, False ) ->
            Zak.updateGame (updateActor id (Actor.setFastWalking True)) world

        _ ->
            world


{-| A left click on `table`, a scene object, an actor or an inventory
item: the game's `Input.on_click(table)` runs as the player's new action
(`playerAction`).
-}
click : Value -> World Game -> World Game
click table =
    playerAction (Callback.Input "on_click") [ table ]


{-| The player picked `verb` for `table` in the verb pop-up: the game's
`Input.on_verb_chosen(table, verb)` runs as the player's new action
(`playerAction`).
-}
chooseVerb : Value -> String -> World Game -> World Game
chooseVerb table verb =
    playerAction (Callback.Input "on_verb_chosen") [ table, String verb ]


{-| What dropping `item` on `target` would do, as the game's
`Inventory.on_drag(item, target)` says it ("Give the dime to Dave"), or
`Nothing` when the drop would do nothing. A query: only what it logged is
kept. A game with no `Inventory.on_drag` has nothing to say.
-}
dropLabel : Value -> Value -> World Game -> ( Maybe String, World Game )
dropLabel item target =
    Callback.query dropAnswer (Callback.Inventory "on_drag") [ item, target ]


{-| `Inventory.on_drag`'s answer: a string. Anything else, `nil`
included, means the drop does nothing.
-}
dropAnswer : Value -> World Game -> Maybe String
dropAnswer value _ =
    case value of
        String text ->
            Just text

        _ ->
            Nothing


{-| The player dropped `item` on `target`: the game's
`Inventory.on_drop(item, target)` runs as the player's new action
(`playerAction`), when `dropLabel` says the drop does something.
Otherwise nothing happens, and the action under way carries on.
-}
drop : Value -> Value -> World Game -> World Game
drop item target world =
    case dropLabel item target world of
        ( Just _, queried ) ->
            playerAction (Callback.Inventory "on_drop") [ item, target ] queried

        ( Nothing, queried ) ->
            queried


{-| The player picked the choice in `slot` of the conversation's menu
(`Engine.Conversation.choose`). Input is off during a conversation, and
this is the input it takes.
-}
pickChoice : Int -> World Game -> World Game
pickChoice slot =
    Conversation.choose conversationHost slot


{-| The player skips the cutscene running, if it may be skipped
(`Engine.Cutscene.skipByPlayer`). Input is off during a cutscene, and
this is the input it takes.
-}
skipCutscene : World Game -> World Game
skipCutscene =
    Cutscene.skipByPlayer cutsceneHost


{-| A new action of the player's: the selected actor's action under way
stops (`cancelAction`), and `callback` runs as its new one. Nothing while
input is off.
-}
playerAction : Callback -> List Value -> World Game -> World Game
playerAction callback args world =
    if isInputOff world then
        world

    else
        let
            stopped =
                cancelAction world
        in
        Callback.run (selectedAction (Zak.game stopped)) callback args stopped


{-| The selected actor's action (`Actor.actionThreadsOwner`): what the
player's input starts. The game's before anyone is selected.
-}
selectedAction : Game -> Zak.ThreadOwner
selectedAction game =
    game.currentActorId
        |> Maybe.map Actor.actionThreadsOwner
        |> Maybe.withDefault gameThreadsOwner


{-| Stops the selected actor's action under way: a new action, or a walk,
replaces it (DeloresDev's `_verb_tid` and `cancelSentence`). Only the
player's input does this; a script's own walk doesn't.
-}
cancelAction : World Game -> World Game
cancelAction world =
    case (Zak.game world).currentActorId of
        Just id ->
            Zak.stopThreads (Actor.actionThreadsOwner id) world

        Nothing ->
            world


{-| ESC, or the back button, on a close-up (`Scene.isCloseUp`): the
selected actor's own scene goes back on screen (`showScene`), as
DeloresDev's close-ups do on `IS_BACK_BUTTON` and from their exit button
(`Book.dinky:66-81`). Only when `canLeaveCloseUp`; anything else leaves
the game as it is.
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
the player's input (`input`). Not during a cutscene, which ESC skips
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
            case input world of
                InputOff ->
                    not (hasInputOffThreads world)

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


{-| The actor the player controls (`Actor.select`), if any.
-}
selectedActor : Game -> Maybe Actor
selectedActor game =
    game.currentActorId |> Maybe.andThen (\id -> findActor id game)
