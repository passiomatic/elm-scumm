module Game exposing (..)

import Dict exposing (Dict)
import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel exposing (WorldModel)

-- EntityData
type EntityComponent
    = LocationComponent LocationData
    | SpriteComponent SpriteData
    -- | VerbComponent


type Direction
    = North
    | East
    | South
    | West


type Status
    = Walk
    | Talk -- String
    | Idle


type alias LocationData =
    { name : String
    , top : Float
    , left : Float
    , width : Float
    , height : Float
    , spawns : Dict WorldModel.ID SpriteData
    }


type alias SpriteData =
    { name : String
    , top : Float
    , left : Float
    , width : Float
    , height : Float
    , status : Status
    , direction : Direction
    }

-- EntityComponent
type alias EntityData =
    { name : String
    , top : Float
    , left : Float
    , width : Float
    , height : Float
    , data: EntityComponent
    }


type alias GameRule =
    Rules.Rule
        { narrative : String

        --, animation_queue: List Animation
        }


makeEntity : { entity : EntityComponent } -> WorldModel.NarrativeComponent a -> WorldModel.NarrativeComponent { entity : EntityComponent }
makeEntity entity narrative =
    { tags = narrative.tags
    , stats = narrative.stats
    , links = narrative.links
    , entity = entity.entity
    }



-- makeSprite : EntityData -> WorldModel.NarrativeComponent a -> GameEntity
-- makeSprite data narrative =
--     narrative
--         { name = data.name
--         , artworkUrl = data.artworkUrl
--         , iconUrl = Just data.iconUrl
--         , top = data.top
--         , left = data.left
--         , width = data.width
--         , height = data.height
--         , direction = West
--         , tags = narrative.tags
--         , stats = narrative.stats
--         , links = narrative.links
--         }


makeRule : { narrative : String } -> Rules.Rule {} -> GameRule
makeRule props rule =
    { narrative = props.narrative
    , trigger = rule.trigger
    , conditions = rule.conditions
    , changes = rule.changes
    }



-- BUILT-IN ENTITIES


-- verbs =
--     [ ( "VERB_WALK.verb"
--       , {entity=VerbComponent}
--       )
--     , ( "VERB_LOOK.verb"
--       , {entity=VerbComponent}
--       )
--     , ( "VERB_TALK.verb"
--       , {entity=VerbComponent}
--       )
--     , ( "VERB_USE.verb"
--       , {entity=VerbComponent}
--       )
--     ]



-- getName : WorldModel.ID -> WorldModel { a | name : String } -> String
-- getName entityID worldModel_ =
--     Dict.get entityID worldModel_
--         |> Maybe.map .name
--         |> Maybe.withDefault ("*ERROR* can't find name for " ++ entityID)
