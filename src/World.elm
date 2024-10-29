module World exposing (..)

import Actor exposing (Actor, ActorID)
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Geometry exposing (Rect)
import Room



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


actors : Dict ActorID Actor
actors =
    Dict.fromList
        [ ( Actor.heroID
          , Actor.make Actor.heroID "The hero"
                |> Actor.setPosition (vec2 300 300 )
            -- |> Actor.setLink "room" "cave-entrance"
          )
        , ( "torch"
          , Actor.make "torch" "Torch"
                |> Actor.setPosition (vec2 200 190 )
                |> Actor.setHitBox (Rect ( 200, 190 ) 80 80)
                |> Actor.setDescription "A fancy torch"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomID
          )
        , ( "lighter"
          , Actor.make "lighter" "Lighter"
                |> Actor.setPosition (vec2 50 200 )
                |> Actor.setHitBox (Rect ( 50, 200 ) 80 80)
                |> Actor.setDescription "A fancy lighter"
                |> Actor.addTag "item"
                |> Actor.setRoom startRoomID
          )
        ]



-- ROOMS


startRoomID =
    "cave-entrance"


rooms =
    Dict.fromList
        [ ( "cave-entrance"
          , Room.make startRoomID
                -- |> Room.addActor Actor.heroID
                -- |> Room.addActor "torch"
                -- |> Room.addActor "lighter"
          )
        ]
