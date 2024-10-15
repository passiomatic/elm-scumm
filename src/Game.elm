module Game exposing (..)

import Dict exposing (Dict)
import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel exposing (WorldModel)


type EntityComponent
    = LocationComponent LocationData
    | SpriteComponent SpriteData
    | VerbComponent { name : String }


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



-- type alias SpawnData =
--     { entityID : WorldModel.ID
--     , x : Float
--     , y : Float
--     -- , width : Float
--     -- , height : Float
--     , direction : Direction
--     }


type alias GameRule =
    Rules.Rule
        { narrative : String

        --, animation_queue: List Animation
        }


makeEntity : EntityComponent -> WorldModel.NarrativeComponent a -> WorldModel.NarrativeComponent EntityComponent
makeEntity _ component =
    { tags = component.tags
    , stats = component.stats
    , links = component.links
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



-- getName : WorldModel.ID -> WorldModel { a | name : String } -> String
-- getName entityID worldModel_ =
--     Dict.get entityID worldModel_
--         |> Maybe.map .name
--         |> Maybe.withDefault ("*ERROR* can't find name for " ++ entityID)
