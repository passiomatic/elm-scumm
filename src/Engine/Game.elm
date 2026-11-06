module Engine.Game exposing
    ( Game
    , Input(..)
    , actorSize
    , canLeaveCloseUp
    , canSave
    , closestReachablePoint
    , conversationHost
    , createObject
    , cutsceneHost
    , enterCurrentScene
    , enterSceneFrom
    , findActor
    , findActorAt
    , hasInputOffThreads
    , init
    , input
    , inputOffThreadsOwner
    , isInputOff
    , leaveCloseUp
    , runTriggers
    , showScene
    , shutUpEveryone
    , skipLines
    , updateActor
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

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Animation exposing (Costume)
import Engine.Camera as Camera exposing (Camera)
import Engine.Conversation as Conversation exposing (Conversations)
import Engine.Cutscene as Cutscene exposing (Cutscene)
import Engine.Direction as Direction
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (Scene, SceneId)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Sound as Sound
import Engine.Trigger as Trigger
import List.Zipper as Zipper exposing (Zipper)
import Time exposing (Posix)
import Zak exposing (Value, World)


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
dress a character in; `costumeSizes` their size in pixels, by sheet
(`actorSize`). Both are known once every costume has loaded, before the
game starts. `conversations` are the
game's yacks, compiled at boot, the conversation running, if any, and the
flags they've set (`Engine.Conversation`). `cutscene` is the cutscene
running, if any (`Engine.Cutscene`). `textSpeed` multiplies the time a
line stays up (`Engine.Motor.say`): 1 at normal, more is slower, set in
the options dialog (`Engine.Ui.Options`), DeloresDev's `sayLineSpeed`.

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
    , costumeSizes : Dict String Vec2
    , conversations : Conversations
    , cutscene : Maybe Cutscene
    , textSpeed : Float
    , saveRequested : Bool
    }


{-| A game in these scenes, with their objects (`sceneObjects`) and no
characters yet, seen through this camera, with these costumes and their
sizes: nothing selected, the objects scripts make numbered after the
scenes' own, no trigger armed,
no effect, no sound playing and none to play, the time at 0, no
conversation, no cutscene, the text at normal speed, no save asked for.
-}
init : Zipper Scene -> Camera -> Dict String Costume -> Dict String Vec2 -> Game
init scenes camera costumes costumeSizes =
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
    , costumeSizes = costumeSizes
    , conversations = Conversation.init Dict.empty
    , cutscene = Nothing
    , textSpeed = 1
    , saveRequested = False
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


{-| The actor under `point` in the current scene, if any, as TWP's `objAt`:
the selected actor left out, and the one in front when several hotspots
hold the point (`Actor.findAt`). What the cursor points at, and what
`Scene.actor_at` answers.
-}
findActorAt : Vec2 -> Game -> Maybe Actor
findActorAt point game =
    Actor.findAt game.currentActorId point (Actor.actorsInScene (Just (Zipper.current game.scenes).id) game.actors)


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
    Actor.closestReachablePoint (sizeOf game walker) (walkRegionsFor game walker) point walker


{-| A character's size in pixels: its costume's (`costumeSizes`), or
`vec2 0 0` for one with no costume. An object's is always `vec2 0 0`,
since its frames are drawn centered on its position: that makes the
anchor math (`Actor.absAnchor`) a no-op.
-}
actorSize : World Game -> Actor -> Vec2
actorSize world =
    sizeOf (Zak.game world)


{-| `actorSize`, from the game.
-}
sizeOf : Game -> Actor -> Vec2
sizeOf game subject =
    case ( Actor.isCharacter subject, Actor.sheet subject ) of
        ( True, Just sheet ) ->
            Dict.get sheet game.costumeSizes
                |> Maybe.withDefault (vec2 0 0)

        _ ->
            vec2 0 0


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


{-| Whether a save may be taken now (`Engine.SaveGame.capture`): not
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
            Actor.resolveUsePlace (actorSize exited through) through
                |> Maybe.withDefault { position = through.position, facing = Direction.Front }

        place walker =
            Actor.placeIntoScene (actorSize exited walker) arrival.position (Just (Direction.opposite arrival.facing)) sceneId walker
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
load (`Engine.SaveGame.load`), the save has made it current, and the game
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
                        Trigger.cross world (Actor.absAnchor (actorSize world actor) actor) sceneId game.actors

                    crossed =
                        Zak.updateGame (\g -> { g | actors = actors }) world
                in
                List.foldl (\crossing w -> Trigger.run sceneId (Zak.game w).actors actor crossing w) crossed crossings

            else
                world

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
