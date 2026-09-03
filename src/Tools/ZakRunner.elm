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
import Dict
import Html exposing (Html, button, div, pre, text, textarea)
import Html.Attributes exposing (placeholder, style, value)
import Html.Events exposing (onClick, onInput)
import Set exposing (Set)
import Zak.Interpreter as Interpreter exposing (Error)
import Zak.Runtime exposing (State, Value(..))


main : Program () Model Msg
main =
    Browser.sandbox { init = init, update = update, view = view }


type alias Model =
    { source : String
    , result : Maybe (Result Error ( Value, State ))
    }


init : Model
init =
    { source = "", result = Nothing }


type Msg
    = ChangedSource String
    | ClickedRun
    | ClickedExample String


update : Msg -> Model -> Model
update msg model =
    case msg of
        ChangedSource source ->
            { model | source = source }

        ClickedRun ->
            let
                ( env, state ) =
                    Interpreter.initialWorld Dict.empty
            in
            { model | result = Just (Interpreter.runIncremental env state model.source) }

        ClickedExample source ->
            -- Loads the example into the textarea without running it —
            -- "paste", not "run" — and clears any previous result, since
            -- it no longer corresponds to the source now showing.
            { model | source = source, result = Nothing }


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
            ]
        ]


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
