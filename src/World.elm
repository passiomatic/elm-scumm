module World exposing (..)

import Engine.Actor as Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Room, RoomId, WorldChange(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)



-- ACTORS


{-| Delores herself -- her placeholder Canvas-era sprite art
(`Artwork.Hero`/`Artwork.HeroFrames`) was deleted once she moved onto the
real WebGL costume pipeline (`Main.elm`'s `deloresEntity`, driven by
`Animation/DeloresAnimation.json`, not `Actor.sprites` at all) -- so
`hero` no longer needs `Actor.template`'s real-sprite-sheet parameter,
just a plain `Actor.make` like `dinerDoor` below gets. `Sprite.default`
(the fallback single-sprite zipper `Actor.make` already seeds every actor
with) is a harmless placeholder for the `sprites` field's own
direction-index bookkeeping (`walkTo`/`ActorSetSprite`/`SaveGame`), which
stays real and load-bearing independent of what actually paints pixels.
-}
hero : Actor
hero =
    Actor.make Actor.heroId Actor.heroId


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
    , dinerDoor
    ]
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList



-- ROOMS


{-| `dinerRoom` (built from `Diner.json`'s real geometry via
`Engine.Scene.toRoom`, decoded once at boot in `Main.elm`) is the game's
only room today -- `TestRoom`/`TestRoom2` (the original placeholder
Canvas-rendered rooms, `Sheriff`/`bear`/`note`/doors/wall clock included)
were removed once Diner became the real, WebGL-rendered room this
project actually develops/tests against.
-}
rooms : Room -> Zipper Room
rooms dinerRoom =
    Zipper.singleton dinerRoom



-- GAME START


startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "DinerDoor" ]
