module Engine.Natives exposing (natives)

{-| Game-specific natives bridging Zak scripts into this engine — see
`design/Engine Implementation.md`'s "`define_room` / `define_actor`"
section for the design this implements. Unlike `Zak.Math`/`Zak.String`/
`Zak.Globals`, these are never unconditional: a caller wires this dict in
explicitly (the same way any other game supplies its own natives), it's
never merged in by `Zak.Interpreter` itself.

**`define_actor` turned out to need no Elm code at all.** The original
design assumed a `NativeFunction` reading the record's heap-backed fields
directly, to auto-pick a default verb and scan for a `verb_*` prefix (the
one thing pure Zak genuinely can't do — there's no `Record.keys`). But
`design/Overview.md`'s own committed example
(`define_actor("Taylor", { health = 100, talk_to = function(self): ... end })`)
doesn't touch verb-scanning at all — it's just "stamp an id onto a
record and hand it back." That's fully expressible in Zak itself, so it's
a `NativeZakExpr`, the same way `Math.abs` is Zak source rather than a
`NativeFunction`.

Also unlike `Zak.Math`, this **doesn't accumulate anything anywhere** — no
`Zak.Runtime.State` extension, no registry. `design/Overview.md` itself
restricts `define_actor` to a "world/actor-definition context" (never
callable from a runtime verb script) — enforced structurally here, by
this dict simply never being passed to whatever native set a future verb-
execution call path ends up using, rather than by a runtime check.
"Registering" an actor happens later and entirely outside script
execution: the Elm-side loader that drives `runIncremental` reads each
script's own top-level `return` value back out of the final `State` it
receives (walking `state.heap` from the returned `VRecord`'s id) — the
same pattern `design/Engine Implementation.md`'s "World loading" section
already established for `Boot.zak`'s own manifest. That harvesting step —
turning a returned Zak record into a real `Engine.ActorDef` — is real,
substantial, not-yet-written Elm code, but it doesn't belong in this
module: it runs once, after a script has already finished, not as
something a running script calls.

**Known, deliberately deferred gaps** (surfaced by actually trying to
implement this against `design/Bank.zak`'s real content, not just this
committed example):

  - `Bank.zak` names its verbs `verb_lookat`/`verb_dial`/`verb_kick`, not
    `talk_to` — inconsistent with `design/Overview.md`'s own example.
    Unresolved; this module doesn't take a side, since it does no
    verb-specific work at all yet.
  - `Bank.zak`'s `verb_dial`/`verb_kick` are custom, game-specific verbs
    with no equivalent in `Engine.Verb`, which is a closed 8-variant
    custom type (`Walk | Look | Use | UseWith | Talk | PickUp | Open |
    Close` — `Engine.elm:204-212`). Opening it to arbitrary verb names
    touches `Actor.elm`/`Engine.elm`/`Editor.elm`/`Main.elm`/
    `SaveGame.elm`/`Verb.elm` (45 references total) — a real, separate
    change, not attempted here.
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..))


natives : Dict String NativeValue
natives =
    Dict.singleton "define_actor"
        (NativeZakExpr
            """
            function(name, record):
                record.id = name
                return record
            end
            """
        )
