module Engine exposing
    ( ActorId
    , SceneId
    , actionThreadsOwner
    , actorId
    , call
    , callGlobal
    , cutsceneThreadsOwner
    , firstCharacterId
    , firstObjectId
    , firstSceneId
    , gameThreadsOwner
    , handler
    , idValue
    , inputOffThreadsOwner
    , isCharacter
    , isInputLocked
    , isObject
    , queryField
    , queryGlobal
    , sceneId
    , sceneThreadsOwner
    , startGlobalThread
    , startHandler
    , startThread
    , yackThreadsOwner
    )

{-| Where the engine meets Zak: the ids it stamps on Zak tables
(`ActorId`, `SceneId`, read back with `actorId`/`sceneId`), the thread
owners, and calling into Zak (`call`, `callGlobal`, `queryGlobal`). Every
engine module can import it: it imports none of them. The actors and scenes
themselves are `Engine.Actor` and `Engine.Scene`.
-}

import Zak exposing (LogLevel(..), Problem(..), Value(..), World)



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



-- THREADS


{-| Who a script thread belongs to (`Zak.ThreadOwner`), so it stops with
its owner (`design/Cutscene.md`, "every thread has an owner"). A thread a
script starts gets the owner of the code that starts it.

The game owns `main()` and whatever lives for the whole game; it's also
the owner of code run outside any thread, set once at `Zak.init`.

-}
gameThreadsOwner : Zak.ThreadOwner
gameThreadsOwner =
    "game"


{-| A scene owns its `enter` and what that starts (Dave's cooking, the
Alleyway neon), and the trigger callbacks run while it's current. Leaving
the scene stops them (`Scene.enter_from`, `Scene.runExit`).
-}
sceneThreadsOwner : SceneId -> Zak.ThreadOwner
sceneThreadsOwner id =
    "scene:" ++ String.fromInt id


{-| An actor's current action: the sentence it's carrying out (a click on
an object, then the verb once it arrives), and what that starts. A new
sentence, or a walk, replaces it, stopping the old one; a scene change
doesn't, so a door's verb survives the change it causes.
-}
actionThreadsOwner : ActorId -> Zak.ThreadOwner
actionThreadsOwner id =
    "action:" ++ String.fromInt id


{-| A `Thread.with_input_off(body)` block: its body and what that starts. The
player's input is off while it has threads (`isInputLocked`).
-}
inputOffThreadsOwner : Zak.ThreadOwner
inputOffThreadsOwner =
    "input_off"


{-| A cutscene (`Cutscene.run`): its body, or its `on_skip` once
skipped, and what that starts. They stop when the cutscene ends or is
skipped (`Engine.Cutscene`).
-}
cutsceneThreadsOwner : Zak.ThreadOwner
cutsceneThreadsOwner =
    "cutscene"


{-| A conversation (`Yack.start`): its `Game.on_yack_started` handler and
what that starts. Ending the conversation stops them.
-}
yackThreadsOwner : Zak.ThreadOwner
yackThreadsOwner =
    "yack"


{-| Whether the player's input is off: a `Thread.with_input_off` block is
running.
Derived from its threads, not a stack the scripts push and pop, so it
comes back on when the block ends, even when its body fails (Zak drops a
failed thread).
-}
isInputLocked : World game -> Bool
isInputLocked =
    Zak.hasThreads inputOffThreadsOwner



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



-- CALLING ZAK


{-| Calls a Zak function: a verb, a scene's `exit`, an engine-called
global (`callGlobal`). What it does acts on the game at once, and what it
logs stays in the world, in order, for `Main` to show.

An error, including a wait outside a thread (a body that waits has to
wrap itself in `Thread.start`), is logged, and the world is otherwise
left as it was before the call: `Zak.call`'s `Err` carries no world.

-}
call : Value -> List Value -> World game -> World game
call fnValue args world =
    case Zak.call fnValue args world of
        Ok ( _, called ) ->
            called

        Err error ->
            logError (Zak.errorToString "" error) world


{-| `call` on a global function, looked up by `name`: the engine-called
`_on_*` entry points of `Shared/SystemHelpers.zak` (`_on_object_clicked`,
`_on_verb_chosen`). A missing global is logged as an
error (e.g. `SystemHelpers.zak` not included by `Boot.zak`), not a crash.
-}
callGlobal : String -> List Value -> World game -> World game
callGlobal name args world =
    case Zak.getGlobal name world of
        Just fnValue ->
            call fnValue args world

        Nothing ->
            logError ("Undefined Zak global: " ++ name) world


{-| `call`, as a thread owned by `owner` (`Zak.startThread`): the
function can wait, and the threads it starts are `owner`'s. An error
before the first wait is logged, and the world is left as it was.
-}
startThread : Zak.ThreadOwner -> Value -> List Value -> World game -> World game
startThread owner fnValue args world =
    case Zak.startThread owner fnValue args world of
        Ok ( _, started ) ->
            started

        Err error ->
            logError (Zak.errorToString "" error) world


{-| `startThread` on a global function, looked up by `name`, as
`callGlobal` does for `call`.
-}
startGlobalThread : Zak.ThreadOwner -> String -> List Value -> World game -> World game
startGlobalThread owner name args world =
    case Zak.getGlobal name world of
        Just fnValue ->
            startThread owner fnValue args world

        Nothing ->
            logError ("Undefined Zak global: " ++ name) world


{-| `startThread` on one of the game's handlers: a function it set in a
field of a table the engine gives it (`Engine.Natives.Game`), such as
`Game.on_entered_scene` or `Inventory.on_drop`. A handler the game didn't
set changes nothing: the game has nothing to do then.

The name is provisional, as are the engine's other ways of calling into
Zak, until they get one design.

-}
startHandler : Zak.ThreadOwner -> String -> String -> List Value -> World game -> World game
startHandler owner tableName fieldName args world =
    case handler tableName fieldName world of
        Just fnValue ->
            startThread owner fnValue args world

        Nothing ->
            world


{-| The game's handler at `tableName.fieldName`, if it set one: for a
native that starts it as a thread and waits for it (`Yack.start`).
-}
handler : String -> String -> World game -> Maybe Value
handler tableName fieldName world =
    Zak.getGlobal tableName world
        |> Maybe.andThen (\table -> Zak.getField fieldName table world)


logError : String -> World game -> World game
logError =
    Zak.log LogError


{-| Calls a Zak global and hands back its **return value**, which `call`
and `callGlobal` throw away: for queries like `Shared/SystemHelpers.zak`'s
`_create_hover_name`, whose answer is a string. The caller decides what to keep of the returned world;
for hover, only the logs it queued.

Callers don't stamp live state first: queries like hover run on every
mouse move and only read script-owned fields (`name`, `verb_*`,
`*_desc`), so the stamping would be pure cost.

-}
queryGlobal : String -> List Value -> World game -> Result String ( Value, World game )
queryGlobal name args world =
    case Zak.getGlobal name world of
        Just fnValue ->
            Zak.call fnValue args world
                |> Result.mapError (\error -> "Zak error in " ++ name ++ ": " ++ Zak.errorToString "" error)

        Nothing ->
            Err ("Undefined Zak global: " ++ name)


{-| `queryGlobal` on one of the game's handlers, such as `Inventory.view`
(see `startHandler`). `Nothing` when the game didn't set it: it doesn't
have that part (no `Inventory.view`, no inventory row), which isn't an
error. Something there that isn't a function is an `Err`, as an error
inside the call is.
-}
queryField : String -> String -> List Value -> World game -> Maybe (Result String ( Value, World game ))
queryField tableName fieldName args world =
    handler tableName fieldName world
        |> Maybe.map
            (\fnValue ->
                Zak.call fnValue args world
                    |> Result.mapError (\error -> "Zak error in " ++ tableName ++ "." ++ fieldName ++ ": " ++ Zak.errorToString "" error)
            )
