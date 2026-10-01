module Test.Engine.Lighting exposing (suite)

{-| The cases come from DeloresDev's own dev build, measured from its
screenshots (`design/Lighting.md`, "Measured against DeloresDev
screenshots"), with the rooms' real converted light data.
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Color exposing (Color)
import Engine
import Engine.Actor as Actor
import Engine.Geometry exposing (Rect)
import Engine.Helpers exposing (stringToColor)
import Engine.Lighting as Lighting
import Engine.Scene as Scene exposing (Light)
import Expect
import Test exposing (Test, describe, test)


light : Int -> Vec2 -> String -> Float -> Float -> Maybe Rect -> Light
light id position color inner outer clipping =
    { id = id
    , position = position
    , color = stringToColor color
    , innerRadius = inner
    , outerRadius = outer
    , flicker = Nothing
    , clipping = clipping
    }


{-| The Diner's ambient, and its door light (#0) and kitchen-window light
(#2), as in `Game/Scenes/Diner.json`.
-}
diner : Scene.Scene
diner =
    room "#cc9c7eff"
        [ light 0 (vec2 113 53) "#f7efb9" 62 95 Nothing
        , light 2 (vec2 268 88) "#94f4d8" 42 44 (Just (Rect -34 -15 77 32))
        ]


{-| MainStreet's ambient and one street-lamp light (#2).
-}
mainStreet : Scene.Scene
mainStreet =
    room "#6097b2ff" [ light 2 (vec2 1752 156) "#d4d487" 23 100 Nothing ]


room : String -> List Light -> Scene.Scene
room ambient lights =
    let
        scene =
            Scene.make "TestRoom"
    in
    { scene | ambientLight = stringToColor ambient, lights = lights }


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
        , test "away from every light: the room's ambient (Delores mid-floor in the Diner)" <|
            \_ ->
                Lighting.tintAt diner (vec2 200 160)
                    |> rgb
                    |> Expect.equal (rgb (stringToColor "#cc9c7e"))
        , test "feet inside a light's inner radius and clipping rect: that light's color, no ambient (Dave behind the kitchen window)" <|
            \_ ->
                Lighting.tintAt diner (vec2 255 85)
                    |> rgb
                    |> Expect.equal (rgb (stringToColor "#94f4d8"))
        , test "inside a light's radius but outside its clipping rect: no light (the window's light doesn't reach the floor in front)" <|
            \_ ->
                Lighting.tintAt diner (vec2 268 120)
                    |> rgb
                    |> Expect.equal (rgb (stringToColor "#cc9c7e"))
        , test "between the radii: the ambient mixed toward the light (Delores between MainStreet's lamps)" <|
            \_ ->
                let
                    f =
                        48 / 77

                    mixed from to =
                        from + (to - from) * f

                    ambient =
                        Color.toRgba (stringToColor "#6097b2")

                    lamp =
                        Color.toRgba (stringToColor "#d4d487")
                in
                Lighting.tintAt mainStreet (vec2 1804 156)
                    |> rgb
                    |> Expect.equal (rgb (Color.rgb (mixed ambient.red lamp.red) (mixed ambient.green lamp.green) (mixed ambient.blue lamp.blue)))
        , test "two lights at full strength add their pulls, clamped to 0..1 (an assumption, not yet measured)" <|
            \_ ->
                room "#808080ff"
                    [ light 0 (vec2 0 0) "#ff8080" 10 20 Nothing
                    , light 1 (vec2 0 0) "#80ff80" 10 20 Nothing
                    ]
                    |> (\scene -> Lighting.tintAt scene (vec2 0 0))
                    |> rgb
                    |> Expect.equal (rgb (Color.rgb 1 1 (128 / 255)))
        , test "characters use lighting by default, objects don't" <|
            \_ ->
                [ Actor.make Engine.firstCharacterId "Delores", Actor.make Engine.firstObjectId "hotDog1" ]
                    |> List.map .useLighting
                    |> Expect.equal [ True, False ]
        ]
