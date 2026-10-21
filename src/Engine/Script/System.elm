module Engine.Script.System exposing (natives)

{-| The engine's global natives, as TWP's `syslib.cpp`: `time()`, and the
semi-private ones `Game/ActorHelpers.zak` and `Game/SystemHelpers.zak`
build on (`_create_actor`, `_attach_scene`, `_register_global`,
`_start_input_off`). A leading underscore marks a name scripts aren't
meant to call themselves: `define_actor`, `define_scene` and
`Thread.with_input_off` are the entry points.

A definition reaches the game the moment it's made, as TWP's
`createActor` and `defineRoom` do: a character is in the game as soon as
`define_actor` creates it, and a scene's objects are attached to their
tables as `define_scene` runs, so whatever the script does to them next
acts on the game.

-}

import Dict
import Engine exposing (ActorId, SceneId)
import Engine.Actor as Actor exposing (Actor)
import Engine.Animation as Animation
import Engine.Scene as Scene exposing (Scene)
import Engine.Script as Script exposing (Game)
import List.Zipper as Zipper exposing (Zipper)
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "_create_actor", Zak.nativeFunction createActor )
    , ( "_attach_scene", Zak.nativeFunction attachScene )
    , ( "_register_global", Zak.nativeFunction registerGlobal )

    -- The scene data `define_scene` reads its ids from. Empty by
    -- default (a world with no scenes loaded, as in the tests); the
    -- game seeds the real one over it (`Engine.Boot.seedScenes`).
    , ( "_scenes", Zak.nativeExpression "{}" )
    , ( "_start_input_off", Zak.nativeFunction startInputOff )
    , ( "time", Zak.nativeFunction time )
    ]


{-| `time()`, DeloresDev's `gametime()`: the seconds the game has been
running, every frame's `dt` added up (`Game.gameTime`), the seconds
`Thread.wait_for` counts, so "`time()` is past `t + 10`" and a
`Thread.wait_for(10)` started at `t` run out on the same frame. It starts
at 0 and, like DeloresDev's, isn't saved: it's the time since the game
was last started.
-}
time : List Value -> World Game -> Result Problem ( Value, World Game )
time args world =
    case args of
        [] ->
            Ok ( Number (Zak.game world).gameTime, world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `_start_input_off(body)`: starts `body` as a thread owned by
`Engine.inputOffThreadsOwner`, so the player's input is off while it runs
(`Engine.isInputLocked`), and gives back its id. `Thread.with_input_off`
(`Game/SystemHelpers.zak`) joins it.
-}
startInputOff : List Value -> World Game -> Result Problem ( Value, World Game )
startInputOff args world =
    case args of
        [ body ] ->
            Zak.startThread Engine.inputOffThreadsOwner body [] world
                |> Result.mapError Zak.errorProblem

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `_create_actor(name, table)`, TWP's `createActor`: puts a new
character in the game, with `table` as its own, stamps its id (`_id`) and
name (`_key`) on the table, and binds `name` as a global. `define_actor`
(`Game/ActorHelpers.zak`) calls it before anything else it does to the
character. Gives the table back.
-}
createActor : List Value -> World Game -> Result Problem ( Value, World Game )
createActor args world =
    case args of
        [ String name, (Table _) as table ] ->
            let
                id =
                    nextCharacterId (Zak.game world)
            in
            Ok
                ( table
                , world
                    |> Zak.setField "_id" (Engine.idValue id) table
                    |> Zak.setField "_key" (String name) table
                    |> Zak.setGlobal name table
                    |> Zak.updateGame (\game -> { game | actors = Dict.insert id (Actor.make id name |> Actor.setZakBehavior table) game.actors })
                )

        [ String _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Characters are numbered from `Engine.firstCharacterId`, in the order
they're defined, as TWP's `newActorId` numbers them: the one after the
last character in the game.
-}
nextCharacterId : Game -> ActorId
nextCharacterId game =
    Dict.keys game.actors
        |> List.filter Engine.isCharacter
        |> List.maximum
        |> Maybe.map ((+) 1)
        |> Maybe.withDefault Engine.firstCharacterId


{-| `_attach_scene(table)`, the engine's half of TWP's `defineRoom`: makes
`table` the scene's own (the scene with the table's `_id`), and each
object table among its fields (the ones `define_scene` stamped with this
scene's `_scene_id`) its object's own, in the state its `initial_state`
gives, with a warning when the object's art has no such animation.
-}
attachScene : List Value -> World Game -> Result Problem ( Value, World Game )
attachScene args world =
    case args of
        [ table ] ->
            Script.sceneArg world table
                |> Result.map (\sceneId -> ( Nil, attach sceneId table world ))

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


attach : SceneId -> Value -> World Game -> World Game
attach sceneId table world =
    let
        objects =
            Zak.fields table world
                |> Maybe.withDefault Dict.empty
                |> Dict.values
                |> List.filter (\value -> Zak.getField "_scene_id" value world == Just (Engine.idValue sceneId))

        attachObject value w =
            case Script.actorArg w value |> Result.toMaybe |> Maybe.andThen (\id -> Script.actor id (Zak.game w)) of
                Just actor ->
                    let
                        ( attached, warning ) =
                            actor
                                |> Actor.setZakBehavior value
                                |> initialState w value (Zak.game w).scenes
                    in
                    w
                        |> Zak.updateGame (\game -> { game | actors = Dict.insert attached.id attached game.actors })
                        |> (warning |> Maybe.map (Zak.log LogWarning) |> Maybe.withDefault identity)

                Nothing ->
                    w
    in
    List.foldl attachObject world objects
        |> Zak.updateGame
            (\game ->
                { game
                    | scenes =
                        Zipper.map
                            (\scene ->
                                if scene.id == sceneId then
                                    Scene.setZakBehavior table scene

                                else
                                    scene
                            )
                            game.scenes
                }
            )


{-| A definition's authored `initial_state = "..."`: the object starts in
that state instead of on its `"default"` animation, at rest
(`Engine.Animation.resting`): settled on its last frame, as
`Actor.set_state(obj, s, true)` leaves it, or looping when it's authored
to loop (the Diner's hot dogs). With a warning when its art has no such
animation (`Actor.stateWarning`).
-}
initialState : World Game -> Value -> Zipper Scene -> Actor -> ( Actor, Maybe String )
initialState world value scenes actor =
    case Zak.getField "initial_state" value world of
        Just (String name) ->
            let
                playback =
                    Animation.resting name (Actor.objectAnimations scenes actor)
                        |> Maybe.map .playback
                        |> Maybe.withDefault Animation.Settled
            in
            ( Actor.setState name playback actor
            , Actor.stateWarning scenes name actor |> Maybe.map (\warning -> "initial_state: " ++ warning)
            )

        _ ->
            ( actor, Nothing )


{-| `_register_global(name, table)`: binds `name` as a global, so a scene
`define_scene` defines inside a function is still reachable by its name
everywhere once that function returns. Gives the table back.
-}
registerGlobal : List Value -> World Game -> Result Problem ( Value, World Game )
registerGlobal args world =
    case args of
        [ String name, (Table _) as table ] ->
            Ok ( table, Zak.setGlobal name table world )

        [ String _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
