module Engine.Natives.System exposing (natives)

{-| The engine's global natives, as TWP's `syslib.cpp`: `time()`.

Defining a character or a scene is `Actor.define` and `Scene.define`
(`Engine.Natives.Actor`, `Engine.Natives.Scene`).

-}

import Engine.Game exposing (Game)
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "time", Zak.nativeFunction time )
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
