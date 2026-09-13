module World exposing (..)

import Engine.Actor as Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, WorldChange(..))
import Engine.Scene exposing (Scene)
import Engine.Geometry as Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)



-- ACTORS


{-| Delores herself -- her placeholder Canvas-era sprite art
(`Artwork.Hero`/`Artwork.HeroFrames`) was deleted once she moved onto the
real WebGL costume pipeline (`Main.elm`'s `costumeEntity`, driven by
`Animation/DeloresAnimation.json` via her own `default_costume` Zak
field) -- so `hero` no longer needs `Actor.template`'s real-sprite-sheet
parameter, just a plain `Actor.make` like `dinerDoor` below gets.
-}
hero : Actor
hero =
    Actor.make Actor.heroId Actor.heroId


{-| The second real, costumed actor -- exists purely to prove actor-costume
rendering (`Main.elm`'s `costumeEntity`/`actorCostumeName`) is genuinely
data-driven off a `default_costume` Zak field, not hardcoded to Delores.
Placed directly in Diner (not his real room, `CoronersOffice`, which
isn't a playable room in this engine yet) at a fixed floor position clear
of the counter objects and Delores's own starting spot -- a deliberate,
temporary placement for testing, matching `Boot.zak`'s own "tentative,
proving the mechanism" precedent for Delores's own content.
-}
coroner : Actor
coroner =
    Actor.make "Coroner" "Coroner"
        |> Actor.setRoom "Diner"
        |> Actor.setPosition (vec2 330 140)


{-| A minimal, invisible anchor actor whose only job is to be a valid
`ChangeRoom` target (`ChangeRoom` looks up a door-shaped actor and reads
*its own* `roomId` to know where to send the traveling actor, then places
them at its use position/direction) -- there's no real "Diner door" Actor
yet (object-to-Actor promotion is separately out of scope, see
`Engine.Scene.BoundObject`'s own doc), so this stands in for it.
-}
dinerDoor : Actor
dinerDoor =
    Actor.make "DinerDoor" "DinerDoor"
        |> Actor.setRoom "Diner"
        |> Actor.setInteractive False
        |> Actor.setVisible False
        |> Actor.setUsePosition (vec2 240 90)


actors : Dict ActorId Actor
actors =
    [ hero
    , coroner
    , dinerDoor
    ]
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList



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


startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "DinerDoor" ]
