module Engine exposing
    ( ActorId
    , SceneId
    , actorId
    , firstCharacterId
    , firstObjectId
    , firstSceneId
    , idValue
    , isCharacter
    , isObject
    , sceneId
    )

{-| The ids the engine stamps on Zak tables (`ActorId`, `SceneId`, read
back with `actorId`/`sceneId`). Every engine module can import it: it
imports none of them. The actors and scenes themselves are `Engine.Actor`
and `Engine.Scene`; calling into the game's scripts is `Engine.Callback`.
-}

import Zak exposing (Value(..), World)



-- IDS


{-| An actor's engine id: a number, allocated by the engine, never a name
(the name is `Actor.name`, `_key` on the Zak side). Partitioned by kind,
as in TWP (`engines/twp/resmanager.h`): characters from
`firstCharacterId`, scene objects from `firstObjectId`, so `isCharacter`/
`isObject` are plain range checks. Scene objects' names repeat across scenes
(`star1`, `streetLight1`, ...); their ids never do.
-}
type alias ActorId =
    Int


{-| Characters (`define_actor`, allocated by `Actor.define`): 1000–2999.
-}
firstCharacterId : ActorId
firstCharacterId =
    1000


{-| Scene objects (every entry in a scene's JSON, allocated when the scenes
load): 3000 and up.
-}
firstObjectId : ActorId
firstObjectId =
    3000


isCharacter : ActorId -> Bool
isCharacter id =
    id >= firstCharacterId && id < firstObjectId


isObject : ActorId -> Bool
isObject id =
    id >= firstObjectId


{-| A scene's engine id: a number, allocated when the scenes load (from
`firstSceneId`, in name order). Its own namespace, apart from `ActorId`.
The scene's name (`Scene.name`) is its asset key and its global name in
Zak.
-}
type alias SceneId =
    Int


{-| The loaded scenes are numbered from 1. 0 is `Scene.void`'s, the scene
the game is in before a script enters a real one.
-}
firstSceneId : SceneId
firstSceneId =
    1



-- IDS IN ZAK


{-| The engine id stamped onto a table as `_id` -- an actor's or an
object's (stamped by `Actor.define` and `Scene.define`). Leading
underscore so it doesn't collide with a game-authored `id` field.
`Nothing` if `value` isn't a table, or has no numeric `_id`.
-}
actorId : World game -> Value -> Maybe ActorId
actorId =
    numericId


{-| A scene table's engine id, stamped as `_id` by `define_scene` -- the
same field as `actorId`, in the scenes' own namespace.
-}
sceneId : World game -> Value -> Maybe SceneId
sceneId =
    numericId


numericId : World game -> Value -> Maybe Int
numericId world value =
    case Zak.getField "_id" value world of
        Just (Number id) ->
            Just (round id)

        _ ->
            Nothing


{-| An engine id as the value an effect carries it in (Zak numbers are
`Float`s).
-}
idValue : Int -> Value
idValue id =
    Number (toFloat id)
