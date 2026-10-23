module Engine.Conversation exposing (Conversation, Choice, Waiting(..), init)

{-| The conversation that's running (`Game.conversation`): which yack
(`Engine.Yack`), where in it, and what it's waiting for. Started by
`Yack.start(actor, other, yack, label)`; `Engine.Natives.Yack` runs it,
a step every frame. See `design/Yack.md`, "The runtime".

@docs Conversation, Choice, Waiting, init

-}

import Engine exposing (ActorId)
import Zak exposing (Value)


{-| A conversation, as far as it got.

  - `yack`: which yack is running, its key in `Game.yacks`.
  - `actor`: DeloresDev's actor1, the player's side. It says the picked
    choice while `parrot` is on.
  - `other`: DeloresDev's actor2, for the start and end handlers.
  - `next`: the index of the statement to run next, in the yack's
    `statements`. A label is a statement too, so this is all the
    position there is.
  - `menu`: the choices collected so far, in source order, at most one
    per slot. Shown when the runner reaches a label or the end of the
    file.
  - `parrot`: whether the player says the picked choice before the
    jump (`parrot on|off`). On by default, as in TWP.
  - `waiting`: what the runner is waiting for before it carries on.

-}
type alias Conversation =
    { yack : String
    , actor : ActorId
    , other : ActorId
    , next : Int
    , menu : List Choice
    , parrot : Bool
    , waiting : Waiting
    }


{-| A choice in the menu: its `slot` (1 to 9, the number key that picks
it), its `text` (already evaluated, as shown), and the statement index
it jumps to (one past the last statement for `-> exit`).
-}
type alias Choice =
    { slot : Int
    , text : String
    , target : Int
    }


{-| What the runner waits for:

  - `Ready`: nothing; it runs statements this frame.
  - `Silence`: a say whose conditions held, until no one is talking.
    Its speaker and text are evaluated when it runs, not before.
  - `ThreadEnd`: a thread (`Zak.startThread`) until it ends:
    `Game.on_yack_started`.
  - `Pick`: the menu is showing, until the player picks a choice.

-}
type Waiting
    = Ready
    | Silence
    | ThreadEnd Value
    | Pick


{-| A conversation between `actor` and `other` in the yack named `yack`,
about to run the statement at `next`, once `waiting` is over.
-}
init : String -> ActorId -> ActorId -> Int -> Waiting -> Conversation
init yack actor other next waiting =
    { yack = yack
    , actor = actor
    , other = other
    , next = next
    , menu = []
    , parrot = True
    , waiting = waiting
    }
