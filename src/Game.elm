module Game exposing (..)

import Dict exposing (Dict)
import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel exposing (WorldModel)


{-| A "component" that adds a name and description to an entity.
-}
type alias DescriptionComponent a =
    { a | name : String, description : String }


{-| Concrete game entity, complete with custom fields
-}
type alias GameEntity =
    -- WorldModel.NarrativeComponent EntityData
    WorldModel.NarrativeComponent (DescriptionComponent {})


type alias EntityData =
    { name : String
    , artworkUrl : String
    , iconUrl : Maybe String
    , width : Int
    , height : Int
    }

-- type alias SpawnData =
--     { id : String, top : Float, left : Float }

{-| Concrete game rule, complete with custom fields.
-}
type alias GameRule =
    Rules.Rule
        { narrative : String
        }


makeEntity : DescriptionComponent {} -> WorldModel.NarrativeComponent {} -> GameEntity
makeEntity props component =
    { name = props.name
    , description = props.description
    , tags = component.tags
    , stats = component.stats
    , links = component.links
    }



-- makeEntity : EntityData -> WorldModel.NarrativeComponent a -> GameEntity
-- makeEntity data narrative =
--     narrative
--         { name = props.name
--         , artworkUrl = props.artworkUrl
--         , iconUrl = props.iconUrl
--         , top = props.top
--         , left = props.left
--         , width = props.width
--         , height = props.height
--         , tags = component.tags
--         , stats = component.stats
--         , links = component.links
--         }


makeRule : { narrative : String } -> Rules.Rule {} -> GameRule
makeRule props rule =
    { narrative = props.narrative
    , trigger = rule.trigger
    , conditions = rule.conditions
    , changes = rule.changes
    }


getDescription : WorldModel.ID -> WorldModel (DescriptionComponent {}) -> String
getDescription entityID worldModel_ =
    Dict.get entityID worldModel_
        |> Maybe.map .description
        |> Maybe.withDefault ("*ERROR* can't find description for " ++ entityID)


getName : WorldModel.ID -> WorldModel { a | name : String } -> String
getName entityID worldModel_ =
    Dict.get entityID worldModel_
        |> Maybe.map .name
        |> Maybe.withDefault ("*ERROR* can't find name for " ++ entityID)
