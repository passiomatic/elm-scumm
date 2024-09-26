module Utils exposing (..)

import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel


{-| A "component" that adds a name and description to an entity.
-}
type alias DescriptionComponent a =
    { a | name : String, description : String }


{-| Concrete game entity, complete with our custom component.
-}
type alias GameEntity =
    WorldModel.NarrativeComponent (DescriptionComponent {})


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


makeRule : { narrative : String } -> Rules.Rule {} -> GameRule
makeRule props rule =
    { narrative = props.narrative
    , trigger = rule.trigger
    , conditions = rule.conditions
    , changes = rule.changes
    }
