module World exposing (..)

import Dict exposing (Dict)
--import NarrativeEngine.Core.WorldModel as WorldModel
import NarrativeEngine.Syntax.EntityParser as EntityParser
import NarrativeEngine.Syntax.RuleParser as RuleParser
import Canvas.Texture as Texture exposing (Texture)
import Game exposing (LocationData)

-- GAME TEXTURES

charactersAtlas = 
    "characters"

itemsAtlas = 
    "items"

textures : (String -> Maybe Texture -> msg) -> List (Texture.Source msg)
textures tagger =
    [ 
    --Texture.loadFromImageUrl "./art/items.png" (tagger itemsAtlas)
    --, Texture.loadFromImageUrl "./art/characters.png" (tagger charactersAtlas)
    Texture.loadFromImageUrl "./art/cave_entrance.jpg" (tagger "CAVE_ENTRANCE")
    ]

-- GAME ENTIIES

world : EntityParser.ParsedWorldModel (Game.DescriptionComponent {})
world =
    EntityParser.parseMany Game.makeEntity
        [                  
        ("PLAYER.fear=1.bagsOfGoldCollected=0.location=CAVE_ENTRANCE.walking.verb=VERB_WALK", { name="Yourself" }),
        ("CAVE_ENTRANCE.location", { name="Entrance to a cave" }),
        ("CAVE.location.dark", { name="Dark cavern" }),
        ("BAG_OF_GOLD.item.can_pickup.location=CAVE", { name="Bag of gold" }),
        ("TORCH.item.can_pickup.illumination=0.location=CAVE_ENTRANCE", { name="Torch" }),
        ("LIGHTER.item.can_pickup.illumination=2.fuel=10.location=PLAYER", { name="Pocket lighter" }),
        ("GOBLIN.character.sleeping.location=CAVE", { name="Sleepy goblin" }),
        ("VERB_WALK.verb", { name="Walk to" }),
        ("VERB_LOOK.verb", { name="Look at" }),
        ("VERB_TALK.verb", { name="Talk to" }),
        ("VERB_USE.verb", { name="Use/grab" })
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