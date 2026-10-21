module Engine exposing
    ( ActorId
    , SceneId
    , WorldChange(..)
    , actorId
    , buildPointTable
    , buildRectTable
    , call
    , callGlobal
    , currentActorId
    , firstCharacterId
    , firstObjectId
    , firstSceneId
    , idValue
    , isCharacter
    , isObject
    , actionThreadsOwner
    , gameThreadsOwner
    , inputOffThreadsOwner
    , isInputLocked
    , sceneThreadsOwner
    , startGlobalThread
    , startThread
    , queryGlobal
    , queryField
    , reservedGlobal
    , sceneId
    , toWorldChange
    )

{-| Where the engine meets Zak: the ids it stamps on Zak tables
(`ActorId`, `SceneId`, read back with `actorId`/`sceneId`), the reserved
globals, the tables the engine writes live state into
(`buildPointTable`), the effects natives queue, turned into `WorldChange`s
(`toWorldChange`), and calling into Zak (`call`, `callGlobal`,
`queryGlobal`). Every engine module can import it: it imports none of
them but `Direction`, `Rect` and `SceneFx`. The actors and scenes
themselves are `Engine.Actor` and `Engine.Scene`.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Color exposing (Color)
import Color.Extra
import Engine.Curve as Curve exposing (Curve)
import Engine.Direction as Direction exposing (Direction)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Rect exposing (Rect)
import Zak exposing (Effect(..), LogLevel, Problem(..), Value(..), World)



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


{-| Characters (`define_actor`, allocated by `_create_actor`): 1000–2999.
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
object's (stamped by `_create_actor` and `define_scene`). Leading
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


{-| The selected actor (`_current_actor`, set by `Actor.select` with
`Zak.setGlobal`), or `Nothing` before anything is selected.
-}
currentActorId : World game -> Maybe ActorId
currentActorId world =
    Zak.getGlobal "_current_actor" world
        |> Maybe.andThen (actorId world)


{-| A native giving back the reserved global `name` (`_current_actor`,
`_current_scene`), which the game sets with `Zak.setGlobal`. Before
anything sets it, it fails with `UndefinedName`, like any other
undefined name. An Elm native rather than a `Zak.nativeExpression`: a
native expression only sees natives, not the globals the game sets.
-}
reservedGlobal : String -> List Value -> World game -> Result Problem ( Value, World game )
reservedGlobal name args world =
    case args of
        [] ->
            case Zak.getGlobal name world of
                Just value ->
                    Ok ( value, world )

                Nothing ->
                    Err (UndefinedName name)

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })



-- TABLES


{-| `existing` with `{ x, y }` written into it, or a new table when
`existing` isn't a table yet: the field a live-state stamp writes every
frame (`Engine.Actor.stampActor`'s `_position`).

Reusing `existing` in place is deliberate: Zak has no garbage collection,
so a fresh table on every stamp would leak one heap entry per field per
actor per frame, forever. The flip side is that a script holding on to
the table (`let p = Actor.position(actor)`) sees it change under it as the
engine stamps it again; it copies `x` and `y` out to keep a snapshot.
-}
buildPointTable : Value -> Vec2 -> World game -> ( Value, World game )
buildPointTable existing point world =
    buildTable existing [ ( "x", Number point.x ), ( "y", Number point.y ) ] world


{-| `buildPointTable` for a rectangle: `{ x, y, width, height }`.
-}
buildRectTable : Value -> Rect -> World game -> ( Value, World game )
buildRectTable existing rect world =
    buildTable existing [ ( "x", Number rect.x ), ( "y", Number rect.y ), ( "width", Number rect.width ), ( "height", Number rect.height ) ] world


{-| `existing` with `fields` written into it, or a new table with them
when `existing` isn't a table yet.
-}
buildTable : Value -> List ( String, Value ) -> World game -> ( Value, World game )
buildTable existing fields world =
    case existing of
        Table _ ->
            ( existing
            , List.foldl (\( name, value ) -> Zak.setField name value existing) world fields
            )

        _ ->
            Zak.newTable fields world



-- WORLD


{-| A rendering or world change triggered by actor verb logic.
-}
type WorldChange
    = ActorSay ActorId String (List String)
    | ActorWalkToPosition ActorId Vec2 (Maybe Direction)
    | ActorWalkToObject ActorId ActorId
    | ActorSetDirection ActorId Direction
    | ActorLockFacing ActorId (Maybe Direction)
    | ActorPlayAnimation ActorId String Bool
    | ActorSetState ActorId String Bool
    | SceneEnterFrom ActorId ActorId
    | CreateActor ActorId String Value
    | SelectActor ActorId
    | ActorPlaceAtPosition ActorId SceneId Vec2 (Maybe Direction)
    | ActorPlaceAtObject ActorId SceneId ActorId
    | ActorSetCostume ActorId String
    | ActorSetUsePosition ActorId ActorId
    | ActorStopWalking ActorId
    | ActorWalkForward ActorId Float
    | ActorSetHotspot ActorId Rect
    | ActorSetLayerVisible ActorId String Bool
    | ActorSetIgnoresWalkboxes ActorId Bool
    | ActorSetInteractive ActorId Bool
    | ActorSetVisible ActorId Bool
    | ActorSetOffset ActorId Vec2 Float Curve
    | TriggerDisabled ActorId
    | SceneSetAmbientLight SceneId Color
    | SceneEnableLight SceneId Int Bool
    | SceneSetLayerVisible SceneId Int Bool
    | SceneSetWalkboxVisible SceneId String Bool
    | ScriptError String
    | ScriptLog LogLevel String
    | StartFx SceneFx
    | SilenceAllActors
    | SoundPlay { handle : Int, event : String, global : Bool, attachedTo : Maybe ActorId }
    | SoundStop Int
    | SoundFinish Int


{-| The `WorldChange` an `Effect` describes, once taken out of the world
(`Zak.takeEffects`): a native's effect (`Zak.emitEffect`, from
`Engine.Actor`/`Engine.Scene`/`Engine.Natives`) by its name and
arguments, or a script's `Debug.log*` line as a `ScriptLog`, so it reaches
the console in order with everything else the script asked for.

`Nothing` for an effect this game doesn't recognize (wrong name or
argument shape) rather than an error: by now it's inert data, with no
script left running to raise a `Problem` against.

Nothing here blocks: starting a walk or a line is fire-and-continue, as
in TWP's own natives. A script that wants to wait uses `Thread.wait_for`
with an `is_walking`/`is_talking` poll.
-}
toWorldChange : Effect -> Maybe WorldChange
toWorldChange effect =
    case effect of
        Log level message ->
            Just (ScriptLog level message)

        Effect effectName args ->
            hostChange effectName args


{-| `toWorldChange` for an effect one of this game's own natives queued:
its name and `args`.
-}
hostChange : String -> List Value -> Maybe WorldChange
hostChange effectName args =
    case ( effectName, args ) of
        ( "say_line", (Number id) :: (String text) :: queued ) ->
            Maybe.map (ActorSay (round id) text) (strings queued)

        ( "walk_to_position", [ Number id, Number x, Number y ] ) ->
            Just (ActorWalkToPosition (round id) (Vector2.vec2 x y) Nothing)

        ( "walk_to_position", [ Number id, Number x, Number y, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorWalkToPosition (round id) (Vector2.vec2 x y))

        ( "walk_to_object", [ Number id, Number targetId ] ) ->
            Just (ActorWalkToObject (round id) (round targetId))

        ( "shut_up", [] ) ->
            Just SilenceAllActors

        ( "play_animation", [ Number id, String name, Bool loop ] ) ->
            Just (ActorPlayAnimation (round id) name loop)

        ( "set_state", [ Number id, String state, Bool instant ] ) ->
            Just (ActorSetState (round id) state instant)

        ( "create_actor", [ Number id, String name, table ] ) ->
            Just (CreateActor (round id) name table)

        ( "select_actor", [ Number id ] ) ->
            Just (SelectActor (round id))

        ( "place_at_position", [ Number subjectId, Number destinationId, Number x, Number y ] ) ->
            Just (ActorPlaceAtPosition (round subjectId) (round destinationId) (Vector2.vec2 x y) Nothing)

        ( "place_at_object", [ Number subjectId, Number destinationId, Number targetId ] ) ->
            Just (ActorPlaceAtObject (round subjectId) (round destinationId) (round targetId))

        ( "set_costume", [ Number id, String name ] ) ->
            Just (ActorSetCostume (round id) name)

        ( "lock_facing", [ Number id, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorLockFacing (round id))

        ( "unlock_facing", [ Number id ] ) ->
            Just (ActorLockFacing (round id) Nothing)

        ( "face", [ Number id, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetDirection (round id))

        ( "use_position", [ Number id, Number targetId ] ) ->
            Just (ActorSetUsePosition (round id) (round targetId))

        ( "stop_walking", [ Number id ] ) ->
            Just (ActorStopWalking (round id))

        ( "walk_forward", [ Number id, Number distance ] ) ->
            Just (ActorWalkForward (round id) distance)

        ( "set_hotspot", [ Number id, Number x1, Number y1, Number x2, Number y2 ] ) ->
            Just (ActorSetHotspot (round id) { x = x1, y = y1, width = x2 - x1, height = y2 - y1 })

        ( "set_layer_visible", [ Number id, String layer, Bool visible ] ) ->
            Just (ActorSetLayerVisible (round id) layer visible)

        ( "set_ignores_walkboxes", [ Number id, Bool ignoresWalkboxes ] ) ->
            Just (ActorSetIgnoresWalkboxes (round id) ignoresWalkboxes)

        ( "set_interactive", [ Number id, Bool interactive ] ) ->
            Just (ActorSetInteractive (round id) interactive)

        ( "set_visible", [ Number id, Bool visible ] ) ->
            Just (ActorSetVisible (round id) visible)

        ( "set_offset", [ Number id, Number x, Number y, Number time, String curveName ] ) ->
            Curve.fromName curveName |> Maybe.map (ActorSetOffset (round id) (Vector2.vec2 x y) time)

        ( "disable_trigger", [ Number id ] ) ->
            Just (TriggerDisabled (round id))

        ( "set_ambient_light", [ Number id, String color ] ) ->
            Color.Extra.parse color |> Maybe.map (SceneSetAmbientLight (round id))

        ( "enable_light", [ Number id, Number lightId, Bool on ] ) ->
            Just (SceneEnableLight (round id) (round lightId) on)

        ( "set_scene_layer_visible", [ Number id, Number layer, Bool visible ] ) ->
            Just (SceneSetLayerVisible (round id) (round layer) visible)

        ( "set_scene_walkbox_visible", [ Number id, String name, Bool visible ] ) ->
            Just (SceneSetWalkboxVisible (round id) name visible)

        ( "enter_scene", [ Number subjectId, Number doorId ] ) ->
            Just (SceneEnterFrom (round subjectId) (round doorId))

        ( "start_fx", [ String name, Number time ] ) ->
            SceneFx.fromName name time |> Maybe.map StartFx

        ( "flash", [ String color, Number time ] ) ->
            Color.Extra.parse color |> Maybe.map (\parsed -> StartFx (SceneFx.flash parsed time))

        ( "sound_play", [ Number handle, String event, Bool global, Number actor ] ) ->
            Just (SoundPlay { handle = round handle, event = event, global = global, attachedTo = Just (round actor) })

        ( "sound_play", [ Number handle, String event, Bool global, Nil ] ) ->
            Just (SoundPlay { handle = round handle, event = event, global = global, attachedTo = Nothing })

        ( "sound_stop", [ Number handle ] ) ->
            Just (SoundStop (round handle))

        ( "sound_finish", [ Number handle ] ) ->
            Just (SoundFinish (round handle))
        _ ->
            Nothing


{-| `Just` the texts if every value is a string.
-}
strings : List Value -> Maybe (List String)
strings values =
    List.foldr
        (\value result ->
            case value of
                String text ->
                    Maybe.map ((::) text) result

                _ ->
                    Nothing
        )
        (Just [])
        values



-- CALLING ZAK


{-| Calls a Zak function and drains the effects it queued right away, as
`WorldChange`s: a verb, a scene's `enter`/`exit`, an engine-called global
(`callGlobal`). Right away, not on the next `Zak.tick`, so a click's
effect shows on the click that caused it.

An error, including a wait outside a thread (a body that waits has to
wrap itself in `Thread.start`), becomes a `ScriptError`, and the world
is left as it was before the call: `Zak.call`'s `Err` carries no world,
so the effects queued before the failure are lost too.
-}
call : Value -> List Value -> World game -> ( List WorldChange, World game )
call fnValue args world =
    case Zak.call fnValue args world of
        Ok ( _, world1 ) ->
            let
                ( effects, world2 ) =
                    Zak.takeEffects world1
            in
            ( List.filterMap toWorldChange effects, world2 )

        Err error ->
            ( [ ScriptError (Zak.errorToString "" error) ], world )


{-| `call` on a global function, looked up by `name`: the engine-called
`_on_*` entry points of `Game/SystemHelpers.zak` (`_on_object_clicked`,
`_on_actor_arrived`, `_on_trigger`, ...). A missing global becomes a
`ScriptError` (e.g. `SystemHelpers.zak` not included by `Boot.zak`),
not a crash.

It doesn't stamp anything first: a caller whose script reads live actor
or scene state (`_position`, `Scene.current()`) runs
`Actor.refreshLiveState` and `Scene.stampCurrent` before it, as
`Main` does.
-}
callGlobal : String -> List Value -> World game -> ( List WorldChange, World game )
callGlobal name args world =
    case Zak.getGlobal name world of
        Just fnValue ->
            call fnValue args world

        Nothing ->
            ( [ ScriptError ("Undefined Zak global: " ++ name) ], world )


{-| `call`, as a thread owned by `owner` (`Zak.startThread`): the
function can wait, and the threads it starts are `owner`'s. What it
queues before its first wait comes back right away, as `WorldChange`s;
what it queues later, `Main`'s `tickZak` drains. An error before the first
wait becomes a `ScriptError`, and the world is left as it was.
-}
startThread : Zak.ThreadOwner -> Value -> List Value -> World game -> ( List WorldChange, World game )
startThread owner fnValue args world =
    case Zak.startThread owner fnValue args world of
        Ok ( _, world1 ) ->
            let
                ( effects, world2 ) =
                    Zak.takeEffects world1
            in
            ( List.filterMap toWorldChange effects, world2 )

        Err error ->
            ( [ ScriptError (Zak.errorToString "" error) ], world )


{-| `startThread` on a global function, looked up by `name`, as
`callGlobal` does for `call`.
-}
startGlobalThread : Zak.ThreadOwner -> String -> List Value -> World game -> ( List WorldChange, World game )
startGlobalThread owner name args world =
    case Zak.getGlobal name world of
        Just fnValue ->
            startThread owner fnValue args world

        Nothing ->
            ( [ ScriptError ("Undefined Zak global: " ++ name) ], world )


{-| Calls a Zak global and hands back its **return value**, which `call`
and `callGlobal` throw away: for queries like `Game/SystemHelpers.zak`'s
`_create_hover_name`, whose answer is a string, not a batch of
`WorldChange`s. The caller decides what to keep of the returned world;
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


{-| `queryGlobal` on a function the game keeps in a field of one of its
global tables, such as `Inventory.view`. `Nothing` when there's no
global `tableName`: the game doesn't have that part (no `Inventory`, no
inventory row), which isn't an error. A table without the field, or with
something there that isn't a function, is an `Err`, as an error inside
the call is.
-}
queryField : String -> String -> List Value -> World game -> Maybe (Result String ( Value, World game ))
queryField tableName fieldName args world =
    let
        name =
            tableName ++ "." ++ fieldName
    in
    Zak.getGlobal tableName world
        |> Maybe.map
            (\table ->
                case Zak.getField fieldName table world of
                    Just fnValue ->
                        Zak.call fnValue args world
                            |> Result.mapError (\error -> "Zak error in " ++ name ++ ": " ++ Zak.errorToString "" error)

                    Nothing ->
                        Err ("Undefined Zak field: " ++ name)
            )
