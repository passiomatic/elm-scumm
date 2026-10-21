module Engine.Script exposing (Game, init, actorArg, sceneArg, actor, gameActor, gameScene, sceneOf, updateActor, actorSize)

{-| The scripting layer's base: the game the scripts act on, and what every
native shares, as TWP's `squtil.h` is for its `actorlib.cpp`,
`roomlib.cpp` and the rest (`sqactor`, `sqroom`).

The natives sit above every domain module, one module per Zak namespace
(`Engine.Script.Actor`, `Engine.Script.Scene`, `Engine.Script.Thread`,
and the global natives' `Engine.Script.System`), so each can use the
actors, scenes, camera, triggers and sounds together. The domain modules
(`Engine.Actor`, `Engine.Scene`, ...) keep what an actor or a scene does;
this module only turns a script's arguments into what they stand for
(`actorArg`, `sceneArg`), and finds what the game holds for them
(`gameActor`, `gameScene`) (`design/TWP-like Model.md`).

What scripts never touch stays in `Main`'s own model: the UI (hover text,
inventory row, verb menu, dragging), the console's logs, and the loaded
assets.

-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId)
import Engine.Actor as Actor exposing (Actor)
import Engine.Camera exposing (Camera)
import Engine.Scene as Scene exposing (Scene)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Sound as Sound
import Engine.Trigger as Trigger exposing (Triggers)
import List.Zipper as Zipper exposing (Zipper)
import Random
import Time exposing (Posix)
import Zak exposing (Problem(..), Value, World)


{-| The game the scripts act on, which Zak's world carries (`Zak.World
Game`), so a native can read and change it while a script runs.

The scenes are a zipper whose current scene is the one the player is in.
`currentActorId` is `Nothing` until a script calls `Actor.select`.
`triggers` are the current scene's armed triggers (`Engine.Trigger`),
armed on entering it and run each frame. `sounds` are what's playing
(`Engine.Sound`), pruned every frame and played by `Main`'s `audio`.
`soundTable` is the sound events the game has (`Engine.Sound`),
`Nothing` for a game with none, which plays silently. `gameTime` is the
seconds the game has been running, every frame's `dt`
added up, what `time()` gives back; `lastFrameTime` is when this frame
started, the start time of an animation played now. `costumeSizes` are
the costumes' sizes in pixels, by name (`actorSize`), known once every
costume has loaded, before the game starts.

-}
type alias Game =
    { actors : Dict ActorId Actor
    , scenes : Zipper Scene
    , currentActorId : Maybe ActorId
    , camera : Camera
    , triggers : Triggers
    , fx : SceneFx
    , sounds : Sound.Sounds
    , soundTable : Maybe Sound.SoundTable
    , gameTime : Float
    , lastFrameTime : Posix
    , costumeSizes : Dict String Vec2
    }


{-| A game with no actors yet, in these scenes, seen through this camera,
with these costume sizes: nothing selected, no trigger armed, no effect,
no sound and no sound table, the time at 0.
-}
init : Zipper Scene -> Camera -> Dict String Vec2 -> Game
init scenes camera costumeSizes =
    { actors = Dict.empty
    , scenes = scenes
    , currentActorId = Nothing
    , camera = camera
    , triggers = Trigger.none
    , fx = SceneFx.none
    , sounds = Sound.init (Random.initialSeed 0)
    , soundTable = Nothing
    , gameTime = 0
    , lastFrameTime = Time.millisToPosix 0
    , costumeSizes = costumeSizes
    }


{-| A script's argument as the actor it stands for: the table's `_id`, or
the error every native gives for anything else (TWP's `sqactor`).
-}
actorArg : World game -> Value -> Result Problem ActorId
actorArg world value =
    Engine.actorId world value
        |> Result.fromMaybe (TypeError { expected = "an actor table (with an id field)", got = value })


{-| A script's argument as the scene it stands for: the table's `_id`, or
the error every native gives for anything else (TWP's `sqroom`).
-}
sceneArg : World game -> Value -> Result Problem SceneId
sceneArg world value =
    Engine.sceneId world value
        |> Result.fromMaybe (TypeError { expected = "a scene table (with an id field)", got = value })


{-| The actor with this id, if the game has it.
-}
actor : ActorId -> Game -> Maybe Actor
actor id game =
    Dict.get id game.actors


{-| The game with `f` applied to the actor with this id, if it has it.
-}
updateActor : ActorId -> (Actor -> Actor) -> Game -> Game
updateActor id f game =
    { game | actors = Dict.update id (Maybe.map f) game.actors }


{-| A script's argument as the actor the game holds for it, or an error:
for anything but an actor table (`actorArg`), and for an actor the game
doesn't have, as TWP's natives fail when `sqactor` finds none.
-}
gameActor : World Game -> Value -> Result Problem Actor
gameActor world value =
    actorArg world value
        |> Result.andThen
            (\id ->
                actor id (Zak.game world)
                    |> Result.fromMaybe (Problem ("the game has no actor with id " ++ String.fromInt id))
            )


{-| A script's argument as the scene the game holds for it, or an error:
for anything but a scene table (`sceneArg`), and for a scene the game
doesn't have, such as an object, whose `_id` is no scene's.
-}
gameScene : World Game -> Value -> Result Problem Scene
gameScene world value =
    sceneArg world value
        |> Result.andThen
            (\id ->
                Scene.find id (Zak.game world).scenes
                    |> Maybe.map Zipper.current
                    |> Result.fromMaybe (Problem ("the game has no scene with id " ++ String.fromInt id))
            )


{-| The scene `subject` is in, or the current one for an actor in none:
whose walkboxes its walks go through. Dave walking in the Diner while the
player is elsewhere paths through the Diner's.
-}
sceneOf : Game -> Actor -> Scene
sceneOf game subject =
    subject.sceneId
        |> Maybe.andThen (\id -> Scene.find id game.scenes)
        |> Maybe.withDefault game.scenes
        |> Zipper.current


{-| An actor's size in pixels: its costume's (`Actor.costumeName`), or
`vec2 0 0` for one with no costume, such as an object, which makes the
anchor math (`Actor.absAnchor`) a no-op.
-}
actorSize : World Game -> Actor -> Vec2
actorSize world subject =
    Actor.costumeName world subject
        |> Maybe.andThen (\name -> Dict.get name (Zak.game world).costumeSizes)
        |> Maybe.withDefault (vec2 0 0)
