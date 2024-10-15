module World exposing (..)

import Dict exposing (Dict)
--import NarrativeEngine.Core.WorldModel as WorldModel
import NarrativeEngine.Syntax.EntityParser as EntityParser
import NarrativeEngine.Syntax.RuleParser as RuleParser
import Canvas.Texture as Texture exposing (Texture)
import Game exposing (LocationData, SpriteData, EntityComponent(..))

-- GAME TEXTURES

charactersAtlas = 
    "characters"

itemsAtlas = 
    "items"

textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ 
    Texture.loadFromImageUrl "./art/items.png" (tagger itemsAtlas),
    --, Texture.loadFromImageUrl "./art/characters.png" (tagger charactersAtlas),
    Texture.loadFromImageUrl "./art/cave_entrance.jpg" (tagger "CAVE_ENTRANCE")
    ]

-- GAME ENTIIES

world : EntityParser.ParsedWorldModel EntityComponent  
world =
    EntityParser.parseMany Game.makeEntity
        [                  
        ("PLAYER.fear=1.bagsOfGoldCollected=0.location=CAVE_ENTRANCE.verb=VERB_WALK", SpriteComponent { name=Entrance to a cave, top=0, left=0, width=0, height=0, direction=East, status=Idle}
),
            ("CAVE_ENTRANCE.location", LocationComponent { name=Entrance to a cave, top=0, left=0, width=0, height=0}
),
            ("CAVE.location.dark", LocationComponent { }
),
            ("BAG_OF_GOLD.item.can_pickup.location=CAVE", SpriteComponent { }
),
            ("TORCH.item.can_pickup.illumination=0.location=CAVE_ENTRANCE", SpriteComponent { name=Entrance to a cave, top=0, left=0, width=0, height=0, direction=East, status=Idle}
),
            ("LIGHTER.item.can_pickup.illumination=2.fuel=10.location=PLAYER", SpriteComponent { }
),
            ("GOBLIN.character.sleeping.location=CAVE", SpriteComponent { }
),
            ("VERB_WALK.verb", VerbComponent { }
),
            ("VERB_LOOK.verb", VerbComponent { }
),
            ("VERB_TALK.verb", VerbComponent { }
),
            ("VERB_USE.verb", VerbComponent { }
)
            ]


-- GAME RULES 

rules : RuleParser.ParsedRules { narrative : String }
rules =
    RuleParser.parseRules 
        Game.makeRule
        (Dict.fromList        
            [                  
            ("Entering dark places", ("""
ON: *.location.dark
IF:
DO: 
""", { narrative="""PLAYER: I can't see anything at all in there. Better find some kind of light before going in.""" })),
            ("Entering dark places with a light source", ("""
ON: *.location.dark
IF: *.item.illumination>5.location=PLAYER
DO: PLAYER.location=CAVE.fear+2
""", { narrative="""""" })),
            ("Picking up items", ("""
ON: *.item
IF:
DO: $.location=PLAYER
""", { narrative="""PLAYER.pickup_anim PLAYER: That might be useful. I'll take it with me.""" })),
            ("Items that cannot picked up", ("""
ON: *.item.!can_pickup
IF:
DO:
""", { narrative="""PLAYER: I cannot pick that up.""" })),
            ("Observe unlit torch", ("""
ON: TORCH.location=PLAYER.illumination=0
""", { narrative="""PLAYER: A perfectly useful torch, except for the fact that is unlit.""" })),
            ("Light the torch", ("""
ON: LIGHTER.location=PLAYER.fuel>0
IF: TORCH.location=PLAYER.illumination=0
DO: TORCH.illumination=7.LIGHTER.fuel-1.PLAYER.fear-1
""", { narrative="""PLAYER: I have a bright torch now, fear no more!""" })),
            ("Moving around", ("""
ON: *.location
IF:
DO: PLAYER.location=$
""", { narrative="""""" }))
            ]
        )