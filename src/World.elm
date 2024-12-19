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
import Sprite exposing (Sprite(..))



-- TEXTURES


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    let
        roomTextures =
            Zipper.map (\r -> Texture.loadFromImageUrl r.artworkUrl (tagger r.artworkUrl)) rooms
                |> Zipper.toList

        actorTextures =
            Dict.map (\_ a -> Texture.loadFromImageUrl a.atlasUrl (tagger a.atlasUrl)) actors
                |> Dict.values
    in
    List.concat
        -- Built-in
        [ [ Texture.loadFromImageUrl Sprite.defaultTexture (tagger Sprite.defaultTexture)
          ]
        , actorTextures
        , roomTextures
        ]



-- ACTORS


heroDef =
    { id = Actor.heroId
    , atlasUrl = Hero.url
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

baseCorridor1Id = 
    "BaseCorridor1"

muraleDef =
    { id = "Murale"
    , atlasUrl = Sprite.defaultTexture
    , sprites = Sprite.default
    , icon = Nothing
    , script = Api.basicScript
    }


testRoom2 =
    Room.make otherRoomId
        |> Room.setArtworkUrl "./art/TestRoom2.png"
        |> Room.setEnterScript (\_ -> [ wait 0.5, heroSay "Is anybody here?" ])
        -- |> Room.setExitScript (\_ -> [ heroSay "Goodbye!" ])

baseCorridor1 =
    Room.make baseCorridor1Id
        |> Room.setArtworkUrl "./art/BaseCorridor1.png"
        -- |> Room.setEnterScript (\_ -> [ wait 0.5, heroSay "Is anybody here?" ])
        -- |> Room.setExitScript (\_ -> [ heroSay "Goodbye!" ])


rooms =
    Zipper.fromCons TestRoom.room [ testRoom2, baseCorridor1 ]



-- GAME START


startupScript : List WorldChange
startupScript =
    [ ChangeRoom Actor.heroId "Door" ]
