module SaveGame exposing (SaveGame, applyState, codec, restore, toString)

{-| Save and restore game state types and helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Engine.Direction as Direction exposing (Direction(..))
import Engine exposing (ActorId, SceneId)
import Engine.Actor exposing (Actor)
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
    , anchor : Vec2
    , direction : Direction
    , hotspot : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , interactive : Bool
    , roomId : Maybe SceneId
    }


fromActor : ActorId -> Actor -> ActorState
fromActor id actor =
    { id = id
    , name = actor.name
    , position = actor.position
    , anchor = actor.anchor
    , direction = actor.direction
    , hotspot = actor.hotspot
    , usePosition = actor.usePosition
    , useDirection = actor.useDirection
    , interactive = actor.interactive
    , roomId = actor.roomId
    }


{-| Overlays a save file's per-instance fields onto an already-fully-formed
`Actor` (one of the templates `Engine.Boot.attachBehaviors`/
`Actor.objectActors` already built, carrying its real zakBehavior) --
everything `ActorState` doesn't carry (zakBehavior, motors,
animation, state) is left exactly as `actor` already had it.
-}
applyState : ActorState -> Actor -> Actor
applyState state actor =
    { actor
        | name = state.name
        , position = state.position
        , anchor = state.anchor
        , direction = state.direction
        , hotspot = state.hotspot
        , usePosition = state.usePosition
        , useDirection = state.useDirection
        , interactive = state.interactive
        , roomId = state.roomId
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
        |> Codec.field "actors" .actors actorsCodec
        |> Codec.field "currentRoomId" .currentRoomId Codec.string
        |> Codec.field "thumbnailUrl" .thumbnailUrl Codec.string
        |> Codec.buildObject


{-| JSON object keys are strings, so ids are written with `String.fromInt`.
-}
actorsCodec : Codec (Dict ActorId ActorState)
actorsCodec =
    Codec.map
        (Dict.foldl (\key value acc -> String.toInt key |> Maybe.map (\id -> Dict.insert id value acc) |> Maybe.withDefault acc) Dict.empty)
        (Dict.foldl (\id value acc -> Dict.insert (String.fromInt id) value acc) Dict.empty)
        (Codec.dict actorCodec)


actorCodec : Codec ActorState
actorCodec =
    Codec.object ActorState
        |> Codec.field "id" .id Codec.int
        |> Codec.field "name" .name Codec.string
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "anchor" .anchor Vector2.codec
        |> Codec.field "direction" .direction Direction.codec
        |> Codec.field "hotspot" .hotspot Geometry.rectCodec
        |> Codec.field "usePosition" .usePosition Vector2.codec
        |> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "interactive" .interactive Codec.bool
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.int)
        |> Codec.buildObject