module Engine.Natives exposing (natives, setTime)

{-| The engine's global natives: `time()` (see `setTime`),
`_start_input_off` and `_start_yack` (see `startOwned`), and the two genuinely irreducible primitives `define_actor`/`define_scene`
need, and can't get from Zak itself — everything else that used to live
here (`_base_actor`, `define_actor`, `define_scene`, `define_object`, all
`Zak.nativeExpression` string literals) has moved to real `.zak` files
(`Game/ActorHelpers.zak`, `Game/SystemHelpers.zak`), loaded
through the normal `include`/`Boot.zak` mechanism like any other game
content — matching how real DeloresDev keeps `_defineActor`/`_defineRoom`/
`_defineObject` in `Scripts/Helpers/ActorHelpers.dinky`/`SystemHelpers.dinky`
rather than baking them into the engine. See those two files' own header
comments for the full design reasoning (the anchor-math hotspot
derivation, the flattening/default-verb open questions, the `Bank.zak`
naming divergences) — none of that is about these two primitives
specifically, so none of it lives here any more.

**`_create_actor`**: stamps `_id` onto a table via a direct heap write,
then pushes the `create_actor` effect `Main.elm`'s own `applyChangesHelp`
later drains into a real `Engine.Actor` in `model.actors`, and registers
`name` as a global (`Zak.setGlobal`) — three things no Zak-level
function can do, all genuinely requiring raw `Zak.World` access.
Real DeloresDev source settles that actor *definition* and *creation* are
the same script-level act (`ActorHelpers.dinky`'s `_defineActor` calls a
real engine native, `createActor(name, actor, actor?.default_costume)`,
right in the middle of defining it) — this is that same act, just split
so only the raw-heap-access half stays in Elm.

**`_register_global`**: `define_scene`'s own equivalent of what
`_create_actor` does for actors, minus the parts that don't apply — no
`_id` stamp (`define_scene`'s own Zak body already does that directly),
no `create_actor`-style effect (a scene isn't *created* this way at all —
`Diner`/`AStreet`/`MainStreet` already exist as real `Scene` records,
loaded from JSON, before any Zak code ever runs; this only ever needs to
make an already-existing table's own name resolvable as a global). Named
generically, not `_register_scene`: kept reusable in case a future
`define_*`-style native needs the identical capability — `define_object`
doesn't, and won't call it (see `Zak.setGlobal`'s own doc).

Leading-underscore names match this codebase's own documented
"semi-private" identifier convention (`Zak/Lexer.elm`'s identifier doc:
"a leading `_` marks a 'semi-private' name by convention, e.g.
`_soundid`") — callable directly, but not meant as public natives in
their own right; `define_actor`/`define_scene` are the real entry points.

Unlike Zak's own standard library (`Math`/`String`/`Debug`/`type`), this
list is never unconditional: a caller wires it in explicitly
(`Zak.init`, the same way any other game supplies its own natives), it's
never merged in by Zak itself. Neither of these two **accumulates anything
anywhere** either — no `Zak.World` extension, no registry.
-}

import Engine exposing (ActorId)
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native )
natives =
    [ ( "_create_actor"
      , Zak.nativeFunction createActor
      )
    , ( "_register_global"
      , Zak.nativeFunction registerGlobal
      )

    -- The scene data `define_scene` reads its ids from. Empty by
    -- default (a world with no scenes loaded, as in the tests); the
    -- game seeds the real one over it (`Engine.Boot.seedScenes`).
    , ( "_scenes", Zak.nativeExpression "{}" )
    , ( "_start_input_off", Zak.nativeFunction (startOwned Engine.inputOffThreadsOwner) )
    , ( "_start_yack", Zak.nativeFunction (startOwned Engine.yackThreadsOwner) )

    -- `time()`: the seconds the game has been running (`setTime`).
    , ( "time", Zak.nativeExpression "function(): return _time end" )
    , ( "_time", Zak.nativeConstant (Number 0) )
    ]


{-| Sets what `time()` gives back: the seconds the game has been running,
DeloresDev's `gametime()` ("the number of seconds the game has been
running", `system.html`). The game sets it every frame, before Zak's
threads resume, to the sum of every frame's `dt`: the seconds
`Thread.wait_for` counts, so "`time()` is past `t + 10`" and a
`Thread.wait_for(10)` started at `t` run out on the same frame. It
starts at 0 and, like DeloresDev's, isn't saved: it's the time since the
game was last started.
-}
setTime : Float -> World -> World
setTime seconds world =
    Zak.setGlobal "_time" (Number seconds) world


{-| `_start_input_off(body)` and `_start_yack(body)`: start `body` as a
thread `owner` owns, and give back its id.

  - `_start_input_off`: `Engine.inputOffThreadsOwner`, so the player's
    input is off while it runs (`Engine.isInputLocked`).
    `Thread.with_input_off` (`Game/SystemHelpers.zak`) joins it: an engine
    native can't add a field to Zak's own `Thread` namespace, as the
    `Thread.wait_while_*` helpers there explain.
  - `_start_yack`: `Engine.yackThreadsOwner`, a conversation's runner
    (`start_yack`, `Game/YackHelpers.zak`), so the engine knows one is
    running (`Engine.isYacking`).

-}
startOwned : Zak.ThreadOwner -> List Value -> World -> Result Problem ( Value, World )
startOwned owner args world =
    case args of
        [ body ] ->
            Zak.startThread owner body [] world
                |> Result.mapError Zak.errorProblem

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `_create_actor(name, table)` — the one piece of `define_actor`'s own
Zak source (above) that genuinely can't be Zak itself: allocating the
character's engine id (`nextCharacterId`) and stamping it as `_id`, with
the name as `_key`, via a direct heap write, pushing the `"create_actor"` effect that
`Main.elm`'s own `applyChangesHelp` later drains into a real
`Engine.Actor` in `model.actors`, and (see `bindGlobal`'s own doc)
registering `name` as a global too — real DeloresDev source settles that
actor *definition* and *creation* are the same script-level act
(`Scripts/Helpers/ActorHelpers.dinky`'s `_defineActor`, which every real
`DEFINE_ACTOR(...)` call runs, stamps the table's identity *and* calls a
real engine native, `createActor(name, actor, actor?.default_costume)`,
right there in the middle of defining it) — this is that same act, just
split so only the raw-heap-access half stays in Elm; everything else
`_defineActor` does (the shared `base_actor` merge, the default hotspot,
calling `init`) is `define_actor`'s own Zak body instead.

Leading-underscore name matches this codebase's own documented
"semi-private" identifier convention (`Zak/Lexer.elm`'s identifier doc:
"a leading `_` marks a 'semi-private' name by convention, e.g.
`_soundid`") — callable directly, but not meant as a public
`Actor.*`-style native; `define_actor` is the real entry point.
-}
createActor : List Value -> World -> Result Problem ( Value, World )
createActor args world =
    case args of
        [ String name, (Table _) as table ] ->
            let
                id =
                    nextCharacterId world
            in
            Ok
                ( table
                , world
                    |> Zak.setField "_id" (Engine.idValue id) table
                    |> Zak.setField "_key" (String name) table
                    |> Zak.setGlobal nextCharacterIdName (Engine.idValue (id + 1))
                    |> Zak.setGlobal name table
                    |> Zak.emitEffect "create_actor" [ Engine.idValue id, String name, table ]
                )

        [ String _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Characters are numbered from `Engine.firstCharacterId`, in the order
they're defined -- TWP's `newActorId`. The next free one is kept in a
reserved global, the only place a native can keep a counter.
-}
nextCharacterId : World -> ActorId
nextCharacterId world =
    case Zak.getGlobal nextCharacterIdName world of
        Just (Number n) ->
            round n

        _ ->
            Engine.firstCharacterId


nextCharacterIdName : String
nextCharacterIdName =
    "_next_character_id"


{-| `_register_global(name, value)` — `define_scene`'s own equivalent of
what `_create_actor` does for actors, minus the parts that don't apply:
no `_id` stamp (`define_scene`'s own Zak body already does that itself,
directly), and no `create_actor`-style effect (a scene isn't *created*
this way at all — `Diner`/`AStreet`/`MainStreet` already exist as real
`Scene` records, loaded from JSON, before any Zak code ever runs; this
only ever needs to make an already-existing table's own name resolvable
as a global). Named generically, not `_register_scene`: kept reusable in
case a future `define_*`-style native needs the identical capability --
`define_object` doesn't, and won't call it (see `Zak.setGlobal`'s
own doc, where this pattern's full reasoning now lives).
-}
registerGlobal : List Value -> World -> Result Problem ( Value, World )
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
