module Engine.Yack.Script exposing (Yack, Statement, Command(..), Once(..), labelIndex)

{-| A conversation as it runs: the statements of a `.yack` file, one
after the other, and where each label is. `Engine.Yack.Compiler` makes
it from the file, `Engine.Conversation` runs it.

@docs Yack, Statement, Command, Once, labelIndex

-}

import Array exposing (Array)
import Dict exposing (Dict)


{-| A conversation: its name (the file's, as `"Sandy"`), its statements
in file order, and where each label is. `code` is how the Zak inside the
statements is kept: its source (`Yack String`, from
`Engine.Yack.Compiler.parse`), then the Zak functions
`Engine.Yack.Compiler.compile` makes of it (`Yack Value`).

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
functions `Engine.Yack.Compiler.compile` makes of them.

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


{-| The index of the statement the label `name` is at, where a goto or a
choice to it jumps. `exit`, like running off the end, is one past the
last statement.
-}
labelIndex : Yack code -> String -> Int
labelIndex yack name =
    Dict.get name yack.labels
        |> Maybe.withDefault (Array.length yack.statements)
