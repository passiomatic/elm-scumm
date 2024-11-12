module SaveGame exposing (ActorSaveGame, codec)

import Actor exposing (Actor, Links, Stats, Tags, Verb(..))
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)


type alias SaveGame =
    { actors : Dict ActorId ActorSaveGame
    , currentRoomId : String
    }


type alias ActorSaveGame =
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
    , visible : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    }


codec : Codec ActorSaveGame
codec =
    Codec.object ActorSaveGame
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
        --|> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "defaultVerb" .defaultVerb verbCodec
        |> Codec.field "roomId" .roomId (Codec.maybe Codec.string)
        |> Codec.buildObject


verbCodec : Codec Verb
verbCodec =
    Codec.enum Codec.string
        [ ( "WalkTo", WalkTo )
        , ( "LookAt", LookAt )
        , ( "Use", Use )
        , ( "TalkTo", TalkTo )
        , ( "PickUp", PickUp )
        , ( "Open", Open )
        , ( "Close", Close )
        ]
