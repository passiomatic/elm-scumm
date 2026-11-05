module Test.Engine.Lighting exposing (suite)

{-| The cases come from DeloresDev's own dev build, measured from its
screenshots (`design/Lighting.md`, "Measured against DeloresDev
screenshots"), with the scenes' real converted light data.
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Color exposing (Color)
import Color.Extra
import Engine.Actor as Actor
import Engine.Lighting as Lighting exposing (Light, Lighting)
import Engine.Rect exposing (Rect)
import Expect
import Test exposing (Test, describe, test)
import Time exposing (Posix)


light : Int -> Vec2 -> String -> Float -> Float -> Maybe Rect -> Light
light id position color inner outer clipping =
    { id = id
    , position = position
    , color = Color.Extra.fromString color
    , innerRadius = inner
    , outerRadius = outer
    , flicker = Nothing
    , clipping = clipping
    , on = True
    }


{-| The Diner's ambient, and its door light (#0) and kitchen-window light
(#2), as in `Delores/Scenes/Diner.json`.
-}
diner : Lighting
diner =
    sceneLighting "#cc9c7eff"
        [ light 0 (vec2 113 53) "#f7efb9" 62 95 Nothing
        , light 2 (vec2 268 88) "#94f4d8" 42 44 (Just (Rect -34 -15 77 32))
        ]


{-| MainStreet's ambient and one street-lamp light (#2).
-}
mainStreet : Lighting
mainStreet =
    sceneLighting "#6097b2ff" [ light 2 (vec2 1752 156) "#d4d487" 23 100 Nothing ]


{-| The Alleyway's ambient and its two neon lights, as in
`Delores/Scenes/Alleyway.json`: same position and radii, a dim purple (#0)
and the brighter one that flickers with the sign (#1).
-}
alleyway : Lighting
alleyway =
    sceneLighting "#575757ff"
        [ light 0 (vec2 298 113) "#9962a5" 0 190 (Just (Rect -198 -5 222 47))
        , light 1 (vec2 298 113) "#9c81f0" 0 190 (Just (Rect -198 -5 222 47))
        ]


{-| AStreet's trash-can fire (#0), as in `Delores/Scenes/AStreet.json`: it
flickers between pale yellow and orange.
-}
fire : Light
fire =
    { id = 0
    , position = vec2 1599 104
    , color = Color.Extra.fromString "#fff5a8"
    , innerRadius = 81
    , outerRadius = 151
    , flicker = Just { color = Color.Extra.fromString "#ffab32", rate = 0.0105 }
    , clipping = Nothing
    , on = True
    }


{-| The tint of an actor standing right on the fire, at `millis`: the
fire's own color then, since inside the inner radius a light replaces
the ambient.
-}
fireColorAt : Int -> ( Float, Float, Float )
fireColorAt millis =
    Lighting.tintAt (Time.millisToPosix millis) (sceneLighting "#7d6557ff" [ fire ]) fire.position |> rgb


{-| Any time works for a light that doesn't flicker.
-}
noon : Posix
noon =
    Time.millisToPosix (12 * 60 * 60 * 1000)


sceneLighting : String -> List Light -> Lighting
sceneLighting ambient lights =
    { ambient = Color.Extra.fromString ambient, lights = lights }


{-| A color's channels, rounded to 3 decimals so float noise doesn't
matter.
-}
rgb : Color -> ( Float, Float, Float )
rgb color =
    let
        c =
            Color.toRgba color

        round3 value =
            toFloat (round (value * 1000)) / 1000
    in
    ( round3 c.red, round3 c.green, round3 c.blue )


suite : Test
suite =
    describe "Engine.Lighting"
        [ describe "falloff: 1 inside innerRadius, linear to 0 at outerRadius"
            (let
                lamp =
                    light 0 (vec2 0 0) "#ffffff" 23 100 Nothing
             in
             [ test "at the center and at innerRadius" <|
                \_ -> [ Lighting.falloff 0 lamp, Lighting.falloff 23 lamp ] |> Expect.equal [ 1, 1 ]
             , test "between the radii (MainStreet's measured 0.63, 52 px from the lamp)" <|
                \_ -> Lighting.falloff 52 lamp |> Expect.within (Expect.Absolute 0.001) (48 / 77)
             , test "at and past outerRadius" <|
                \_ -> [ Lighting.falloff 100 lamp, Lighting.falloff 150 lamp ] |> Expect.equal [ 0, 0 ]
             ]
            )
        , test "away from every light: the scene's ambient (Delores mid-floor in the Diner)" <|
            \_ ->
                Lighting.tintAt noon diner (vec2 200 160)
                    |> rgb
                    |> Expect.equal (rgb (Color.Extra.fromString "#cc9c7e"))
        , test "feet inside a light's inner radius and clipping rect: that light's color, no ambient (Dave behind the kitchen window)" <|
            \_ ->
                Lighting.tintAt noon diner (vec2 255 85)
                    |> rgb
                    |> Expect.equal (rgb (Color.Extra.fromString "#94f4d8"))
        , test "inside a light's radius but outside its clipping rect: no light (the window's light doesn't reach the floor in front)" <|
            \_ ->
                Lighting.tintAt noon diner (vec2 268 120)
                    |> rgb
                    |> Expect.equal (rgb (Color.Extra.fromString "#cc9c7e"))
        , test "between the radii: the ambient mixed toward the light (Delores between MainStreet's lamps)" <|
            \_ ->
                let
                    f =
                        48 / 77

                    mixed from to =
                        from + (to - from) * f

                    ambient =
                        Color.toRgba (Color.Extra.fromString "#6097b2")

                    lamp =
                        Color.toRgba (Color.Extra.fromString "#d4d487")
                in
                Lighting.tintAt noon mainStreet (vec2 1804 156)
                    |> rgb
                    |> Expect.equal (rgb (Color.rgb (mixed ambient.red lamp.red) (mixed ambient.green lamp.green) (mixed ambient.blue lamp.blue)))
        , describe "enableLight: a light that's off doesn't count (DeloresDev's roomLightEnable)"
            [ test "Dave behind the kitchen window, its light off: the scene's ambient" <|
                \_ ->
                    Lighting.tintAt noon (Lighting.enableLight 2 False diner) (vec2 255 85)
                        |> rgb
                        |> Expect.equal (rgb (Color.Extra.fromString "#cc9c7e"))
            , test "turned back on: the light's color again" <|
                \_ ->
                    Lighting.tintAt noon (diner |> Lighting.enableLight 2 False |> Lighting.enableLight 2 True) (vec2 255 85)
                        |> rgb
                        |> Expect.equal (rgb (Color.Extra.fromString "#94f4d8"))
            , test "only that light: the door light (#0) stays on" <|
                \_ ->
                    Lighting.enableLight 2 False diner
                        |> .lights
                        |> List.map (\each -> ( each.id, each.on ))
                        |> Expect.equal [ ( 0, True ), ( 2, False ) ]
            , test "an id the scene has no light for changes nothing" <|
                \_ ->
                    Lighting.enableLight 7 False diner
                        |> Expect.equal diner
            ]
        , describe "overlapping lights mix one after another, in id order (measured from a recording of DeloresDev's Alleyway neon)"
            [ test "the Alleyway neon going out dims Delores by the recorded ratio" <|
                \_ ->
                    let
                        -- 87.4 px left of the lights: f = 0.54, the fit to the recording.
                        feet =
                            vec2 210.6 113

                        lit =
                            Lighting.tintAt noon alleyway feet |> rgb

                        out =
                            Lighting.tintAt noon (Lighting.enableLight 1 False alleyway) feet |> rgb

                        ratio ( r1, g1, b1 ) ( r2, g2, b2 ) =
                            [ r1 / r2, g1 / g2, b1 / b2 ]
                    in
                    ratio out lit
                        |> List.map2 (\measured value -> abs (measured - value) < 0.01) [ 0.865, 0.828, 0.682 ]
                        |> Expect.equal [ True, True, True ]
            , test "at full strength, the light with the higher id wins" <|
                \_ ->
                    sceneLighting "#808080ff"
                        [ light 0 (vec2 0 0) "#ff8080" 10 20 Nothing
                        , light 1 (vec2 0 0) "#80ff80" 10 20 Nothing
                        ]
                        |> (\lighting -> Lighting.tintAt noon lighting (vec2 0 0))
                        |> rgb
                        |> Expect.equal (rgb (Color.Extra.fromString "#80ff80"))
            , test "id order, not list order" <|
                \_ ->
                    Lighting.tintAt noon { alleyway | lights = List.reverse alleyway.lights } (vec2 210.6 113)
                        |> rgb
                        |> Expect.equal (Lighting.tintAt noon alleyway (vec2 210.6 113) |> rgb)
            ]
        , describe "a fire's flicker (measured from a recording of DeloresDev's AStreet fire)"
            (let
                slots =
                    -- Two seconds of 10.5 ms slots, one time in each.
                    List.range 0 190 |> List.map (\slot -> round (toFloat slot * 10.5) + 5)

                yellow =
                    rgb (Color.Extra.fromString "#fff5a8")

                orange =
                    rgb (Color.Extra.fromString "#ffab32")

                within ( r, g, b ) =
                    let
                        ( r1, g1, b1 ) =
                            yellow

                        ( r2, g2, b2 ) =
                            orange

                        between x a c =
                            min a c <= x && x <= max a c
                    in
                    between r r1 r2 && between g g1 g2 && between b b1 b2

                share ( _, g, b ) =
                    let
                        ( _, g1, b1 ) =
                            yellow

                        ( _, g2, b2 ) =
                            orange
                    in
                    ( (g - g1) / (g2 - g1), (b - b1) / (b2 - b1) )
             in
             [ test "every channel stays between the fire's two colors" <|
                \_ ->
                    slots
                        |> List.map fireColorAt
                        |> List.filter (not << within)
                        |> Expect.equal []
             , test "the same color all through a rate-long slot" <|
                \_ -> [ fireColorAt 0, fireColorAt 5, fireColorAt 10 ] |> Expect.equal [ fireColorAt 0, fireColorAt 0, fireColorAt 0 ]
             , test "a new color from one slot to the next" <|
                \_ -> fireColorAt 11 |> Expect.notEqual (fireColorAt 0)
             , test "green and blue are picked independently, not as one mix" <|
                \_ ->
                    slots
                        |> List.map (fireColorAt >> share)
                        |> List.filter (\( g, b ) -> abs (g - b) > 0.3)
                        |> List.length
                        |> Expect.greaterThan 20
             , test "a light without a flicker keeps its color at any time" <|
                \_ ->
                    [ 0, 11, 5000 ]
                        |> List.map (\millis -> Lighting.tintAt (Time.millisToPosix millis) diner (vec2 255 85) |> rgb)
                        |> Expect.equal (List.repeat 3 (rgb (Color.Extra.fromString "#94f4d8")))
             ]
            )
        , test "characters use lighting by default, objects don't" <|
            \_ ->
                [ Actor.make Actor.characterKind Actor.firstCharacterId "Delores", Actor.make Actor.objectKind Actor.firstObjectId "hotDog1" ]
                    |> List.map (Actor.appearance >> Maybe.map .useLighting)
                    |> Expect.equal [ Just True, Just False ]
        ]
