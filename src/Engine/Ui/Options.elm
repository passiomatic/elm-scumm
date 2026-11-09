module Engine.Ui.Options exposing (Msg, dialogId, update, view)

{-| The options dialog, a minimal take on DeloresDev's options screen
(`Options.dinky`): the music and sound effects volumes, 0 to 100% in
steps of 10%, the text speed, and "Restart game".

As in DeloresDev, a volume slider is the group's mix volume itself
(`soundMixVolume`), so the music starts at its default, 10%
(`Engine.Sound`'s `defaultMusicVolume`). DeloresDev's sliders go up
to 200%; these stop at 100%.

The text speed (`Game.textSpeed`) is one of DeloresDev's seven, from
slowest to fastest (`textSpeeds`); its slider steps from one to the
next.

It's a modal `<dialog>`: always in the page, shown by `showModal()`, which
Elm can't call, so `Main` asks `game.html` through a port, with
`dialogId`. The dialog closes itself, on Done (a `method="dialog"` form) or
Esc, and its `close` event tells `Main`.

"Restart game" is DeloresDev's "Delete all progress and quit", without its
confirmation for now: `restart` deletes the saved game and starts a new
one (`design/Save Games.md`).

-}

import Engine.Sound as Sound exposing (Group(..), Sounds)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Json.Decode as Decode
import List.Extra


{-| The text speeds, slowest first: their names and how much they
multiply a line's time, DeloresDev's (`Options.dinky:345-351`).
-}
textSpeeds : List ( String, Float )
textSpeeds =
    [ ( "slowest", 2 )
    , ( "slower", 1.5 )
    , ( "slow", 1.25 )
    , ( "normal", 1 )
    , ( "fast", 0.75 )
    , ( "faster", 0.5 )
    , ( "fastest", 0.25 )
    ]


type Msg
    = MusicVolumeChanged Float
    | EffectsVolumeChanged Float
    | TextSpeedChanged Float


dialogId : String
dialogId =
    "options"


update : Msg -> { a | sounds : Sounds, textSpeed : Float } -> { a | sounds : Sounds, textSpeed : Float }
update msg settings =
    case msg of
        MusicVolumeChanged volume ->
            { settings | sounds = Sound.setMixVolume Music volume settings.sounds }

        EffectsVolumeChanged volume ->
            { settings | sounds = Sound.setMixVolume Effects volume settings.sounds }

        TextSpeedChanged speed ->
            { settings | textSpeed = speed }


view : { toMsg : Msg -> msg, closed : msg, restart : msg } -> { a | sounds : Sounds, textSpeed : Float } -> Html msg
view { toMsg, closed, restart } settings =
    H.node "dialog"
        [ A.id dialogId
        , A.class "options"
        , A.attribute "aria-label" "Options"
        , Events.on "close" (Decode.succeed closed)
        ]
        [ H.form [ A.method "dialog" ]
            [ volumeSlider "Music" (Sound.mixVolume Music settings.sounds) (MusicVolumeChanged >> toMsg)
            , volumeSlider "Sound effects" (Sound.mixVolume Effects settings.sounds) (EffectsVolumeChanged >> toMsg)
            , textSpeedSlider settings.textSpeed (TextSpeedChanged >> toMsg)
            , H.div [ A.class "options__actions" ]
                [ H.button [ A.type_ "button", A.class "btn", Events.onClick restart ] [ H.text "Restart game" ]
                , H.button [ A.class "btn" ] [ H.text "Done" ]
                ]
            ]
        ]


volumeSlider : String -> Float -> (Float -> msg) -> Html msg
volumeSlider label volume changed =
    let
        percent =
            round (volume * 100)
    in
    slider
        { label = label
        , max = 100
        , step = 10
        , value = percent
        , shown = String.fromInt percent ++ "%"
        , changed = \value -> changed (toFloat value / 100)
        }


textSpeedSlider : Float -> (Float -> msg) -> Html msg
textSpeedSlider textSpeed changed =
    let
        index =
            List.Extra.findIndex (\( _, speed ) -> speed == textSpeed) textSpeeds
                |> Maybe.withDefault 0
    in
    slider
        { label = "Text speed"
        , max = List.length textSpeeds - 1
        , step = 1
        , value = index
        , shown = List.Extra.getAt index textSpeeds |> Maybe.map Tuple.first |> Maybe.withDefault ""
        , changed = \value -> List.Extra.getAt value textSpeeds |> Maybe.map Tuple.second |> Maybe.withDefault textSpeed |> changed
        }


{-| A row of the dialog: `label`, a range from 0 to `max` in steps of
`step`, at `value`, and `shown` next to it.
-}
slider : { label : String, max : Int, step : Int, value : Int, shown : String, changed : Int -> msg } -> Html msg
slider { label, max, step, value, shown, changed } =
    H.label [ A.class "options__slider" ]
        [ H.span [] [ H.text label ]
        , H.input
            [ A.type_ "range"
            , A.min "0"
            , A.max (String.fromInt max)
            , A.step (String.fromInt step)
            , A.value (String.fromInt value)
            , Events.on "input" (Decode.at [ "target", "valueAsNumber" ] Decode.int |> Decode.map changed)
            ]
            []
        , H.output [] [ H.text shown ]
        ]
