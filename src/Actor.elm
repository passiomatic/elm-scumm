module Actor exposing (..)

{-| Actor type and helpers.
-}

-- import Game exposing (Change(..))

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Geometry exposing (Rect)
import Room exposing (Room, RoomID)
import Set exposing (Set)
import Vector2.Extra as Vector2


type alias ActorID =
    String


heroID =
    "HERO"


type Actor
    = Actor ActorData


type alias VerbContext =
    { actors : Dict ActorID Actor

    -- , currentRoom : Room
    }


type alias ActorData =
    { id : ActorID
    , name : String
    , position : Vec2

    -- , status : Status
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- For doors this links to other Rooms
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , visible : Bool

    -- animation ???
    , roomID : Maybe RoomID
    , onWalkTo : Actor -> VerbContext -> List Change
    , onLookAt : Actor -> VerbContext -> List Change
    , onUse : Actor -> VerbContext -> List Change
    , onUseWith : Actor -> Actor -> VerbContext -> List Change
    , onTalkTo : Actor -> VerbContext -> List Change
    , onPickUp : Actor -> VerbContext -> List Change
    }


map : (ActorData -> ActorData) -> Actor -> Actor
map fn (Actor data) =
    Actor (fn data)


setPosition : Vec2 -> Actor -> Actor
setPosition position (Actor data) =
    -- @@TODO Use real usePosition
    Actor { data | position = position, usePosition = position }


setDirection : Direction -> Actor -> Actor
setDirection direction (Actor data) =
    Actor { data | direction = direction }


setDescription : String -> Actor -> Actor
setDescription description (Actor data) =
    Actor { data | description = description }


setHitBox : Rect -> Actor -> Actor
setHitBox rect (Actor data) =
    Actor { data | hitBox = rect }


setRoom : RoomID -> Actor -> Actor
setRoom roomID (Actor data) =
    Actor { data | roomID = Just roomID }


removeFromRoom (Actor data) =
    Actor { data | roomID = Nothing }



-- placeIntoRoom : Point -> Direction -> RoomID -> Actor -> Actor
-- placeIntoRoom position direction roomID actor =
--     actor
--         |> setPosition position
--         |> setDirection direction
--         |> setRoom roomID


make : ActorID -> String -> Actor
make id name =
    Actor
        { id = id
        , name = name
        , position = Vector2.zero
        , direction = West
        , description = ""
        , hitBox = Rect ( 0, 0 ) 0 0
        , usePosition = Vector2.zero
        , tags = Set.empty
        , stats = Dict.empty
        , links = Dict.empty
        , visible = True
        , roomID = Nothing
        , onWalkTo = defaultWalkTo
        , onLookAt = defaultLookAt
        , onUse = cannotUse
        , onUseWith = \_ _ _ -> []
        , onTalkTo = \_ _ -> []
        , onPickUp = defaultPickUp
        }


defaultLookAt : Actor -> VerbContext -> List Change
defaultLookAt (Actor target) _ =
    [ say target.description
    ]


defaultWalkTo : Actor -> VerbContext -> List Change
defaultWalkTo (Actor target) _ =
    [ walkTo target.usePosition
    ]


defaultPickUp : Actor -> VerbContext -> List Change
defaultPickUp target _ =
    let
        (Actor data) =
            target
    in
    if hasTag "item" target then
        [ say "Uhm, this might be useful later"
        , ActorPickUp data.id
        ]

    else
        [ say "I cannot pick that up"
        ]



-- cannotPickUp : Actor -> VerbContext -> List Change
-- cannotPickUp (Actor _) _ =
--     [ say "I cannot pick that up"
--     ]


cannotUse : Actor -> VerbContext -> List Change
cannotUse (Actor _) _ =
    [ say "It doesn’t seem to work"
    ]



-- type Status
--     = Walking
--     | Talking -- String
--     | Idle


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


hasTag : String -> Actor -> Bool
hasTag value (Actor data) =
    Set.member value data.tags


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
increaseStat : String -> Int -> Actor -> Actor
increaseStat key delta (Actor data) =
    let
        current =
            Dict.get key data.stats
                |> Maybe.withDefault 0
    in
    Actor { data | stats = Dict.insert key (current + delta) data.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
decreaseStat : String -> Int -> Actor -> Actor
decreaseStat key delta (Actor data) =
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

    TODO rename to WorldChange

-}
type Change
    = ActorSay ActorID String
    | ActorWalkTo ActorID Vec2
    | ActorPickUp ActorID
    | ActorSetDirection ActorID Direction


runVerb : Verb -> Room -> Actor -> { a | actors : Dict ActorID Actor } -> List Change
runVerb verb room (Actor data) model =
    let
        context =
            { actors = model.actors

            -- , currentRoom = room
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


say : String -> Change
say text =
    sayWithActor heroID text


walkTo : Vec2 -> Change
walkTo position =
    ActorWalkTo heroID position


sayWithActor : ActorID -> String -> Change
sayWithActor actorID text =
    ActorSay actorID text


render : Actor -> Maybe Texture -> Renderable
render (Actor data) maybeTexture =
    let
        position =
            Vector2.toPoint data.position
    in
    case maybeTexture of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] position <| Texture.sprite { x = 0, y = 0, width = 80, height = 80 } texture
                , renderLabel data.id position
                ]

        Nothing ->
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect position 80 80 ]
                , renderLabel data.id position
                ]


renderLabel : String -> Point -> Renderable
renderLabel text ( x, y ) =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Settings.fill Color.white
        ]
        ( x, y - 8 )
        text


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
            make "$actor-not-found" "Actor not found"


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



-- MOVEMENT


epsilon =
    0.5


{-| Pixels/sec.
-}
walkSpeed : Vec2
walkSpeed =
    vec2 80 80



-- moveAlong : Float -> Vec2 ->  Actor -> Actor
-- moveAlong dt d (Actor data) =
--     let
--         dir =
--             Vector2.mul walkSpeed d
--         newPosition =
--             Geometry.toVec2 data.position
--                 |> Vector2.add (Vector2.scale dt dir)
--     in
--     Actor
--         { data
--             | position = ( newPosition.x, newPosition.y )
--         }


{-| Move actor along the given destination at walkSpeed
-}
moveTo : Float -> Vec2 -> Actor -> Actor
moveTo dt target (Actor data) =
    let
        p =
            data.position
    in
    if Vector2.distance target p < epsilon then
        -- Already at destination
        Actor data

    else
        let
            p2 =
                data.position
                    |> Vector2.add (Vector2.mul walkSpeed (Vector2.direction target p))
        in
        Actor
            { data
                | position = p2
            }



-- nextPoint : List Point -> Point -> (List Point, Point)
-- nextPoint points position =
--     case points of
--         firstPoint :: secondPoint :: rest ->
--             if Vector2.distance firstPoint position < epsilon then
--                 let
--                     newPoints =
--                         secondPoint :: (rest ++ [ firstPoint ])
--                 in
--                     (newPoints, secondPoint)
--             else
--                 -- Not there yet, keep using the list head
--                 (points, firstPoint)
--         -- Handle "degenerate" cases
--         firstPoint :: [] ->
--             -- Just reach the point
--             (points, firstPoint)
--         [] ->
--             -- Nowhere to go, stand still
--             (points, position)
