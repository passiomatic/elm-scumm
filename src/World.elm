module World exposing (..)

import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Actor exposing (Direction(..), EntityData(..), Status(..), WorldModel)



-- GAME TEXTURES


charactersAtlas =
    "characters"


itemsAtlas =
    "items"


textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ Texture.loadFromImageUrl "./art/items.png" (tagger itemsAtlas)
    , --, Texture.loadFromImageUrl "./art/characters.png" (tagger charactersAtlas),
      Texture.loadFromImageUrl "./art/cave_entrance.jpg" (tagger "CAVE_ENTRANCE")
    ]



-- GAME ENTIIES


entities : WorldModel
entities =
    Dict.fromList
        [ ( "HERO"
          , Actor.makeEntity (SpriteEntityData { description = "", direction = East, status = Idle })
                |> Actor.setLink "location" "CAVE_ENTRANCE"
          )
        , ( "TORCH"
          , Actor.makeEntity (SpriteEntityData { description = "", direction = East, status = Idle })
                |> Actor.addTag "item"
          )
        , ( "LIGHTER"
          , Actor.makeEntity (SpriteEntityData { description = "", direction = East, status = Idle })
                |> Actor.addTag "item"
          )
        , ( "CAVE_ENTRANCE"
          , Actor.makeEntity (LocationEntityData { spawns = Dict.empty })
                |> Actor.addTag "location"
          )
        ]



-- GAME RULES
-- rules : RuleParser.ParsedRules { narrative : String }
-- rules =
--     RuleParser.parseRules
--         Game.makeRule
--         (Dict.fromList
--             [ ( "Entering dark places", ( """
-- ON: *.location.dark
-- IF:
-- DO:
-- """, { narrative = """PLAYER: I can't see anything at all in there. Better find some kind of light before going in.""" } ) )
--             , ( "Entering dark places with a light source", ( """
-- ON: *.location.dark
-- IF: *.item.illumination>5.location=PLAYER
-- DO: PLAYER.location=CAVE.fear+2
-- """, { narrative = """""" } ) )
--             , ( "Picking up items", ( """
-- ON: *.item
-- IF:
-- DO: $.location=PLAYER
-- """, { narrative = """PLAYER.pickup_anim PLAYER: That might be useful. I'll take it with me.""" } ) )
--             , ( "Items that cannot picked up", ( """
-- ON: *.item.!can_pickup
-- IF:
-- DO:
-- """, { narrative = """PLAYER: I cannot pick that up.""" } ) )
--             , ( "Observe unlit torch", ( """
-- ON: TORCH.location=PLAYER.illumination=0
-- """, { narrative = """PLAYER: A perfectly useful torch, except for the fact that is unlit.""" } ) )
--             , ( "Light the torch", ( """
-- ON: LIGHTER.location=PLAYER.fuel>0
-- IF: TORCH.location=PLAYER.illumination=0
-- DO: TORCH.illumination=7.LIGHTER.fuel-1.PLAYER.fear-1
-- """, { narrative = """PLAYER: I have a bright torch now, fear no more!""" } ) )
--             , ( "Moving around", ( """
-- ON: *.location
-- IF:
-- DO: PLAYER.location=$
-- """, { narrative = """""" } ) )
--             ]
--         )
