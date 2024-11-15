module Game exposing
    ( Actor
    , ActorId
    , ActorScript(..)
    , ActorWalkingData
    , Links
    , Room
    , RoomId
    , ScriptContext
    , Stats
    , Tags
    , Verb(..)
    , WorldChange(..)
    )

{-| Core game engine types. We put everything here to avoid circular imports.
See Actor.elm and Room.elm files for helper functions that work with these types.
-}

-- import Canvas.Texture as Texture exposing (Texture)
-- import Codec exposing (Codec, Error, Value)
-- import Color exposing (Color)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Set exposing (Set)
import Sprite exposing (Sprite(..))



-- import Time exposing (Posix)


type alias RoomId =
    String



-- ACTOR


type alias ActorId =
    String


type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2
    , zOrder : Int
    , pivot : Vec2
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links -- @@TODO For doors this links to other doors
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    , atlasUrl : String
    , sprites : Zipper ( Int, Sprite )
    , scripts : ActorScript
    }


type alias ScriptContext =
    { -- @@TODO add relevent fields
    }


type ActorScript
    = ActorScript
        { walkTo : Actor -> ScriptContext -> List WorldChange
        , lookAt : Actor -> ScriptContext -> List WorldChange
        , use : Actor -> ScriptContext -> List WorldChange
        , useWith : Actor -> Actor -> ScriptContext -> List WorldChange
        , talkTo : Actor -> ScriptContext -> List WorldChange
        , pickUp : Actor -> ScriptContext -> List WorldChange
        , open : Actor -> ScriptContext -> List WorldChange
        , close : Actor -> ScriptContext -> List WorldChange
        }


{-| "Tags" on an actor.

E.g.: "item", "edible", "poisonous", "SmithFamily", etc.

-}
type alias Tags =
    Set String


{-| "Links" on an actor.

E.g.: "locatedIn", "knows", "suspects", etc.

-}
type alias Links =
    Dict String ActorId


{-| "Stats" on an actor.

Examples: "health", "honor", "plotProgression", etc.

-}
type alias Stats =
    Dict String Int



-- ROOM


type alias Room =
    { id : RoomId
    , top : Float
    , left : Float
    , width : Float
    , height : Float
    , walkZone : List Point
    , artworkUrl : String

    -- , enter : Actor -> List WorldChange
    -- , exit : Actor -> List WorldChange
    }



-- VERBS


type Verb
    = WalkTo
    | LookAt
    | Use
      -- | UseWith ActorId
    | TalkTo
    | PickUp
    | Open
    | Close



-- WORLD


type alias ActorWalkingData =
    { movingActorId : ActorId

    -- , dir : Vec2
    , startingDir : Vec2
    , target : Vec2
    }

{-| A render or world change triggered by actor game logic.

    OpenCurtains

    CloseCurtains

-}

type WorldChange
    = ActorSay ActorId String Float
    | StartActorWalkTo ActorId Vec2
    | ActorWalkingTo ActorWalkingData
    | ActorPickUp ActorId
    | ActorSetDirection ActorId Direction
    | ActorSetSprite ActorId Int
    | ActorTagUpdate ActorId (Actor -> Actor)
    | ChangeRoom ActorId ActorId
    | Wait Float


-- type alias ActorDef =
--     { id : ActorId
--     , atlasUrl : String
--     , sprites : Zipper ( Int, Sprite )
--     , walkTo : Actor -> ScriptContext -> List WorldChange
--     , lookAt : Actor -> ScriptContext -> List WorldChange
--     , use : Actor -> ScriptContext -> List WorldChange
--     , useWith : Actor -> Actor -> ScriptContext -> List WorldChange
--     , talkTo : Actor -> ScriptContext -> List WorldChange
--     , pickUp : Actor -> ScriptContext -> List WorldChange
--     , open : Actor -> ScriptContext -> List WorldChange
--     , close : Actor -> ScriptContext -> List WorldChange
--     }
