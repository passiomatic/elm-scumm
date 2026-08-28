module Zak.Lexer exposing (identifier, keyword, number, reservedWords, string, symbol)

{-| Low-level lexeme parsers for Zak source text.

Follows the "Tiny Interpreters" convention (<https://blog.tinyinterpreters.dev/posts/>):
a *lexeme* parser recognizes one lexical unit and consumes its own trailing
whitespace; leading whitespace is handled once, at the top of the grammar
(not needed yet, since there is no top-level parser in this module).
-}

import Parser as P exposing ((|.), (|=), Parser)
import Set exposing (Set)


{-| A Zak number literal: one or more digits, optionally followed by a `.`
and one or more digits. There is no sign here — Zak's design treats a
negative number as the unary `-` operator applied to a number expression,
not part of the literal itself.
-}
number : Parser Float
number =
    P.succeed ()
        |. chompOneOrMore Char.isDigit
        |. P.oneOf
            [ P.succeed ()
                |. P.symbol "."
                |. chompOneOrMore Char.isDigit
            , P.succeed ()
            ]
        |> P.getChompedString
        |> P.andThen toFloatOrFail
        |> lexeme


toFloatOrFail : String -> Parser Float
toFloatOrFail chomped =
    case String.toFloat chomped of
        Just value ->
            P.succeed value

        Nothing ->
            P.problem ("expected a number, got \"" ++ chomped ++ "\"")


{-| A Zak string literal: single- or double-quoted, with `\` escaping either
the string's own delimiter or another backslash. Any other use of `\` is a
parse error rather than a recognized escape (e.g. there is no `\n`).
-}
string : Parser String
string =
    P.oneOf
        [ quotedString '"'
        , quotedString '\''
        ]
        |> lexeme


quotedString : Char -> Parser String
quotedString quoteChar =
    P.succeed identity
        |. P.chompIf ((==) quoteChar)
        |= P.loop [] (stringBody quoteChar)


stringBody : Char -> List String -> Parser (P.Step (List String) String)
stringBody quoteChar revChunks =
    P.oneOf
        [ P.succeed (\chunk -> P.Loop (chunk :: revChunks))
            |. P.symbol "\\"
            |= escapedChar quoteChar
        , P.symbol (String.fromChar quoteChar)
            |> P.map (\_ -> P.Done (revChunks |> List.reverse |> String.concat))
        , P.chompIf (\c -> c /= quoteChar && c /= '\\')
            |> P.getChompedString
            |> P.map (\chunk -> P.Loop (chunk :: revChunks))
        ]


escapedChar : Char -> Parser String
escapedChar quoteChar =
    P.oneOf
        [ P.symbol (String.fromChar quoteChar) |> P.map (\_ -> String.fromChar quoteChar)
        , P.symbol "\\" |> P.map (\_ -> "\\")
        ]


{-| The structural keywords that are part of the grammar itself, per Zak's
EBNF `reserved-word` rule. These are the only names special-cased at the
tokenizer level. `true`, `false`, and `nil` are deliberately **not** here —
they're ordinary pre-bound values, not reserved words (see the "Identifiers
and reserved words" section of `design/Zak Language Reference.md`).
-}
reservedWords : Set String
reservedWords =
    Set.fromList
        [ "let", "if", "else", "end", "while", "return"
        , "and", "or", "not", "function"
        ]


{-| A Zak identifier: starts with a letter, continues with letters, digits,
or underscores, and cannot be one of the `reservedWords`.
-}
identifier : Parser String
identifier =
    P.variable
        { start = Char.isAlpha
        , inner = \c -> Char.isAlphaNum c || c == '_'
        , reserved = reservedWords
        }
        |> lexeme


{-| Matches one of the structural keywords exactly — e.g. `keyword "if"` —
failing if it's immediately followed by another identifier character (so
`"ifx"` does not match `keyword "if"`).
-}
keyword : String -> Parser ()
keyword =
    lexeme << P.keyword


{-| Matches an exact piece of punctuation or an operator — e.g. `symbol "=="`
or `symbol "("`.
-}
symbol : String -> Parser ()
symbol =
    lexeme << P.symbol


chompOneOrMore : (Char -> Bool) -> Parser ()
chompOneOrMore isGood =
    P.succeed ()
        |. P.chompIf isGood
        |. P.chompWhile isGood


lexeme : Parser a -> Parser a
lexeme p =
    P.succeed identity
        |= p
        |. spaces


spaces : Parser ()
spaces =
    P.spaces
