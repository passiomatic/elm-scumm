module SaveGame exposing (SaveGame, codec, restore, toString)

{-| Save and restore game state types and helpers.
-}

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Bitwise
import Codec exposing (Codec, Error, Value)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorDef, ActorId, Balloon(..), Links, Movement(..), Room, RoomId, Stats, Tags, Verb(..))
import Geometry exposing (Rect)
import Hex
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
    , textColor = actor.textColor
    }


toActor : ActorId -> ActorState -> ActorDef -> Actor
toActor id state def =
    let
        spriteIndex =
            Direction.toInt state.direction

        -- Try to restore sprite index from save game, assuming an "idle" state
        newSprites =
            Zipper.findFirst (\( idx, _ ) -> idx == spriteIndex) def.sprites
                |> Maybe.withDefault def.sprites
    in
    { id = id
    , name = state.name
    , position = state.position
    , zOrder = state.zOrder
    , pivot = state.pivot
    , allowsScaling = state.allowsScaling
    , direction = state.direction
    , description = state.description
    , hitBox = state.hitBox
    , usePosition = state.usePosition
    , useDirection = state.useDirection
    , tags = state.tags
    , stats = state.stats
    , links = state.links
    , visible = state.visible
    , interactive = state.interactive
    , defaultVerb = state.defaultVerb
    , roomId = state.roomId
    , atlas = def.atlas
    , sprites = newSprites
    , icon = def.icon
    , scripts = def.script
    , movement = Idle
    , balloon = Silent
    , textColor = state.textColor
    }


restore : Dict ActorId ActorDef -> SaveGame -> { a | rooms : Zipper Room, actors : Dict ActorId Actor } -> { a | rooms : Zipper Room, actors : Dict ActorId Actor }
restore defs saveGame model =
    let
        newActors =
            Dict.merge
                (\_ _ accum -> accum)
                (\id state def accum -> Dict.insert id (toActor id state def) accum)
                (\id def accum -> Dict.insert id (Actor.fromDef def) accum)
                saveGame.actors
                defs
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
        -- TODO Convert from JSON string to Color
        -- Codec.map Element.fromRgb Color.toCssString
        |> Codec.field "textColor" .textColor (Codec.succeed Color.white)
        |> Codec.buildObject


-- colorToString : Color -> String
-- colorToString value =
--     let
--         floatTo256 f =
--             if f >= 1 then
--                 255

--             else
--                 floor (f * 256)

--         converter =
--             floatTo256 >> Hex.toString >> String.padLeft 2 '0'

--         rgba =
--             Element.toRgb value
--     in
--     "#"
--         ++ converter rgba.red
--         ++ converter rgba.green
--         ++ converter rgba.blue


-- stringToColor : String -> Color
-- stringToColor value =
--     let
--         rgb =
--             -- Drop #
--             (if String.startsWith "#" value then
--                 String.dropLeft 1 value

--              else
--                 value
--             )
--                 -- |> String.toLower
--                 |> Hex.fromString
--                 |> Result.withDefault 0

--         r =
--             Bitwise.shiftRightBy 16 rgb
--                 |> Bitwise.and 0xFF

--         g =
--             Bitwise.shiftRightBy 8 rgb
--                 |> Bitwise.and 0xFF

--         b =
--             Bitwise.and 0xFF rgb
--     in
--     Element.fromRgb255
--         { red = r
--         , green = g
--         , blue = b
--         , alpha = 1.0
--         }
