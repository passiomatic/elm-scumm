module Engine.Ui.Button exposing (Art, Button, art, view)

{-| A graphical button over the scene, DeloresDev's `createButton`: a
frame of one of the game's sprite sheets, scaled and tinted, with its own
look under the mouse. DeloresDev makes its close-ups' exit button
(`createExitButton`, `Helpers.dinky:19-45`) and its options gear
(`showGearIcon`, `Options.dinky:63-79`) this way. `Main` decides where a
button goes, when it shows and what a press does.

It's an HTML `<button>`, not a sprite in the WebGL scene, so the browser
hit-tests it and handles its hover. CSS draws it (`.ui-button` in
`misc/game.css`): the sheet as its background, multiplied by the tint, and
as its mask, which cuts that to the frame's own alpha, as DeloresDev's
`imageColor` tints an image. The browser loads the sheet itself, from its
URL.

In screen pixels, like `Engine.Ui.VerbMenu`.

-}

import AltMath.Vector2 exposing (Vec2)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Json.Decode as Decode


{-| A button's art: a frame of a sprite sheet, and the sheet's URL.
-}
type alias Art =
    { url : String
    , sheet : SpriteSheet
    , frame : FrameGeometry
    }


{-| A button:

  - `center`: where its art's untrimmed canvas is centered, as
    DeloresDev's `imageAt` places an image.
  - `scale`: DeloresDev's `imageScale`.
  - `color` and `hoverColor`: the tint at rest and under the mouse,
    `#rrggbb`. White leaves the art as it is.
  - `wiggle`: how far, in screen pixels, it shakes when the mouse gets
    on it, DeloresDev's `imageWiggle` amount; 0 for no shake.
  - `press`: gets the mouse button pressed (`MouseEvent.button`, 0 for
    the main one). The button keeps every press, and its context menu,
    from the scene under it.

-}
type alias Button msg =
    { art : Art
    , center : Vec2
    , scale : Float
    , color : String
    , hoverColor : String
    , wiggle : Float
    , press : Int -> msg
    }


{-| The frame named `name` of `sheet`, found at `url`, if the sheet has
it.
-}
art : String -> SpriteSheet -> String -> Maybe Art
art url sheet name =
    SpriteSheet.frame name sheet |> Maybe.map (Art url sheet)


view : Button msg -> Html msg
view button =
    let
        { frame, offset, sourceSize } =
            button.art.frame

        scale =
            button.scale

        -- The frame's top left: its untrimmed canvas centered on
        -- `center`, the trimmed frame at its offset in it. The box is
        -- only the trimmed frame: a bigger one would show the sheet's
        -- next frames too.
        left =
            button.center.x + (offset.x - sourceSize.x / 2) * scale

        top =
            button.center.y + (offset.y - sourceSize.y / 2) * scale

        image =
            "url(\"" ++ button.art.url ++ "\")"

        position =
            px (-frame.x * scale) ++ " " ++ px (-frame.y * scale)

        size =
            px (button.art.sheet.size.x * scale) ++ " " ++ px (button.art.sheet.size.y * scale)

        -- The whole `style` attribute, since `A.style` can't set the
        -- custom properties: `elm/virtual-dom` assigns
        -- `element.style[name]`, which ignores them. The sheet itself is set
        -- here, not through a custom property, so its URL is the page's,
        -- not the stylesheet's.
        style =
            [ ( "left", px left )
            , ( "top", px top )
            , ( "width", px (frame.width * scale) )
            , ( "height", px (frame.height * scale) )
            , ( "background-image", image )
            , ( "background-position", position )
            , ( "background-size", size )
            , ( "mask-image", image )
            , ( "mask-position", position )
            , ( "mask-size", size )
            , ( "--color", button.color )
            , ( "--hover-color", button.hoverColor )
            , ( "--wiggle", String.fromFloat button.wiggle )
            ]
                |> List.map (\( name, value ) -> name ++ ": " ++ value ++ ";")
                |> String.join " "
    in
    H.button
        [ A.class "ui-button"
        , A.attribute "style" style
        , A.type_ "button" 
        , Events.custom "mousedown"
            (Decode.field "button" Decode.int
                |> Decode.map (\pressed -> { message = button.press pressed, stopPropagation = True, preventDefault = True })
            )
        , Events.custom "contextmenu"
            (Decode.succeed { message = button.press 2, stopPropagation = True, preventDefault = True })
        ]
        []


px : Float -> String
px value =
    String.fromFloat value ++ "px"
