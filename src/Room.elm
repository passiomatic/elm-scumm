module Room exposing
    ( find
    , inventoryId
    , make
    , render
    , runEnter
    , runExit
    , setArtworkUrl
    , setEnterScript
    , setExitScript
    , setWalkGraph
    , setZakBehavior
    )

{-| Room type helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Line as Line
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (ActorId, Room, RoomId, Scale, WorldChange(..))
import Engine.Load as Load
import Fx exposing (Fx(..))
import Graph exposing (Graph)
import List.Zipper as Zipper exposing (Zipper)
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (State, Value(..))

{-| Special room id for inventory.
-}
inventoryId =
    "$Inventory"


roomHeight : Float
roomHeight =
    192


make : RoomId -> Room
make id =
    { id = id
    , width = 320
    , height = roomHeight
    , walkGraph = Graph.empty
    , artworkUrl = ""
    , scaling = Scale 0.9 118 1.0 roomHeight
    , enter = \_ -> []
    , exit = \_ -> []
    , zakBehavior = Nothing
    }


setEnterScript : (ActorId -> List WorldChange) -> Room -> Room
setEnterScript fn room =
    { room | enter = fn }


setExitScript : (ActorId -> List WorldChange) -> Room -> Room
setExitScript fn room =
    { room | exit = fn }


setArtworkUrl : String -> Room -> Room
setArtworkUrl value room =
    { room | artworkUrl = value }


setWalkGraph : Graph Vec2 () -> Room -> Room
setWalkGraph value room =
    { room | walkGraph = value }


{-| Attaches the Zak table `define_scene` returned for this room, the same
role `Actor.setZakBehavior` plays for actors -- `runEnter`/`runExit` try a
field on it (`"enter"`/`"exit"`) before ever falling back to this room's own
`enter`/`exit` Elm closures.
-}
setZakBehavior : Value -> Room -> Room
setZakBehavior value room =
    { room | zakBehavior = Just value }


{-| Runs this room's `enter` hook for `actorId` (the actor arriving) --
Zak-first: if `room.zakBehavior` is set and its table defines an `"enter"`
field, that Zak function runs (as `enter(self, from_door)`, matching
Dinky's own `enter(from_door=null)` shape; `from_door` is always `VNil` for
now -- no door carries its own Zak table yet), draining whatever effects it
queues into `WorldChange`s the same way `Actor.callVerb` already does.
Falls back to the room's own Elm `enter` closure otherwise, unchanged.
-}
runEnter : Room -> ActorId -> State -> ( List WorldChange, State )
runEnter room actorId state =
    case zakHook "enter" [ VNil ] room state of
        Just result ->
            result

        Nothing ->
            ( room.enter actorId, state )


{-| Runs this room's `exit` hook -- same Zak-first/Elm-fallback shape as
`runEnter`, but calling `exit(self)` with no extra argument, matching
Dinky's own `exit()` shape.
-}
runExit : Room -> ActorId -> State -> ( List WorldChange, State )
runExit room actorId state =
    case zakHook "exit" [] room state of
        Just result ->
            result

        Nothing ->
            ( room.exit actorId, state )


zakHook : String -> List Value -> Room -> State -> Maybe ( List WorldChange, State )
zakHook fieldName extraArgs room state =
    room.zakBehavior
        |> Maybe.andThen
            (\selfValue ->
                Load.readField state selfValue fieldName
                    |> Maybe.map (\fnValue -> callHook state fnValue (selfValue :: extraArgs))
            )


{-| Calls an already-resolved Zak `enter`/`exit` function and drains
whatever effects it queued immediately, mirroring `Actor.callVerb` exactly
(a `RuntimeError` becomes a `ScriptError`, leaving `state` as it was before
this call).
-}
callHook : State -> Value -> List Value -> ( List WorldChange, State )
callHook state fnValue args =
    case Interpreter.call state fnValue args of
        Ok ( _, state1 ) ->
            let
                ( effects, state2 ) =
                    Interpreter.drainEffects state1
            in
            ( List.filterMap Load.toWorldChange effects, state2 )

        Err error ->
            ( [ ScriptError (Debug.toString error) ], state )


render : Room -> Dict String Texture -> Renderable
render room textures =
    case Dict.get room.artworkUrl textures of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] ( 0, 0 ) texture

                -- , renderWalkZones room
                ]

        Nothing ->
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ]
                    [ Canvas.rect ( 0, 0 ) room.width room.height
                    ]
                , renderLabel room.id
                ]



-- renderWalkZones : Room -> Renderable
-- renderWalkZones room =
--     Canvas.shapes [ Settings.stroke Color.yellow, Line.lineDash [ 1 ] ]
--         [ case room.walkZone of
--             first :: rest ->
--                 Canvas.path ( first.x, first.y )
--                     (List.append
--                         (List.map (\v -> Canvas.lineTo ( v.x, v.y )) rest)
--                         -- Close path
--                         [ Canvas.lineTo ( first.x, first.y ) ]
--                     )
--             [] ->
--                 -- Mark the entire room as walkable
--                 Canvas.rect ( 0, 0 ) room.width room.height
--         ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 6, family = "system-ui, sans-serif" }
        , Settings.fill Color.darkBlue
        ]
        ( 4, roomHeight - 4 )
        text


find : RoomId -> Zipper Room -> Maybe (Zipper Room)
find id rooms =
    Zipper.findFirst (\room -> room.id == id) rooms
