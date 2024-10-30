module Actor exposing
    ( Actor
    , ActorID
    , ActorScript(..)
    , Change(..)
    , Links
    , Stats
    , Tags
    , Verb(..)
    , addTag
    , findAt
    , get
    , getMany
    , hasTag
    , make
    , moveTo
    , removeFromRoom
    , removeTag
    , render
    , setDescription
    , setDirection
    , setHitBox
    , setLink
    , setPosition
    , setRoom
    , setStat
    , stat
    , verbLabel
    , heroID
    , runVerb
    , increaseStat
    , decreaseStat
    )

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


type alias VerbContext =
    { -- @@TODO add relevent fields
    }


type alias Actor =
    { id : ActorID
    , name : String
    , position : Vec2
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- For doors this links to other Rooms
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , visible : Bool
    , defaultVerb : Verb
    , roomID : Maybe RoomID

    -- animation ???
    , scripts : ActorScript
    }


type ActorScript
    = ActorScript
        { walkTo : Actor -> VerbContext -> List Change
        , lookAt : Actor -> VerbContext -> List Change
        , use : Actor -> VerbContext -> List Change
        , useWith : Actor -> Actor -> VerbContext -> List Change
        , talkTo : Actor -> VerbContext -> List Change
        , pickUp : Actor -> VerbContext -> List Change
        }


setPosition : Vec2 -> Actor -> Actor
setPosition position actor =
    -- @@TODO Use real usePosition
    { actor | position = position, usePosition = position }


setDirection : Direction -> Actor -> Actor
setDirection direction actor =
    { actor | direction = direction }


setDescription : String -> Actor -> Actor
setDescription description actor =
    { actor | description = description }


setHitBox : Rect -> Actor -> Actor
setHitBox rect actor =
    { actor | hitBox = rect }


setRoom : RoomID -> Actor -> Actor
setRoom roomID actor =
    { actor | roomID = Just roomID }


removeFromRoom actor =
    { actor | roomID = Nothing }



-- placeIntoRoom : Point -> Direction -> RoomID -> Actor -> Actor
-- placeIntoRoom position direction roomID actor =
--     actor
--         |> setPosition position
--         |> setDirection direction
--         |> setRoom roomID


make : ActorID -> String -> Actor
make id name =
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
    , defaultVerb = LookAt
    , roomID = Nothing
    , scripts = defaultScripts
    }


defaultScripts : ActorScript
defaultScripts =
    ActorScript
        { walkTo = \target _ -> [ walkTo target.usePosition ]
        , lookAt = \target _ -> [ say target.description ]
        , use = \_ _ -> [ say "It doesn’t seem to work." ]
        , useWith = \_ _ _ -> [ say "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp =
            \target _ ->
                if hasTag "item" target then
                    [ say "Uhm, this might be useful later."
                    , ActorPickUp target.id
                    ]

                else
                    [ say "I cannot pick that up."
                    ]
        }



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
addTag value actor =
    { actor | tags = Set.insert value actor.tags }


{-| Remove an tag from an actor. If the tag is not found, no changes are made.
-}
removeTag : String -> Actor -> Actor
removeTag value actor =
    { actor | tags = Set.remove value actor.tags }


hasTag : String -> Actor -> Bool
hasTag value actor =
    Set.member value actor.tags


{-| "Links" on an entity.

E.g.: "locatedIn", "knows", "suspects", etc.

-}
type alias Links =
    Dict String ActorID


{-| Add a link to an actor. The key is the type of relationship, and the value is intended to be the id of another actor.
-}
setLink : String -> ActorID -> Actor -> Actor
setLink key value actor =
    { actor | links = Dict.insert key value actor.links }


{-| "Stats" on an actor.

Examples: "health", "honor", "plotProgression", "bars of gold", etc.

-}
type alias Stats =
    Dict String Int


{-| Add a stat to an actor. A stat is a key and a integer value on any scale you like.
-}
setStat : String -> Int -> Actor -> Actor
setStat key value actor =
    { actor | stats = Dict.insert key value actor.stats }


{-| Get a given stat. If stat isn't set 0 will be returned.
-}
stat : String -> Actor -> Int
stat key actor =
    Dict.get key actor.stats
        |> Maybe.withDefault 0


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
increaseStat : String -> Int -> Actor -> Actor
increaseStat key delta actor =
    let
        current =
            Dict.get key actor.stats
                |> Maybe.withDefault 0
    in
    { actor | stats = Dict.insert key (current + delta) actor.stats }


{-| If the specified stat has not been set, this will assume it was 0, and adjust from there.
-}
decreaseStat : String -> Int -> Actor -> Actor
decreaseStat key delta actor =
    let
        current =
            Dict.get key actor.stats
                |> Maybe.withDefault 0
    in
    { actor | stats = Dict.insert key (current - delta) actor.stats }



-- VERBS


type Verb
    = WalkTo
    | LookAt
    | Use
    | UseWith ActorID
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
runVerb verb room actor model =
    let
        context =
            { -- actors = model.actors
              -- , currentRoom = room
            }

        scripts =
            case actor.scripts of
                ActorScript scripts_ ->
                    scripts_
    in
    case verb of
        LookAt ->
            scripts.lookAt actor context

        Use ->
            scripts.use actor context

        UseWith otherId ->
            let
                other =
                    get otherId model.actors
            in
            scripts.useWith actor other context

        TalkTo ->
            scripts.talkTo actor context

        WalkTo ->
            scripts.walkTo actor context

        PickUp ->
            scripts.pickUp actor context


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
render actor maybeTexture =
    let
        position =
            Vector2.toPoint actor.position
    in
    case maybeTexture of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] position <| Texture.sprite { x = 0, y = 0, width = 80, height = 80 } texture
                , renderLabel actor.id position
                ]

        Nothing ->
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect position 80 80 ]
                , renderLabel actor.id position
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
        (\actor found ->
            if Geometry.isPointInside point actor.hitBox then
                actor :: found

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
-- moveAlong dt d actor =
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
moveTo dt target actor =
    let
        p =
            actor.position
    in
    if Vector2.distance target p < epsilon then
        -- Already at destination
        actor

    else
        let
            p2 =
                actor.position
                    |> Vector2.add (Vector2.mul walkSpeed (Vector2.direction target p))
        in
        { actor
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
