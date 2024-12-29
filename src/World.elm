module World exposing (..)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Artwork.Hero as Hero
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorDef, ActorId, Room, RoomId, WorldChange(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room
import Scripts.Api as Api exposing (..)
import Scripts.TestRoom as TestRoom
import Scripts.TestRoom as BaseCorridor1
import Sprite exposing (Sprite(..))
import Sprite exposing (Atlas(..))



-- TEXTURES


textures : (String -> Maybe Texture -> msg) -> (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures roomTagger actorTagger =
    let
        roomTextures =
            Zipper.map (\r -> Texture.loadFromImageUrl r.artworkUrl (roomTagger r.artworkUrl)) rooms
                |> Zipper.toList

        actorTextures =
            Dict.values actors 
                |> List.foldl (\a accum -> 
                    case a.atlas of 
                        FromUrl url ->
                            Texture.loadFromImageUrl url (actorTagger url) :: accum
                        _ ->
                            accum 
                    ) 
                    []
    in
    List.concat
        -- Built-in
        [ [ Texture.loadFromImageUrl Sprite.defaultTexture (actorTagger Sprite.defaultTexture)
          ]
        , actorTextures
        , roomTextures
        ]



-- ACTORS


heroDef =
    { id = Actor.heroId
    , atlas = Hero.atlas
    , sprites = Hero.heroSprites
    , icon = Nothing
    , script = Api.emptyScript
    }


actors : Dict ActorId ActorDef
actors =
    [ heroDef
    , TestRoom.bearDef
    , TestRoom.noteDef
    , TestRoom.doorDef
    , TestRoom.wallClockDef
    , TestRoom.door2Def
    , TestRoom.door3Def
    , TestRoom.sheriffDef
    , muraleDef
    ]
        |> List.map (\def -> ( def.id, def ))
        |> Dict.fromList



-- ROOMS


otherRoomId =
    "TestRoom2"


muraleDef =
    { id = "Murale"
    , atlas = Sprite.defaultAtlas
    , sprites = Sprite.default
    , icon = Nothing
    , script = Api.basicScript
    }


testRoom2 =
    Room.make otherRoomId
        |> Room.setArtworkUrl "./art/TestRoom2.png"
        |> Room.setEnterScript (\_ -> [ wait 0.5, heroSayNoWait "Is anybody here?" ])
        -- |> Room.setExitScript (\_ -> [ heroSay "Goodbye!" ])




rooms =
    Zipper.fromCons TestRoom.room [ testRoom2, BaseCorridor1.room ]



-- GAME START


startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "Door" ]
