module Engine.Options exposing (Options, decode, default, encode, textSpeeds)

{-| The player's options: what the options dialog (`Engine.Ui.Options`)
changes, and the browser keeps between sessions, as `game.html` stores
the saved game. DeloresDev keeps them as user preferences
(`getuserpref`/`setuserpref`, `Settings.dinky`).

`musicVolume` and `effectsVolume` are the two groups' mix volumes
(`Engine.Sound`'s `setMixVolume`), from 0 to 1. `textSpeed` multiplies
the time a line stays up (`Game.textSpeed`), one of `textSpeeds`.

They're stored as JSON, `{"music_volume": 0.1, "effects_volume": 1,
"text_speed": 1}`. Reading them never fails: a field that's missing or
can't be read, a volume out of range, or a text speed that isn't one of
`textSpeeds` is its default, and so is everything when the JSON itself
doesn't read.

-}

import Engine.Sound as Sound
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode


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


type alias Options =
    { musicVolume : Float
    , effectsVolume : Float
    , textSpeed : Float
    }


{-| The options before the player changes any: the music at
`Sound.defaultMusicVolume`, the effects at full volume, the text at
normal speed.
-}
default : Options
default =
    { musicVolume = Sound.defaultMusicVolume
    , effectsVolume = 1
    , textSpeed = 1
    }


{-| The options stored as `json`, each one that doesn't read at its
default.
-}
decode : String -> Options
decode json =
    Decode.decodeString decoder json
        |> Result.withDefault default


decoder : Decoder Options
decoder =
    Decode.map3 Options
        (fieldOr "music_volume" volume default.musicVolume)
        (fieldOr "effects_volume" volume default.effectsVolume)
        (fieldOr "text_speed" textSpeed default.textSpeed)


fieldOr : String -> Decoder a -> a -> Decoder a
fieldOr name fieldDecoder fallback =
    Decode.oneOf [ Decode.field name fieldDecoder, Decode.succeed fallback ]


volume : Decoder Float
volume =
    Decode.float |> Decode.map (clamp 0 1)


textSpeed : Decoder Float
textSpeed =
    Decode.float
        |> Decode.andThen
            (\speed ->
                if List.any (\( _, known ) -> known == speed) textSpeeds then
                    Decode.succeed speed

                else
                    Decode.fail ("not a text speed: " ++ String.fromFloat speed)
            )


{-| The options as JSON, to store.
-}
encode : Options -> String
encode options =
    Encode.object
        [ ( "music_volume", Encode.float options.musicVolume )
        , ( "effects_volume", Encode.float options.effectsVolume )
        , ( "text_speed", Encode.float options.textSpeed )
        ]
        |> Encode.encode 0
