module Engine.Actor exposing (natives)

{-| `Actor.say_line`/`Actor.shut_up`/`Actor.walk_to` — the verb-execution
natives `design/Engine Implementation.md`'s "Actor verb-execution natives"
section tentatively designed. A separate module from `Engine.Natives`
(`define_actor`/`define_scene`) on purpose: that module's own doc is
explicit those two must never be reachable from a runtime verb script,
enforced structurally by that dict never being merged into whatever
natives set a live game actually wires into `runIncremental` — putting
these three in the same dict would break that guarantee the moment this
module *is* wired in. Named to match the `Thread` ↔ `Zak.Thread` naming
precedent: this Elm module name mirrors the Zak-visible namespace
(`Actor.*`) it feeds, 1:1.

Unlike `define_actor`/`define_scene`, these *do* need a channel to an
already-running game — a verb calling `say_line` has to make an actor
really talk, not just build and return a table. That channel is
`Zak.Runtime.State.pendingEffects` (see that module's own `Effect` doc):
each native's entire job is appending one `Effect` and returning, still
fully pure, the same shape `Zak.Globals`' logging natives already use for
`pendingLogs`. Turning a queued `Effect` into a real `Engine.WorldChange`
is `Engine.Load.toWorldChange`'s job, and applying it to a live game is
`Main.elm`'s — never this module's.

Reuses `Engine.Load.readField`/`actorId` to pull plain data out of the
Zak tables a script passes in, rather than reinventing that decode step —
that module's own doc explicitly invites this ("added as something real
needs them").
-}

import Dict exposing (Dict)
import Engine.Load as Load
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.singleton "Actor"
        (NativeNamespace
            (Dict.fromList
                [ ( "say_line", NativeFunction sayLine )
                , ( "shut_up", NativeFunction shutUp )
                , ( "walk_to", NativeFunction walkTo )
                ]
            )
        )


{-| Appends one `Effect` to `state.pendingEffects` — the one place every
native below actually touches `State`, matching `Zak.Globals.logNative`'s
own inline-append style (no dedicated push abstraction for a handful of
call sites).
-}
pushEffect : String -> List Value -> State -> State
pushEffect name args state =
    { state | pendingEffects = state.pendingEffects ++ [ { name = name, args = args } ] }


{-| `Actor.say_line(text, actor)` — queues a `"say_line"` effect naming
`actor`'s id and `text`. `actor` must already be a table with an `id`
field (i.e. one `define_actor` produced) — `Engine.Load.actorId` is what
actually checks this; nothing here inspects the table's shape beyond
that one field. Operand first, `actor` last — matches `String.replace`'s
own argument-order precedent (`design/Zak Built-in Functions.md`).
-}
sayLine : State -> List Value -> Result RuntimeError ( Value, State )
sayLine state args =
    case args of
        [ VString text, actorValue ] ->
            case Load.actorId state actorValue of
                Just actorId ->
                    Ok ( VNil, pushEffect "say_line" [ VString actorId, VString text ] state )

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.shut_up()` — queues a `"shut_up"` effect with no arguments;
stops every actor talking, matching the reference engine's own no-arg
`sayLine()` overload (Zak has no optional arguments, so this got its own
function rather than trying to overload `say_line`'s arity).
-}
shutUp : State -> List Value -> Result RuntimeError ( Value, State )
shutUp state args =
    case args of
        [] ->
            Ok ( VNil, pushEffect "shut_up" [] state )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Actor.walk_to(target, actor)` — queues a `"walk_to"` effect naming
`actor`'s id and the `x`/`y` read off `target`. `target` is a position
table (`{ x = ..., y = ... }`) only for now — `target` as an object or
another actor is designed but not implemented yet (see
`design/Engine Implementation.md`'s own open point on this).
-}
walkTo : State -> List Value -> Result RuntimeError ( Value, State )
walkTo state args =
    case args of
        [ targetValue, actorValue ] ->
            case ( Load.readField state targetValue "x", Load.readField state targetValue "y", Load.actorId state actorValue ) of
                ( Just (VNumber x), Just (VNumber y), Just actorId ) ->
                    Ok ( VNil, pushEffect "walk_to" [ VNumber x, VNumber y, VString actorId ] state )

                _ ->
                    Err (TypeError { expected = "a { x, y } table and an actor table", got = targetValue })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
