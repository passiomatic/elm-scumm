module Inspector exposing (InspectorModel, initModel, setActor, view)

import Actor exposing (Actor(..), ActorID, Tags)
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Debug exposing (toString)
import Dict exposing (Dict)
import Direction exposing (Direction)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A exposing (..)
import Room exposing (Room, RoomID)
import Set exposing (Set)


type alias InspectorModel =
    { currentActorID : Maybe ActorID
    }


initModel =
    { currentActorID = Nothing }


setActor : Actor -> InspectorModel -> InspectorModel
setActor (Actor data) model =
    { model | currentActorID = Just data.id }


view : { a | actors : Dict ActorID Actor, rooms : Dict RoomID Room, currentRoomID : RoomID, inspector : InspectorModel } -> Html msg
view { actors, rooms, inspector, currentRoomID } =
    case inspector.currentActorID of
        Just actorID ->
            let
                actor =
                    Actor.get actorID actors
            in
            H.div [ A.class "inspector" ]
                [ H.section []
                    [ H.h2 [] [ H.text "Actor" ]
                    , actorView actor
                    ]
                ]

        Nothing ->
            let
                room =
                    Room.get currentRoomID rooms
            in
            H.div [ A.class "inspector" ]
                [ H.section []
                    [ H.h2 [] [ H.text "Room" ]
                    , roomView room
                    ]
                ]


actorView : Actor -> Html msg
actorView (Actor data) =
    H.table [ A.class "" ]
        (List.concat
            [ [ H.tr []
                    [ H.th [ A.colspan 2 ] [ H.text ("$" ++ data.id) ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Name" ]
                    , H.td [] [ H.text data.name ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Description" ]
                    , H.td [] [ H.text data.description ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Position" ]
                    , H.td [] [ vec2View data.position ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Hit Box" ]
                    , H.td [] [ rectView data.hitBox ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Use Position" ]
                    , H.td [] [ vec2View data.usePosition ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Direction" ]
                    , H.td [] [ H.text (Direction.name data.direction) ]
                    ]
              ]
            , tagsView data.tags
            ]
        )


roomView : Room -> Html msg
roomView room =
    H.table []
        [ H.tr []
            [ H.td [ A.colspan 2 ] [ H.text ("$" ++ room.id) ]
            ]
        , H.tr []
            [ H.td [] [ H.text "Width" ]
            , H.td [] [ H.text (toString room.width) ]
            ]
        , H.tr []
            [ H.td [] [ H.text "Height" ]
            , H.td [] [ H.text (toString room.height) ]
            ]

        -- , H.tr []
        --     [ H.td [] [ H.text "Tags" ]
        --     , H.td [] [ H.text (Actor.directionName data.direction) ]
        --     ]
        ]



-- HELPERS


tagsView : Tags -> List (Html msg)
tagsView tags =
    tags
        |> Set.toList
        |> List.map
            (\tag ->
                H.tr []
                    [ H.td [ A.class "text-info", A.colspan 2 ] [ H.text ("#" ++ tag) ]
                    ]
            )


vec2View : Vec2 -> Html msg
vec2View v =
    H.text <| toString v.x ++ ";" ++ toString v.y


rectView : Rect -> Html msg
rectView { position, width, height } =
    let
        ( x, y ) =
            position
    in
    H.text <| toString x ++ ";" ++ toString y ++ " " ++ "W" ++ toString width ++ " " ++ "H" ++ toString height
