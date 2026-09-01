module ZakRunner exposing (main)

{-| A small standalone tool for writing and running Zak programs, separate
from the actual game (`Main.elm`). A textarea for source on top, a "Run"
button, and the evaluated result (or error) at the bottom.

Build/run it on its own, e.g.:

    elm reactor

then open `src/ZakRunner.elm`, or `elm make src/ZakRunner.elm --output=zak-runner.html`.
-}

import Browser
import Dict
import Html exposing (Html, button, div, pre, text, textarea)
import Html.Attributes exposing (placeholder, style, value)
import Html.Events exposing (onClick, onInput)
import Zak.Interpreter as Interpreter exposing (Error)
import Zak.Runtime exposing (Value)


main : Program () Model Msg
main =
    Browser.sandbox { init = init, update = update, view = view }


type alias Model =
    { source : String
    , result : Maybe (Result Error Value)
    }


init : Model
init =
    { source = "", result = Nothing }


type Msg
    = ChangedSource String
    | ClickedRun


update : Msg -> Model -> Model
update msg model =
    case msg of
        ChangedSource source ->
            { model | source = source }

        ClickedRun ->
            { model | result = Just (Interpreter.run Dict.empty model.source) }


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
            [ textarea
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


{-| Uses `Debug.toString` rather than a hand-written pretty-printer — good
enough for a small dev tool, and note it's necessarily incomplete for
`VRecord`: the heap that holds a record's actual fields is private to
`Zak.Interpreter`, so from outside all a `VRecord` can show is its opaque
id, not its contents.
-}
viewResult : Maybe (Result Error Value) -> String
viewResult maybeResult =
    case maybeResult of
        Nothing ->
            "(not run yet)"

        Just (Ok value) ->
            Debug.toString value

        Just (Err error) ->
            "An error occured while running program:\n\n" ++ Debug.toString error


isError : Maybe (Result Error Value) -> Bool
isError maybeResult =
    case maybeResult of
        Just (Err _) ->
            True

        _ ->
            False
