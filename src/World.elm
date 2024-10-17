module World exposing (..)

import Canvas.Texture as Texture exposing (Texture)
import Dict exposing (Dict)
import Game exposing (Direction(..), EntityComponent(..), LocationData, SpriteData, Status(..))
import NarrativeEngine.Syntax.EntityParser as EntityParser
import NarrativeEngine.Syntax.RuleParser as RuleParser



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


entities : EntityParser.ParsedWorldModel {entity: EntityComponent}
entities =
    EntityParser.parseMany Game.makeEntity
        (List.concat
            [ [ ( "PLAYER.fear=1.gold=0.location=CAVE_ENTRANCE.verb=VERB_WALK"
                , {entity= SpriteComponent { name = "Yourself", top = 0, left = 0, width = 0, height = 0, direction = East, status = Idle }}
                )
              , ( "TORCH.item.can_pickup.illumination=0.location=CAVE_ENTRANCE"
                ,  {entity=SpriteComponent { name = "Torch", top = 50, left = 50, width = 0, height = 0, direction = East, status = Idle }}
                )
              , ( "LIGHTER.item.can_pickup.illumination=2.fuel=10.location=PLAYER"
                ,  {entity=SpriteComponent { name = "Ligther", top = 0, left = 0, width = 0, height = 0, direction = East, status = Idle }}
                )
              , ( "CAVE_ENTRANCE.location"
                ,  {entity=LocationComponent { name = "Entrance to a cave", top = 0, left = 0, width = 0, height = 0, spawns = Dict.empty }}
                )
              ]
            ]
        )



-- GAME RULES


rules : RuleParser.ParsedRules { narrative : String }
rules =
    RuleParser.parseRules
        Game.makeRule
        (Dict.fromList
            [ ( "Entering dark places", ( """
ON: *.location.dark
IF:
DO: 
""", { narrative = """PLAYER: I can't see anything at all in there. Better find some kind of light before going in.""" } ) )
            , ( "Entering dark places with a light source", ( """
ON: *.location.dark
IF: *.item.illumination>5.location=PLAYER
DO: PLAYER.location=CAVE.fear+2
""", { narrative = """""" } ) )
            , ( "Picking up items", ( """
ON: *.item
IF:
DO: $.location=PLAYER
""", { narrative = """PLAYER.pickup_anim PLAYER: That might be useful. I'll take it with me.""" } ) )
            , ( "Items that cannot picked up", ( """
ON: *.item.!can_pickup
IF:
DO:
""", { narrative = """PLAYER: I cannot pick that up.""" } ) )
            , ( "Observe unlit torch", ( """
ON: TORCH.location=PLAYER.illumination=0
""", { narrative = """PLAYER: A perfectly useful torch, except for the fact that is unlit.""" } ) )
            , ( "Light the torch", ( """
ON: LIGHTER.location=PLAYER.fuel>0
IF: TORCH.location=PLAYER.illumination=0
DO: TORCH.illumination=7.LIGHTER.fuel-1.PLAYER.fear-1
""", { narrative = """PLAYER: I have a bright torch now, fear no more!""" } ) )
            , ( "Moving around", ( """
ON: *.location
IF:
DO: PLAYER.location=$
""", { narrative = """""" } ) )
            ]
        )
