module World exposing (..)

import Actor exposing (Actor)
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Artwork.Hero as Hero
import Artwork.Items as Items
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room
import Scripts.CaveEntrance as CaveEntrance
import Sprite exposing (Sprite(..))



-- TEXTURES


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ Texture.loadFromImageUrl "./art/items.png" (tagger Items.atlas)
    , Texture.loadFromImageUrl "./art/hero.png" (tagger Hero.atlas)
    , Texture.loadFromImageUrl "./art/default.png" (tagger Sprite.defaultAtlas)
    , Texture.loadFromImageUrl "./art/TestRoom.png" (tagger "cave-entrance")
    ]



-- ACTORS


actors : Dict ActorId Actor
actors =
    Dict.fromList
        [ ( Actor.heroId
          , Actor.make Actor.heroId "The hero"
                -- |> Actor.setPosition (vec2 30 20)
                |> Actor.setHitBox (Rect (vec2 2 0) 30 78)
                |> Actor.setAtlas Hero.atlas
                |> Actor.setSprites Hero.heroSprites
          )
        , ( "torch"
          , Actor.make "torch" "Torch"
                |> Actor.setPosition (vec2 50 100)
                |> Actor.setHitBox (Rect (vec2 0 0) 20 20)
                |> Actor.setDescription "A fancy torch"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.torchSprites
            -- |> Actor.setScripts CaveEntrance.torchScript
          )
        , ( "lighter"
          , Actor.make "lighter" "Lighter"
                |> Actor.setPosition (vec2 90 100)
                |> Actor.setHitBox (Rect (vec2 0 0) 20 20)
                |> Actor.setDescription "A fancy lighter"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.lighterSprites
          )
        ]



-- ROOMS


startRoomId =
    "cave-entrance"


rooms =
    Zipper.singleton (Room.make startRoomId)



-- Dict.fromList
--     [ ( "cave-entrance"
--       , Room.make startRoomId
--       )
--     ]
