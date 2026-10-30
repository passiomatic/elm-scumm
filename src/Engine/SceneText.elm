module Engine.SceneText exposing (Align(..), Piece, SceneText, parse)

{-| A text drawn over a scene (`Scene.draw_text`), as DeloresDev's close-ups
draw theirs with `createTextImage` (`design/Close-ups.md`): the assignment
sheet, the FORTRAN book, the newspaper headline. The scene keeps its texts
until it's left (`Engine.Scene.addText`); `Engine.Ui.SceneText` draws them.

-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Color.Extra


{-| A text and its look. `at` is where it hangs, in scene pixels: the
point of the text's top edge `align` picks, which `rotation` (degrees,
negative counter-clockwise) turns it about. `size` and `width` are in
scene pixels too; with no `width` the lines don't wrap.
-}
type alias SceneText =
    { at : Vec2
    , pieces : List Piece
    , font : String
    , size : Float
    , color : Color
    , align : Align
    , width : Maybe Float
    , rotation : Float
    }


type Align
    = Left
    | Center
    | Right


{-| A run of text in one color: `Nothing` is the text's own.
-}
type alias Piece =
    { text : String
    , color : Maybe Color
    }


{-| DeloresDev's text markup, the only one its texts use: `⏎` breaks the
line, `#{rrggbb}` colors what follows, and `#{}` goes back to the text's
own color. A new color replaces the one before; they don't nest. A `#`
not followed by `{` is plain text. An unclosed `#{` or a color that isn't
six hex digits is an error, for the script to fix.

Neighboring text in the same color is one piece.

-}
parse : String -> Result String (List Piece)
parse markup =
    parseHelp (String.toList markup) Nothing [] []


parseHelp : List Char -> Maybe Color -> List Char -> List Piece -> Result String (List Piece)
parseHelp chars color revText revPieces =
    let
        flushed =
            if List.isEmpty revText then
                revPieces

            else
                append { text = String.fromList (List.reverse revText), color = color } revPieces
    in
    case chars of
        [] ->
            Ok (List.reverse flushed)

        '#' :: '{' :: rest ->
            let
                code =
                    takeUntilClose rest []
            in
            case code of
                Nothing ->
                    Err "an unclosed #{"

                Just ( "", after ) ->
                    parseHelp after Nothing [] flushed

                Just ( hex, after ) ->
                    case colorCode hex of
                        Just newColor ->
                            parseHelp after (Just newColor) [] flushed

                        Nothing ->
                            Err ("not a #{rrggbb} color: #{" ++ hex ++ "}")

        '⏎' :: rest ->
            parseHelp rest color ('\n' :: revText) revPieces

        char :: rest ->
            parseHelp rest color (char :: revText) revPieces


{-| The characters up to the next `}`, and what's after it.
-}
takeUntilClose : List Char -> List Char -> Maybe ( String, List Char )
takeUntilClose chars revCode =
    case chars of
        [] ->
            Nothing

        '}' :: rest ->
            Just ( String.fromList (List.reverse revCode), rest )

        char :: rest ->
            takeUntilClose rest (char :: revCode)


colorCode : String -> Maybe Color
colorCode hex =
    if String.length hex == 6 then
        Color.Extra.parse ("#" ++ hex)

    else
        Nothing


{-| `piece` after `revPieces`, joined to the last one if it has the same
color.
-}
append : Piece -> List Piece -> List Piece
append piece revPieces =
    case revPieces of
        last :: before ->
            if last.color == piece.color then
                { last | text = last.text ++ piece.text } :: before

            else
                piece :: revPieces

        [] ->
            [ piece ]
