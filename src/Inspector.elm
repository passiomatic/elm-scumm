module Inspector exposing (InspectorModel, initModel, setActor, setLastVerb, view)

import Actor exposing (Actor, WorldChange(..), Tags, Verb)
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Debug exposing (toString)
import Dict exposing (Dict)
import Direction exposing (Direction)
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A exposing (..)
import Room exposing (Room)
import Set exposing (Set)


type alias InspectorModel =
    { currentActorID : Maybe ActorId
    , lastRunVerb : Maybe ( Verb, List WorldChange )
    }


initModel =
    { currentActorID = Nothing
    , lastRunVerb = Nothing
    }


setActor : Actor -> InspectorModel -> InspectorModel
setActor actor model =
    { model | currentActorID = Just actor.id }


setLastVerb : Verb -> List WorldChange -> InspectorModel -> InspectorModel
setLastVerb verb changes model =
    { model | lastRunVerb = Just ( verb, changes ) }


view : { a | actors : Dict ActorId Actor, rooms : Dict RoomId Room, currentRoomID : RoomId, inspector : InspectorModel } -> Html msg
view { actors, rooms, inspector, currentRoomID } =
    H.div [ A.class "inspector" ]
        [ case inspector.currentActorID of
            Just actorID ->
                let
                    actor =
                        Actor.get actorID actors
                in
                H.section []
                    [ H.h2 [] [ H.text "Actor" ]
                    , actorView actor
                    ]

            Nothing ->
                let
                    room =
                        Room.get currentRoomID rooms
                in
                H.section []
                    [ H.h2 [] [ H.text "Room" ]
                    , roomView room
                    ]
        , case inspector.lastRunVerb of
            Just ( verb, changes ) ->
                verbView verb changes

            Nothing ->
                H.text "None yet"
        ]


verbView : Verb -> List WorldChange -> Html msg
verbView verb changes =
    H.section [ A.class "section__verb" ]
        (List.concat
            [ [ H.h2 [] [ H.text "Last Verb" ]
              , H.text (Actor.verbLabel verb)
              ]
            , List.map changeView changes
            ]
        )


changeView : WorldChange -> Html msg
changeView change =
    H.div []
        (case change of
            ActorSay id text _ ->
                [ H.text "Say:"
                , H.text text
                ]

            ActorPickUp id ->
                [ H.text "Pick up:"
                , H.text id
                ]

            _ ->
                [ H.text "---" ]
        )


actorView : Actor -> Html msg
actorView actor =
    H.table [ A.class "" ]
        (List.concat
            [ [ H.tr []
                    [ H.th [ A.colspan 2 ] [ H.text ("$" ++ actor.id) ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Name" ]
                    , H.td [] [ H.text actor.name ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Description" ]
                    , H.td [] [ H.text actor.description ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Position" ]
                    , H.td [] [ vec2View actor.position ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Hit Box" ]
                    , H.td [] [ rectView actor.hitBox ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Use Position" ]
                    , H.td [] [ vec2View actor.usePosition ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Direction" ]
                    , H.td [] [ H.text (Direction.name actor.direction) ]
                    ]
              ]
            , tagsView actor.tags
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
