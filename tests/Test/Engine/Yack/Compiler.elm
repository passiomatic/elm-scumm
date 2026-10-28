module Test.Engine.Yack.Compiler exposing (suite)

import Array
import Dict
import Engine.Yack.Compiler as Compiler
import Engine.Yack.Script as Script exposing (Command(..), Once(..), Yack)
import Expect
import Test exposing (Test, describe, test)
import Zak


{-| DeloresDev's `Willie.yack`, written the way our `.yack` files are.
-}
willie : String
willie =
    """# Willie, at his watch repair shop on MainStreet.

=== start ===
Delores: "Hi Willie."
Willie: "Hello Delores."

1 "You're closing up late." -> late
2 "How's business?" -> late

=== late ===
Willie: "Business is booming."
Willie: "Sorry I can't talk, I've got to get home."
Willie: "It's my night to cook dinner."
-> done

=== done ===
-> exit
"""


{-| Part of DeloresDev's `Coroner.yack`, written the way our `.yack`
files are.
-}
coroner : String
coroner =
    """=== start ===
Delores: "Hi Coroner!"
Coroner: "Hello-a-who Delores."

=== main ===
1 "When did you start adding 'a-who' after everything?" -> a_who [once]
1 "Right there! You just did it again!" -> a_who [a_who_counter == 1] [showonce]
3 "Did I read about someone named Boris being murdered?" -> boris [has_heard_about("boris")]
4 "Sheriff wants to see you." -> sheriff [once] [asked_for_coroner_time != 0]
5 "Got to run... bye." -> done

=== a_who ===
Coroner: "Hey, the 'a-who' bit is mine!" [a_who_counter == 2]
{ a_who_counter = a_who_counter + 1 }
-> main

=== boris ===
Coroner: "What-a-who!"
parrot off
1 "I read it in your confidential coroner files." -> rumor
2 "I read it in that trash-rag the Nickel News." -> rumor

=== rumor ===
Delores: "I don't know. I can't remember."
parrot on
-> main

=== sheriff ===
Coroner: "Really? Me-a-who? That's exciting."
waitfor Coroner
{
    asked_for_coroner_time = Game.time()   # when Delores told him
    Thread.with_input_off(function():
        Actor.walk_to(Coroner, CoronersOffice.door)
        Thread.wait_for(0.5)
        Thread.wait_while_walking(Coroner)
    end)
}

=== done ===
-> exit
"""


parsed : String -> Result (List Compiler.Error) (Yack String)
parsed =
    Compiler.parse "Test"


commands : String -> Result (List Compiler.Error) (List (Command String))
commands source =
    parsed source |> Result.map (.statements >> Array.toList >> List.map .command)


{-| The conditions of each statement that has any.
-}
conditionsOf : String -> Result (List Compiler.Error) (List ( Maybe Once, List String ))
conditionsOf source =
    parsed source
        |> Result.map
            (.statements
                >> Array.toList
                >> List.filter (\statement -> statement.once /= Nothing || statement.conditions /= [])
                >> List.map (\statement -> ( statement.once, statement.conditions ))
            )


errorsOf : String -> List ( Int, String )
errorsOf source =
    case parsed source of
        Ok _ ->
            []

        Err errors ->
            List.map (\error -> ( error.line, error.message )) errors


{-| The conversation, compiled into a fresh world.
-}
compiled : String -> Result String ( Yack Zak.Value, Zak.World () )
compiled source =
    parsed source
        |> Result.andThen (\yack -> Compiler.compile yack (Zak.init () []))
        |> Result.mapError (List.map (Compiler.errorToString source) >> String.join "\n")


{-| The statement at `at`, and the world it was compiled into.
-}
statementAt : Int -> String -> Result String ( Script.Statement Zak.Value, Zak.World () )
statementAt at source =
    compiled source
        |> Result.andThen
            (\( yack, world ) ->
                Array.get at yack.statements
                    |> Maybe.map (\statement -> ( statement, world ))
                    |> Result.fromMaybe "no such statement"
            )


{-| Calls a compiled piece: what it gives back, or the row of the error
it stops with.
-}
callPiece : Zak.World () -> Zak.Value -> Result (Maybe Int) Zak.Value
callPiece world function =
    Zak.call function [] world
        |> Result.map Tuple.first
        |> Result.mapError (Zak.errorPosition >> Maybe.map .row)


suite : Test
suite =
    describe "Engine.Yack.Compiler"
        [ describe "parse"
            [ test "Willie's statements, in file order" <|
                \_ ->
                    commands willie
                        |> Expect.equal
                            (Ok
                                [ Label "start"
                                , Say { actor = "Delores", text = "\"Hi Willie.\"" }
                                , Say { actor = "Willie", text = "\"Hello Delores.\"" }
                                , Choice { slot = 1, text = "\"You're closing up late.\"", target = "late" }
                                , Choice { slot = 2, text = "\"How's business?\"", target = "late" }
                                , Label "late"
                                , Say { actor = "Willie", text = "\"Business is booming.\"" }
                                , Say { actor = "Willie", text = "\"Sorry I can't talk, I've got to get home.\"" }
                                , Say { actor = "Willie", text = "\"It's my night to cook dinner.\"" }
                                , Goto "done"
                                , Label "done"
                                , Goto "exit"
                                ]
                            )
            , test "each label is the index of its own line" <|
                \_ ->
                    parsed willie
                        |> Result.map (.labels >> Dict.toList)
                        |> Expect.equal (Ok [ ( "done", 10 ), ( "late", 5 ), ( "start", 0 ) ])
            , test "each statement has the line it's on" <|
                \_ ->
                    parsed willie
                        |> Result.map (.statements >> Array.toList >> List.map .line >> List.take 4)
                        |> Expect.equal (Ok [ 3, 4, 5, 7 ])
            , test "a label takes any number of `=` each side" <|
                \_ ->
                    commands "== start ===\n=main=\n"
                        |> Expect.equal (Ok [ Label "start", Label "main" ])
            , test "a part of DeloresDev's Coroner reads with no mistakes" <|
                \_ ->
                    parsed coroner
                        |> Result.map (.statements >> Array.length)
                        |> Expect.equal (Ok 28)
            , test "a say's text and a choice's are any Zak expression" <|
                \_ ->
                    commands "=== start ===\nLenore: Random.pick([\"Nada!\", \"Zip squat!\"])\n1 String.format(\"%d left\", [n]) -> start\n"
                        |> Expect.equal
                            (Ok
                                [ Label "start"
                                , Say { actor = "Lenore", text = "Random.pick([\"Nada!\", \"Zip squat!\"])" }
                                , Choice { slot = 1, text = "String.format(\"%d left\", [n])", target = "start" }
                                ]
                            )
            , test "a `->` inside a choice's string is part of the text" <|
                \_ ->
                    commands "=== start ===\n1 \"Go -> there\" -> start\n"
                        |> Expect.equal (Ok [ Label "start", Choice { slot = 1, text = "\"Go -> there\"", target = "start" } ])
            , test "pause, waitfor and parrot" <|
                \_ ->
                    commands "=== start ===\npause 1.5\npause 2\nwaitfor Natalie\nparrot off\nparrot on\n"
                        |> Expect.equal (Ok [ Label "start", Pause 1.5, Pause 2, WaitFor "Natalie", Parrot False, Parrot True ])
            , test "a comment can take a whole line or end one" <|
                \_ ->
                    commands "# about Sandy\n=== start === # the first one\n  ## Sandy: \"cut\"\nSandy: \"Hi\" # hello\n"
                        |> Expect.equal (Ok [ Label "start", Say { actor = "Sandy", text = "\"Hi\"" } ])
            , test "a `#` inside a string isn't a comment" <|
                \_ ->
                    commands "=== start ===\nSandy: \"Table #4\"\n"
                        |> Expect.equal (Ok [ Label "start", Say { actor = "Sandy", text = "\"Table #4\"" } ])
            ]
        , describe "where a statement is"
            [ test "its label, and its position there, the label's own line 0" <|
                \_ ->
                    parsed "=== start ===\nSandy: \"Hi\"\nif x:\n    Sandy: \"x\"\nend\n=== main ===\n-> start\n"
                        |> Result.map (.statements >> Array.toList >> List.map (\statement -> ( statement.label, statement.position )))
                        |> Expect.equal (Ok [ ( "start", 0 ), ( "start", 1 ), ( "start", 2 ), ( "start", 3 ), ( "main", 0 ), ( "main", 1 ) ])
            ]
        , describe "conditions"
            [ test "once, showonce and temponce, and Zak expressions in order" <|
                \_ ->
                    conditionsOf "=== start ===\n1 \"a\" -> start [once] [x == 1]\n2 \"b\" -> start [showonce]\n3 \"c\" -> start [temponce]\nSandy: \"Hi\" [a] [not b]\n"
                        |> Expect.equal
                            (Ok
                                [ ( Just Once, [ "x == 1" ] )
                                , ( Just ShowOnce, [] )
                                , ( Just TempOnce, [] )
                                , ( Nothing, [ "a", "not b" ] )
                                ]
                            )
            , test "a condition can hold arrays, indexing and strings with brackets" <|
                \_ ->
                    conditionsOf "=== start ===\nSandy: \"Hi [there]\" [x in [\"a\", \"b]\"]] [items[0] == 1]\n"
                        |> Expect.equal (Ok [ ( Nothing, [ "x in [\"a\", \"b]\"]", "items[0] == 1" ] ) ])
            , test "any number of conditions" <|
                \_ ->
                    conditionsOf "=== start ===\n-> start [a] [b] [c] [once]\n"
                        |> Expect.equal (Ok [ ( Just Once, [ "a", "b", "c" ] ) ])
            , test "in a text, the first `[` outside brackets starts the conditions" <|
                \_ ->
                    parsed "=== start ===\nLenore: (lines[0])\nLenore: lines[0]\n"
                        |> Result.map (.statements >> Array.toList >> List.drop 1 >> List.map (\statement -> ( statement.command, statement.conditions )))
                        |> Expect.equal
                            (Ok
                                [ ( Say { actor = "Lenore", text = "(lines[0])" }, [] )
                                , ( Say { actor = "Lenore", text = "lines" }, [ "0" ] )
                                ]
                            )
            ]
        , describe "code blocks"
            [ test "on one line, with a condition" <|
                \_ ->
                    parsed "=== start ===\n{ a = a + 1 } [a < 3]\n"
                        |> Result.map (.statements >> Array.toList >> List.map (\statement -> ( statement.conditions, statement.command )))
                        |> Expect.equal (Ok [ ( [], Label "start" ), ( [ "a < 3" ], Code " a = a + 1 " ) ])
            , test "across lines, ending at the `}` that matches, not a table's" <|
                \_ ->
                    parsed "=== start ===\n{\n    let t = {\n        x = 1\n    }\n    f(t)   # } not this one\n}\nSandy: \"after\"\n"
                        |> Result.map (.statements >> Array.toList >> List.map (\statement -> ( statement.line, statement.command )))
                        |> Expect.equal
                            (Ok
                                [ ( 1, Label "start" )
                                , ( 2, Code "\n    let t = {\n        x = 1\n    }\n    f(t)   # } not this one\n" )
                                , ( 8, Say { actor = "Sandy", text = "\"after\"" } )
                                ]
                            )
            ]
        , describe "if, else, end"
            [ test "a failed `if` jumps past its block, or into its `else`" <|
                \_ ->
                    commands "=== start ===\nif once:\n  Sandy: \"a\"\nelse:\n  Sandy: \"b\"\nend\nSandy: \"c\"\nif x:\n  Sandy: \"d\"\nend\n"
                        |> Expect.equal
                            (Ok
                                [ Label "start"
                                , If { otherwise = 4 }
                                , Say { actor = "Sandy", text = "\"a\"" }
                                , Else { endif = 5 }
                                , Say { actor = "Sandy", text = "\"b\"" }
                                , Say { actor = "Sandy", text = "\"c\"" }
                                , If { otherwise = 8 }
                                , Say { actor = "Sandy", text = "\"d\"" }
                                ]
                            )
            , test "an `if`'s condition: `once` on its own, or a Zak expression" <|
                \_ ->
                    conditionsOf "=== start ===\nif once:\nend\nif x in [\"a\", \"b:\"]:\nend\n"
                        |> Expect.equal (Ok [ ( Just Once, [] ), ( Nothing, [ "x in [\"a\", \"b:\"]" ] ) ])
            , test "else if, as in Zak" <|
                \_ ->
                    parsed "=== start ===\nif a:\n  Sandy: \"a\"\nelse if b:\n  Sandy: \"b\"\nelse:\n  Sandy: \"c\"\nend\n"
                        |> Result.map (.statements >> Array.toList >> List.map (\statement -> ( statement.line, statement.command )))
                        |> Expect.equal
                            (Ok
                                [ ( 1, Label "start" )
                                , ( 2, If { otherwise = 4 } )
                                , ( 3, Say { actor = "Sandy", text = "\"a\"" } )
                                , ( 4, Else { endif = 8 } )
                                , ( 4, If { otherwise = 7 } )
                                , ( 5, Say { actor = "Sandy", text = "\"b\"" } )
                                , ( 7, Else { endif = 8 } )
                                , ( 7, Say { actor = "Sandy", text = "\"c\"" } )
                                ]
                            )
            , test "ifs can nest" <|
                \_ ->
                    commands "=== start ===\nif a:\n  if b:\n    Sandy: \"x\"\n  end\nend\n"
                        |> Expect.equal (Ok [ Label "start", If { otherwise = 4 }, If { otherwise = 4 }, Say { actor = "Sandy", text = "\"x\"" } ])
            ]
        , describe "mistakes"
            [ test "how the lines fit together: every mistake, by line" <|
                \_ ->
                    errorsOf "=== start ===\n-> nowhere\n=== start ===\n=== exit ===\n-> start [once] [showonce]\n-> start []\n"
                        |> Expect.equal
                            [ ( 2, "There's no label named `nowhere`." )
                            , ( 3, "There's already a label named `start`, at line 1." )
                            , ( 4, "A label can't be named `exit`: `-> exit` ends the conversation." )
                            , ( 5, "A line can only have one of `[once]`, `[showonce]` and `[temponce]`." )
                            , ( 6, "This condition is empty." )
                            ]
            , test "only a choice can have showonce or temponce" <|
                \_ ->
                    errorsOf "=== start ===\nSandy: \"Hi\" [showonce]\n-> start [temponce]\nif showonce:\nend\n"
                        |> Expect.equal
                            [ ( 2, "Only a choice can have `[showonce]`: it's about the menu." )
                            , ( 3, "Only a choice can have `[temponce]`: it's about the menu." )
                            , ( 4, "Only a choice can have `[showonce]`: it's about the menu." )
                            ]
            , test "a line before the first label" <|
                \_ ->
                    errorsOf "Sandy: \"Hi\"\n=== start ===\n"
                        |> Expect.equal [ ( 1, "Every line has to come after a label, like `=== start ===`." ) ]
            , test "a line that can't be read stops the reading there" <|
                \_ ->
                    errorsOf "=== start ===\nhello there\n-> nowhere\n"
                        |> Expect.equal [ ( 2, "I don't understand this line." ) ]
            , describe "lines that can't be read" <|
                List.map
                    (\( source, expected ) ->
                        test source <|
                            \_ ->
                                errorsOf ("=== start ===\n" ++ source ++ "\n")
                                    |> Expect.equal [ ( 2, expected ) ]
                    )
                    [ ( "=== 401k ===", "Expected a name: letters, digits and `_`, not starting with a digit, and not a Zak keyword." )
                    , ( "=== end ===", "Expected a name: letters, digits and `_`, not starting with a digit, and not a Zak keyword." )
                    , ( "=== main", "A label is written `=== name ===`." )
                    , ( "\"Hi\"", "I don't understand this line." )
                    , ( "// hi", "Comments start with `#`, not `//`." )
                    , ( "Sandy:", "`Sandy:` needs something to say." )
                    , ( "Sandy: \"Hi", "This string never ends: it needs a closing `\"`." )
                    , ( "Sandy: f(x] [a]", "Expected `)`." )
                    , ( "if", "An `if` ends with `:`, like `if once:`." )
                    , ( "if:", "`if` needs a condition, like `if once:`." )
                    , ( "if [once]", "An `if` ends with `:`, like `if once:`." )
                    , ( "if a: Sandy: \"Hi\" end", "A block starts on the line after its `:`." )
                    , ( "else", "This `else` has no `if`." )
                    , ( "end", "This `end` has no `if`." )
                    , ( "0 \"a\" -> start", "Choices are numbered 1 to 9." )
                    , ( "10 \"a\" -> start", "Choices are numbered 1 to 9." )
                    , ( "1 \"a\"", "A choice needs `-> label` after its text." )
                    , ( "1 -> start", "This choice has no text." )
                    , ( "pause soon", "`pause` takes a number of seconds, like `pause 0.5`." )
                    , ( "waitfor", "Expected a name: letters, digits and `_`, not starting with a digit, and not a Zak keyword." )
                    , ( "parrot NO", "`parrot` is either `parrot on` or `parrot off`." )
                    , ( "{ a = 1 } -> start", "Expected the end of the line." )
                    ]
            , test "a label inside an `if`" <|
                \_ ->
                    errorsOf "=== start ===\nif a:\n=== main ===\nend\n"
                        |> Expect.equal [ ( 3, "A label can't be inside an `if`." ) ]
            , test "a second `else`" <|
                \_ ->
                    errorsOf "=== start ===\nif a:\nelse:\nelse:\nend\n"
                        |> Expect.equal [ ( 4, "This `if` already has an `else`." ) ]
            , test "an `if` with no `end`" <|
                \_ ->
                    errorsOf "=== start ===\nif a:\n  Sandy: \"Hi\"\n"
                        |> Expect.equal [ ( 4, "This `if` never ends: it needs an `end`." ) ]
            , test "a code block that never ends: the reading gets to the end of the file" <|
                \_ ->
                    errorsOf "=== start ===\n{ a = 1\nSandy: \"Hi\"\n"
                        |> Expect.equal [ ( 4, "Expected `}`." ) ]
            , test "errorToString shows the line" <|
                \_ ->
                    Compiler.errorToString "=== start ===\n  -> nowhere\n" { line = 2, message = "There's no label named `nowhere`." }
                        |> Expect.equal "Yack error at line 2:\n\n    -> nowhere\n\nThere's no label named `nowhere`."
            ]
        , describe "compile"
            [ test "Coroner compiles, with every statement" <|
                \_ ->
                    compiled coroner
                        |> Result.map (\( yack, _ ) -> Array.length yack.statements)
                        |> Expect.equal (Ok 28)
            , test "a say's speaker and text are functions giving each" <|
                \_ ->
                    statementAt 1 "=== start ===\nSandy: String.format(\"Hi %s\", [\"Delores\"])\n"
                        |> Result.map
                            (\( statement, world ) ->
                                case statement.command of
                                    Say say ->
                                        [ callPiece world say.text ]

                                    _ ->
                                        []
                            )
                        |> Expect.equal (Ok [ Ok (Zak.String "Hi Delores") ])
            , test "each condition is a function giving its value" <|
                \_ ->
                    statementAt 1 "=== start ===\n-> start [once] [1 < 2] [\"a\" in [\"b\"]]\n"
                        |> Result.map (\( statement, world ) -> ( statement.once, List.map (callPiece world) statement.conditions ))
                        |> Expect.equal (Ok ( Just Once, [ Ok (Zak.Bool True), Ok (Zak.Bool False) ] ))
            , test "a code block is a function running it" <|
                \_ ->
                    statementAt 1 "=== start ===\n{ let a = 1\n  return a + 1 }\n"
                        |> Result.map
                            (\( statement, world ) ->
                                case statement.command of
                                    Code code ->
                                        callPiece world code

                                    _ ->
                                        Err Nothing
                            )
                        |> Expect.equal (Ok (Ok (Zak.Number 2)))
            , test "`-> exit` is one past the last statement" <|
                \_ ->
                    parsed willie
                        |> Result.map (\yack -> ( Script.labelIndex yack "exit", Script.labelIndex yack "late" ))
                        |> Expect.equal (Ok ( 12, 5 ))
            , test "a Zak syntax error has the `.yack` line" <|
                \_ ->
                    compiled "=== start ===\nSandy: \"Hi\"\n\n-> start [1 +]\nSandy: (\"a\" \"b\")\n"
                        |> Result.map (always [])
                        |> Result.mapError (String.lines >> List.filter (String.startsWith "Yack error"))
                        |> Expect.equal (Err [ "Yack error at line 4:", "Yack error at line 5:" ])
            , test "a runtime error in a condition has the `.yack` line" <|
                \_ ->
                    statementAt 2 "=== start ===\nSandy: \"Hi\"\n-> start [not_defined]\n"
                        |> Result.map (\( statement, world ) -> List.map (callPiece world) statement.conditions)
                        |> Expect.equal (Ok [ Err (Just 3) ])
            , test "a runtime error in a code block has the `.yack` line, after a block across lines" <|
                \_ ->
                    statementAt 2 "=== start ===\n{\n    let t = {\n        x = 1\n    }\n}\n{\n    let a = 1\n    not_defined()\n}\n"
                        |> Result.map
                            (\( statement, world ) ->
                                case statement.command of
                                    Code code ->
                                        callPiece world code

                                    _ ->
                                        Ok Zak.Nil
                            )
                        |> Expect.equal (Ok (Err (Just 9)))
            ]
        ]
