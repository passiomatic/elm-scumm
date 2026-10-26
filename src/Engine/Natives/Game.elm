module Engine.Natives.Game exposing (natives)

{-| The two tables the engine gives the game to fill in with its handlers,
the functions the engine calls when something happens:

  - `Game`, for what happens in the world (`Game.on_entered_scene`,
    `Game.on_actor_arrived`, ...). The engine puts `Game.time()` and
    `Game.is_input_off()` in it;
  - `Inventory`, for the inventory row (`Inventory.view`,
    `Inventory.on_drag`, `Inventory.on_drop`), empty.

The game adds its handlers as fields (`Game.on_entered_scene = function(scene): ... end`).
A handler it doesn't set isn't called (`Engine.startHandler`,
`Engine.queryField`).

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
            ]
      )
    , ( "Inventory", Zak.nativeTable [] )
    ]


{-| `Game.time()`, DeloresDev's `gametime()`: the seconds the game has
been running, every frame's `dt` added up (`Game.gameTime`), the seconds
`Thread.wait_for` counts, so "`Game.time()` is past `t + 10`" and a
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


{-| `Game.is_input_off()`: whether the player's input is off
(`Engine.Game.isInputOff`), while a `Thread.with_input_off` block or a
conversation runs. DeloresDev's idles check `inputState() == INPUT_OFF`
and `isYacking()` for this; its `inCutscene()` will count too once
cutscenes switch input off.
-}
isInputOff : List Value -> World Game -> Result Problem ( Value, World Game )
isInputOff args world =
    case args of
        [] ->
            Ok ( Bool (Game.isInputOff world), world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })
