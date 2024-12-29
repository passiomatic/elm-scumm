module Engine exposing
    ( Actor
    , ActorDef
    , ActorId
    , ActorWalkingData
    , Balloon(..)
    , BalloonData
    , Links
    , Movement(..)
    , Room
    , RoomId
    , Scale
    , Script(..)
    , ScriptContext
    , SignalId
    , Stats
    , Tags
    , Verb(..)
    , WorldChange(..)
    , actorsInRoom
    , broadcast
    , inventory
    , lock
    , release
    , updateActor
    , updateRunLock
    )

{-| Core game engine types. We put everything here to avoid circular imports.
See Actor.elm and Room.elm files for helper functions that work with these types.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Canvas exposing (Point, Renderable)
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Fx exposing (..)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Set exposing (Set)
import Sprite exposing (Atlas(..), Frame, Sprite(..))


{-| Special room id for inventory.
-}
inventoryId =
    "$Inventory"



-- ACTOR


type alias ActorId =
    String


{-| Actor state and definition at runtime.
-}
type alias Actor =
    { id : ActorId
    , name : String
    , position : Vec2
    , zOrder : Float
    , pivot : Vec2
    , allowsScaling: Bool
    , direction : Direction
    , description : String
    , tags : Tags
    , links : Links
    , stats : Stats
    , hitBox : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    , atlas : Atlas
    , sprites : Zipper ( Int, Sprite )
    , icon : Maybe Frame
    , scripts : Script
    , movement : Movement
    , balloon : Balloon
    , textColor : Color
    }


type Balloon
    = Balloon BalloonData
    | Silent


type alias BalloonData =
    { --color : Color
      text : String
    , timeout : Float
    , wait : Bool
    }


type Movement
    = Moving MovementData
    | Idle


type alias MovementData =
    { startingDir : Vec2
    , target : Vec2
    }


type alias ScriptContext =
    { actors : Dict ActorId Actor
    }


{-| Connect an actor to verb logic.
-}
type Script
    = Script
        { walkTo : Actor -> ScriptContext -> List WorldChange
        , lookAt : Actor -> ScriptContext -> List WorldChange
        , use : Actor -> ScriptContext -> List WorldChange
        , useWith : Actor -> Actor -> ScriptContext -> List WorldChange
        , talkTo : Actor -> ScriptContext -> List WorldChange
        , pickUp : Actor -> ScriptContext -> List WorldChange
        , open : Actor -> ScriptContext -> List WorldChange
        , close : Actor -> ScriptContext -> List WorldChange
        }


{-| Actor definition found in Elm code.
-}
type alias ActorDef =
    { id : ActorId
    , atlas : Atlas
    , sprites : Zipper ( Int, Sprite )
    , icon : Maybe Frame
    , script : Script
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


type alias RoomId =
    String


type alias Room =
    { id : RoomId
    , width : Float
    , height : Float
    , walkZone : List Vec2
    , artworkUrl : String
    , scaling : Scale
    , enter : ActorId -> List WorldChange
    , exit : ActorId -> List WorldChange
    }


type alias Scale =
    { minScale : Float
    , minY : Float
    , maxScale : Float
    , maxY : Float
    }



-- VERBS


type Verb
    = Walk
    | Look
    | Use
    | UseWith ActorId
    | Talk
    | PickUp
    | Open
    | Close



-- WORLD


type alias ActorWalkingData =
    { -- , dir : Vec2
      movingActorId : ActorId
    , startingDir : Vec2
    , target : Vec2
    }


{-| A rendering or world change triggered by actor verb logic.
-}
type WorldChange
    = ActorSay ActorId String Bool
    | ActorWalkTo ActorId Vec2 Bool
    | ActorPickUp ActorId
    | ActorSetDirection ActorId Direction
    | ActorSetSprite ActorId Int
    | ActorTagUpdate ActorId (Actor -> Actor)
    | ChangeRoom ActorId ActorId
    | Error String
    | Wait Float
    | StartFx Fx



-- | WaitFor SignalId


type alias SignalId =
    String


broadcast : SignalId -> { a | signals : Set SignalId } -> { a | signals : Set SignalId }
broadcast signalId model =
    { model | signals = Set.insert signalId model.signals }



-- HELPERS


actorsInRoom : Maybe RoomId -> Dict ActorId Actor -> List Actor
actorsInRoom maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.roomId == maybeId
        )
        actors
        |> Dict.values


inventory : Dict ActorId Actor -> List Actor
inventory actors =
    actorsInRoom (Just inventoryId) actors


updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor actorId fn actors =
    Dict.update actorId
        (\maybeActor -> Maybe.map fn maybeActor)
        actors


lock : { a | runLock : Int } -> { a | runLock : Int }
lock model =
    updateRunLock 1 model


release : { a | runLock : Int } -> { a | runLock : Int }
release model =
    updateRunLock -1 model


updateRunLock : Int -> { a | runLock : Int } -> { a | runLock : Int }
updateRunLock value model =
    { model | runLock = max 0 (model.runLock + value) }
