module World exposing (..)

import Actor exposing (Actor)
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room
import Scripts.CaveEntrance as CaveEntrance
import Sprite exposing (Sprite(..))
import Frames.Hero as Hero


-- TEXTURES


charactersAtlas =
    "characters"


itemsAtlas =
    "items"


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ Texture.loadFromImageUrl "./art/items.png" (tagger itemsAtlas)
    , Texture.loadFromImageUrl "./art/hero.png" (tagger charactersAtlas),
      Texture.loadFromImageUrl "./art/TestRoom.png" (tagger "cave-entrance")
    ]



bogusSprites = Zipper.singleton (0, Still Hero.heroIdleEastFrame ) 

-- ACTORS


actors : Dict ActorId Actor
actors =
    Dict.fromList
        [ ( Actor.heroId
          , Actor.make Actor.heroId "The hero" bogusSprites
          )
        , ( "torch"
          , Actor.make "torch" "Torch"  bogusSprites
                |> Actor.setPosition (vec2 50 100)
                |> Actor.setHitBox (Rect (vec2 0 0 ) 20 20)
                |> Actor.setDescription "A fancy torch"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
            -- |> Actor.setScripts CaveEntrance.torchScript
          )
        , ( "lighter"
          , Actor.make "lighter" "Lighter" bogusSprites
                |> Actor.setPosition (vec2 90 100)
                |> Actor.setHitBox (Rect (vec2 0 0 ) 20 20)
                |> Actor.setDescription "A fancy lighter"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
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
