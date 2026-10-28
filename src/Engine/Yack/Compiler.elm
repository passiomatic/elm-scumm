module Engine.Yack.Compiler exposing
    ( parse, Error, errorToString
    , compile
    )

{-| Reads a `.yack` file, one conversation, and turns it into the
`Engine.Yack.Script` the conversation's runner (`Engine.Conversation`)
runs. See `design/Yack.md`.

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


# Reading

@docs parse, Error, errorToString


# Running

@docs compile

-}

import Array exposing (Array)
import Dict exposing (Dict)
import Engine.Yack.Parser as Parser exposing (Line(..))
import Engine.Yack.Script exposing (Command(..), Once(..), Statement, Yack)
import Zak exposing (Value(..), World)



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
    case Parser.parse source of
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

        Err error ->
            Err [ error ]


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
