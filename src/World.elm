module World exposing (..)

import Actor exposing (Actor, ActorID)
import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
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
      Texture.loadFromImageUrl "./art/cave_entrance.jpg" (tagger "cave-entrance")
    ]



-- ACTORS


actors : Dict ActorID Actor
actors =
    Dict.fromList
        [ ( Actor.heroID
          , Actor.make Actor.heroID "The hero"
                |> Actor.setPosition ( 100, 100 )
            -- |> Actor.setLink "room" "cave-entrance"
          )
        , ( "torch"
          , Actor.make "torch" "Torch"
                |> Actor.setPosition ( 200, 100 )
                |> Actor.addTag "item"
          )
        , ( "lighter"
          , Actor.make "lighter" "Lighter"
                |> Actor.setPosition ( 50, 100 )
                |> Actor.addTag "item"
          )
        ]



-- ROOMS


rooms =
    Dict.fromList
        [ ( "cave-entrance"
          , Room.make "cave-entrance"
                |> Room.addActor Actor.heroID
                |> Room.addActor "torch"
                |> Room.addActor "lighter"
          )
        ]
