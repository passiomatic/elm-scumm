module Engine.Boot exposing (attachBehaviors)

{-| Runs `src/Game/Boot.zak` once, at boot, and attaches the actors it
defines to the matching Elm `Actor` values -- the last missing piece of
"the Zak path": `Actor.zakDispatch`/`Verb.zakField`/`Engine.Actor`'s
natives have all been live and tested since earlier this session, but
nothing has ever actually populated a real actor's `zakBehavior` in the
running game until this module.

Deliberately a separate module from `Engine.Load` rather than an addition
to it: `Engine.Load`'s own doc is explicit that it "needs nothing from
`Zak.Interpreter` itself" -- it only ever reads state something else
already produced. This module *runs* a script
(`Zak.Interpreter.runIncremental`), a different, one-time boot-time
responsibility; keeping it separate preserves `Engine.Load`'s existing
purity boundary instead of blurring it.
-}

import Actor
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId)
import Engine.Load as Load
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env(..), State)


{-| `src/Game/Boot.zak`'s own functional content (its `let`s, not its
header commentary -- comments don't change interpreter behavior, so
they're not duplicated here). Keep this in sync by hand with that file
until the real per-file HTTP loader (`design/Engine Implementation.md`'s
"Web loading strategy") replaces this entirely -- a deliberate, temporary
duplication, not an oversight: the smallest possible slice that proves
parse/run/harvest/attach/dispatch actually fires in the live game,
without also building a fetch pipeline.
-}
source : String
source =
    """
    let Hero = define_actor("$Hero", {})

    let Sheriff = define_actor("Sheriff", {
        verb_talkto = function(self):
            Thread.start(function():
                Actor.say_line("Busy day, uh?", Hero)
                Thread.wait_for(1.4)
                Actor.say_line("Get lost. We don't like strangers here.", self)
            end)
            return nil
        end
    })
    """


{-| Runs `source` once against the given world (`env`/`state`, as returned
by `Zak.Interpreter.initialWorld` and threaded through every
`runIncremental` call since), then attaches each defined actor's Zak
table to the matching Elm `Actor` (by id) via `Actor.setZakBehavior`.

No `return`-ed manifest needed: every top-level `let` `source` (or any
other file run against the same `env`/`state`) writes lands in the one
heap-backed frame `env` points to (`Env frameId _`) -- reading
`state.heap` at that id back out, after running, gives every top-level
name defined so far, filtered down to real actor tables via the
already-existing `Engine.Load.actorId`.

An id `source` defines with no matching Elm actor, or an actor with no
matching Zak definition, is left exactly as it was -- same "structural
presence, no hard error" precedent `Engine.Load.toWorldChange` already
follows for effects.
-}
attachBehaviors : Env -> State -> Dict ActorId Actor -> Result Interpreter.Error ( Dict ActorId Actor, State )
attachBehaviors env state actors =
    Interpreter.runIncremental env state source
        |> Result.map
            (\( _, state1 ) ->
                case env of
                    Env frameId _ ->
                        let
                            worldFrame =
                                Dict.get frameId state1.heap |> Maybe.withDefault Dict.empty

                            newActors =
                                Dict.foldl
                                    (\_ value acc ->
                                        case Load.actorId state1 value of
                                            Just id ->
                                                Dict.update id (Maybe.map (Actor.setZakBehavior value)) acc

                                            Nothing ->
                                                acc
                                    )
                                    actors
                                    worldFrame
                        in
                        ( newActors, state1 )
            )
