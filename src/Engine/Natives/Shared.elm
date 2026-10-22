module Engine.Natives.Shared exposing (actorArg, sceneArg, gameActor, gameScene)

{-| What every native shares, as TWP's `squtil.h` is for its
`actorlib.cpp`, `roomlib.cpp` and the rest (`sqactor`, `sqroom`).

The natives sit above every domain module, one module per Zak namespace
(`Engine.Natives.Actor`, `Engine.Natives.Scene`, `Engine.Natives.Sound`,
`Engine.Natives.Thread`, and the global natives' `Engine.Natives.System`),
so each can use the actors, scenes, camera, triggers and sounds together.
The domain modules (`Engine.Actor`, `Engine.Scene`, ...) keep what an
actor or a scene does; this module only turns a script's arguments into
what they stand for (`actorArg`, `sceneArg`), and finds what the game holds
for them (`gameActor`, `gameScene`) (`design/TWP-like Model.md`).

-}

import Engine exposing (ActorId, SceneId)
import Engine.Actor exposing (Actor)
import Engine.Game as Game exposing (Game)
import Engine.Scene as Scene exposing (Scene)
import List.Zipper as Zipper
import Zak exposing (Problem(..), Value, World)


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


{-| A script's argument as the actor the game holds for it, or an error:
for anything but an actor table (`actorArg`), and for an actor the game
doesn't have, as TWP's natives fail when `sqactor` finds none.
-}
gameActor : World Game -> Value -> Result Problem Actor
gameActor world value =
    actorArg world value
        |> Result.andThen
            (\id ->
                Game.actor id (Zak.game world)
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
