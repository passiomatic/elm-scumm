module World exposing (..)

import Engine.Actor as Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Artwork.Hero as Hero
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Room, RoomId, WorldChange(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Scripts.Api as Api exposing (..)
import Sprite exposing (Atlas(..), Sprite(..))



-- TEXTURES


roomTextures : Zipper Room -> (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
roomTextures roomsZipper tagger =
    Zipper.map (\r -> Texture.loadFromImageUrl r.artworkUrl (tagger r.artworkUrl)) roomsZipper
        |> Zipper.toList


actorTextures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
actorTextures tagger =
    Dict.values actors
        |> List.foldl
            (\a accum ->
                case a.atlas of
                    FromUrl url ->
                        Texture.loadFromImageUrl url (tagger url) :: accum

                    _ ->
                        accum
            )
            []



-- ACTORS


hero =
    Actor.template Actor.heroId Hero.atlas Hero.heroSprites Api.emptyScript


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
