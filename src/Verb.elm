module Verb exposing
    ( close
    , line
    , look_at
    , name
    , open
    , pick_up
    , talk_to
    , use
    , use_with
    , walk_to
    )

{-| Named `VerbId` constants for the engine's own well-known verbs, plus
display-name helpers -- built on `Engine.VerbId`'s plain string alias, not
a closed type: a custom, object-specific verb (`Bank.zak`'s `verb_dial`/
`verb_kick`) is just a `VerbId` string with no dedicated constant here,
flowing through the exact same channel as any of these.

Underscored, matching this project's own deliberate naming convention
(`verb_look_at`, not the real DeloresDev source's solid `verb_lookat`) --
see `design/Engine Implementation.md`.
-}

import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, VerbId)


look_at : VerbId
look_at =
    "verb_look_at"


walk_to : VerbId
walk_to =
    "verb_walk_to"


use : VerbId
use =
    "verb_use"


use_with : VerbId
use_with =
    "verb_use_with"


talk_to : VerbId
talk_to =
    "verb_talk_to"


pick_up : VerbId
pick_up =
    "verb_pick_up"


open : VerbId
open =
    "verb_open"


close : VerbId
close =
    "verb_close"


{-| Display text for a verb id -- the known constants above get their own
hand-picked labels; anything else (a custom object-specific verb, e.g.
`"verb_dial"`) falls back to a best-effort label: strip the `verb_`
prefix and turn remaining underscores into spaces, then capitalize the
first letter (`"verb_dial" -> "Dial"`). Matches DeloresDev's own deferred
`master_verb_names` gap (`design/Engine Implementation.md`) -- not solving
it fully, just not leaving a custom verb with no label at all.
-}
name : VerbId -> String
name verbId =
    if verbId == look_at then
        "Look at"

    else if verbId == use then
        "Use"

    else if verbId == talk_to then
        "Talk to"

    else if verbId == pick_up then
        "Pick up"

    else if verbId == open then
        "Open"

    else if verbId == close then
        "Close"

    else if verbId == walk_to then
        "Walk to"

    else
        capitalize (String.replace "_" " " (String.replace "verb_" "" verbId))


capitalize : String -> String
capitalize text =
    case String.uncons text of
        Just ( first, rest ) ->
            String.cons (Char.toUpper first) rest

        Nothing ->
            text


{-| The verb line shown to the player: `name verbId` normally, or
`"Use <other> with"` when a second target (`noun2`, the item currently
armed via the inventory's "use X with" flow) is present -- matching the
real engine's own `_callVerb(actor, verb, noun1, noun2)` shape, where
"which verb" and "used with what" are separate parameters rather than a
verb-id encoding its own second target.
-}
line : VerbId -> Maybe ActorId -> Dict ActorId Actor -> String
line verbId noun2 actors =
    case noun2 of
        Just otherId ->
            case Dict.get otherId actors of
                Just other ->
                    "Use " ++ other.name ++ " with"

                Nothing ->
                    "Use *actor-not-found* with"

        Nothing ->
            name verbId
