module SaveGame exposing (SaveGame, codec, restore, toString)

{-| Save and restore game state types and helpers.
-}

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (Actor, ActorDef, ActorId, Links, Room, RoomId, Stats, Tags, Verb(..))
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Verb


indent =
    2


{-| The entire game state on disk will be stored here.
-}
type alias SaveGame =
    { actors : Dict ActorId ActorState
    , currentRoomId : String
    , thumbnailUrl : String
    }


{-| Actor fields serialized on disk.
-}
type alias ActorState =
    { id : ActorId
    , name : String
    , position : Vec2
    , pivot : Vec2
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
    }


fromActor : ActorId -> Actor -> ActorState
fromActor id actor =
    { id = id
    , name = actor.name
    , position = actor.position
    , pivot = actor.pivot
    , direction = actor.direction
    , description = actor.description
    , tags = actor.tags
    , links = actor.links
    , stats = actor.stats
    , hitBox = actor.hitBox
    , usePosition = actor.usePosition
    , useDirection = actor.useDirection
    , visible = actor.visible
    , interactive = actor.interactive
    , defaultVerb = actor.defaultVerb
    , roomId = actor.roomId
    }


toActor : ActorId -> ActorState -> ActorDef -> Actor
toActor id s a =
    { id = id
    , name = s.name
    , position = s.position
    , zOrder = 1
    , pivot = s.pivot
    , direction = s.direction
    , description = s.description
    , hitBox = s.hitBox
    , usePosition = s.usePosition
    , useDirection = East
    , tags = s.tags
    , stats = s.stats
    , links = s.links
    , visible = s.visible
    , interactive = s.interactive
    , defaultVerb = s.defaultVerb
    , roomId = s.roomId
    , atlasUrl = a.atlasUrl
    , sprites = a.sprites
    , scripts = a.script
    }


restore : Dict ActorId ActorDef -> SaveGame -> { a | actors : Dict ActorId Actor } -> { a | actors : Dict ActorId Actor }
restore defs saveGame model =
    let
        -- @@TODO restore roomId
        newActors =
            Dict.merge
                (\id _ accum -> accum)
                (\id state def accum -> Dict.insert id (toActor id state def) accum)
                (\id def accum -> Dict.insert id (Actor.fromDef id def) accum)
                saveGame.actors
                defs
                Dict.empty
    in
    { model | actors = newActors }


toString : { a | rooms : Zipper Room, actors : Dict ActorId Actor } -> String
toString model =
    let
        actors =
            Dict.map fromActor model.actors

        room =
            Zipper.current model.rooms

        data =
            { actors = actors
            , currentRoomId = room.id
            , thumbnailUrl = ""
            }
    in
    Codec.encodeToString indent codec data


codec : Codec SaveGame
codec =
    Codec.object SaveGame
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
        |> Codec.field "pivot" .pivot Vector2.codec
        |> Codec.field "direction" .direction Direction.codec
        |> Codec.field "description" .description Codec.string
        |> Codec.field "tags" .tags (Codec.set Codec.string)
        |> Codec.field "links" .links (Codec.dict Codec.string)
        |> Codec.field "stats" .stats (Codec.dict Codec.int)
        |> Codec.field "hitBox" .hitBox Geometry.rectCodec
        |> Codec.field "usePosition" .usePosition Vector2.codec
        |> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "interactive" .interactive Codec.bool
        |> Codec.field "defaultVerb" .defaultVerb Verb.codec
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.string)
        |> Codec.buildObject
