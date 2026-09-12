# Random functions: DeloresDev's real API, ranked by actual use

No randomness exists in Zak at all yet (`design/Zak Language Implementation.md`'s own open point: *"No `Math.random`-equivalent exists yet... though it might belong in `Math` instead"*). This page checks real usage first, the same way `design/Actor Functions.md` already did for the actor API, before weighing what implementing it would actually take.

## Source and method

DeloresDev's own official reference, `HelpDocsHtml/random.html` (`/Users/andrea.peltrin/Projects/DeloresDev`) — a short, complete page describing exactly four functions: `random`, `randomseed`, `randomodds`, `randomfrom`. Usage counts are `grep`-equivalent (regex, comment-stripped) over all 49 `.dinky` files in that same real game source tree — not just the 5 distinct files this repo itself carries a copy of. Spot-checked the one macro that could hide/inflate a count (`Defines.dinky`'s `#macro FLIPCOIN($a,$b) (randomodds(0.5)?($a):($b))`) directly: it's used nowhere in the real game outside its own definition, so it doesn't hide any real `randomodds` traffic.

## Table

| Function | Description | Real uses |
|---|---|---|
| `randomfrom(array)` (Zak: array-only, not variadic — see "Weighing the effort") | Returns a random element from an array. | **50** |
| `random(start, end)` | Random number in `[start, end]`, inclusive; `int` if both args are `int`, `float` if either is `float`. | **39** |
| `randomodds(odds)` | Returns `true`/`false` with probability `odds`. | **11** |
| `randomseed(seed)` / `randomseed()` | Seeds the RNG (`null` seeds from time); no-arg form reads the current seed back. | 1 |
| `FLIPCOIN($a,$b)` macro (`(randomodds(0.5)?($a):($b))`) | 50/50 pick between two expressions. | 0 (only its own definition) |

## Reading the ranking

`randomfrom` alone is half of all real random-family calls (50 of 101) — overwhelmingly used for *dialogue variety*: `sayLine(randomfrom(SAY(...), SAY(...), SAY(...)))`, so repeatedly examining/using the same object doesn't say the same line every time (`SheriffsOffice.dinky`, `Inventory.dinky`, `AStreet.dinky` lean on this heavily). A smaller, real second use is randomizing a boolean/state (`randomfrom(YES, NO)`, `randomfrom("here","gone")`).

`random(start,end)` is the next tier — almost entirely small numeric jitter, not gameplay logic: star-twinkle timing/opacity (`twinkleStar(star, 0.01, 0.1, random(0,0.3), random(0.6, 1))`, identical in `Bank.dinky`/`AStreet.dinky`/`MainStreet.dinky`), a wandering rat's offset, a book-pile count increment.

`randomodds(p)` is real but rare — gating occasional branches: a cooking animation's loop chance, a `SETTING(flashback_odds)`-driven rare flashback trigger.

`randomseed`/`FLIPCOIN` are the long tail, for the same reason `createActor` was in `Actor Functions.md`'s own table despite sitting at 1 use: `randomseed(null)` is a real, one-time engine-boot reseed (`Boot.dinky`), not a per-script tool — low frequency, but foundational if built at all. `FLIPCOIN` is genuinely unused anywhere in the shipped game (same "maybe never" category `Actor Functions.md` found for `cameraOffset`/`actorColor`).

## Weighing the effort

Three real functions cover 99% of actual usage (`randomfrom`, `random`, `randomodds`) — this is a small, well-bounded feature, not an open-ended one, and several pieces already line up with this codebase's existing patterns:

- **`elm/random` is already a direct dependency** (`elm.json`), unused anywhere in `src/` today — no new package to add or get approved.
- **Zak natives are already pure, synchronous transforms of `State`** (`State -> List Value -> Result RuntimeError ( Value, State )`) — `elm/random`'s `Random.step generator seed -> ( value, newSeed )` fits that shape directly, the same way `Zak.Runtime.State`'s existing `nextId`/`nextThreadId` counters already thread a "next value" through `State` one call at a time. A new `randomSeed : Random.Seed` field on `State`, updated by `Random.step` inside each native, is the natural fit — no `Cmd`/message round-trip needed (which Zak's native signature couldn't support anyway).
- **A new `Zak.Random` module** (alongside `Zak.Math`/`Zak.String`/`Zak.Debug`) is the right home — these are language-level utilities, not game-specific (unlike `Engine.Natives`' `define_actor`/`define_object`).
- **`randomfrom` takes one array argument, not a variadic list — no need to invent Zak's first true variadic native at all.** DeloresDev's own `randomfrom(item, item, ...)` accepts loose args as sugar over the same array case, but a caller can always just pass a list instead (`randomfrom([SAY(...), SAY(...), SAY(...)])`); Zak already has array literals and `Zak.Array`'s own `arrayHeap`-reading natives (`arrayGet`/`arrayLength`) to build directly on, so `randomfrom` is a fixed one-argument native like every other one in the language — the same simplification-over-verbatim-port precedent this project already leans on elsewhere (no ternary, no `ONCE`-gating), not a new kind of complexity.
- **`int` vs `float`, dropped.** Zak's `Value` has only `VNumber Float` (no separate int), so `random`'s real int/float-typed-by-argument behavior can't be preserved exactly — it would just always return a `VNumber`, matching several other already-precedented simplifications this port has made elsewhere (no ternary, no `ONCE`-gating, etc.).

**Stdlib (`Zak.Random`, alongside `Math`/`String`/`Debug`), not an `Engine.Natives`-style embedder-supplied native.** Checked whether making these "engine calls" instead would be simpler to implement — it isn't: any native that returns a value synchronously (unlike `say_line`/`walk_to`'s fire-and-forget `pendingEffects`) has to read/write its RNG state through the one `State` every native call threads, so `randomSeed` lives on `Zak.Runtime.State` regardless of which `natives` dict the function itself is registered in. Every `State` value is built in exactly one place (`Zak.Interpreter.seedState`, `Zak/Interpreter.elm:307-319`, the same function that already initializes `nextId`/`pendingEffects`), so the actual touch point is identical either way. What placement *does* change is availability, not effort: stdlib means `random(...)` works in any Zak program unconditionally (matching `design/Zak Built-in Functions.md`'s own line between genuine language built-ins and game-specific natives) — and these are core Squirrel/Dinky language built-ins (DeloresDev's own `random.html` reference frames them like a `Math` namespace, not an actor/room API), so stdlib is the right side of that existing line regardless of the tie on implementation cost.

**The one real open design point: where the initial seed comes from.** `initialWorld`/`run` are pure — they can't generate real entropy themselves. The natural split: `Tools/ZakRunner.elm`/tests use a fixed seed (deterministic, matching how `elm-test`'s own fuzz suite already works), while `Main.elm`'s real game boot seeds from something like `Time.now` at init. Not designed here — flagged the same way `define_scene`'s object-flattening was flagged in `design/Engine Implementation.md`, as a real decision to make when this actually gets built, not before.

**Bottom line: low effort.** No architectural surprises, no new dependency, the `State`-threading pattern is already established by `nextId`, all three real functions (`randomfrom`, `random`, `randomodds`) end up as ordinary fixed-arity natives once `randomfrom` takes a plain array — and the real usage data narrows the build target to just those three; `randomseed`'s introspection form (returning the current seed) and `FLIPCOIN` are both reasonable to skip for now, on the same "low use, not proven necessary" grounds `Actor Functions.md` already used for its own long tail.
