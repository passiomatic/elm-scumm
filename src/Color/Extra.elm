module Color.Extra exposing (codec, fromString, parse, toString)

{-| Extras for `avh4/elm-color`'s `Color`, like `AltMath.Vector2.Extra`
for vectors: the CSS-style hex string round trip (`toString`/
`fromString`), and the `Codec` built on it, which every color in the
game's JSON files goes through (a room's ambient light, its lights).

Built on `rtfeldman/elm-hex` (byte <-> hex-digit pair) and `Bitwise`
(extracting each byte from the parsed integer).
-}

import Bitwise
import Codec exposing (Codec)
import Color exposing (Color)
import Hex


{-| `#rrggbbaa` hex strings, through `toString`/`fromString`.
-}
codec : Codec Color
codec =
    Codec.map fromString toString Codec.string


{-| Always encodes all four channels, `#rrggbbaa` — even fully-opaque
colors get an explicit `ff`, so encoding has one canonical shape rather
than conditionally omitting alpha. `fromString` is the lenient side of
this pair: it accepts the shorter `#rrggbb` form too, for values that
predate alpha (e.g. `Bank.json`'s `ambientLight`, ported from DeloresDev's
own alpha-less-in-practice color strings).
-}
toString : Color -> String
toString value =
    let
        byteToHex f =
            (if f >= 1 then
                255

             else
                floor (f * 256)
            )
                |> Hex.toString
                |> String.padLeft 2 '0'

        rgba =
            Color.toRgba value
    in
    "#"
        ++ byteToHex rgba.red
        ++ byteToHex rgba.green
        ++ byteToHex rgba.blue
        ++ byteToHex rgba.alpha


{-| Accepts both `#rrggbb` and `#rrggbbaa` (a leading `#` is required
either way) — alpha defaults to fully opaque (`1.0`) when the shorter,
6-digit form is given. An unparseable string (wrong length, non-hex
characters) decodes to black, matching the original `SaveGame.elm`
behavior (`Result.withDefault 0`) rather than failing outright — needed
anyway since it's the total `String -> Color` half of `codec`, which has
no failure path of its own.
-}
fromString : String -> Color
fromString value =
    parse value |> Maybe.withDefault Color.black


{-| The strict side of `fromString`: `Nothing` for anything that isn't
`#rrggbb` or `#rrggbbaa`, for callers that report a bad color instead of
drawing black (`Scene.flash`).
-}
parse : String -> Maybe Color
parse value =
    let
        hexDigits =
            String.dropLeft 1 value

        byteAt parsed shift =
            Bitwise.shiftRightBy shift parsed
                |> Bitwise.and 0xFF
                |> toFloat
                |> (\b -> b / 255)
    in
    if not (String.startsWith "#" value) || not (String.all Char.isHexDigit hexDigits) then
        Nothing

    else
        case ( String.length hexDigits, Hex.fromString (String.toLower hexDigits) ) of
            ( 8, Ok parsed ) ->
                Just (Color.rgba (byteAt parsed 24) (byteAt parsed 16) (byteAt parsed 8) (byteAt parsed 0))

            ( 6, Ok parsed ) ->
                Just (Color.rgba (byteAt parsed 16) (byteAt parsed 8) (byteAt parsed 0) 1.0)

            _ ->
                Nothing
