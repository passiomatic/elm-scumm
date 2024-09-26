module Utils exposing (..)

import NarrativeEngine.Core.WorldModel as WorldModel


{-| A "component" that adds a name and description to an entity.
-}
type alias DescriptionComponent a =
    { a | name : String, description : String }


{-| Our concrete entity, complete with our custom component (you could add additional
components in this same way if desired.
-}
type alias MyEntity =
    WorldModel.NarrativeComponent (DescriptionComponent {})


makeEntity : DescriptionComponent {} -> WorldModel.NarrativeComponent {} -> MyEntity
makeEntity props component =
    { name = props.name
    , description = props.description
    , tags = component.tags
    , stats = component.stats
    , links = component.links
    }
