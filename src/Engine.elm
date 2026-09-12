module Engine exposing
    ( Actor
    , ActorId
    , Motor(..)
    , Room
    , RoomId
    , Scale
    , SignalId
    , TalkingData
    , VerbId
    , WalkingData
    , WorldChange(..)
    , actorsInRoom
    , broadcast
    , inventory
    , inventoryId
    , lock
    , release
    , updateActor
    , updateRunLock
    )

{-| Core game engine types. We put everything here to avoid circular imports.
See `Engine.Actor`/`Engine.Scene` for helper functions that work with these types.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Canvas exposing (Point, Renderable)
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Direction exposing (Direction(..))
import Fx exposing (..)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Set exposing (Set)
import Sprite exposing (Atlas(..), Sprite(..))
import Zak.Runtime exposing (Value)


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
    , allowsScaling : Bool
    , direction : Direction
    , hotspot : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , roomId : Maybe RoomId
    , atlas : Atlas
    , sprites : Zipper ( Int, Sprite )
    , motors : List Motor
    , textColor : Color
    , zakBehavior : Maybe Value
    }


{-| Something an actor is currently doing that plays out over time. An actor
can have several motors active at once (e.g. walking and talking
simultaneously) — at most one of each kind, enforced by whoever starts one
(see `Actor.replaceMotor`), not by this type itself.
-}
type Motor
    = Walking WalkingData
    | Talking TalkingData


type alias WalkingData =
    { startingDir : Vec2
    , target : Vec2
    }


type alias TalkingData =
    { text : String
    , timeout : Float
    , wait : Bool
    }


-- type Capability
--     = CanInteract
--     | CanWalk
--     | CanPickUp
--     | CanTalk

-- ROOM


type alias RoomId =
    String


type alias Room =
    { id : RoomId
    , width : Float
    , height : Float
    , artworkUrl : String
    , scaling : Scale
    , enter : ActorId -> List WorldChange
    , exit : ActorId -> List WorldChange
    , zakBehavior : Maybe Value
    }


type alias Scale =
    { minScale : Float
    , minY : Float
    , maxScale : Float
    , maxY : Float
    }



-- VERBS


{-| A verb's identity is just its own Zak field name (`"verb_look_at"`,
`"verb_use"`, a custom object-specific `"verb_dial"`, ...) -- there is no
closed set of verbs, matching DeloresDev's own Dinky-side model
(`Scripts/Helpers/VerbHelpers.dinky`'s `registerVerbs`: a verb exists on
an object purely by structural presence of a `"verb_"`-prefixed field,
never a fixed dispatch type). See `Verb.elm` for the named constants and
display-name/line helpers built on top of this alias.
-}
type alias VerbId =
    String



-- WORLD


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
    | ScriptError String
    | Wait Float
    | StartFx Fx
    | SilenceAllActors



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
