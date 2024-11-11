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
import Direction exposing (Direction(..))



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
                -- |> Actor.setHitBox (Rect (vec2 2 0) 30 78)
                |> Actor.setPivot (vec2 15 78) 
                -- |> Actor.setAtlas Hero.atlas
                -- |> Actor.setSprites Hero.heroSprites
          )
        , ( "Bear"
          , Actor.make "Bear" "Matt the bear"
                |> Actor.setPosition (vec2 50 100)
                |> Actor.setHitBox (Rect (vec2 0 0) 27 20)
                |> Actor.setPivot (vec2 13.5 20)                 
                |> Actor.setDescription "How cute."
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.bearSprites
                |> Actor.setScripts CaveEntrance.bearScript
          )
        , ( "Note"
          , Actor.make "Note" "Note"
                |> Actor.setPosition (vec2 90 100)
                |> Actor.setHitBox (Rect (vec2 0 0) 32 20)
                |> Actor.setPivot (vec2 16 10)     
                |> Actor.setDescription "Dear diary..."
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.noteSprites
          )
        , ( "WallClock"
          , Actor.make "WallClock" "Wall clock"
                |> Actor.setPosition (vec2 90 8)
                |> Actor.setUsePosition (vec2 98 93)
                |> Actor.setDirection North
                |> Actor.setHitBox (Rect (vec2 0 0) 17 18)
                |> Actor.setDescription "It's the 1.56 pm"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.clockSprite
          )        
        , ( "Door"
          , Actor.make "Door" "Door"
                |> Actor.setPosition (vec2 132 5)
                |> Actor.setUsePosition (vec2 152 84)
                |> Actor.setDirection North
                |> Actor.setHitBox (Rect (vec2 0 0) 38 72)
                |> Actor.setDescription "It's a door"
                |> Actor.setRoom startRoomId
                |> Actor.setAtlas Items.atlas
                |> Actor.setSprites Items.doorSprites
                |> Actor.setScripts CaveEntrance.doorScript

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
