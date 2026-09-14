module World exposing (..)

import Engine.Actor as Actor
import Engine exposing (WorldChange(..))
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


{-| No hand-rolled anchor actor needed for this: `MainStreetDoor` is the
real, promoted door object-actor already sitting in Diner (from
`Diner.json`'s own geometry, via `Engine.Actor.objectActors`) -- its own
`roomId` ("Diner") and real `usePosition`/`useDirection` are exactly what
`ChangeRoom`'s handler needs to place Delores at boot, the same way it
would for a real in-game door traversal.
-}
startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "MainStreetDoor" ]
