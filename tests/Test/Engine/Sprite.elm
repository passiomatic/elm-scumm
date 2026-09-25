module Test.Engine.Sprite exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Engine.Sprite as Sprite
import Expect
import Math.Vector4 as V4 exposing (Vec4)
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Sprite.spriteRects (the CPU half of sprite rendering -- where a frame lands and which atlas pixels it samples; the shader does the rest)" <|
        -- A 200x100 atlas, a 40x50 packed frame at (20, 10), drawn
        -- centered on (100, 80). u: 20/200 = 0.1 .. 60/200 = 0.3;
        -- v (flipY-inverted): 1 - 10/100 = 0.9 .. 1 - 60/100 = 0.4.
        let
            packed =
                { x = 20, y = 10, width = 40, height = 50 }

            untrimmed =
                { frame = packed, offset = vec2 0 0, sourceSize = vec2 40 50 }

            center =
                vec2 100 80
        in
        [ test "an untrimmed frame is centered on `center`, V inverted for flipY" <|
            \_ ->
                Sprite.spriteRects 200 100 center False untrimmed
                    |> Expect.all
                        [ .destRect >> expectVec4 (V4.vec4 80 55 40 50)
                        , .uvRect >> expectVec4 (V4.vec4 0.1 0.9 0.3 0.4)
                        ]
        , test "a trimmed frame sits at `offset` inside its centered `sourceSize` box" <|
            \_ ->
                Sprite.spriteRects 200 100 center False { frame = packed, offset = vec2 5 8, sourceSize = vec2 60 70 }
                    |> .destRect
                    |> expectVec4 (V4.vec4 75 53 40 50)
        , test "flip swaps the left/right u values and leaves the quad where it was" <|
            \_ ->
                Sprite.spriteRects 200 100 center True untrimmed
                    |> Expect.all
                        [ .destRect >> expectVec4 (V4.vec4 80 55 40 50)
                        , .uvRect >> expectVec4 (V4.vec4 0.3 0.9 0.1 0.4)
                        ]
        ]


expectVec4 : Vec4 -> Vec4 -> Expect.Expectation
expectVec4 expected actual =
    let
        e =
            V4.toRecord expected

        a =
            V4.toRecord actual

        near want got =
            \_ -> got |> Expect.within (Expect.Absolute 1.0e-6) want
    in
    Expect.all
        [ near e.x a.x
        , near e.y a.y
        , near e.z a.z
        , near e.w a.w
        ]
        ()
