module Engine.Natives.Cutscene exposing (natives)

{-| The script side of cutscenes: `Cutscene.run`, `Cutscene.skip`,
`Cutscene.set_skippable` and `Cutscene.is_running`, DeloresDev's
`cutscene`, `cutsceneDoOverride`, `cutsceneCanOverride` and `inCutscene`. The cutscene itself is `Engine.Cutscene`
(`design/Cutscene.md`).
-}

import Engine.Cutscene as Cutscene
import Engine.Game as Game exposing (Game)
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Cutscene"
      , Zak.nativeTable
            [ ( "run", Zak.nativeWaitingFunction run )
            , ( "skip", Zak.nativeFunction skip )
            , ( "set_skippable", Zak.nativeFunction setSkippable )
            , ( "is_running", Zak.nativeFunction isRunning )
            ]
      )
    ]


{-| `Cutscene.run(body)` or `Cutscene.run(body, on_skip)`, DeloresDev's
`cutscene(body, override)`: runs `body` as a cutscene, input off and the
inventory hidden, and waits until it's over. ESC or `Cutscene.skip()`
stops it and runs `on_skip`; without one, it can't be skipped
(`Cutscene.start`). The caller has to be a thread, as every script entry
point is, and carries on a frame after the cutscene ends at the earliest.
-}
run : List Value -> World Game -> Result Problem ( World Game -> Bool, World Game )
run args world =
    let
        started body onSkip =
            Cutscene.start Game.cutsceneHost body onSkip world
                |> Result.map (Tuple.pair (\w -> Cutscene.isRunning (Zak.game w).cutscene))
    in
    case args of
        [ body ] ->
            started body Nothing

        [ body, Nil ] ->
            started body Nothing

        [ body, (Function _) as onSkip ] ->
            started body (Just onSkip)

        [ _, other ] ->
            Err (TypeError { expected = "a function, or nil", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Cutscene.skip()`, DeloresDev's `cutsceneDoOverride()`: skips the
running cutscene, as ESC does (`Cutscene.skip`). Called at the end of a
body, it runs the `on_skip` cleanup whether or not the player skipped, as
DeloresDev's Diner dance does.
-}
skip : List Value -> World Game -> Result Problem ( Value, World Game )
skip args world =
    case args of
        [] ->
            Ok ( Nil, Cutscene.skip Game.cutsceneHost world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Cutscene.set_skippable(skippable)`, DeloresDev's
`cutsceneCanOverride(state)`: whether ESC skips the running cutscene
(`Cutscene.setSkippable`). `Cutscene.skip()` skips it either way. It's
the running cutscene's own, so a body that's never skippable says so on
its first line.
-}
setSkippable : List Value -> World Game -> Result Problem ( Value, World Game )
setSkippable args world =
    case args of
        [ Bool skippable ] ->
            Cutscene.setSkippable Game.cutsceneHost skippable world
                |> Result.map (Tuple.pair Nil)

        [ other ] ->
            Err (TypeError { expected = "a bool", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Cutscene.is_running()`, DeloresDev's `inCutscene()`: whether a
cutscene is running, `on_skip` included.
-}
isRunning : List Value -> World Game -> Result Problem ( Value, World Game )
isRunning args world =
    case args of
        [] ->
            Ok ( Bool (Cutscene.isRunning (Zak.game world).cutscene), world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })
