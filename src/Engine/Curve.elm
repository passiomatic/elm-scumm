module Engine.Curve exposing
    ( Curve(..)
    , ease
    , fromName
    , toName
    )

{-| How a change over time is spread out: a slide with `EASE_IN` starts
slow and speeds up. DeloresDev's interpolation constants (`Defines.dinky`),
for `Actor.set_offset`'s slides (`Engine.Motor`).

DeloresDev defines six curves, and its scripts use four of them:
`EASE_OUT` (15 times: the inventory's slide-in, the ending), `LINEAR` (7:
the BookStore's rats, the stars' twinkling, the credits), `EASE_IN` (5:
the jail door, the ending) and `EASE_INOUT` (2: the BookStore's ladders).
Left out:

  - `SLOW_EASE_IN` and `SLOW_EASE_OUT`: no script uses them, and in TWP
    they're the same functions as `EASE_IN` and `EASE_OUT` (`easing.h`);
  - the `SWING`, `LOOPING` and `STOP_LOOPING` flags combined with a
    curve: no script uses them on a curve.

The shapes are TWP's (`engines/twp/easing.h`), since DeloresDev's engine
isn't public: quartic, which `elm-community/easing-functions` has exactly.

-}

import Ease


type Curve
    = Linear
    | EaseIn
    | EaseOut
    | EaseInOut


{-| A curve from its name in scripts (`LINEAR`, `EASE_IN`, `EASE_OUT`,
`EASE_INOUT` in `Game/Helpers.zak`), or `Nothing` for any other name.
-}
fromName : String -> Maybe Curve
fromName name =
    case name of
        "linear" ->
            Just Linear

        "ease_in" ->
            Just EaseIn

        "ease_out" ->
            Just EaseOut

        "ease_inout" ->
            Just EaseInOut

        _ ->
            Nothing


toName : Curve -> String
toName curve =
    case curve of
        Linear ->
            "linear"

        EaseIn ->
            "ease_in"

        EaseOut ->
            "ease_out"

        EaseInOut ->
            "ease_inout"


{-| How far along a change is, from 0 to 1, at `progress` of its time,
also from 0 to 1 (clamped to it):

  - `Linear`: `t`;
  - `EaseIn`: `t⁴`, slow to start;
  - `EaseOut`: `1 − (1 − t)⁴`, slow to end;
  - `EaseInOut`: `8t⁴` for the first half, mirrored for the second.

-}
ease : Curve -> Float -> Float
ease curve progress =
    let
        easing =
            case curve of
                Linear ->
                    Ease.linear

                EaseIn ->
                    Ease.inQuart

                EaseOut ->
                    Ease.outQuart

                EaseInOut ->
                    Ease.inOutQuart
    in
    easing (clamp 0 1 progress)
