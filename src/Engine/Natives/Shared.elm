module Engine.Natives.Shared exposing (actorArg, gameActor, gameScene, numberField, pointArg, sceneArg)

{-| What every native shares, as TWP's `squtil.h` is for its
`actorlib.cpp`, `roomlib.cpp` and the rest (`sqactor`, `sqroom`).

The natives sit above every domain module, one module per Zak namespace
(`Engine.Natives.Actor`, `Engine.Natives.Scene`, `Engine.Natives.Sound`,
`Engine.Natives.Thread`, and `Engine.Natives.Game`, the game's tables),
so each can use the actors, scenes, camera, triggers and sounds together.
The domain modules (`Engine.Actor`, `Engine.Scene`, ...) keep what an
actor or a scene does; this module only turns a script's arguments into
what they stand for (`actorArg`, `sceneArg`, `pointArg`), and finds what the game holds
for them (`gameActor`, `gameScene`) (`design/TWP-like Model.md`).

-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Engine exposing (ActorId, SceneId)
import Engine.Actor exposing (Actor)
import Engine.Game as Game exposing (Game)
import Engine.Scene as Scene exposing (Scene)
import List.Zipper as Zipper
import Zak exposing (Problem(..), Value(..), World)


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
                Game.findActor id (Zak.game world)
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


{-| A `{ x, y }` table's two numbers.
-}
pointArg : World game -> Value -> Maybe Vec2
pointArg world value =
    Maybe.map2 vec2 (numberField world value "x") (numberField world value "y")


{-| The table's field `name`, if it's a number.
-}
numberField : World game -> Value -> String -> Maybe Float
numberField world value name =
    case Zak.getField name value world of
        Just (Number n) ->
            Just n

        _ ->
            Nothing
