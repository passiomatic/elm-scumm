module Actor exposing (..)

{-| Actor type and helpers.
-}

import Canvas exposing (Point)
import Dict exposing (Dict)
import Room exposing (Room)
import Set exposing (Set)


type alias ID =
    String


heroID =
    "HERO"


type Actor
    = Actor ActorData




type alias ActorData =
    { status : Status
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- For doors this links to other Rooms
    , stats : Stats

    -- , hitBox: Rect
    -- verbPosition: Point -- + use direction
    --
    , onWalkTo : Actor -> Room -> WorldModel -> WorldModel
    , onLookAt : Actor -> Room -> WorldModel -> WorldModel
    , onUse : Actor -> Room -> WorldModel -> WorldModel
    , onUseWith : Actor -> Actor -> Room -> WorldModel -> WorldModel
    , onTalkTo : Actor -> Room -> WorldModel -> WorldModel
    , onPickUp : Actor -> Room -> WorldModel -> WorldModel
    }



-- makeActor : () -> Actor
-- makeActor data =
--     { top = 0
--     , left = 0
--     , width = 0
--     , height = 0
--     , tags = Set.empty
--     , description = ""
--     , links = Dict.empty
--     , onLook = \_ world -> world
--     , onUse = \_ world -> world
--     , onUseWith = \_ _ world -> world
--     , onTalkTo = \_ world -> world
--     }


type Direction
    = North
    | East
    | South
    | West


type Status
    = Walking
    | Talking -- String
    | Idle


{-| "Tags" on an entity.

E.g.: "item", "edible", "poisonous", "SmithFamily", etc.

-}
type alias Tags =
    Set String


{-| Add a tag to an actor.
-}
addTag : String -> Actor -> Actor
addTag value (Actor actorData) =
    Actor { actorData | tags = Set.insert value actorData.tags }


{-| Remove an tag from an actor. If the tag is not found, no changes are made.
-}
removeTag : String -> Actor -> Actor
removeTag value (Actor actorData) =
    Actor { actorData | tags = Set.remove value actorData.tags }


{-| "Links" on an entity.

E.g.: "locatedIn", "knows", "suspects", etc.

-}
type alias Links =
    Dict String ID


{-| Add a link to an actor. The key is the type of relationship, and the value is intended to be the id of another actor.
-}
setLink : String -> ID -> Actor -> Actor
setLink key value (Actor actorData) =
    Actor { actorData | links = Dict.insert key value actorData.links }


{-| "Stats" on an entity.

Examples: "health", "honor", "plotProgression", "bars of gold", etc.

-}
type alias Stats =
    Dict String Int



-- {-| A helper function to add a stat to an entity when setting up your world model. A stat is a key and a numeric value on any scale you like.
-- -}
-- stat : String -> Int -> ( ID, NarrativeComponent a ) -> ( ID, NarrativeComponent a )
-- stat key value ( id, entity ) =
--     ( id, setStat key value entity )


{-| Add a stat to a narrative component. A stat is a key and a numeric value on any scale you like.
-}
setStat : String -> Int -> Actor -> Actor
setStat key value (Actor actorData) =
    Actor { actorData | stats = Dict.insert key value actorData.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
incStat : String -> Int -> Actor -> Actor
incStat key delta (Actor actorData) =
    let
        current =
            Dict.get key actorData.stats
                |> Maybe.withDefault 0
    in
    Actor { actorData | stats = Dict.insert key (current + delta) actorData.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
decStat : String -> Int -> Actor -> Actor
decStat key delta (Actor actorData) =
    let
        current =
            Dict.get key actorData.stats
                |> Maybe.withDefault 0
    in
    Actor { actorData | stats = Dict.insert key (current - delta) actorData.stats }



-- VERBS


type Verb
    = WalkToVerb
    | LookAtVerb
    | UseVerb
    | UseWithVerb Actor
    | TalkToVerb
    | PickUpVerb


verbLabel : Verb -> String
verbLabel verb =
    case verb of
        LookAtVerb ->
            "Look at"

        WalkToVerb ->
            "Walk to"

        UseVerb ->
            "Use"

        UseWithVerb _ ->
            "Use with"

        TalkToVerb ->
            "Talk to"

        PickUpVerb ->
            "Pick up"


runVerb : Verb -> Room -> Actor -> Actor
runVerb verb room (Actor actorData) =
    case verb of
        LookAtVerb ->
            actorData.onLookAt (Actor actorData) room

        UseVerb ->
            actorData.onUse (Actor actorData) room

        UseWithVerb other ->
            actorData.onUseWith (Actor actorData) other room

        TalkToVerb ->
            actorData.onTalkTo (Actor actorData) room

        WalkToVerb ->
            actorData.onWalkTo (Actor actorData) room

        PickUpVerb ->
            actorData.onPickUp (Actor actorData) room



-- render: List ( WorldModel.ID, GameEntity ) ->  Dict String -> Texture -> List Renderable
-- render items textures =
--     List.map (\(id, item) ->
-- case Dict.get name textures of
--     Just texture ->
--         Canvas.sprite {x=item.x, y=item.y, width=80, height=80} texture
--     Nothing ->
--         Canvas.shapes [ fill Color.purple ] [ rect ( item.x, item.y ) 80 80 ]
--     ) items
-- Texture.sprite
--     { x = 0
--     , y = 0
--     , width = canvasWidth
--     , height = canvasHeight
--     }
--     texture