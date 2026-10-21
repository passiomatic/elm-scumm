module Engine.Game exposing (Game)

{-| What the scripts act on: the actors, the scenes, who the player
controls, the camera, the triggers, the screen effect, the sounds playing,
and the time. Zak's world carries it (`Zak.World Game`), so a native can
read and change it while a script runs, as TWP's natives reach the engine
through its global (`design/TWP-like Model.md`).

What scripts never touch stays in `Main`'s own model: the UI (hover text,
inventory row, verb menu, dragging), the console's logs, and the loaded
assets.

-}

import Dict exposing (Dict)
import Engine exposing (ActorId)
import Engine.Actor exposing (Actor)
import Engine.Camera exposing (Camera)
import Engine.Scene exposing (Scene)
import Engine.SceneFx exposing (SceneFx)
import Engine.Sound as Sound
import Engine.Trigger exposing (Triggers)
import List.Zipper exposing (Zipper)
import Time exposing (Posix)


{-| The scenes are a zipper whose current scene is the one the player is
in. `currentActorId` is `Nothing` until a script calls `Actor.select`.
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
