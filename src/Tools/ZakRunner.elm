port module Tools.ZakRunner exposing (main)

{-| A small standalone tool for writing and running Zak programs, separate
from the actual game (`Main.elm`). A row of example buttons, a textarea for
source, a "Run" button, and the evaluated result (or error) at the bottom.

Build/run it via `npm run zak` (`elm-watch hot ZakRunner`, per
`elm-watch.json`) and open `zak-runner.html` at the project root — **not**
a plain `elm make ... --output=zak-runner.html` anymore: this module has a
port now (`logToConsole`, below), and Elm's own single-file HTML output
mode has no slot for a JS-side `app.ports.*.subscribe(...)` call, so it
needs the same hand-authored-HTML-plus-`elm-watch`-target setup
`scene-studio.html`/`Tools/SceneStudio.elm` and
`animation-studio.html`/`Tools/AnimationStudio.elm` already use — see
`zak-runner.html` itself for the JS side of this port.
-}

import Array
import Browser
import Browser.Events
import Dict
import Html exposing (Html, button, div, pre, text, textarea)
import Html.Attributes exposing (placeholder, style, value)
import Html.Events exposing (onClick, onInput)
import Parser exposing (DeadEnd, Problem(..))
import Set exposing (Set)
import Zak.AST exposing (Position)
import Zak.Interpreter as Interpreter exposing (Error)
import Zak.Runtime exposing (LogEntry, LogLevel(..), RuntimeError(..), State, Value(..))


{-| The one JS-facing effect this tool has: hand every `LogEntry` drained
this call (`State.pendingLogs`, via `Zak.Interpreter.drainLogs`) to the
real browser console, in the order the script actually logged them.

**One port call carrying the whole ordered list, deliberately, not one
call per entry.** The first version of this used `Cmd.batch (List.map
logCmd entries)` — one `logToConsole` call per entry — and it looked
right until it was actually run in a real browser: the five messages
came back in *reverse* order every time, confirmed with Playwright's own
`page.on('console', ...)`, not assumed. `Cmd.batch` doesn't promise
same-order dispatch for independently-mapped port calls, and for a
logging feature specifically, message order *is* the point — so this
sends one list in one call instead, and the JS side (`zak-runner.html`)
iterates it in order itself, which is the only place an ordering
guarantee can actually be made to hold.

`level` is already the exact `console.*` method name to call
(`"log"`/`"debug"`/`"info"`/`"warn"`/`"error"` — see `consoleMethod`
below), not a Zak-level name, so the JS side can stay a one-liner per
entry: `console[entry.level](entry.message)`. This is genuinely the
*only* way a `LogEntry` ever becomes a real console call — see
`Zak.Runtime`'s own `pendingLogs` doc for why no native function could
ever do this itself, no matter what it stashed in `State`.
-}
port logToConsole : List { level : String, message : String } -> Cmd msg


main : Program () Model Msg
main =
    Browser.element { init = init, update = update, view = view, subscriptions = subscriptions }


{-| `lastRunSource` is a separate field from `source`, not the same one
reused, because an error's source-line snippet (see `viewResult` below)
has to be rendered against whatever text actually produced it — editing
the textarea after a failed run must not silently reattribute the old
error to a since-changed line.
-}
type alias Model =
    { source : String
    , lastRunSource : String
    , result : Maybe (Result Error ( Value, State ))
    }


init : () -> ( Model, Cmd Msg )
init _ =
    ( { source = "", lastRunSource = "", result = Nothing }, Cmd.none )


type Msg
    = ChangedSource String
    | ClickedRun
    | ClickedExample String
    | Tick Float


{-| Drains every `LogEntry` queued in `state` since the last drain and
hands them all to *one* `logToConsole` call, in order — `Cmd.none` if
none were queued (an empty list would be a harmless no-op port call
either way, but there's no reason to make one). Called from both
`ClickedRun` and `Tick` below, since either one could have run a
`Debug.log`/`Debug.log_debug`/`Debug.log_info`/`Debug.log_warning`/
`Debug.log_error` call (`ClickedRun` from the script's own top level,
`Tick` from a resumed thread's body).
-}
drainAndLog : State -> ( State, Cmd Msg )
drainAndLog state =
    let
        ( entries, state1 ) =
            Interpreter.drainLogs state
    in
    ( state1
    , if List.isEmpty entries then
        Cmd.none

      else
        logToConsole (List.map toPortEntry entries)
    )


toPortEntry : LogEntry -> { level : String, message : String }
toPortEntry entry =
    { level = consoleMethod entry.level, message = entry.message }


{-| The real `console.*` method each `LogLevel` maps to. None of the five
match their Zak-level `Debug.log*` names *literally* — `Debug.log` maps
to `console.log`, not a `console.print`/`console.debug`/... family this
already isn't — but each is still the obvious, predictable suffix once
the shared `Debug.log`/`Debug.log_` prefix is stripped off, except
`LogWarning`: `console.warn`, not `console.warning` (the one place the
browser API's own naming and Zak's diverge — `warning` chosen for
`Debug.log_warning` to read better as an imperative-verb suffix than the
browser's own noun-shaped `warn` would).
-}
consoleMethod : LogLevel -> String
consoleMethod level =
    case level of
        LogPrint ->
            "log"

        LogDebug ->
            "debug"

        LogInfo ->
            "info"

        LogWarning ->
            "warn"

        LogError ->
            "error"


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        ChangedSource source ->
            ( { model | source = source }, Cmd.none )

        ClickedRun ->
            let
                ( env, state ) =
                    Interpreter.initialWorld Dict.empty
            in
            case Interpreter.runIncremental env state model.source of
                Ok ( _, state1 ) ->
                    -- A required main() -- same willingness to let a
                    -- missing one surface as an ordinary
                    -- UndefinedName "main" failure, not a bespoke case
                    -- of its own, as Engine.Boot.callMain already uses
                    -- for the real game -- but "return main()", not
                    -- Engine.Boot's own bare "main()": that engine-side
                    -- call only cares about the WorldChanges main()
                    -- queues as a side effect, discarding its own
                    -- return value on purpose, while this tool's whole
                    -- job is showing that return value, so the
                    -- synthesized program needs its own explicit
                    -- return to carry it out.
                    case Interpreter.runIncremental env state1 "return main()" of
                        Ok ( value, state2 ) ->
                            let
                                ( state3, cmd ) =
                                    drainAndLog state2
                            in
                            ( { model | lastRunSource = model.source, result = Just (Ok ( value, state3 )) }, cmd )

                        (Err _) as result ->
                            ( { model | lastRunSource = model.source, result = Just result }, Cmd.none )

                (Err _) as result ->
                    -- A syntax/runtime error means nothing ran far enough
                    -- to have queued anything worth draining.
                    ( { model | lastRunSource = model.source, result = Just result }, Cmd.none )

        ClickedExample source ->
            -- Loads the example into the textarea without running it —
            -- "paste", not "run" — and clears any previous result, since
            -- it no longer corresponds to the source now showing.
            ( { model | source = source, result = Nothing }, Cmd.none )

        Tick deltaMs ->
            -- Advances every currently-suspended thread by one scheduler
            -- step (see `Zak.Interpreter.tick`'s own doc) -- `result`'s own
            -- `Value` (the top-level script's return value, captured the
            -- moment it returned) never changes here, only `State`, so a
            -- resumed thread's effects only ever become visible through
            -- `state.threads`/`state.heap`, rendered below by `viewThreads`
            -- -- or, for a `Debug.log`/`Debug.log_debug`/`Debug.log_info`/
            -- `Debug.log_warning`/`Debug.log_error` call
            -- made from inside a resumed thread body, drained here into a
            -- real console call the same way `ClickedRun` already does.
            -- Per-thread runtime errors from a bad resume are silently
            -- dropped for now (a `NativeThreadFunction`'s two natives
            -- can't actually raise one in practice -- see `Zak.Thread`'s
            -- own doc) rather than surfacing a second, parallel error
            -- channel alongside `result`'s own.
            case model.result of
                Just (Ok ( value, state )) ->
                    let
                        ( state1, _ ) =
                            Interpreter.tick (deltaMs / 1000) state

                        ( state2, cmd ) =
                            drainAndLog state1
                    in
                    ( { model | result = Just (Ok ( value, state2 )) }, cmd )

                _ ->
                    ( model, Cmd.none )


{-| Only subscribes to animation frames while there's actually a thread to
advance — an empty/errored/not-yet-run result has nothing for `Tick` to
do, so there's no reason to keep the browser ticking this tool for
nothing.
-}
subscriptions : Model -> Sub Msg
subscriptions model =
    case model.result of
        Just (Ok ( _, state )) ->
            if Dict.isEmpty state.threads then
                Sub.none

            else
                Browser.Events.onAnimationFrameDelta Tick

        _ ->
            Sub.none


view : Model -> Html Msg
view model =
    div
        [ style "display" "flex"
        , style "flex-direction" "column"
        , style "height" "100vh"
        , style "font-family" "-apple-system, sans-serif"
        ]
        [ div
            [ style "flex" "4"
            , style "display" "flex"
            , style "flex-direction" "column"
            , style "padding" "12px"
            , style "min-height" "0"
            ]
            [ div
                [ style "display" "flex"
                , style "gap" "8px"
                , style "margin-bottom" "8px"
                ]
                (List.map exampleButton examples)
            , textarea
                [ value model.source
                , onInput ChangedSource
                , placeholder "let main = function():\n    let x = 1\n    return Math.abs(-x)\nend"
                , style "flex" "1"
                , style "font-family" "ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
                , style "font-size" "14px"
                , style "resize" "none"
                , style "padding" "8px"
                ]
                []
            , button
                [ onClick ClickedRun
                , style "margin-top" "8px"
                , style "align-self" "flex-start"
                , style "padding" "8px 20px"
                , style "font-size" "14px"
                ]
                [ text "Run" ]
            ]
        , div
            [ style "flex" "1"
            , style "border-top" "2px solid #ccc"
            , style "padding" "12px"
            , style "overflow" "auto"
            , style "background" "#f6f8fa"
            , style "min-height" "0"
            ]
            [ pre
                [ style "margin" "0"
                , style "white-space" "pre-wrap"
                , style "font-family" "ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
                , style "color"
                    (if isError model.result then
                        "#c00"

                     else
                        "inherit"
                    )
                ]
                [ text (viewResult model.lastRunSource model.result) ]
            , viewThreads model.result
            ]
        ]


{-| "N threads still running" while `state.threads` is non-empty — the one
place this tool makes the scheduler itself observable, per this session's
whole point in wiring `Tick` up at all. Nothing to show once every thread
has finished (or none were ever spawned), matching `subscriptions`'s own
"nothing to advance" check.
-}
viewThreads : Maybe (Result Error ( Value, State )) -> Html Msg
viewThreads result =
    case result of
        Just (Ok ( _, state )) ->
            let
                count =
                    Dict.size state.threads
            in
            if count == 0 then
                text ""

            else
                div
                    [ style "margin-top" "8px"
                    , style "font-size" "13px"
                    , style "color" "#666"
                    ]
                    [ text
                        (String.fromInt count
                            ++ (if count == 1 then
                                    " thread still running…"

                                else
                                    " threads still running…"
                               )
                        )
                    ]

        _ ->
            text ""


exampleButton : ( String, String ) -> Html Msg
exampleButton ( label, source ) =
    button
        [ onClick (ClickedExample source)
        , style "padding" "6px 12px"
        , style "font-size" "13px"
        , style "background" "#eee"
        , style "border" "1px solid #ccc"
        , style "border-radius" "4px"
        , style "cursor" "pointer"
        ]
        [ text label ]



-- EXAMPLES


examples : List ( String, String )
examples =
    [ ( "Hello, world!", helloWorldExample )
    , ( "Fibonacci", fibonacciExample )
    , ( "Double an array", doubleArrayExample )
    , ( "Actor table", actorTableExample )
    , ( "Background thread", threadingExample )
    , ( "String.format", stringFormatExample )
    , ( "Logging", loggingExample )
    ]


helloWorldExample : String
helloWorldExample =
    """# The classic hello world — every script needs a main(), and its
# returned value is shown below
let main = function():
    return "Hello, world!"
end
"""


fibonacciExample : String
fibonacciExample =
    """# Recursive fibonacci — fib calls itself; main() returns the final call's value
let fib = function(n):
    if n < 2:
        return n
    end
    return fib(n - 1) + fib(n - 2)
end

let main = function():
    return fib(10)
end"""


doubleArrayExample : String
doubleArrayExample =
    """# Doubles every element of an array via Array.map
let double = function(x):
    return x * 2
end

let main = function():
    let numbers = [1, 2, 3, 4, 5]
    return Array.map(numbers, double)
end"""


actorTableExample : String
actorTableExample =
    """# A game actor table, created then updated
let main = function():
    let actor = {
        name = "Taylor",
        health = 100,
        position = { x = 0, y = 0 }
    }

    actor.health = actor.health - 25
    actor.position.x = 10

    return actor
end"""


threadingExample : String
threadingExample =
    """# Thread.start spawns a background thread -- its body runs
# immediately up to its own first wait_for, then the *caller*
# keeps going right away, without waiting. Click Run, then watch "threads
# still running…" below count down as the scheduler resumes it, once per
# second.
let main = function():
    let log = { value = "" }

    Thread.start(function():
        log.value = log.value ++ "A"
        Thread.wait_for(1.0)
        log.value = log.value ++ "B"
        Thread.wait_for(1.0)
        log.value = log.value ++ "C"
    end)

    # this runs immediately -- start never blocks its caller
    return log
end"""


stringFormatExample : String
stringFormatExample =
    """# String.format substitutes %s/%d/%f/%% in order from an Array of args
let main = function():
    let shots = 3.9
    return String.format("%d apples, %s left, that's %f%%!", [shots, "some", 100])
end"""


loggingExample : String
loggingExample =
    """# Debug.log/log_debug/log_info/log_warning/log_error all reach the real
# browser console (open DevTools to see these) -- each maps to
# console.log/debug/info/warn/error respectively, so the console's own
# filtering and coloring apply automatically, no UI of our own needed for
# that. Note: most browsers hide console.debug behind a "Verbose" filter
# by default.
let main = function():
    Debug.log("a plain message")
    Debug.log_debug("only visible with the console's Verbose filter enabled")
    Debug.log_info("an informational message")
    Debug.log_warning("something worth a second look")
    Debug.log_error("something actually wrong")

    return "check the browser console"
end
"""



-- RENDERING THE RESULT


{-| Recursively renders `value`'s actual contents using `state`'s heap.
`VArray`/`VTable` are just opaque heap ids on their own (see `Value`'s own
doc in `Zak.Runtime`) — `Debug.toString` alone would only ever show
`VArray 7`, never `[2, 4, 6, 8, 10]`. Rendering them meaningfully needs the
`State` they were produced against, which is why `ClickedRun` below reaches
for `Interpreter.initialWorld`/`runIncremental` (the same pair `run` itself
is built from) instead of the simpler `run`, which discards `State` once
it's done with it.

Cycle-guarded via `seen` — the ids currently being rendered on the path
from the root, not "ever seen anywhere" (so `[a, a]`, the same table
twice but not circular, still renders both) — because a genuinely
self-referential array (`Array.push(a, a)`) is completely legal Zak, and
this tool lets you type anything. `Zak.String`'s own `String.from` sidesteps
this by not recursing into `Array`/`Table` at all; this tool can afford to
recurse, since it's for interactive exploration, not a shipped game.
-}
renderValue : State -> Set Int -> Value -> String
renderValue state seen value =
    case value of
        VString s ->
            "\"" ++ s ++ "\""

        VNumber n ->
            String.fromFloat n

        VBool True ->
            "true"

        VBool False ->
            "false"

        VNil ->
            "nil"

        VArray id ->
            if Set.member id seen then
                "<cycle>"

            else
                Dict.get id state.arrayHeap
                    |> Maybe.withDefault Array.empty
                    |> Array.toList
                    |> List.map (renderValue state (Set.insert id seen))
                    |> String.join ", "
                    |> (\inner -> "[" ++ inner ++ "]")

        VTable id ->
            if Set.member id seen then
                "<cycle>"

            else
                Dict.get id state.heap
                    |> Maybe.withDefault Dict.empty
                    |> Dict.toList
                    |> List.map (\( name, fieldValue ) -> name ++ " = " ++ renderValue state (Set.insert id seen) fieldValue)
                    |> String.join ", "
                    |> (\inner -> "{ " ++ inner ++ " }")

        VFunction _ _ _ ->
            "<function>"

        VNative _ ->
            "<function>"

        VNativeThread _ ->
            "<function>"


{-| `source` is the script that actually produced `maybeResult` (see
`Model`'s own doc for why that's a separate field from whatever's
currently in the textarea) — needed here only to print the offending
line an error points at.
-}
viewResult : String -> Maybe (Result Error ( Value, State )) -> String
viewResult source maybeResult =
    case maybeResult of
        Nothing ->
            "(not run yet)"

        Just (Ok ( value, state )) ->
            renderValue state Set.empty value

        Just (Err error) ->
            formatError source error


{-| A one-line, plain-English description of a `Zak.Interpreter.Error`,
plus the exact source line it happened on with a `^` under the column it
happened at — this tool's one caller-facing improvement over
`Debug.toString`, which only ever dumps the raw constructor tree (fine
for a test's own `Expect.equal`, useless for a person actually writing a
script here).
-}
formatError : String -> Error -> String
formatError source error =
    case error of
        Interpreter.SyntaxError deadEnds ->
            formatSyntaxError source deadEnds

        Interpreter.RuntimeError runtimeError ->
            formatRuntimeError source runtimeError


{-| A `RuntimeError` reaching here is always `AtPosition`-tagged in
practice: `ClickedRun` runs `model.source` through `runIncremental`, then
`"return main()"` through a second `runIncremental` call against the
same accumulated state (a required `main`, same willingness to let a
missing one surface as an ordinary `UndefinedName "main"` failure, not a
bespoke case of its own, `Engine.Boot.callMain` already has for the real
game — though that one calls bare `"main()"`, discarding its own return
value on purpose, since only the `WorldChange`s it queues matter there;
this tool's whole job is showing that return value, hence the explicit
`return`), and every statement `execStatements` executes gets tagged on
its way out either way (see that function's own doc in
`Zak.Interpreter`) — `runExpr`, the one entry point that deliberately
never tags a position, is never called from this tool at all. A missing-
`main` error's own position is `{ row = 1, col = 1 }` relative to the
synthesized `"return main()"` string, not `model.source` — `errorBlock`
below still renders it against `source` regardless, so the line it
points at is coincidental, not meaningful; harmless in practice since
`UndefinedName "main"`'s own message is self-explanatory either way, and
not special-cased for the same "let it be an ordinary error" reason
`Engine.Boot.callMain` doesn't special-case it. The untagged branch below
still exists because `RuntimeError` itself carries no such guarantee
structurally — only degrading to a positionless message instead of
refusing to compile
or crashing outright, if that guarantee were ever weakened later.
-}
formatRuntimeError : String -> RuntimeError -> String
formatRuntimeError source runtimeError =
    case runtimeError of
        AtPosition position innerError ->
            errorBlock "Runtime error" position source (describeRuntimeError innerError)

        untaggedError ->
            "Runtime error: " ++ describeRuntimeError untaggedError


{-| The leaf `RuntimeError` variants, one plain-English sentence each —
mirrors `design/Zak Built-in Functions.md`'s own per-error phrasing where
one already exists, rather than inventing new wording for the same
condition.
-}
describeRuntimeError : RuntimeError -> String
describeRuntimeError runtimeError =
    case runtimeError of
        UndefinedName name ->
            "“" ++ name ++ "” is not defined"

        AlreadyDefined name ->
            "“" ++ name ++ "” is already defined in this scope"

        ConstReassigned name ->
            "“" ++ name ++ "” is const and cannot be reassigned"

        UndefinedField field ->
            "there is no field named “" ++ field ++ "”"

        NotATable value field ->
            describeValue value ++ " has no field “" ++ field ++ "” — it is not a table"

        NotAFunction value ->
            describeValue value ++ " is not a function, and cannot be called"

        WrongArgCount { expected, got } ->
            "expected " ++ pluralize expected "argument" ++ ", got " ++ String.fromInt got

        TypeError { expected, got } ->
            "expected a " ++ expected ++ ", but got " ++ describeValue got

        DivisionByZero explanation ->
            explanation

        DomainError explanation ->
            explanation

        AssertionFailed message ->
            message

        IndexOutOfBounds { index, length } ->
            "index " ++ formatNumber index ++ " is out of bounds — the array has " ++ pluralize length "element"

        NotAnInteger { index } ->
            "index " ++ formatNumber index ++ " is not a whole number"

        NegativeIndex { index } ->
            "index " ++ formatNumber index ++ " can't be negative"

        EmptyArray ->
            "the array is empty"

        SuspendedNotAllowed ->
            "this call can only suspend from inside a Thread.start body"

        FormatArgMismatch { expected, got } ->
            "String.format expected " ++ pluralize expected "argument" ++ ", got " ++ String.fromInt got

        UnknownFormatDirective directive ->
            "unknown String.format directive “" ++ directive ++ "”"

        ImportNotFound path ->
            "“" ++ path ++ "” was not found among the loaded Zak sources"

        ImportParseError path deadEnds ->
            case deepestDeadEnds deadEnds of
                Just ( position, problems ) ->
                    "“" ++ path ++ "” failed to parse at line " ++ String.fromInt position.row ++ ", column " ++ String.fromInt position.col ++ ": " ++ describeProblems problems

                Nothing ->
                    "“" ++ path ++ "” failed to parse"

        AtPosition _ innerError ->
            -- `tagPosition` only ever wraps once (see its own doc), so
            -- this never actually recurses in practice — kept only so
            -- this match stays exhaustive without a wildcard swallowing
            -- a real future variant by accident.
            describeRuntimeError innerError


{-| A value mentioned *inside* a `RuntimeError` (`NotATable`'s/
`NotAFunction`'s/`TypeError`'s own payload) can't be rendered the same
way a successful result is (`renderValue`, above): that needs a `State`
to resolve a `VArray`/`VTable` id against its heap, and `runIncremental`
returns no `State` at all on `Err` — evaluation stopped before producing
one. So this stays deliberately shallow: enough to say *what kind* of
thing was found, not a full recursive rendering of its contents.
-}
describeValue : Value -> String
describeValue value =
    case value of
        VString s ->
            "the string \"" ++ s ++ "\""

        VNumber n ->
            "the number " ++ formatNumber n

        VBool True ->
            "the boolean true"

        VBool False ->
            "the boolean false"

        VNil ->
            "nil"

        VArray _ ->
            "an array"

        VTable _ ->
            "a table"

        VFunction _ _ _ ->
            "a function"

        VNative _ ->
            "a function"

        VNativeThread _ ->
            "a function"


{-| `elm/parser` accumulates one `DeadEnd` per alternative a `P.oneOf`
tried and abandoned, not just the one that "really" failed — most of
them are shallow, uninteresting backtracks (an earlier alternative bailing
after only a character or two). The `DeadEnd`(s) that got *furthest*
into the input before giving up are the ones actually worth showing;
picking the single deepest `(row, col)` and keeping only the `DeadEnd`s
that reached it is `elm/parser`'s own documented technique for this
(see the "Tiny Interpreters" series `Zak.Parser`'s own doc already cites),
not something invented here.
-}
formatSyntaxError : String -> List DeadEnd -> String
formatSyntaxError source deadEnds =
    case deepestDeadEnds deadEnds of
        Nothing ->
            -- `Parser.run` only ever produces a non-empty `DeadEnd` list
            -- on `Err` — this branch is unreachable in practice, kept
            -- only so this function stays total.
            "Syntax error."

        Just ( position, problems ) ->
            errorBlock "Syntax error" position source (describeProblems problems)


deepestDeadEnds : List DeadEnd -> Maybe ( Position, List Problem )
deepestDeadEnds deadEnds =
    case deadEnds of
        [] ->
            Nothing

        first :: rest ->
            let
                deepest =
                    List.foldl
                        (\candidate best ->
                            if ( candidate.row, candidate.col ) > ( best.row, best.col ) then
                                candidate

                            else
                                best
                        )
                        first
                        rest
            in
            Just
                ( { row = deepest.row, col = deepest.col }
                , (first :: rest)
                    |> List.filter (\d -> d.row == deepest.row && d.col == deepest.col)
                    |> List.map .problem
                    |> dedupe
                )


{-| A custom `Zak.Parser`/`Zak.Lexer` message (`P.problem "..."`, e.g.
"break can only appear inside a while/for loop body") is already a
complete, specific sentence — shown as-is, in preference to whatever
generic `ExpectingSymbol`/`ExpectingKeyword` alternatives failed
alongside it at the same position, since those would only restate the
same spot in vaguer terms. Only once every alternative at the deepest
position turns out to be one of `elm/parser`'s own generic problems does
this fall back to combining them into one "expected ... or ..." sentence.
-}
describeProblems : List Problem -> String
describeProblems problems =
    let
        customMessages =
            problems
                |> List.filterMap
                    (\p ->
                        case p of
                            Problem message ->
                                Just message

                            _ ->
                                Nothing
                    )
    in
    if not (List.isEmpty customMessages) then
        String.join "; " customMessages

    else
        "expected " ++ String.join ", or " (List.map expectationText problems)


{-| What `elm/parser` was expecting to find next, phrased to slot
directly after "expected " in `describeProblems` above. Zak's own
lexer/parser only ever actually produces `ExpectingSymbol`/
`ExpectingKeyword`/`UnexpectedChar`/`ExpectingEnd`/`Problem` in
practice (see `Zak.Lexer`/`Zak.Parser`'s own combinator choices — no
`P.int`/`P.float`/`P.variable` anywhere in either), but this still
covers every constructor `elm/parser`'s own `Problem` type has, so this
stays exhaustive rather than silently going generic if a future change
ever introduces one of the others.
-}
expectationText : Problem -> String
expectationText problem =
    case problem of
        Expecting s ->
            "“" ++ s ++ "”"

        ExpectingInt ->
            "a whole number"

        ExpectingHex ->
            "a hexadecimal number"

        ExpectingOctal ->
            "an octal number"

        ExpectingBinary ->
            "a binary number"

        ExpectingFloat ->
            "a number"

        ExpectingNumber ->
            "a number"

        ExpectingVariable ->
            "a name"

        ExpectingSymbol s ->
            "“" ++ s ++ "”"

        ExpectingKeyword s ->
            "“" ++ s ++ "”"

        ExpectingEnd ->
            "the end of the program"

        UnexpectedChar ->
            "something else here"

        Problem message ->
            message

        BadRepeat ->
            "something else here"


{-| The shared rendering both `formatRuntimeError` and `formatSyntaxError`
funnel through: a header naming what kind of error this is and where, the
exact source line at `position.row` with a `^` under `position.col`, and
`message` underneath. `position.row`/`.col` are both 1-based, matching
`elm/parser`'s own convention (and `Zak.Parser.position`'s, which reads
them straight from it) — subtracted back down to 0-based only where this
needs to index into `sourceLines`.
-}
errorBlock : String -> Position -> String -> String -> String
errorBlock kind position source message =
    kind
        ++ " at line "
        ++ String.fromInt position.row
        ++ ", column "
        ++ String.fromInt position.col
        ++ ":\n\n"
        ++ sourceLineSnippet source position
        ++ "\n\n"
        ++ message


{-| The one source line `position.row` names, indented under a caret
pointing at `position.col` — `""` (so `errorBlock` above prints two bare
newlines, not a broken snippet) if `position.row` somehow doesn't name a
real line in `source` at all, which is only possible if this were ever
called against a `source` other than the one that actually produced
`position` in the first place.
-}
sourceLineSnippet : String -> Position -> String
sourceLineSnippet source position =
    case List.head (List.drop (position.row - 1) (String.split "\n" source)) of
        Nothing ->
            ""

        Just line ->
            "    " ++ line ++ "\n    " ++ String.repeat (max 0 (position.col - 1)) " " ++ "^"


pluralize : Int -> String -> String
pluralize count singular =
    String.fromInt count
        ++ " "
        ++ singular
        ++ (if count == 1 then
                ""

            else
                "s"
           )


{-| `index`/`Math` results are always a `Float` under the hood (Zak has
only one `Number` type), but a whole-number index displayed as `3.0`
reads as a mistake, not a value — shown as `3` whenever it actually is
one, the fractional form only when it genuinely isn't (which is
precisely the interesting case for `NotAnInteger`'s own message).
-}
formatNumber : Float -> String
formatNumber n =
    if n == toFloat (round n) then
        String.fromInt (round n)

    else
        String.fromFloat n


dedupe : List a -> List a
dedupe =
    List.foldl
        (\x acc ->
            if List.member x acc then
                acc

            else
                acc ++ [ x ]
        )
        []


isError : Maybe (Result Error ( Value, State )) -> Bool
isError maybeResult =
    case maybeResult of
        Just (Err _) ->
            True

        _ ->
            False
