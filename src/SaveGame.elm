module SaveGame exposing (SaveGame, applyState, codec, restore, toString)

{-| Save and restore game state types and helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Direction as Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, SceneId)
import Engine.Helpers
import Engine.Scene exposing (Scene)
import Engine.Geometry as Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)


schemaVersion =
    0


indent =
    2


{-| The entire game state on disk.
-}
type alias SaveGame =
    { schemaVersion : Int
    , actors : Dict ActorId ActorState
    , currentRoomId : String
    , thumbnailUrl : String
    }


{-| Actual actor fields serialized on disk.
-}
type alias ActorState =
    { id : ActorId
    , name : String
    , position : Vec2
    , zOrder : Float
    , anchor : Vec2
    , allowsScaling : Bool
    , direction : Direction
    , hotspot : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , roomId : Maybe SceneId
    , textColor : Color
    }


fromActor : ActorId -> Actor -> ActorState
fromActor id actor =
    { id = id
    , name = actor.name
    , position = actor.position
    , zOrder = actor.zOrder
    , anchor = actor.anchor
    , allowsScaling = actor.allowsScaling
    , direction = actor.direction
    , hotspot = actor.hotspot
    , usePosition = actor.usePosition
    , useDirection = actor.useDirection
    , visible = actor.visible
    , interactive = actor.interactive
    , roomId = actor.roomId
    , textColor = actor.textColor
    }


{-| Overlays a save file's per-instance fields onto an already-fully-formed
`Actor` (one of `World.actors`' template actors, carrying its real
zakBehavior) -- everything `ActorState` doesn't carry (zakBehavior,
motors, playingAnimation) is left exactly as `actor` already had it.
-}
applyState : ActorState -> Actor -> Actor
applyState state actor =
    { actor
        | name = state.name
        , position = state.position
        , zOrder = state.zOrder
        , anchor = state.anchor
        , allowsScaling = state.allowsScaling
        , direction = state.direction
        , hotspot = state.hotspot
        , usePosition = state.usePosition
        , useDirection = state.useDirection
        , visible = state.visible
        , interactive = state.interactive
        , roomId = state.roomId
        , textColor = state.textColor
    }


restore : Dict ActorId Actor -> SaveGame -> { a | rooms : Zipper Scene, actors : Dict ActorId Actor } -> { a | rooms : Zipper Scene, actors : Dict ActorId Actor }
restore templates saveGame model =
    let
        newActors =
            Dict.merge
                (\_ _ accum -> accum)
                (\id state actor accum -> Dict.insert id (applyState state actor) accum)
                (\id actor accum -> Dict.insert id actor accum)
                saveGame.actors
                templates
                Dict.empty

        newRooms =
            Zipper.findFirst (\room -> room.name == saveGame.currentRoomId) model.rooms
                -- Fallback to first room
                |> Maybe.withDefault model.rooms
    in
    { model | rooms = newRooms, actors = newActors }


toString : { a | rooms : Zipper Scene, actors : Dict ActorId Actor } -> String
toString model =
    let
        actors =
            -- Do not serialize actor without a room
            Dict.filter (\_ a -> a.roomId /= Nothing) model.actors
                |> Dict.map fromActor

        room =
            Zipper.current model.rooms

        data =
            { schemaVersion = schemaVersion
            , actors = actors
            , currentRoomId = room.name
            , thumbnailUrl = ""
            }
    in
    Codec.encodeToString indent codec data


codec : Codec SaveGame
codec =
    Codec.object SaveGame
        |> Codec.field "schemaVersion" .schemaVersion Codec.int
        |> Codec.field "actors" .actors (Codec.dict actorCodec)
        |> Codec.field "currentRoomId" .currentRoomId Codec.string
        |> Codec.field "thumbnailUrl" .thumbnailUrl Codec.string
        |> Codec.buildObject


actorCodec : Codec ActorState
actorCodec =
    Codec.object ActorState
        |> Codec.field "id" .id Codec.string
        |> Codec.field "name" .name Codec.string
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "zOrder" .zOrder Codec.float
        |> Codec.field "anchor" .anchor Vector2.codec
        |> Codec.field "allowsScaling" .allowsScaling Codec.bool
        |> Codec.field "direction" .direction Direction.codec
        |> Codec.field "hotspot" .hotspot Geometry.rectCodec
        |> Codec.field "usePosition" .usePosition Vector2.codec
        |> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "interactive" .interactive Codec.bool
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.string)
        |> Codec.field "textColor" .textColor (Codec.map Engine.Helpers.stringToColor Engine.Helpers.colorToString Codec.string)
        |> Codec.buildObject 