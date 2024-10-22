module Actor exposing (..)

{-| Actor type and helpers.
-}

-- import Game exposing (Change(..))

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Geometry exposing (Rect)
import Room exposing (Room)
import Set exposing (Set)


type alias ActorID =
    String


heroID =
    "HERO"


type Actor
    = Actor ActorData


type alias VerbContext =
    { actors : Dict ActorID Actor
    , currentRoom : Room
    }


type alias ActorData =
    { id : ActorID
    , name : String
    , position : Point

    -- , status : Status
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- For doors this links to other Rooms
    , stats : Stats
    , hitBox : Rect

    -- usePosition: Point -- + use direction
    -- animation ???
    -- room: RoomID
    , onWalkTo : Actor -> VerbContext -> List Change
    , onLookAt : Actor -> VerbContext -> List Change
    , onUse : Actor -> VerbContext -> List Change
    , onUseWith : Actor -> Actor -> VerbContext -> List Change
    , onTalkTo : Actor -> VerbContext -> List Change
    , onPickUp : Actor -> VerbContext -> List Change
    }


make : ActorID -> String -> Actor
make id name =
    Actor
        { id = id
        , name = name
        , position = ( 0, 0 )
        , direction = West
        , description = ""
        , hitBox = Rect ( 0, 0 ) 0 0
        , tags = Set.empty
        , stats = Dict.empty
        , links = Dict.empty
        , onWalkTo = \_ _ -> []
        , onLookAt = defaultLookAt
        , onUse = \_ _ -> []
        , onUseWith = \_ _ _ -> []
        , onTalkTo = \_ _ -> []
        , onPickUp = \_ _ -> []
        }


defaultLookAt : Actor -> VerbContext -> List Change
defaultLookAt (Actor target) _ =
    [ sayLine target target.description
    ]


sayLine : { a | id : ActorID } -> String -> Change
sayLine target text =
    ActorSay target.id text


setPosition : Point -> Actor -> Actor
setPosition position (Actor data) =
    Actor { data | position = position }


setHitBox : Rect -> Actor -> Actor
setHitBox rect (Actor data) =
    Actor { data | hitBox = rect }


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
addTag value (Actor data) =
    Actor { data | tags = Set.insert value data.tags }


{-| Remove an tag from an actor. If the tag is not found, no changes are made.
-}
removeTag : String -> Actor -> Actor
removeTag value (Actor data) =
    Actor { data | tags = Set.remove value data.tags }


{-| "Links" on an entity.

E.g.: "locatedIn", "knows", "suspects", etc.

-}
type alias Links =
    Dict String ActorID


{-| Add a link to an actor. The key is the type of relationship, and the value is intended to be the id of another actor.
-}
setLink : String -> ActorID -> Actor -> Actor
setLink key value (Actor data) =
    Actor { data | links = Dict.insert key value data.links }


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
setStat key value (Actor data) =
    Actor { data | stats = Dict.insert key value data.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
incStat : String -> Int -> Actor -> Actor
incStat key delta (Actor data) =
    let
        current =
            Dict.get key data.stats
                |> Maybe.withDefault 0
    in
    Actor { data | stats = Dict.insert key (current + delta) data.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
decStat : String -> Int -> Actor -> Actor
decStat key delta (Actor data) =
    let
        current =
            Dict.get key data.stats
                |> Maybe.withDefault 0
    in
    Actor { data | stats = Dict.insert key (current - delta) data.stats }



-- VERBS


type Verb
    = WalkTo
    | LookAt
    | Use
    | UseWith Actor
    | TalkTo
    | PickUp


verbLabel : Verb -> String
verbLabel verb =
    case verb of
        LookAt ->
            "Look at"

        WalkTo ->
            "Walk to"

        Use ->
            "Use"

        UseWith _ ->
            "Use with"

        TalkTo ->
            "Talk to"

        PickUp ->
            "Pick up"


{-| A render or world change triggered by actor game logic.

    ActorEnter ID Room
    ActorExit ID Room
    | ActorStatUpdate ID a -> b
    OpenCurtains
    CloseCurtains

-}
type Change
    = ActorSay ActorID String
    | ActorWalkTo ActorID Point
    | ActorPickUp ActorID
    | ActorSetDirection ActorID Direction


runVerb : Verb -> Room -> Actor -> { a | actors : Dict ActorID Actor } -> List Change
runVerb verb room (Actor data) model =
    let
        context =
            { actors = model.actors
            , currentRoom = room
            }
    in
    case verb of
        LookAt ->
            data.onLookAt (Actor data) context

        Use ->
            data.onUse (Actor data) context

        UseWith other ->
            data.onUseWith (Actor data) other context

        TalkTo ->
            data.onTalkTo (Actor data) context

        WalkTo ->
            data.onWalkTo (Actor data) context

        PickUp ->
            data.onPickUp (Actor data) context


render : Actor -> Maybe Texture -> Renderable
render (Actor data) maybeTexture =
    -- let
    --     (x, y ) = data.position
    -- in
    case maybeTexture of
        Just texture ->
            Canvas.texture [] data.position <| Texture.sprite { x = 0, y = 0, width = 80, height = 80 } texture

        Nothing ->
            Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect data.position 80 80 ]


findAt : Point -> List Actor -> List Actor
findAt point actors =
    List.foldl
        (\(Actor data) found ->
            if Geometry.isPointInside point data.hitBox then
                Actor data :: found

            else
                found
        )
        []
        actors


get : ActorID -> Dict ActorID Actor -> Actor
get id actors =
    case Dict.get id actors of
        Just actor ->
            actor

        Nothing ->
            make "**error**" "Actor not found"


getMany : List ActorID -> Dict ActorID Actor -> List Actor
getMany ids actors =
    Dict.foldl
        (\id actor found ->
            if List.member id ids then
                actor :: found

            else
                found
        )
        []
        actors
