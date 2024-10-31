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



-- TEXTURES


charactersAtlas =
    "characters"


itemsAtlas =
    "items"


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ Texture.loadFromImageUrl "./art/items.png" (tagger itemsAtlas)
    , --, Texture.loadFromImageUrl "./art/characters.png" (tagger charactersAtlas),
      Texture.loadFromImageUrl "./art/cave_entrance2.jpg" (tagger "cave-entrance")
    ]



-- ACTORS


actors : Dict ActorId Actor
actors =
    Dict.fromList
        [ ( Actor.heroId
          , Actor.make Actor.heroId "The hero"
                |> Actor.setPosition (vec2 300 300)
          )
        , ( "torch"
          , Actor.make "torch" "Torch"
                |> Actor.setPosition (vec2 200 190)
                |> Actor.setHitBox (Rect ( 200, 190 ) 80 80)
                |> Actor.setDescription "A fancy torch"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomId
            -- |> Actor.setScripts CaveEntrance.torchScript
          )
        , ( "lighter"
          , Actor.make "lighter" "Lighter"
                |> Actor.setPosition (vec2 50 200)
                |> Actor.setHitBox (Rect ( 50, 200 ) 80 80)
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
