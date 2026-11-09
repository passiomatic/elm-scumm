module Engine.Cutscene exposing
    ( Cutscene, Host
    , start, skip, skipByPlayer, setSkippable, settle, isRunning
    , cutsceneThreadsOwner
    )

{-| The game's cutscene (`Game.cutscene`), DeloresDev's `cutscene(body,
override)`: a sequence the player watches, input off, that the player can
skip with ESC when it has an `on_skip` (`design/Cutscene.md`).
`Engine.Natives.Cutscene` gives scripts `Cutscene.run`, `Cutscene.skip`,
`Cutscene.set_skippable` and `Cutscene.is_running`; `Main` skips on ESC
(`skipByPlayer`) and ends the cutscene once its thread has (`settle`),
every frame.

Its body runs as a thread of `cutsceneThreadsOwner`. The cutscene
lasts as long as that one thread, as TWP's does (`thread.cpp:210-297`):
when it ends, the threads it started are stopped. Skipping stops them all
and runs `on_skip` under the same owner, and the cutscene then lasts as
long as `on_skip`. It works on any `World game`: what it needs from the
game comes through a `Host` (`Game.cutsceneHost`).

@docs Cutscene, Host
@docs start, skip, skipByPlayer, setSkippable, settle, isRunning
@docs cutsceneThreadsOwner

-}

import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


{-| A running cutscene: the thread it lasts as long as, its body's or,
once skipped, `on_skip`'s, the `on_skip` it hasn't run yet, and whether
the player may skip it (`setSkippable`). With no `on_skip`, it can't be
skipped, as in TWP (`twp.cpp:2092-2100`): there was none, or it's already
running.

The cutscene is stored before its thread starts, with `thread` at `Nil`
until the thread reaches its first wait, so the code before that already
sees it running, and a skip there isn't undone (`startUnder`).

-}
type Cutscene
    = Cutscene { thread : Value, onSkip : Maybe Value, skippable : Bool }


{-| What a cutscene needs from the game it runs in: where its `Maybe
Cutscene` is (`get`, `set`), whether a conversation is running
(`isYacking`), and, for skipping, how to end one (`stopYack`) and to make
everyone stop talking (`shutUpEveryone`).
`Game.cutsceneHost` is the one for `Engine.Game`.
-}
type alias Host game =
    { get : game -> Maybe Cutscene
    , set : Maybe Cutscene -> game -> game
    , isYacking : game -> Bool
    , stopYack : World game -> World game
    , shutUpEveryone : game -> game
    }


{-| Whether a cutscene is running.
-}
isRunning : Maybe Cutscene -> Bool
isRunning cutscene =
    case cutscene of
        Just _ ->
            True

        Nothing ->
            False


{-| A cutscene (`Cutscene.run`): its body, or its `on_skip` once
skipped, and what that starts. They stop when the cutscene ends or is
skipped.
-}
cutsceneThreadsOwner : Zak.ThreadOwner
cutsceneThreadsOwner =
    "cutscene"


{-| Starts a cutscene: `body` as a thread of `cutsceneThreadsOwner`,
skipped with `onSkip`, if given. It doesn't wait: `Cutscene.run`'s caller
waits while it `isRunning`.

Starting one while a cutscene runs is an error: TWP has a single slot,
which a second one overwrites. So is starting one during a conversation,
which DeloresDev ends instead (`cutscenes.html`), not needed so far. An
error in `body` before its first wait is `start`'s, and no cutscene starts.

-}
start : Host game -> Value -> Maybe Value -> World game -> Result Problem (World game)
start host body onSkip world =
    let
        game =
            Zak.game world
    in
    if isRunning (host.get game) then
        Err (Problem "a cutscene is already running")

    else if host.isYacking game then
        Err (Problem "a cutscene can't start during a conversation")

    else
        startUnder host body onSkip world
            |> Result.mapError Zak.errorProblem


{-| Skips the running cutscene, ESC or `Cutscene.skip()`, DeloresDev's
`cutsceneDoOverride()`: ends a running conversation, as DeloresDev's
`_overrideCutscene` does, stops the cutscene's threads, silences everyone,
so a line the body started doesn't play on over what `on_skip` says, and
starts its `on_skip` under the same owner. At once, not on the next frame: a thread
that called it, such as the body, carries on to its next wait and ends
there (`Zak.stopThreads`).

A cutscene with no `on_skip` left, or no cutscene, does nothing. An error
in `on_skip` before its first wait is logged, and the cutscene ends.

-}
skip : Host game -> World game -> World game
skip host world =
    case host.get (Zak.game world) of
        Just (Cutscene { onSkip }) ->
            case onSkip of
                Just fn ->
                    let
                        stopped =
                            world
                                |> (if host.isYacking (Zak.game world) then
                                        host.stopYack

                                    else
                                        identity
                                   )
                                |> Zak.stopThreads cutsceneThreadsOwner
                                |> Zak.updateGame host.shutUpEveryone
                    in
                    case startUnder host fn Nothing stopped of
                        Ok started ->
                            started

                        Err error ->
                            stopped
                                |> Zak.updateGame (host.set Nothing)
                                |> Zak.log LogError (Zak.errorToString "" error)

                Nothing ->
                    world

        Nothing ->
            world


{-| Skips the running cutscene for the player, on ESC: `skip`, unless a
script made it unskippable (`setSkippable`), as DeloresDev's ESC handler
asks `cutsceneCanOverride()` first.
-}
skipByPlayer : Host game -> World game -> World game
skipByPlayer host world =
    case host.get (Zak.game world) of
        Just (Cutscene { skippable }) ->
            if skippable then
                skip host world

            else
                world

        Nothing ->
            world


{-| Whether the player may skip the running cutscene (`skipByPlayer`),
DeloresDev's `cutsceneCanOverride(state)`: the opening turns it off once
Delores is in the Nickel, where `on_skip` would only replay what's on
screen. `skip` itself doesn't ask, as `cutsceneDoOverride()` doesn't. Each
cutscene starts skippable. An error with no cutscene running.
-}
setSkippable : Host game -> Bool -> World game -> Result Problem (World game)
setSkippable host skippable world =
    case host.get (Zak.game world) of
        Just (Cutscene cutscene) ->
            Ok (Zak.updateGame (host.set (Just (Cutscene { cutscene | skippable = skippable }))) world)

        Nothing ->
            Err (Problem "no cutscene is running")


{-| Stores the cutscene, skipped with `onSkip`, then starts `fn` as its
thread, which runs up to its first wait, and fills in that thread. Unless
`fn` has replaced the cutscene by then: skipped it, so its `on_skip`'s
thread is the one, or failed in `on_skip`, which ended it.
-}
startUnder : Host game -> Value -> Maybe Value -> World game -> Result Zak.Error (World game)
startUnder host fn onSkip world =
    let
        fillThread thread started =
            case host.get (Zak.game started) of
                Just (Cutscene cutscene) ->
                    if cutscene.thread == Nil then
                        Zak.updateGame (host.set (Just (Cutscene { cutscene | thread = thread }))) started

                    else
                        started

                Nothing ->
                    started
    in
    world
        |> Zak.updateGame (host.set (Just (Cutscene { thread = Nil, onSkip = onSkip, skippable = True })))
        |> Zak.startThread cutsceneThreadsOwner fn []
        |> Result.map (\( thread, started ) -> fillThread thread started)


{-| Ends the cutscene once its thread has, the body's or `on_skip`'s,
stopping whatever else it left running. Every frame, before the threads
run (`Zak.tick`), so `Cutscene.run`'s caller carries on that frame. A
thread that failed has ended too, so a failing body can't leave input
off.
-}
settle : Host game -> World game -> World game
settle host world =
    case host.get (Zak.game world) of
        Just (Cutscene { thread }) ->
            if Zak.isThreadRunning thread world then
                world

            else
                world
                    |> Zak.stopThreads cutsceneThreadsOwner
                    |> Zak.updateGame (host.set Nothing)

        Nothing ->
            world
