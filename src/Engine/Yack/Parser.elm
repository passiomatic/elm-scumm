module Engine.Yack.Parser exposing (Line(..), parse)

{-| Reads the lines of a `.yack` file, with `elm/parser`. The Zak inside
them is kept as source: the parser only finds where each piece starts
and ends, skipping over Zak strings, brackets and comments.

@docs Line, parse

-}

import Engine.Yack.Script exposing (Command(..))
import List.Extra
import Parser as P exposing ((|.), (|=), Parser)
import Set


{-| Words a label can't be named: a label is a Zak name.
-}
zakKeywords : List String
zakKeywords =
    [ "and", "const", "else", "end", "for", "function", "if", "in", "let", "not", "or", "return", "while", "break", "continue" ]


{-| The lines of a `.yack` source, each with the line it's on; or the
first line that can't be read.
-}
parse : String -> Result { line : Int, message : String } (List ( Int, Line ))
parse source =
    P.run yackFile (String.replace "\u{000D}\n" "\n" source)
        |> Result.mapError syntaxError


{-| Where `elm/parser` got furthest, with the most specific message
there: a `P.problem` of ours if there's one, as `Zak` does.
-}
syntaxError : List P.DeadEnd -> { line : Int, message : String }
syntaxError deadEnds =
    let
        deepest =
            List.foldl max ( 1, 1 ) (List.map (\deadEnd -> ( deadEnd.row, deadEnd.col )) deadEnds)

        problems =
            deadEnds
                |> List.filter (\deadEnd -> ( deadEnd.row, deadEnd.col ) == deepest)
                |> List.map .problem

        custom =
            List.filterMap
                (\problem ->
                    case problem of
                        P.Problem message ->
                            Just message

                        _ ->
                            Nothing
                )
                problems

        expected =
            List.filterMap expectation problems |> List.Extra.unique
    in
    { line = Tuple.first deepest
    , message =
        case ( custom, expected ) of
            ( message :: _, _ ) ->
                message

            ( [], [] ) ->
                "I don't understand this line."

            _ ->
                "Expected " ++ String.join " or " expected ++ "."
    }


expectation : P.Problem -> Maybe String
expectation problem =
    case problem of
        P.ExpectingSymbol symbol ->
            Just ("`" ++ symbol ++ "`")

        P.ExpectingKeyword keyword ->
            Just ("`" ++ keyword ++ "`")

        P.ExpectingVariable ->
            Just "a name"

        P.ExpectingFloat ->
            Just "a number"

        P.ExpectingEnd ->
            Just "the end of the line"

        _ ->
            Nothing



-- GRAMMAR


{-| A line, as read: what it does, and the text inside each of its
conditions. An `if` holds the lines of its block and of its `else`
(another `if`, for an `else if`).
-}
type Line
    = LabelLine String
    | StatementLine (List String) (Command String)
    | IfLine String (List ( Int, Line )) (List ( Int, Line ))


{-| `yackFile ::= { line }`, one line per statement, with blank and
comment lines anywhere. Each step is either the end of the file or a
whole line, so a line that can't be read reports its own error.
-}
yackFile : Parser (List ( Int, Line ))
yackFile =
    P.succeed identity
        |. blankSpace
        |= P.loop [] yackHelp


yackHelp : List ( Int, Line ) -> Parser (P.Step (List ( Int, Line )) (List ( Int, Line )))
yackHelp revLines =
    P.oneOf
        [ P.succeed (P.Done (List.reverse revLines))
            |. P.end
        , P.succeed (\numbered -> P.Loop (numbered :: revLines))
            |= numberedLine False
            |. P.oneOf [ newline, P.end ]
        ]


{-| A line, and the row it starts on. `insideIf` says whether a label
is out of place, as `insideLoop` does for `break` in Zak's parser.
-}
numberedLine : Bool -> Parser ( Int, Line )
numberedLine insideIf =
    P.succeed Tuple.pair
        |= P.getRow
        |= yackLine insideIf
        |. spaces


yackLine : Bool -> Parser Line
yackLine insideIf =
    P.oneOf
        [ if insideIf then
            P.symbol "=" |> P.andThen (\_ -> P.problem "A label can't be inside an `if`.")

          else
            P.succeed LabelLine
                |. chompOneOrMore ((==) '=')
                |. hspace
                |= requiredName
                |. hspace
                |. P.oneOf [ chompOneOrMore ((==) '='), P.problem "A label is written `=== name ===`." ]
        , statementLine Code
            (P.succeed identity
                |. P.symbol "{"
                |= P.getChompedString zak
                |. P.symbol "}"
            )
        , statementLine Goto
            (P.succeed identity
                |. P.symbol "->"
                |. hspace
                |= requiredName
            )
        , statementLine identity choiceCommand
        , P.variable { start = isNameStart, inner = isNameChar, reserved = Set.empty }
            |> P.andThen wordLine
        , P.symbol "//"
            |> P.andThen (\_ -> P.problem "Comments start with `#`, not `//`.")
        , P.problem "I don't understand this line."
        ]


{-| A line that starts with a name: a keyword, or who's speaking.
-}
wordLine : String -> Parser Line
wordLine word =
    case word of
        "if" ->
            ifRest

        "else" ->
            P.problem "This `else` has no `if`."

        "end" ->
            P.problem "This `end` has no `if`."

        "pause" ->
            statementLine Pause
                (P.succeed identity
                    |. hspace
                    |= P.oneOf [ P.float, P.problem "`pause` takes a number of seconds, like `pause 0.5`." ]
                )

        "waitfor" ->
            statementLine WaitFor
                (P.succeed identity
                    |. hspace
                    |= requiredName
                )

        "parrot" ->
            statementLine Parrot
                (P.succeed identity
                    |. hspace
                    |= P.oneOf
                        [ P.map (\_ -> True) (P.keyword "on")
                        , P.map (\_ -> False) (P.keyword "off")
                        , P.problem "`parrot` is either `parrot on` or `parrot off`."
                        ]
                )

        _ ->
            statementLine (\text -> Say { actor = word, text = text })
                (P.succeed identity
                    |. hspace
                    |. P.oneOf [ P.symbol ":", P.problem "I don't understand this line." ]
                    |. hspace
                    |= (P.getChompedString (many textPiece) |> P.andThen (nonEmpty ("`" ++ word ++ ":` needs something to say.")))
                )


{-| An `if`, after its keyword, written as in Zak: `if condition:`, its
lines, then `else if condition:`, `else:` or `end`.
-}
ifRest : Parser Line
ifRest =
    P.succeed Tuple.pair
        |. hspace
        |= (until ":" "An `if` ends with `:`, like `if once:`." conditionPiece
                |> P.andThen (nonEmpty "`if` needs a condition, like `if once:`.")
           )
        |= P.lazy (\_ -> block)
        |> P.andThen
            (\( condition, ( thenLines, endsWithElse ) ) ->
                if endsWithElse then
                    P.map (IfLine condition thenLines) elseRest

                else
                    P.succeed (IfLine condition thenLines [])
            )


elseRest : Parser (List ( Int, Line ))
elseRest =
    P.succeed identity
        |. hspace
        |= P.oneOf
            [ P.succeed (\number line -> [ ( number, line ) ])
                |= P.getRow
                |. P.keyword "if"
                |= P.lazy (\_ -> ifRest)
            , P.succeed identity
                |. P.symbol ":"
                |= P.lazy (\_ -> block)
                |> P.andThen
                    (\( lines, endsWithElse ) ->
                        if endsWithElse then
                            P.problem "This `if` already has an `else`."

                        else
                            P.succeed lines
                    )
            ]


{-| The lines of an `if` or `else` block, from the end of its `:` line,
and whether it ends with an `else` (rather than `end`).
-}
block : Parser ( List ( Int, Line ), Bool )
block =
    P.succeed identity
        |. spaces
        |. P.oneOf [ newline, P.problem "A block starts on the line after its `:`." ]
        |= P.loop [] blockHelp


blockHelp : List ( Int, Line ) -> Parser (P.Step (List ( Int, Line )) ( List ( Int, Line ), Bool ))
blockHelp revLines =
    P.oneOf
        [ P.succeed (P.Done ( List.reverse revLines, False ))
            |. P.keyword "end"
        , P.succeed (P.Done ( List.reverse revLines, True ))
            |. P.keyword "else"
        , P.end
            |> P.andThen (\_ -> P.problem "This `if` never ends: it needs an `end`.")
        , P.succeed (\numbered -> P.Loop (numbered :: revLines))
            |= numberedLine True
            |. P.oneOf [ newline, P.end ]
        ]


{-| A statement line: what it does, then its conditions.
-}
statementLine : (a -> Command String) -> Parser a -> Parser Line
statementLine toCommand argument =
    P.succeed (\found conditionsFound -> StatementLine conditionsFound (toCommand found))
        |= argument
        |= trailingConditions


{-| `1 text -> label`: the text is Zak source up to the first `->`
outside strings and brackets.
-}
choiceCommand : Parser (Command String)
choiceCommand =
    P.succeed (\slot text target -> Choice { slot = slot, text = text, target = target })
        |= (P.getChompedString (P.chompIf Char.isDigit) |> P.andThen slotNumber)
        |. P.oneOf [ P.chompIf isSpace, P.problem "Choices are numbered 1 to 9." ]
        |= (until "->" "A choice needs `-> label` after its text." textPiece
                |> P.andThen (nonEmpty "This choice has no text.")
           )
        |. hspace
        |= requiredName


slotNumber : String -> Parser Int
slotNumber digit =
    case String.toInt digit of
        Just slot ->
            if slot > 0 then
                P.succeed slot

            else
                P.problem "Choices are numbered 1 to 9."

        Nothing ->
            P.problem "Choices are numbered 1 to 9."


{-| The source of `piece`s up to `end`, which it consumes. `message` is
for when the line runs out first.
-}
until : String -> String -> Parser () -> Parser String
until end message piece =
    P.loop ""
        (\soFar ->
            P.oneOf
                [ P.map (\_ -> P.Done soFar) (P.symbol end)
                , P.map (\more -> P.Loop (soFar ++ more)) (P.getChompedString piece)
                , P.problem message
                ]
        )


{-| The `[ ]` a line ends with: the Zak source inside each.
-}
trailingConditions : Parser (List String)
trailingConditions =
    P.loop []
        (\found ->
            P.oneOf
                [ P.succeed (\condition -> P.Loop (String.trim condition :: found))
                    |. P.backtrackable hspace
                    |. P.symbol "["
                    |= P.getChompedString zak
                    |. P.symbol "]"
                , P.succeed (P.Done (List.reverse found))
                ]
        )


nonEmpty : String -> String -> Parser String
nonEmpty message source =
    if String.trim source == "" then
        P.problem message

    else
        P.succeed (String.trim source)


requiredName : Parser String
requiredName =
    P.oneOf
        [ P.variable { start = isNameStart, inner = isNameChar, reserved = Set.fromList zakKeywords }
        , P.problem "Expected a name: letters, digits and `_`, not starting with a digit, and not a Zak keyword."
        ]



-- ZAK SOURCE


{-| Zak source inside brackets, which can span lines: strings, comments
and brackets are skipped over whole, up to a closing bracket.
-}
zak : Parser ()
zak =
    many (P.oneOf [ comment, zakString, brackets, P.chompIf (not << isSpecial) ])


{-| A piece of the Zak source of a say's or a choice's text. It stays on
the line, and stops at a comment or at a `[` outside brackets, which
starts the conditions.
-}
textPiece : Parser ()
textPiece =
    P.oneOf [ zakString, group "(" ")", group "{" "}", onLine ]


{-| A piece of the Zak source of an `if`'s condition: it stays on the
line, but takes brackets of every kind.
-}
conditionPiece : Parser ()
conditionPiece =
    P.oneOf [ zakString, brackets, onLine ]


onLine : Parser ()
onLine =
    P.chompIf (\char -> not (isSpecial char) && char /= '\n')


brackets : Parser ()
brackets =
    P.oneOf [ group "(" ")", group "[" "]", group "{" "}" ]


group : String -> String -> Parser ()
group open close =
    P.succeed ()
        |. P.symbol open
        |. P.lazy (\_ -> zak)
        |. P.symbol close


{-| A Zak string literal, on one line.
-}
zakString : Parser ()
zakString =
    P.succeed ()
        |. P.symbol "\""
        |. many (P.oneOf [ P.symbol "\\" |. P.chompIf (always True), P.chompIf (\char -> char /= '"' && char /= '\\' && char /= '\n') ])
        |. P.oneOf [ P.symbol "\"", P.problem "This string never ends: it needs a closing `\"`." ]


isSpecial : Char -> Bool
isSpecial char =
    String.contains (String.fromChar char) "\"#()[]{}"



-- SPACE


{-| Spaces and tabs, then a comment if there is one: the rest of a line.
-}
spaces : Parser ()
spaces =
    P.succeed ()
        |. hspace
        |. P.oneOf [ comment, P.succeed () ]


hspace : Parser ()
hspace =
    P.chompWhile isSpace


{-| The newline ending a line, and any blank and comment lines after it.
-}
newline : Parser ()
newline =
    P.succeed ()
        |. P.chompIf ((==) '\n')
        |. blankSpace


blankSpace : Parser ()
blankSpace =
    many
        (P.oneOf
            [ chompOneOrMore (\char -> isSpace char || char == '\n')
            , comment
            ]
        )


comment : Parser ()
comment =
    P.succeed ()
        |. P.chompIf ((==) '#')
        |. P.chompWhile ((/=) '\n')


many : Parser () -> Parser ()
many piece =
    P.loop () (\_ -> P.oneOf [ P.map P.Loop piece, P.succeed (P.Done ()) ])


chompOneOrMore : (Char -> Bool) -> Parser ()
chompOneOrMore isGood =
    P.succeed ()
        |. P.chompIf isGood
        |. P.chompWhile isGood


isSpace : Char -> Bool
isSpace char =
    char == ' ' || char == '\t'


isNameStart : Char -> Bool
isNameStart char =
    Char.isAlpha char || char == '_'


isNameChar : Char -> Bool
isNameChar char =
    Char.isAlphaNum char || char == '_'
