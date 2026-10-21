module Engine.Script exposing (Game, init, actorArg, sceneArg, actor, gameActor)

{-| The scripting layer's base: the game the scripts act on, and what every
native shares, as TWP's `squtil.h` is for its `actorlib.cpp`,
`roomlib.cpp` and the rest (`sqactor`, `sqroom`).

The natives sit above every domain module, one module per Zak namespace
(`Engine.Script.Actor`, `Engine.Script.Thread`, and the global natives'
`Engine.Script.System` to come), so each can use the actors, scenes, camera, triggers and sounds
together. The domain modules (`Engine.Actor`, `Engine.Scene`, ...) keep
what an actor or a scene does; this module only turns a script's
arguments into what they stand for, and finds what the game holds
(`design/TWP-like Model.md`).

What scripts never touch stays in `Main`'s own model: the UI (hover text,
inventory row, verb menu, dragging), the console's logs, and the loaded
assets.

-}

import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId)
import Engine.Actor exposing (Actor)
import Engine.Camera exposing (Camera)
import Engine.Scene exposing (Scene)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Sound as Sound
import Engine.Trigger as Trigger exposing (Triggers)
import List.Zipper exposing (Zipper)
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
`gameTime` is the seconds the game has been running, every frame's `dt`
added up, what `time()` gives back; `lastFrameTime` is when this frame
started, the start time of an animation played now.

-}
type alias Game =
    { actors : Dict ActorId Actor
    , scenes : Zipper Scene
    , currentActorId : Maybe ActorId
    , camera : Camera
    , triggers : Triggers
    , fx : SceneFx
    , sounds : Sound.Sounds
    , gameTime : Float
    , lastFrameTime : Posix
    }


{-| A game with no actors yet, in these scenes, seen through this camera:
nothing selected, no trigger armed, no effect, no sound, the time at 0.
-}
init : Zipper Scene -> Camera -> Game
init scenes camera =
    { actors = Dict.empty
    , scenes = scenes
    , currentActorId = Nothing
    , camera = camera
    , triggers = Trigger.none
    , fx = SceneFx.none
    , sounds = Sound.init (Random.initialSeed 0)
    , gameTime = 0
    , lastFrameTime = Time.millisToPosix 0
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
