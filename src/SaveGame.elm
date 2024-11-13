module SaveGame exposing (SaveGame, codec, toString)

import Actor exposing (Actor, Links, Stats, Tags, Verb(..))
import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Room exposing (Room)


indent =
    2


{-| The entire game state on disk will be stored here
-}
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
    , useDirection : Direction
    , visible : Bool
    , interactive : Bool
    , defaultVerb : Verb
    , roomId : Maybe RoomId
    }


fromActor : ActorId -> Actor -> ActorSaveGame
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


toActor : ActorId -> ActorSaveGame -> Actor -> Actor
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
    , scripts = a.scripts
    }


restore : { a | actors : Dict ActorId Actor } -> SaveGame -> { a | actors : Dict ActorId Actor }
restore model saveGame =
    let
        -- TODO restore roomId
        newActors =
            Dict.merge
                (\id _ accum -> accum)
                (\id s a accum -> Dict.insert id (toActor id s a) accum)
                (\id _ accum -> accum)
                saveGame.actors
                model.actors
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
            }
    in
    Codec.encodeToString indent codec data


codec : Codec SaveGame
codec =
    Codec.object SaveGame
        |> Codec.field "actors" .actors (Codec.dict actorCodec)
        |> Codec.field "currentRoomId" .currentRoomId Codec.string
        |> Codec.buildObject


actorCodec : Codec ActorSaveGame
actorCodec =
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
        |> Codec.field "useDirection" .useDirection Direction.codec
        |> Codec.field "visible" .visible Codec.bool
        |> Codec.field "interactive" .interactive Codec.bool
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
