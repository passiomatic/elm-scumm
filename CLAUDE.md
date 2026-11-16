# CLAUDE.md

An adventure game engine in Elm, inspired by SCUMM, with its own scripting language, Zak. Games are folders of Zak scripts and assets:

- `delores/`: a port of Ron Gilbert's [DeloresDev](https://github.com/grumpygamer/DeloresDev), the main game.
- `maniac/`: a second game of the same shape, on hold.
- `shared/`: Zak helpers every game includes, as `include("shared/<file>")`.

Zak itself lives in the sibling checkout `../elm-zak`, which `elm.json` pulls in through `source-directories`. So does `elm-audio`: `../elm-audio` is our fork, on its `stereo-pan` branch (stereo pan, not upstream yet; `design/Sounds.md`), and `misc/elm-audio.js` is that branch's JS.

## Commands

- `npx elm-test`: the test suite. Run Elm through `npx`, which uses the version in `package.json` (0.19.3): a globally installed `elm` may be older.
- `make dev`: copies the game into `build/`, regenerates `src/Manifest.elm` and starts elm-watch. `make dev GAME=maniac` serves the other game.
- `make manifest`: regenerates `src/Manifest.elm`. Run it after adding a `.zak` file or an asset: the game only loads what the manifest lists.
- `make build-opt`: an optimized build.
- To see a change in the running game, use the `run-elm-adventure` skill (`.claude/skills/run-elm-adventure/driver.mjs`), a Playwright Chromium driver. Chromium only: the user runs Safari, so avoid Chromium-only web APIs.

## Layout

- `src/Engine/`: the engine. `Engine.Game` orchestrates; `Engine.Natives.*` are the functions Zak scripts call (`Actor.*`, `Scene.*`, `Sound.*`, …).
- `src/Main.elm`: the game app. `src/Tools/`: AnimationStudio and SceneStudio.
- `guide/`: the engine API for game scripts (MkDocs, `make guide`). It lists functions with examples, not design rationale.
- `design/`: design notes. `design/Puzzle Dependencies.md` is the roadmap of the Delores port: flip a step's status when it's ported. `design/Unimplemented.md` lists what's left out, and `design/Refactors.md` the planned renames.
- `tests/`: elm-test. `tests/Test/Engine/DefineHelpersFixture.elm` holds hand-synced copies of the `shared/` helpers: change both together.

## Primary sources

Check claims against the real code, not memory:

- DeloresDev: a checkout of [grumpygamer/DeloresDev](https://github.com/grumpygamer/DeloresDev) next to this repo, at `../DeloresDev`, where the makefile's `DELORESDEV` also looks. Without one, read it on GitHub: `gh api repos/grumpygamer/DeloresDev/contents/Scripts/...`.
- Thimbleweed Park's engine, ScummVM's `twp`: `gh api repos/scummvm/scummvm/contents/engines/twp/...`. It's a related but different engine, not authoritative for DeloresDev's own behavior.
- Never copy Thimbleweed Park game data into this repo.

## Writing Zak code

Read the stdlib reference first, `../elm-zak/guide/stdlib/` (Array, Table, String, Math, …), before writing a helper: it gains functions often.

### Extend the stdlib tables

When an operation is common and belongs to a stdlib table, add it to that table in `shared/Helpers.zak` instead of writing a free-standing helper, so call sites read like the stdlib: `Array.any(...)`, `Math.distance(p1, p2)`. Each one gets a `Debug.assert` that fires once elm-zak ships its own, as a reminder to delete ours:

```
# `Math.distance`, tried here before it goes in the stdlib too: the
# straight-line distance between two points, `{x, y}` tables.
Debug.assert(not ("distance" in Math), "Math.distance is in the stdlib now: remove this one")
Math.distance = fn(p1, p2):
    let dx = p1.x - p2.x
    let dy = p1.y - p2.y
    return Math.sqrt(dx * dx + dy * dy)
end
```

`Table.merge`, `Array.any` and `Array.find` are there the same way. Sync the copy in `DefineHelpersFixture.elm` too.

### Don't end a function with `return nil`

A function that reaches its `end` gives back `nil`, so a trailing `return nil` is noise:

```
# No
verb_look_at = fn(self):
    Actor.say_line(Actor.current(), "It's a speck of dust.")
    return nil
end

# Yes
verb_look_at = fn(self):
    Actor.say_line(Actor.current(), "It's a speck of dust.")
end
```

- An early exit is a bare `return`: `if exec == nil: return end`.
- An empty handler is a one-liner: `exit = fn(self): end,`.
- Keep `return nil` only where `nil` is a real result of a function that returns values on other paths: a search that found nothing, a `for_story` with no story.

### Other rules

- **Waiting calls are statements.** A call that waits (`say_line`, `Thread.wait_for`, a walk, or a verb that does those) must stand on its own line inside a thread, never in a `return` or an expression. To delegate to another verb, call it, then let the function end: `self.verb_open(self)`, not `return self.verb_open(self)`.
- **`say_line` returns at once.** Back-to-back `say_line` calls show only the last one: wait with `Thread.wait_while_talking` between them.
- **Names:**
  - snake_case for variables, local or global, functions, table fields and scene objects: `first_speck_of_dust`, `create_speck_of_dust`, `shots_left`, `door_1`.
  - PascalCase for tables that work as modules, whether the stdlib's, the engine's or the game's (`Array`, `Actor`, `Scene`, `Items`, `Note`, `Sounds`), and for characters and scenes (`Delores`, `MainStreet`).
  - UPPER_SNAKE_CASE for constant values: `SPECK_LIFETIME`, `FRONT`.
  - camelCase never. The Delores port still has camelCase names inherited from DeloresDev (`Items.specksOfDust`, `Diner.hotDog1`); they're due for a rename, so don't add new ones.
- **Strings:** build them with `String.format(format, value, ...)`, not `++`. Not-equal is `!=`.
- **Presence checks:** `"key" in table`, not `Table.get`, for flags and optional fields.
- **Directions:** the `FRONT`, `BACK`, `LEFT`, `RIGHT` constants from `shared/Helpers.zak`, not string literals.
- **Saves:** names starting with `_` aren't saved; public globals and scene fields are. State the game must remember goes in a public name.
- **Where code goes:** game-agnostic helpers in `shared/`, game-specific code in the game folder. All `Game.on_entered_scene` code lives in the game's `Boot.zak`.
- **Ported code cites its source:** a ported function's comment names the DeloresDev original and where it is, e.g. "Real `createSpeckOfDust` (`DustHelpers.dinky:46-75`)", and lists deliberate divergences.

## Elm conventions

- `Engine.Game` orchestrates anything that crosses modules; domain modules keep their own logic; natives only check their arguments; `Main` calls `Game.*`, not natives.
- Engine features are typed Elm state: no Zak source strings built in Elm, no hidden Zak globals for engine state.
- Constants go right under the imports.
- `find…` names a search through a collection; a lookup by key, `Dict.get`'s kind, isn't a `find`.
- Say "scene", not "room", except when quoting DeloresDev or TWP names.
- Zak functions an object defines are handlers, hooks or callbacks, never "methods".
- No unused helpers or constructors: drop or unexport what nobody calls.
- Don't rename an exposed function because a local shadows it: rename the local.
- Never put a `Foo.elm` next to a `Foo/` folder of submodules.
- Prefer a published Elm package over a hand-rolled structure.

## Writing in general

- American spelling everywhere: color, behavior, center.
- While a design idea is still being discussed, talk it through in chat before rewriting the design doc.

### More on writing style for the dev guide 

- When writing the engine dev guide, write in clear, flowing prose using complete paragraphs. Use standard paragraph breaks for organization. Reserve markdown primarily for inline code, code blocks, and simple headings.
- DO NOT use ordered lists or unordered lists unless you're presenting truly discrete items where a list format is the best option, or the user explicitly requests a list.
- Instead of listing items with bullets, incorporate them naturally into sentences. Your goal is readable, flowing text that guides the reader naturally through ideas.

## Git

- Work and commit on the checked-out branch, `dev`; don't cut a branch for each change.
- Show the plan before coding a phase; commit after each finished phase.
- Before committing, check the branch and `git status`, and add files by name: never `git commit -a`.
- No AI author or co-author lines (`Co-Authored-By` and the like) in commits or code.
