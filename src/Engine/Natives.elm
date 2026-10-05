module Engine.Natives exposing (natives)

{-| The two genuinely irreducible primitives `define_actor`/`define_scene`
need, and can't get from Zak itself — everything else that used to live
here (`_base_actor`, `define_actor`, `define_scene`, `define_object`, all
`NativeZakExpr` string literals) has moved to real `.zak` files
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
`name` as a global (`Zak.Internal.Runtime.bindGlobal`) — three things no Zak-level
function can do, all genuinely requiring raw `Zak.Internal.Runtime.State` access.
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
doesn't, and won't call it (see `Zak.Internal.Runtime.bindGlobal`'s own doc).

Leading-underscore names match this codebase's own documented
"semi-private" identifier convention (`Zak/Lexer.elm`'s identifier doc:
"a leading `_` marks a 'semi-private' name by convention, e.g.
`_soundid`") — callable directly, but not meant as public natives in
their own right; `define_actor`/`define_scene` are the real entry points.

Unlike `Zak.Internal.Library.Math`/`Zak.Internal.Library.String`/`Zak.Internal.Library.Debug`/`Zak.Internal.Library.Globals`, this dict is
never unconditional: a caller wires it in explicitly (the same way any
other game supplies its own natives), it's never merged in by
`Zak.Internal.Interpreter` itself. Neither of these two **accumulates anything
anywhere** either — no `Zak.Internal.Runtime.State` extension, no registry.
-}

import Dict exposing (Dict)
import Engine exposing (ActorId)
import Engine.Load as Load
import Zak.Internal.Runtime as Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "_create_actor"
          , NativeFunction createActor
          )
        , ( "_register_global"
          , NativeFunction registerGlobal
          )

        -- The room data `define_scene` reads its ids from. Empty by
        -- default (a world with no rooms loaded, as in the tests); the
        -- game seeds the real one over it (`Engine.Boot.seedRooms`).
        , ( "_scenes", NativeZakExpr "{}" )
        ]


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
createActor : State -> List Value -> Result RuntimeError ( Value, State )
createActor state args =
    case args of
        [ VString name, (VTable cell) as table ] ->
            let
                id =
                    nextCharacterId state

                fields =
                    Dict.get cell state.heap |> Maybe.withDefault Dict.empty

                stamped =
                    fields
                        |> Dict.insert "_id" (Load.idValue id)
                        |> Dict.insert "_key" (VString name)

                state1 =
                    { state | heap = Dict.insert cell stamped state.heap }
                        |> Runtime.bindGlobal nextCharacterIdName (Load.idValue (id + 1))
            in
            Ok
                ( table
                , Load.pushEffect "create_actor" [ Load.idValue id, VString name, table ] (Runtime.bindGlobal name table state1)
                )

        [ VString _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Characters are numbered from `Engine.firstCharacterId`, in the order
they're defined -- TWP's `newActorId`. The next free one is kept in a
reserved global, the only place a native can keep a counter.
-}
nextCharacterId : State -> ActorId
nextCharacterId state =
    case Dict.get state.globalFrameId state.heap |> Maybe.andThen (Dict.get nextCharacterIdName) of
        Just (VNumber n) ->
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
`define_object` doesn't, and won't call it (see `Zak.Internal.Runtime.bindGlobal`'s
own doc, where this pattern's full reasoning now lives).
-}
registerGlobal : State -> List Value -> Result RuntimeError ( Value, State )
registerGlobal state args =
    case args of
        [ VString name, (VTable _) as table ] ->
            Ok ( table, Runtime.bindGlobal name table state )

        [ VString _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
