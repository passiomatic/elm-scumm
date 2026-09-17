module World exposing (..)

import Engine.Scene exposing (Scene)
import List.Zipper as Zipper exposing (Zipper)



-- ROOMS


{-| `dinerScene` (`Diner.json`'s real geometry, decoded once at boot in
`Main.elm`) is the game's only scene today -- `TestRoom`/`TestRoom2` (the
original placeholder Canvas-rendered rooms, `Sheriff`/`bear`/`note`/doors/
wall clock included) were removed once Diner became the real,
WebGL-rendered scene this project actually develops/tests against.
-}
rooms : Scene -> Zipper Scene
rooms dinerScene =
    Zipper.singleton dinerScene



-- GAME START


{-| Which door this build's starting room places its selected actor at --
no hand-rolled anchor actor needed: `MainStreetDoor` is the real, promoted
door object-actor already sitting in Diner (from `Diner.json`'s own
geometry, via `Engine.Actor.objectActors`) -- its own `roomId` ("Diner")
and real `usePosition`/`useDirection` are exactly what `ChangeRoom`'s
handler needs to place an actor at boot, the same way it would for a real
in-game door traversal.

Deliberately just a door name now, not a full `WorldChange` (the old
`startupScript : List WorldChange` this replaced hardcoded *which actor*
too, via `Actor.heroId`) -- *which actor* is now a Zak-settable, runtime
concept (`Actor.select`, called from `Boot.zak`'s own `main()`), not
something this module can know at all: `Main.elm`'s `tryStartPlaying`
builds the real `ChangeRoom` itself, once boot has actually run and
`PlayingModel.currentActorId` is populated, using this constant as the
still-legitimate "which door" half only.
-}
startupDoor : String
startupDoor =
    "MainStreetDoor"
