module Engine.Helpers exposing
    ( colorToString
    , nonEmpty
    , stringToColor
    )

{-| Shared hex-string `Color` conversions — originally extracted from
`SaveGame.elm`'s own private `colorToString`/`stringToColor` (written for
the now-removed `Actor.textColor`, dead weight since nothing ever read
`talk_color` back out of Zak into it) since `Engine.Scene.ambientLight`
needs the exact same kind of round-trip, and duplicating the logic
per-caller wasn't worth it. `SaveGame.elm` no longer has a color field of
its own to encode, so `Engine.Scene` is this module's only real caller
today.

Encodes/decodes `avh4/elm-color`'s `Color` as a CSS-style hex string, using
`rtfeldman/elm-hex` (byte <-> hex-digit-pair) and `Bitwise` (extracting each
byte from the parsed integer) for the round trip — the same building blocks
the original `SaveGame.elm` implementation used, just parameterized over a
4th (alpha) byte.

-}

import Bitwise
import Color exposing (Color)
import Hex


{-| Always encodes all four channels, `#rrggbbaa` — even fully-opaque
colors get an explicit `ff`, so encoding has one canonical shape rather
than conditionally omitting alpha. `stringToColor` is the lenient side of
this pair: it accepts the shorter `#rrggbb` form too, for values that
predate alpha (e.g. `Bank.json`'s `ambientLight`, ported from DeloresDev's
own alpha-less-in-practice color strings).
-}
colorToString : Color -> String
colorToString value =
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
anyway since this is meant to be used as the total `String -> Color` half
of a `Codec.map` pair, which has no failure path of its own.
-}
stringToColor : String -> Color
stringToColor value =
    let
        hexDigits =
            String.dropLeft 1 value

        parsed =
            Hex.fromString hexDigits |> Result.withDefault 0

        byteAt shift =
            Bitwise.shiftRightBy shift parsed
                |> Bitwise.and 0xFF
                |> toFloat
                |> (\b -> b / 255)
    in
    if String.length hexDigits == 8 then
        Color.rgba (byteAt 24) (byteAt 16) (byteAt 8) (byteAt 0)

    else
        Color.rgba (byteAt 16) (byteAt 8) (byteAt 0) 1.0


{-| `Nothing` for an empty list -- pairs with `Codec.optionalField` so an
empty list and an absent JSON key decode/encode the same way, rather than
writing e.g. `"frames": []` explicitly. Shared by `Engine.Animation` and
`Engine.Scene`, both of which decode several fields with this exact
"absent means empty, not an error" shape.
-}
nonEmpty : (a -> List b) -> a -> Maybe (List b)
nonEmpty get value =
    case get value of
        [] ->
            Nothing

        list ->
            Just list
