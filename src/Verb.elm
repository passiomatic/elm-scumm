module Verb exposing
    ( close
    , look_at
    , open
    , pick_up
    , talk_to
    , use
    , use_with
    , walk_to
    )

{-| Named `VerbId` constants for the engine's own well-known verbs -- built
on `Engine.VerbId`'s plain string alias, not a closed type: a custom,
object-specific verb (`verb_dial`/`verb_kick`) is just a `VerbId` string
with no dedicated constant here, flowing through the exact same channel as
any of these.

Display labels ("Look at", "Talk to", ...) are not here anymore: they live
in Zak (`master_verb_names`, `Game/SystemHelpers.zak`), which builds the
hover text itself (`_create_hover_name`).

Underscored, matching this project's own deliberate naming convention
(`verb_look_at`, not the real DeloresDev source's solid `verb_lookat`) --
see `design/Engine Implementation.md`.
-}

import Engine exposing (VerbId)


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
