module Engine.Natives.Game exposing (natives)

{-| The tables the engine gives the game to fill in with its handlers,
the functions the engine calls when something happens:

  - `Game`, for what happens in the world (`Game.on_entered_scene`,
    `Game.on_actor_arrived`, ...). The engine puts `Game.time()`,
    `Game.is_input_off()` and `Game.save()` in it;
  - `Inventory`, for the inventory row (`Inventory.items`,
    `Inventory.on_drag`, `Inventory.on_drop`), empty;
  - `Input`, for the player pointing at things: the hover text, a click
    and the verb pop-up (`Input.on_hover`, `Input.on_click`,
    `Input.verb_menu`, `Input.on_verb_chosen`), empty.

The game adds its handlers as fields (`Game.on_entered_scene = fn(scene): ... end`).
A handler it doesn't set isn't called (`Engine.Callback`).

Defining a character or a scene is `Actor.define` and `Scene.define`
(`Engine.Natives.Actor`, `Engine.Natives.Scene`).

-}

import Engine.Game as Game exposing (Game)
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Game"
      , Zak.nativeTable
            [ ( "time", Zak.nativeFunction time )
            , ( "is_input_off", Zak.nativeFunction isInputOff )
            , ( "save", Zak.nativeFunction save )
            ]
      )
    , ( "Inventory", Zak.nativeTable [] )
    , ( "Input", Zak.nativeTable [] )
    ]


{-| `Game.time()`, DeloresDev's `gametime()`: the seconds the game has
been running, every frame's `dt` added up (`Game.gameTime`), the seconds
`Thread.wait_for` counts, so "`Game.time()` is past `t + 10`" and a
`Thread.wait_for(10)` started at `t` run out on the same frame. It starts
at 0, and a saved game brings it back (`Engine.SaveGame.SaveGame`).
-}
time : List Value -> World Game -> Result Problem ( Value, World Game )
time args world =
    case args of
        [] ->
            Ok ( Number (Zak.game world).gameTime, world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Game.is_input_off()`: whether the player's input is off
(`Engine.Game.isInputOff`), while a conversation, a cutscene or a
`Thread.with_input_off` block runs. DeloresDev's idles check
`inCutscene()`, `isYacking()` and `inputState() == INPUT_OFF` for this.
-}
isInputOff : List Value -> World Game -> Result Problem ( Value, World Game )
isInputOff args world =
    case args of
        [] ->
            Ok ( Bool (Game.isInputOff world), world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Game.save()`: asks for a checkpoint, and returns at once. The engine
takes the save at the first moment it may (`Engine.Game.canSave`), so a
script can ask in the middle of a sequence that has the input off, and the
save has everything the sequence did. Asking again before then still
makes one save (`design/Save Games.md`).
-}
save : List Value -> World Game -> Result Problem ( Value, World Game )
save args world =
    case args of
        [] ->
            Ok ( Nil, Zak.updateGame (\game -> { game | saveRequested = True }) world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })
