module Engine.Callback exposing (Callback(..), find, query, run)

{-| The functions the engine calls in the game's scripts: DeloresDev's
callbacks. Two kinds:

  - **Handlers**, the functions the game sets in the tables the engine
    gives it (`Engine.Natives.Game`): `Game.on_entered_scene`,
    `Input.on_click`, `Inventory.items`.
  - **Hooks**, the functions in a scene's or a trigger's own table: a
    scene's `enter` and `exit`, a trigger's `trigger_enter` and
    `trigger_leave`.

Every one of them is optional: a callback the game didn't set isn't
called, and that's not an error. The engine calls one in two ways, as the
guide tells them apart: an event runs (`run`), a query gives an answer
(`query`).

@docs Callback, find, query, run

-}

import Zak exposing (Effect(..), LogLevel(..), Value, World)


{-| A callback, by where the engine finds it: a field of one of its own
tables, `Input "on_click"` for `Input.on_click`, or a field of a table it
holds, `Hook scene "enter"`. A hook gets no `self` of its own: as any
function in a Zak table, it gets the table among its arguments.
-}
type Callback
    = Game String
    | Input String
    | Inventory String
    | Hook Value String


{-| The function itself, if the game set it: for a caller that needs to
start the thread itself, to wait for it (`Yack.start`).
-}
find : Callback -> World game -> Maybe Value
find callback world =
    case callback of
        Game field ->
            handler "Game" field world

        Input field ->
            handler "Input" field world

        Inventory field ->
            handler "Inventory" field world

        Hook table field ->
            Zak.getField field table world


handler : String -> String -> World game -> Maybe Value
handler tableName field world =
    Zak.getGlobal tableName world
        |> Maybe.andThen (\table -> Zak.getField field table world)


{-| An event: runs the callback as a thread `owner` owns, so it can wait,
and what it starts is `owner`'s too. What it does acts on the game at
once. A callback the game didn't set changes nothing. An error before its
first wait is logged, and the world is otherwise left as it was.
-}
run : Zak.ThreadOwner -> Callback -> List Value -> World game -> World game
run owner callback args world =
    case find callback world of
        Just function ->
            case Zak.startThread owner function args world of
                Ok ( _, started ) ->
                    started

                Err error ->
                    Zak.log LogError (Zak.errorToString "" error) world

        Nothing ->
            world


{-| A query: calls the callback for its answer, which `read` turns into
Elm data, as a JSON decoder does: the answer can be a table the call
made, and only the world the call left has it. The world comes back as it
was, apart from what the call logged, so a `Debug.log` in it still
reaches the console.

`Nothing` when the game didn't set it, when `read` finds no answer in
what it returned, or when it failed: the error is logged, and something
there that isn't a function is one.

-}
query : (Value -> World game -> Maybe answer) -> Callback -> List Value -> World game -> ( Maybe answer, World game )
query read callback args world =
    case find callback world of
        Just function ->
            case Zak.call function args world of
                Ok ( value, called ) ->
                    ( read value called, keepLogs called world )

                Err error ->
                    ( Nothing, Zak.log LogError ("Zak error in " ++ name callback ++ ": " ++ Zak.errorToString "" error) world )

        Nothing ->
            ( Nothing, world )


{-| `world`, with what `called` logged after it.
-}
keepLogs : World game -> World game -> World game
keepLogs called world =
    let
        ( before, _ ) =
            Zak.takeEffects world

        ( after, _ ) =
            Zak.takeEffects called
    in
    List.drop (List.length before) after
        |> List.foldl
            (\effect logging ->
                case effect of
                    Log level message ->
                        Zak.log level message logging

                    Effect _ _ ->
                        logging
            )
            world


{-| The callback as the game writes it, for error messages.
-}
name : Callback -> String
name callback =
    case callback of
        Game field ->
            "Game." ++ field

        Input field ->
            "Input." ++ field

        Inventory field ->
            "Inventory." ++ field

        Hook _ field ->
            field
