# Remove Debug lines so the game compiles with `--optimize`

Elm refuses `--optimize` while any `Debug.*` call is reachable from the compiled modules. This plan removes every `Debug` call from the game and from `../elm-zak`, so `make build-opt` works and the GitHub Pages deploy can use it.

## Status

| Sites | Where | Status |
|---|---|---|
| 1–6 | `../elm-zak`: `Debug.todo` in `Zak.Interpreter` and `Zak.String` | **Done** |
| 7–8 | `Engine.Actor.callVerb`, `Engine.Scene.callHook`: `Debug.toString` | **Done**: both use `Zak.errorToString`, and are now one function, `Engine.call` |
| 9–10 | `Main.elm`: boot error/warning `Debug.log` | **Done** (`logToConsole` port) |
| Deploy | `.github/workflows/deploy-pages.yml` still runs `make build` | To do, after sites 7–8 |

`elm make src/Main.elm --optimize` succeeds (checked 2026-10-07).

**Check with a real output file:** `elm make src/Main.elm --optimize --output=/tmp/app.js`. With `--output=/dev/null`, Elm skips code generation, and the `Debug` check with it, so the build falsely reports success.

## Approach

Prefer a real error, through the `Result`/`RuntimeError` channel that's already there, over a crash or a made-up value. The exception is a case that's provably unreachable and would need disproportionate plumbing to report; there, fall back to a safe default. That's the precedent `arrayContents` in `Zak.Interpreter` already sets.

## Done: elm-zak (sites 1–6)

**New `RuntimeError` constructor `InternalError String`** (`Zak.Runtime`, just before `AtPosition`): an interpreter bug, not a script error.
- `Zak.Helpers.describeRuntimeError` shows it as `internal interpreter error: <message>`.
- It was the only exhaustive `case` over `RuntimeError` that needed a new arm. The Try Zak playground and the game both still compile.

**Sites 1–2, `resolveNative`'s `NativeZakExpr` branch** (`Zak.Interpreter`).
- The source is fixed Zak code written alongside a native, never script input: `Math.abs`, `Thread.wait_while`, and the host's own natives.
- `resolveNative` now returns `( Maybe Value, State )`, and `resolveNatives` skips a `Nothing`.
- So a native whose source doesn't parse or evaluate is simply left undefined: a script calling it gets the usual `UndefinedName`, and the other natives still load.
- It isn't logged. The test suite already exercises every one of these sources.

**Sites 3–4, `signalValue`'s `Breaking`/`Continuing` arms** (`Zak.Interpreter`).
- These are unreachable: the parser only accepts `break`/`continue` inside a `while`/`for` body, and the loop absorbs them.
- A narrower "block result" type would mean duplicating the whole statement-execution recursion, so the cases stay and report an error instead.
- `signalValue : Signal -> Result RuntimeError Value` returns `Err (InternalError …)` for both. Its two callers:
  - `runProgramInto`, already inside a `Result` pipeline;
  - `callFunction`, through a new `Runtime.mapOutcomeResult : (a -> Result RuntimeError b) -> Outcome a -> Result RuntimeError (Outcome b)`. That's `mapOutcome` for a mapping that can fail; for a suspended call, the error surfaces when it resumes.

**Site 5, `evalBinary`'s `In` arm** (`Zak.Interpreter`). It's unreachable: `evalExpr` handles `Binary In` itself (`evalIn`), because it needs `State`. It now returns `Err (InternalError "Binary In is handled directly in evalExpr (needs State) -- see evalIn")`.

**Site 6, `substituteFormat`'s five "no argument left" arms** (`Zak.String`: `%s`, `%d`, `%f`, `%x`, `%X`). They're unreachable, since `stringFormat` checks the argument count first. Each now returns an error that only says what went wrong, e.g. `Err (InternalError "String.format ran out of arguments at %s")`. The reason it can't happen stays in the code comment.

**Tests** (`tests/Test/Zak/Interpreter.elm`, 791 passing):
- a `NativeZakExpr` that doesn't parse, and one that fails to evaluate, are both left undefined;
- a broken native doesn't take the others down;
- `mapOutcomeResult` on a `Done` outcome, on a failing mapping, and on a suspended outcome when it resumes;
- the `InternalError` description.

## Done: Main's boot logs (sites 9–10)

`Main.elm` is a `port module` with `port logToConsole : List { level : String, message : String } -> Cmd msg`. `game.html` subscribes and calls `console[level](message)` for each entry.

Boot errors and warnings, and Zak's own `Debug.log*` output (`zakState.pendingLogs`), are sent as one list per call, so their order is kept.

## Done: sites 7–8, script errors from verbs and room hooks

`Engine.Actor.callVerb` (`src/Engine/Actor.elm:856`) and `Engine.Scene.callHook` (`src/Engine/Scene.elm:724`) both turn a failed Zak call into `ScriptError (Debug.toString error)`, where `error : Zak.Interpreter.Error`.

**Fix:** `Zak.Helpers.formatError "" error` at both sites.
- `formatError` is the formatter meant for this. It takes the source text for a line snippet, which neither site has, and with `""` it gives the message without a snippet.
- `Engine.Actor` already imports `Zak.Helpers`; `Engine.Scene` needs the import.

**The effect is visible:** Main now logs `ScriptError` messages to the console (`ScriptError message -> … logError message model`). So this turns a raw constructor dump into a readable error, and it unblocks `--optimize`.

## To do: deploy

Once sites 7–8 are in, switch `.github/workflows/deploy-pages.yml` from `make build` to `make build-opt`, and drop its comment saying `--optimize` refuses to compile.

## Verification

- **`npx elm-test`** in both repositories: the game (417 today) and `../elm-zak` (791).
- **`elm make src/Main.elm --optimize --output=/tmp/app.js` compiles.** That's the point of the whole change; use a real output file, as noted above.
- **The game in the dev server** (`run-elm-adventure` skill): a verb call, a room change, a script running a `while` loop with `break`. Confirm there's no regression and the console stays clean.
- **A deliberately broken verb** (temporary) shows a readable `formatError` message in the console, not a constructor dump.
- **`make build-opt`** end to end, then the deploy workflow on it.
