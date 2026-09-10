module SaveGame exposing (SaveGame, applyState, codec, restore, toString)

{-| Save and restore game state types and helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Room, RoomId, Verb(..))
import Engine.Helpers
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Verb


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
    , pivot : Vec2
    , allowsScaling : Bool
    , direction : Direction
    , description : String
    , hitBox : Rect
    , usePosition : Vec2
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    , textColor : Color
    }


fromActor : ActorId -> Actor -> ActorState
fromActor id actor =
    { id = id
    , name = actor.name
    , position = actor.position
    , zOrder = actor.zOrder
    , pivot = actor.pivot
    , allowsScaling = actor.allowsScaling
    , direction = actor.direction
    , description = actor.description
    , hitBox = actor.hitBox
    , usePosition = actor.usePosition
    , useDirection = actor.useDirection
    , visible = actor.visible
    , interactive = actor.interactive
    , defaultVerb = actor.defaultVerb
    , roomId = actor.roomId
    , textColor = actor.textColor
    }


{-| Overlays a save file's per-instance fields onto an already-fully-formed
`Actor` (one of `World.actors`' template actors, carrying its real
atlas/sprites/icon/scripts/zakBehavior) -- everything `ActorState` doesn't
carry (atlas, the sprites zipper's underlying frames, icon, scripts,
zakBehavior, motors) is left exactly as `actor` already had it.
-}
applyState : ActorState -> Actor -> Actor
applyState state actor =
    let
        spriteIndex =
            Direction.toInt state.direction

        -- Try to restore sprite index from save game, assuming an "idle" state
        newSprites =
            Zipper.findFirst (\( idx, _ ) -> idx == spriteIndex) actor.sprites
                |> Maybe.withDefault actor.sprites
    in
    { actor
        | name = state.name
        , position = state.position
        , zOrder = state.zOrder
        , pivot = state.pivot
        , allowsScaling = state.allowsScaling
        , direction = state.direction
        , description = state.description
        , hitBox = state.hitBox
        , usePosition = state.usePosition
        , useDirection = state.useDirection
        , visible = state.visible
        , interactive = state.interactive
        , defaultVerb = state.defaultVerb
        , roomId = state.roomId
        , sprites = newSprites
        , textColor = state.textColor
    }


restore : Dict ActorId Actor -> SaveGame -> { a | rooms : Zipper Room, actors : Dict ActorId Actor } -> { a | rooms : Zipper Room, actors : Dict ActorId Actor }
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
            Zipper.findFirst (\room -> room.id == saveGame.currentRoomId) model.rooms
                -- Fallback to first room
                |> Maybe.withDefault model.rooms
    in
    { model | rooms = newRooms, actors = newActors }


toString : { a | rooms : Zipper Room, actors : Dict ActorId Actor } -> String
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
            , currentRoomId = room.id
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
        |> Codec.field "pivot" .pivot Vector2.codec
        |> Codec.field "allowsScaling" .allowsScaling Codec.bool
        |> Codec.field "direction" .direction Direction.codec
        |> Codec.field "description" .description Codec.string
        |> Codec.field "hitBox" .hitBox Geometry.rectCodec
        |> Codec.field "usePosition" .usePosition Vector2.codec
        |> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "interactive" .interactive Codec.bool
        |> Codec.field "defaultVerb" .defaultVerb Verb.codec
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.string)
        |> Codec.field "textColor" .textColor (Codec.map Engine.Helpers.stringToColor Engine.Helpers.colorToString Codec.string)
        |> Codec.buildObject 