module Inspector exposing (Config, InspectorModel, initModel, setActor, setLastVerb, view)

import Actor exposing (Actor, Tags, Verb, WorldChange(..))
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Debug exposing (toString)
import Dict exposing (Dict)
import Direction exposing (Direction)
import Game exposing (ActorId, RoomId)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A exposing (..)
import Html.Events as E
import List.Zipper as Zipper exposing (Zipper)
import Phosphor
import Room exposing (Room)
import Set exposing (Set)


type alias Config msg =
    { toggle : msg
    , download : msg
    }


type alias InspectorModel =
    { currentActorId : Maybe ActorId
    , lastRunVerb : Maybe ( Verb, List WorldChange )
    }


initModel =
    { currentActorId = Nothing
    , lastRunVerb = Nothing
    }


setActor : Actor -> InspectorModel -> InspectorModel
setActor actor model =
    { model | currentActorId = Just actor.id }


setLastVerb : Verb -> List WorldChange -> InspectorModel -> InspectorModel
setLastVerb verb changes model =
    { model | lastRunVerb = Just ( verb, changes ) }


playIcon =
    Phosphor.play Phosphor.Regular
        |> Phosphor.toHtml []


pauseIcon =
    Phosphor.pause Phosphor.Regular
        |> Phosphor.toHtml []


downloadIcon =
    Phosphor.fileArrowDown Phosphor.Regular
        |> Phosphor.toHtml []


view : { a | actors : Dict ActorId Actor, rooms : Zipper Room, inspector : InspectorModel, editing : Bool } -> Config msg -> Html msg
view { actors, rooms, inspector, editing } config =
    H.div [ A.classList [ ( "inspector", True ), ( "inspector--editing", editing ) ] ]
        [ H.div [ A.class "inspector__header" ]
            (if editing then
                [ H.h2 [] [ H.text "Editing" ]
                , H.button [ A.type_ "button", A.class "btn", E.onClick config.toggle ] [ playIcon ]
                ]

             else
                [ H.h2 [] [ H.text "Playing" ]
                , H.button [ A.type_ "button", A.class "btn", E.onClick config.toggle ] [ pauseIcon ]
                ]
            )
        , H.div [ A.class "inspector__body" ]
            [ case inspector.currentActorId of
                Just actorId ->
                    let
                        actor =
                            Actor.get actorId actors
                    in
                    H.section [ A.class "" ]
                        [ H.h2 [] [ H.text "Actor" ]
                        , actorView actor
                        ]

                Nothing ->
                    H.section [ A.class "" ]
                        [ H.h2 [] [ H.text "Room" ]
                        , roomView (Zipper.current rooms)
                        ]

            -- , case inspector.lastRunVerb of
            --     Just ( verb, changes ) ->
            --         verbView verb changes
            --     Nothing ->
            --         H.text "None yet"
            , H.section [ A.class "" ]
                [ H.button [ A.type_ "button", A.class "btn", E.onClick config.download ] [ downloadIcon ]
                ]
            ]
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
                    [ H.th [] [ H.text "Id" ]
                    , H.td [] [ H.text actor.id ]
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
                    [ H.th [] [ H.text "Direction" ]
                    , H.td [] [ H.text (Direction.name actor.direction) ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Use Position" ]
                    , H.td [] [ vec2View actor.usePosition ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Use Direction" ]
                    , H.td [] [ H.text (Direction.name actor.useDirection) ]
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
    H.text <| Vector2.toString v


rectView : Rect -> Html msg
rectView { position, width, height } =
    H.text <| toString position.x ++ ";" ++ toString position.y ++ " " ++ "W" ++ toString width ++ " " ++ "H" ++ toString height
