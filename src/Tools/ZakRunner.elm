module Tools.ZakRunner exposing (main)

{-| A small standalone tool for writing and running Zak programs, separate
from the actual game (`Main.elm`). A row of example buttons, a textarea for
source, a "Run" button, and the evaluated result (or error) at the bottom.

Build/run it on its own, e.g.:

    elm reactor

then open `src/Tools/ZakRunner.elm`, or `elm make src/Tools/ZakRunner.elm --output=zak-runner.html` (or just `npm run zak`).
-}

import Array
import Browser
import Browser.Events
import Dict
import Html exposing (Html, button, div, pre, text, textarea)
import Html.Attributes exposing (placeholder, style, value)
import Html.Events exposing (onClick, onInput)
import Set exposing (Set)
import Zak.Interpreter as Interpreter exposing (Error)
import Zak.Runtime exposing (State, Value(..))


main : Program () Model Msg
main =
    Browser.element { init = init, update = update, view = view, subscriptions = subscriptions }


type alias Model =
    { source : String
    , result : Maybe (Result Error ( Value, State ))
    }


init : () -> ( Model, Cmd Msg )
init _ =
    ( { source = "", result = Nothing }, Cmd.none )


type Msg
    = ChangedSource String
    | ClickedRun
    | ClickedExample String
    | Tick Float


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
            ( { model | result = Just (Interpreter.runIncremental env state model.source) }, Cmd.none )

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
            -- `state.threads`/`state.heap`, rendered below by `viewThreads`.
            -- Per-thread runtime errors from a bad resume are silently
            -- dropped for now (a `NativeThreadFunction`'s three natives
            -- can't actually raise one in practice -- see `Zak.Threading`'s
            -- own doc) rather than surfacing a second, parallel error
            -- channel alongside `result`'s own.
            case model.result of
                Just (Ok ( value, state )) ->
                    let
                        ( state1, _ ) =
                            Interpreter.tick (deltaMs / 1000) state
                    in
                    ( { model | result = Just (Ok ( value, state1 )) }, Cmd.none )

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
            [ style "flex" "1"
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
                , placeholder "let x = 1\nreturn Math.abs(-x)"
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
                [ text (viewResult model.result) ]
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
    , ( "Actor record", actorRecordExample )
    , ( "Background thread", threadingExample )
    , ( "String.format", stringFormatExample )
    ]


helloWorldExample : String
helloWorldExample =
    """# The classic hello world — the returned value is shown below
return "Hello, world!"
"""


fibonacciExample : String
fibonacciExample =
    """# Recursive fibonacci — fib calls itself; the final call's value is returned
let fib = function(n):
    if n < 2:
        return n
    end
    return fib(n - 1) + fib(n - 2)
end

return fib(10)"""


doubleArrayExample : String
doubleArrayExample =
    """# Doubles every element of an array via Array.map
let double = function(x):
    return x * 2
end

let numbers = [1, 2, 3, 4, 5]
return Array.map(double, numbers)"""


actorRecordExample : String
actorRecordExample =
    """# A game actor record, created then updated
let actor = {
    name = "Taylor",
    health = 100,
    position = { x = 0, y = 0 }
}

actor.health = actor.health - 25
actor.position.x = 10

return actor"""


threadingExample : String
threadingExample =
    """# Threading.start_thread spawns a background thread -- its body runs
# immediately up to its own first yield_time/yield_here, then the *caller*
# keeps going right away, without waiting. Click Run, then watch "threads
# still running…" below count down as the scheduler resumes it, once per
# second.
let log = { value = "" }

Threading.start_thread(function():
    log.value = log.value ++ "A"
    Threading.yield_time(1.0)
    log.value = log.value ++ "B"
    Threading.yield_time(1.0)
    log.value = log.value ++ "C"
end)

# this runs immediately -- start_thread never blocks its caller
return log"""


stringFormatExample : String
stringFormatExample =
    """# String.format substitutes %s/%d/%f/%% in order from an Array of args
let shots = 3.9
return String.format("%d apples, %s left, that's %f%%!", [shots, "some", 100])"""



-- RENDERING THE RESULT


{-| Recursively renders `value`'s actual contents using `state`'s heap.
`VArray`/`VRecord` are just opaque heap ids on their own (see `Value`'s own
doc in `Zak.Runtime`) — `Debug.toString` alone would only ever show
`VArray 7`, never `[2, 4, 6, 8, 10]`. Rendering them meaningfully needs the
`State` they were produced against, which is why `ClickedRun` below reaches
for `Interpreter.initialWorld`/`runIncremental` (the same pair `run` itself
is built from) instead of the simpler `run`, which discards `State` once
it's done with it.

Cycle-guarded via `seen` — the ids currently being rendered on the path
from the root, not "ever seen anywhere" (so `[a, a]`, the same record
twice but not circular, still renders both) — because a genuinely
self-referential array (`Array.push(a, a)`) is completely legal Zak, and
this tool lets you type anything. `Zak.String`'s own `String.from` sidesteps
this by not recursing into `Array`/`Record` at all; this tool can afford to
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

        VRecord id ->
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


viewResult : Maybe (Result Error ( Value, State )) -> String
viewResult maybeResult =
    case maybeResult of
        Nothing ->
            "(not run yet)"

        Just (Ok ( value, state )) ->
            renderValue state Set.empty value

        Just (Err error) ->
            "An error occured while running program:\n\n" ++ Debug.toString error


isError : Maybe (Result Error ( Value, State )) -> Bool
isError maybeResult =
    case maybeResult of
        Just (Err _) ->
            True

        _ ->
            False
