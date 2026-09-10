module World exposing (..)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Artwork.Hero as Hero
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Room, RoomId, WorldChange(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room
import Scripts.Api as Api exposing (..)
import Scripts.TestRoom as TestRoom
-- import Scripts.TestRoom as BaseCorridor1
import Sprite exposing (Atlas(..), Sprite(..))



-- TEXTURES


roomTextures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
roomTextures tagger =
    Zipper.map (\r -> Texture.loadFromImageUrl r.artworkUrl (tagger r.artworkUrl)) rooms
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
    Actor.template Actor.heroId Hero.atlas Hero.heroSprites Nothing Api.emptyScript


actors : Dict ActorId Actor
actors =
    [ hero
    , TestRoom.bear
    , TestRoom.note
    , TestRoom.door
    , TestRoom.wallClock
    , TestRoom.door2
    , TestRoom.door3
    , TestRoom.sheriff
    , murale
    ]
        |> List.map (\actor -> ( actor.id, actor ))
        |> Dict.fromList



-- ROOMS


otherRoomId =
    "TestRoom2"


murale =
    Actor.template "Murale" Sprite.defaultAtlas Sprite.default Nothing Api.basicScript


testRoom2 =
    Room.make otherRoomId
        |> Room.setArtworkUrl "./art/TestRoom2.png"
        |> Room.setEnterScript (\_ -> [ wait 0.5, heroSayNoWait "Is anybody here?" ])


rooms =
    Zipper.fromCons TestRoom.room [ testRoom2 ]



-- GAME START


startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "Door" ]
