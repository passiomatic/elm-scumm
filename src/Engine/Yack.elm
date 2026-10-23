module Engine.Yack exposing
    ( Yack, Statement, Command(..), Once(..)
    , parse, Error, errorToString
    , compile, labelIndex
    )

{-| A Yack: one conversation, read from a `.yack` file. See
`design/Yack.md`.

A `.yack` file is a screenplay. Labels mark places to jump to, and
under them come the lines spoken, the menu of choices, and some game
code:

    === start ===
    Delores: "Hi Sandy."

    === main ===
    1 "How's life?" -> life [once]
    2 "Can I have some water?" -> water [not has_glass]
    9 "Bye!" -> exit

    === life ===
    Sandy: "Can't complain."
    -> main

    === water ===
    { pickup_object(Inventory.glass, Delores, true)
      has_glass = true }
    -> main

Each line is one of these:

| Line | Meaning |
| ----------------------------- | ---------------------------------------------------- |
| `=== name ===` | A label (any number of `=`). |
| `Speaker: text` | `Speaker` says `text`. |
| `1 text -> label` | A choice in menu slot 1 (slots 1 to 9). |
| `-> label` | Jump. `-> exit` ends the conversation. |
| `{ code }` | Zak statements; can span lines. |
| `if x:`, `else if x:`, `else:`, `end` | As in Zak: play some lines or skip them. |
| `pause 0.5` | Wait that many seconds. |
| `waitfor Sandy` | Wait until `Sandy` is done. |
| `parrot on`, `parrot off` | Whether the player says the choice they pick. |
| `# ...` | A comment, also at the end of a line. |

Every line but a label and an `if`'s own lines can end with conditions,
each in `[ ]`: `[once]`, `[showonce]`, `[temponce]`, or a Zak
expression. A line whose conditions aren't all true is skipped. In a
say's or a choice's text, the first `[` outside brackets starts the
conditions, so an index goes in parentheses: `Lenore: (lines[0])`.
An `if`'s condition is a Zak expression, or `once`, `showonce` or
`temponce` on its own.

Zak never sees the yack lines themselves, only what's inside them: a
speaker, a `text` and a condition are Zak expressions, and a `{ }`
block is Zak statements. [`parse`](#parse) finds where each one starts
and ends (skipping over Zak strings, brackets and comments) and keeps
its source as it is; [`compile`](#compile) turns each one into a Zak
function for the conversation's runner (`Engine.Conversation`) to call.


# Yack

@docs Yack, Statement, Command, Once


# Reading

@docs parse, Error, errorToString


# Running

@docs compile, labelIndex

-}

import Array exposing (Array)
import Dict exposing (Dict)
import List.Extra
import Parser as P exposing ((|.), (|=), Parser)
import Set
import Zak exposing (Value(..), World)


{-| Words a label can't be named: a label is a Zak name.
-}
zakKeywords : List String
zakKeywords =
    [ "and", "const", "else", "end", "for", "function", "if", "in", "let", "not", "or", "return", "while", "break", "continue" ]



-- YACK


{-| A conversation: its name (the file's, as `"Sandy"`), its statements
in file order, and where each label is. `code` is how the Zak inside the
statements is kept: its source (`Yack String`, from [`parse`](#parse)),
then the Zak functions [`compile`](#compile) makes of it (`Yack Value`).

The statements are one flat list, the way the conversation runs: it
carries on from one statement to the next, across labels too (a label
running out of lines falls into the next one), and only jumps on a
goto, a choice, an `if` or an `else`. Running off the end ends it.

`labels` gives each label's index in `statements`: where
`start_yack(..., "Sandy:returning")` begins.

-}
type alias Yack code =
    { name : String
    , statements : Array (Statement code)
    , labels : Dict String Int
    }


{-| One statement, with the line it's on, and the `label` it's under
and its `position` there (the label's own line is 0): where it is in a
way that only edits to that label change, the key of its `once` flag.

`once` and `conditions` are the `[ ]` at the end of the line:
`conditions` holds the Zak expressions, in order, and the statement
only runs when they're all `true`.

-}
type alias Statement code =
    { line : Int
    , label : String
    , position : Int
    , once : Maybe Once
    , conditions : List code
    , command : Command code
    }


{-| The conditions about the player having seen a line before:

  - `Once`: until the choice is picked (or the line has run).
  - `ShowOnce`: until the choice has been in a menu once.
  - `TempOnce`: as `ShowOnce`, but only for this conversation.

`ShowOnce` and `TempOnce` are about the menu, so only a choice has one.

-}
type Once
    = Once
    | ShowOnce
    | TempOnce


{-| What a statement does. `actor`, `text` and the `WaitFor` actor are
Zak expressions, `Code` is Zak statements: their source, or the
functions [`compile`](#compile) makes of them.

  - `Label`: a label's own line. It does nothing, but ends the menu
    being built: the choices before it are shown.
  - `Say`: `actor` says `text`.
  - `Choice`: adds `text` to the menu, in `slot` (1 to 9). Picking it
    jumps to the label `target`.
  - `Goto`: jumps to a label. `"exit"` ends the conversation.
  - `Code`: runs Zak statements, which can wait.
  - `Pause`: waits that many seconds.
  - `WaitFor`: waits until an actor is done walking and talking.
  - `Parrot`: whether the player says the choice they pick.
  - `If`: when its conditions aren't all true, jumps to the statement
    at index `otherwise`, past its block (or into its `else`).
  - `Else`: the end of an `if`'s block: jumps to the statement at index
    `endif`, past the `else` block.

`If` and `Else` are how a block is skipped, not statements of their
own: they don't end the menu being built, as a `Say` would.

-}
type Command code
    = Label String
    | Say { actor : code, text : code }
    | Choice { slot : Int, text : code, target : String }
    | Goto String
    | Code code
    | Pause Float
    | WaitFor code
    | Parrot Bool
    | If { otherwise : Int }
    | Else { endif : Int }



-- READING


{-| A mistake in a `.yack` file, and the line it's on.
-}
type alias Error =
    { line : Int
    , message : String
    }


{-| Reads a `.yack` file, given its name and its source.

A line that can't be read stops the reading there, as a syntax error
does in Zak. Once every line reads, all the mistakes in how they fit
together (a jump to a label that isn't there, an `if` with no `endif`)
are given back, by line.

-}
parse : String -> String -> Result (List Error) (Yack String)
parse name source =
    case P.run yackFile (String.replace "\u{000D}\n" "\n" source) of
        Ok lines ->
            let
                state =
                    List.foldl (\( number, line ) -> add number line) emptyState (flatten 0 lines)
                        |> finish
            in
            if List.isEmpty state.errors then
                Ok { name = name, statements = state.statements, labels = state.labels }

            else
                Err (List.sortBy .line state.errors)

        Err deadEnds ->
            Err [ syntaxError deadEnds ]


{-| A message a person can read. Pass the `.yack` source, and the
message shows the line:

    Yack error at line 12:

        1 "Hi!" -> hello

    There's no label named `hello`.

Pass `""` when there's no source to show: the message is then one line.

-}
errorToString : String -> Error -> String
errorToString source error =
    let
        heading =
            "Yack error at line " ++ String.fromInt error.line ++ ":"
    in
    case String.lines source |> List.drop (error.line - 1) |> List.head of
        Just line ->
            heading ++ "\n\n    " ++ String.trim line ++ "\n\n" ++ error.message

        Nothing ->
            heading ++ " " ++ error.message


{-| Where `elm/parser` got furthest, with the most specific message
there: a `P.problem` of ours if there's one, as `Zak` does.
-}
syntaxError : List P.DeadEnd -> Error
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



-- HOW THE LINES FIT TOGETHER


type alias State =
    { statements : Array (Statement String)
    , label : String
    , labelAt : Int
    , labels : Dict String Int
    , targets : List ( Int, String )
    , errors : List Error
    }


emptyState : State
emptyState =
    { statements = Array.empty
    , label = ""
    , labelAt = 0
    , labels = Dict.empty
    , targets = []
    , errors = []
    }


{-| The lines as one flat list of statements, from index `start` on: an
`if` becomes an `If` that jumps past its block (or into its `else`),
and an `else` an `Else` that jumps past the `else` block.
-}
flatten : Int -> List ( Int, Line ) -> List ( Int, Line )
flatten start lines =
    List.foldl (\( number, line ) done -> done ++ flattenLine (start + List.length done) number line) [] lines


flattenLine : Int -> Int -> Line -> List ( Int, Line )
flattenLine at number line =
    case line of
        IfLine condition thenLines elseLines ->
            let
                thenFlat =
                    flatten (at + 1) thenLines

                elseStart =
                    at
                        + 1
                        + List.length thenFlat
                        + (if List.isEmpty elseLines then
                            0

                           else
                            1
                          )

                elseFlat =
                    flatten elseStart elseLines
            in
            ( number, StatementLine [ condition ] (If { otherwise = elseStart }) )
                :: thenFlat
                ++ (case elseLines of
                        ( elseNumber, _ ) :: _ ->
                            ( elseNumber, StatementLine [] (Else { endif = elseStart + List.length elseFlat }) ) :: elseFlat

                        [] ->
                            []
                   )

        _ ->
            [ ( number, line ) ]


add : Int -> Line -> State -> State
add number line state =
    let
        result =
            case line of
                LabelLine name ->
                    addLabel number name state

                StatementLine conditions command ->
                    push number conditions command state

                IfLine _ _ _ ->
                    Ok state
    in
    case result of
        Ok next ->
            next

        Err message ->
            { state | errors = { line = number, message = message } :: state.errors }


{-| A jump to a label that doesn't exist is only known once every line
is in.
-}
finish : State -> State
finish state =
    let
        missing =
            state.targets
                |> List.filter (\( _, target ) -> target /= "exit" && not (Dict.member target state.labels))
                |> List.map (\( line, target ) -> { line = line, message = "There's no label named `" ++ target ++ "`." })
    in
    { state | errors = missing ++ state.errors }


addLabel : Int -> String -> State -> Result String State
addLabel number name state =
    if name == "exit" then
        Err "A label can't be named `exit`: `-> exit` ends the conversation."

    else
        case Dict.get name state.labels |> Maybe.andThen (\at -> Array.get at state.statements) of
            Just label ->
                Err ("There's already a label named `" ++ name ++ "`, at line " ++ String.fromInt label.line ++ ".")

            Nothing ->
                Ok
                    { state
                        | labels = Dict.insert name (Array.length state.statements) state.labels
                        , label = name
                        , labelAt = Array.length state.statements
                        , statements = Array.push { line = number, label = name, position = 0, once = Nothing, conditions = [], command = Label name } state.statements
                    }


push : Int -> List String -> Command String -> State -> Result String State
push number conditions command state =
    if Dict.isEmpty state.labels then
        Err "Every line has to come after a label, like `=== start ===`."

    else
        readConditions conditions
            |> Result.andThen
                (\( once, tests ) ->
                    case ( once, command ) of
                        ( Just ShowOnce, Choice _ ) ->
                            Ok ( once, tests )

                        ( Just TempOnce, Choice _ ) ->
                            Ok ( once, tests )

                        ( Just ShowOnce, _ ) ->
                            Err "Only a choice can have `[showonce]`: it's about the menu."

                        ( Just TempOnce, _ ) ->
                            Err "Only a choice can have `[temponce]`: it's about the menu."

                        _ ->
                            Ok ( once, tests )
                )
            |> Result.map
                (\( once, tests ) ->
                    { state
                        | statements =
                            Array.push
                                { line = number
                                , label = state.label
                                , position = Array.length state.statements - state.labelAt
                                , once = once
                                , conditions = tests
                                , command = command
                                }
                                state.statements
                        , targets =
                            case command of
                                Goto target ->
                                    ( number, target ) :: state.targets

                                Choice choice ->
                                    ( number, choice.target ) :: state.targets

                                _ ->
                                    state.targets
                    }
                )


readConditions : List String -> Result String ( Maybe Once, List String )
readConditions conditions =
    List.foldl
        (\condition result ->
            Result.andThen
                (\( once, tests ) ->
                    case ( onceFromName condition, once ) of
                        ( Just _, Just _ ) ->
                            Err "A line can only have one of `[once]`, `[showonce]` and `[temponce]`."

                        ( Just new, Nothing ) ->
                            Ok ( Just new, tests )

                        ( Nothing, _ ) ->
                            if condition == "" then
                                Err "This condition is empty."

                            else
                                Ok ( once, tests ++ [ condition ] )
                )
                result
        )
        (Ok ( Nothing, [] ))
        conditions


onceFromName : String -> Maybe Once
onceFromName name =
    case name of
        "once" ->
            Just Once

        "showonce" ->
            Just ShowOnce

        "temponce" ->
            Just TempOnce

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



-- RUNNING


{-| Turns the Zak inside `yack` into functions, run into `world`: one
giving each speaker, text and `waitfor` actor, one giving each
condition's value, and one running each code block. Zak looks names up
only when a function is called, so this can run before the game has
defined the actors and globals the pieces name.

Each piece is compiled on its own, starting on its line of the `.yack`
file, so an error Zak reports, now or when the function is called, has
the `.yack` line. Its column is off by what wraps the piece. Every
piece Zak can't read is given back, by line.

-}
compile : Yack String -> World game -> Result (List Error) ( Yack Value, World game )
compile yack world =
    let
        ( statements, compiled ) =
            Array.foldl
                (\statement ( done, state ) ->
                    let
                        ( next, nextState ) =
                            compileStatement statement state
                    in
                    ( Array.push next done, nextState )
                )
                ( Array.empty, { errors = [], world = world } )
                yack.statements
    in
    if List.isEmpty compiled.errors then
        Ok ( { name = yack.name, statements = statements, labels = yack.labels }, compiled.world )

    else
        Err (List.sortBy .line compiled.errors)


{-| The index of the statement the label `name` is at, where a goto or a
choice to it jumps. `exit`, like running off the end, is one past the
last statement.
-}
labelIndex : Yack code -> String -> Int
labelIndex yack name =
    Dict.get name yack.labels
        |> Maybe.withDefault (Array.length yack.statements)


type alias Compiling game =
    { errors : List Error
    , world : World game
    }


compileStatement : Statement String -> Compiling game -> ( Statement Value, Compiling game )
compileStatement statement state =
    let
        expression =
            compilePiece (\source -> "return function(): return (" ++ source ++ ") end") statement.line

        ( conditions, conditionsState ) =
            List.foldr
                (\condition ( done, s ) -> Tuple.mapFirst (\value -> value :: done) (expression condition s))
                ( [], state )
                statement.conditions

        ( command, commandState ) =
            case statement.command of
                Say say ->
                    let
                        ( actor, s1 ) =
                            expression say.actor conditionsState

                        ( text, s2 ) =
                            expression say.text s1
                    in
                    ( Say { actor = actor, text = text }, s2 )

                Choice choice ->
                    Tuple.mapFirst (\text -> Choice { slot = choice.slot, text = text, target = choice.target })
                        (expression choice.text conditionsState)

                Code code ->
                    -- `end` goes on a line of its own, in case the code's
                    -- last line ends in a comment.
                    Tuple.mapFirst Code
                        (compilePiece (\source -> "return function():" ++ source ++ "\nend") statement.line code conditionsState)

                WaitFor actor ->
                    Tuple.mapFirst WaitFor (expression actor conditionsState)

                Label name ->
                    ( Label name, conditionsState )

                Goto name ->
                    ( Goto name, conditionsState )

                Pause seconds ->
                    ( Pause seconds, conditionsState )

                Parrot on ->
                    ( Parrot on, conditionsState )

                If jump ->
                    ( If jump, conditionsState )

                Else jump ->
                    ( Else jump, conditionsState )
    in
    ( { line = statement.line, label = statement.label, position = statement.position, once = statement.once, conditions = conditions, command = command }, commandState )


{-| The function `wrap source` gives back once run, with the source
starting on `line`.
-}
compilePiece : (String -> String) -> Int -> String -> Compiling game -> ( Value, Compiling game )
compilePiece wrap line source state =
    case Zak.run (String.repeat (line - 1) "\n" ++ wrap source) state.world of
        Ok ( value, world ) ->
            ( value, { state | world = world } )

        Err error ->
            ( Nil
            , { state
                | errors =
                    { line = Zak.errorPosition error |> Maybe.map .row |> Maybe.withDefault line
                    , message =
                        case Zak.errorProblem error of
                            Zak.SyntaxError message ->
                                message

                            _ ->
                                Zak.errorToString "" error
                    }
                        :: state.errors
              }
            )
