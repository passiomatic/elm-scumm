module Engine.Conversation exposing (Conversation, Choice, Waiting(..), OnceKey, init)

{-| The conversation that's running (`Game.conversation`): which yack
(`Engine.Yack`), where in it, and what it's waiting for. Started by
`Yack.start(actor, other, yack, label)`; `Engine.Natives.Yack` runs it,
a step every frame. See `design/Yack.md`, "The runtime".

@docs Conversation, Choice, Waiting, OnceKey, init

-}

import Engine exposing (ActorId)
import Set exposing (Set)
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
  - `tempOnce`: the `[temponce]` choices already shown, by statement
    index. They last one conversation, so they live here; the `[once]`
    and `[showonce]` flags outlive it, in `Game.yackOnce`.
  - `waiting`: what the runner is waiting for before it carries on.

-}
type alias Conversation =
    { yack : String
    , actor : ActorId
    , other : ActorId
    , next : Int
    , menu : List Choice
    , parrot : Bool
    , tempOnce : Set Int
    , waiting : Waiting
    }


{-| A choice in the menu: its `slot` (1 to 9, the number key that picks
it), its `text` (already evaluated, as shown), the statement index it
jumps to (one past the last statement for `-> exit`), and its own
statement index, for its once flag.
-}
type alias Choice =
    { slot : Int
    , text : String
    , target : Int
    , statement : Int
    }


{-| A `[once]` or `[showonce]` flag that's set, in `Game.yackOnce`: the
yack's name, the name of the actor it's set for (the player's side,
`Conversation.actor`), and where the statement is: its label and its
position there (`Engine.Yack.Statement`), so editing a yack only moves
the flags of the label edited.
-}
type alias OnceKey =
    ( String, String, ( String, Int ) )


{-| What the runner waits for:

  - `Ready`: nothing; it runs statements this frame.
  - `Silence`: a say whose conditions held, until no one is talking.
    Its speaker and text are evaluated when it runs, not before.
  - `ThreadEnd`: a thread (`Zak.startThread`) until it ends: a code
    block, or `Game.on_yack_started`.
  - `Pause`: the seconds left of a `pause`.
  - `ActorIdle`: a `waitfor`, until the actor stops walking and talking.
  - `Pick`: the menu is showing, until the player picks a choice.

-}
type Waiting
    = Ready
    | Silence
    | ThreadEnd Value
    | Pause Float
    | ActorIdle ActorId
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
    , tempOnce = Set.empty
    , waiting = waiting
    }
