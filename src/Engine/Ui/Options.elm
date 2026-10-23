module Engine.Ui.Options exposing (Msg, dialogId, update, view)

{-| The options dialog, a minimal take on DeloresDev's options screen
(`Options.dinky`): the music and sound effects volumes, 0 to 100% in
steps of 10%.

As in DeloresDev, a slider is the group's mix volume itself
(`soundMixVolume`), so the music starts at its default, 10%
(`Engine.Sound`'s `defaultMusicVolume`). DeloresDev's sliders go up
to 200%; these stop at 100%.

It's a modal `<dialog>`: always in the page, shown by `showModal()`, which
Elm can't call, so `Main` asks `game.html` through a port, with
`dialogId`. The dialog closes itself, on Done (a `method="dialog"` form) or
Esc, and its `close` event tells `Main`.

-}

import Engine.Sound as Sound exposing (Group(..), Sounds)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Json.Decode as Decode


type Msg
    = MusicVolumeChanged Float
    | EffectsVolumeChanged Float


dialogId : String
dialogId =
    "options"


{-| The `paused` group follows the music, as in DeloresDev
(`Options.dinky:298-299`).
-}
update : Msg -> Sounds -> Sounds
update msg sounds =
    case msg of
        MusicVolumeChanged volume ->
            sounds
                |> Sound.setMixVolume Music volume
                |> Sound.setMixVolume Paused volume

        EffectsVolumeChanged volume ->
            Sound.setMixVolume Effects volume sounds


view : { toMsg : Msg -> msg, closed : msg } -> Sounds -> Html msg
view { toMsg, closed } sounds =
    H.node "dialog"
        [ A.id dialogId
        , A.class "options"
        , A.attribute "aria-label" "Options"
        , Events.on "close" (Decode.succeed closed)
        ]
        [ H.form [ A.method "dialog" ]
            [ slider "Music" (Sound.mixVolume Music sounds) (MusicVolumeChanged >> toMsg)
            , slider "Sound effects" (Sound.mixVolume Effects sounds) (EffectsVolumeChanged >> toMsg)
            , H.div [ A.class "options__actions" ]
                [ H.button [ A.class "btn" ] [ H.text "Done" ] ]
            ]
        ]


slider : String -> Float -> (Float -> msg) -> Html msg
slider label volume changed =
    let
        percent =
            String.fromInt (round (volume * 100))
    in
    H.label [ A.class "options__slider" ]
        [ H.span [] [ H.text label ]
        , H.input
            [ A.type_ "range"
            , A.min "0"
            , A.max "100"
            , A.step "10"
            , A.value percent
            , Events.on "input" (Decode.at [ "target", "valueAsNumber" ] Decode.float |> Decode.map (\value -> changed (value / 100)))
            ]
            []
        , H.output [] [ H.text (percent ++ "%") ]
        ]
