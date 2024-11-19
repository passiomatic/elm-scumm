module Inspector exposing (Config, Drag(..), InspectorModel, initModel, setActor, setDrag, setLastVerb, view)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Dict exposing (Dict)
import Direction exposing (Direction)
import Game exposing (Actor, ActorId, Links, Room, RoomId, Tags, Verb, WorldChange(..))
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A exposing (..)
import Html.Entity as Entity
import Html.Events as E
import List.Zipper as Zipper exposing (Zipper)
import Phosphor
import Set exposing (Set)
import Verb
import Html.Keyed as Keyed


type alias Config msg =
    { toggle : msg
    , download : msg
    }


type Drag
    = Dragging ActorId Vec2
    | None


type alias InspectorModel =
    { currentActorId : Maybe ActorId
    , lastRunScript : Maybe ( Verb, List WorldChange )
    , drag : Drag
    }


initModel =
    { currentActorId = Nothing
    , lastRunScript = Nothing
    , drag = None
    }


setActor : Maybe ActorId -> InspectorModel -> InspectorModel
setActor maybeId model =
    { model | currentActorId = maybeId }


setLastVerb : Verb -> List WorldChange -> InspectorModel -> InspectorModel
setLastVerb verb changes model =
    { model | lastRunScript = Just ( verb, changes ) }


setDrag : Drag -> InspectorModel -> InspectorModel
setDrag value model =
    { model | drag = value }


playIcon =
    Phosphor.play Phosphor.Bold
        |> Phosphor.toHtml []


pauseIcon =
    Phosphor.pause Phosphor.Bold
        |> Phosphor.toHtml []


downloadIcon =
    Phosphor.fileArrowDown Phosphor.Bold
        |> Phosphor.toHtml []


view : { a | actors : Dict ActorId Actor, rooms : Zipper Room, inspector : InspectorModel, editing : Bool } -> Config msg -> Html msg
view { actors, rooms, inspector, editing } config =
    H.div [ A.classList [ ( "inspector", True ), ( "inspector--editing", editing ) ] ]
        [ H.div [ A.class "inspector__header" ]
            (if editing then
                [ H.h2 [] [ H.text "Inspector" ]
                , H.button [ A.type_ "button", A.title "Download game state as JSON file", A.class "btn", A.style "margin-left" "auto", E.onClick config.download ] [ downloadIcon ]
                , H.button [ A.type_ "button", A.title "Resume game", A.class "btn", E.onClick config.toggle ] [ playIcon ]
                ]

             else
                [ H.h2 [] [ H.text "Play" ]
                , H.button [ A.type_ "button", A.title "Start editing", A.class "btn", E.onClick config.toggle ] [ pauseIcon ]
                ]
            )
        , H.div [ A.class "inspector__body" ]
            [ case inspector.currentActorId of
                Just actorId ->
                    let
                        actor =
                            Actor.getSafe actorId actors
                    in
                    H.section []
                        [ H.h2 [] [ H.text "Actor" ]
                        , actorView actor
                        ]

                Nothing ->
                    H.section []
                        [ H.h2 [] [ H.text "Room" ]
                        , roomView (Zipper.current rooms)
                        ]
            , case inspector.lastRunScript of
                Just ( verb, changes ) ->
                    scriptView verb changes

                Nothing ->
                    H.text ""
            ]
        ]


scriptView : Verb -> List WorldChange -> Html msg
scriptView verb changes =
    H.section [ A.class "section__script" ]
        [ H.h2 [] [ H.text ("Last script: " ++ Verb.label verb) ]
        , H.ol [ A.class "transcript" ] (List.map changeView changes)
        ]


changeView : WorldChange -> Html msg
changeView change =
    H.li []
        (case change of
            ActorSay id text _ ->
                [ H.text (id ++ " say: ")
                , H.text text
                ]

            StartActorWalkTo id position ->
                [ H.text (id ++ " walk to ")
                , vec2View position
                ]

            ActorPickUp id ->
                [ H.text "Pick up "
                , H.span [ A.class "text-violet-dark text-bold" ] [ H.text id ]
                ]

            ActorSetSprite id index ->
                [ H.text (id ++ " set sprite ")
                , H.text (String.fromInt index)
                ]

            ActorTagUpdate id _ ->
                [ H.text (id ++ " update tag")
                ]

            ChangeRoom actorId doorId ->
                [ H.text (actorId ++ " entered room via ")
                , H.span [ A.class "text-violet-dark text-bold" ] [ H.text doorId ]
                ]

            Wait timeout ->
                [ H.text ("Wait " ++ String.fromFloat timeout ++ "s")
                ]

            ActorSetDirection id direction ->
                [ H.text (id ++ " set direction to ")
                , H.span [ A.class "text-blue-dark text-bold" ] [ H.text (Direction.name direction) ]
                ]

            _ ->
                [ H.text "*" ]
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
                    [ H.th [] [ H.text "Default Verb" ]
                    , H.td [] [ H.text (Verb.label actor.defaultVerb) ]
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
                    [ H.th [] [ H.text "Pivot" ]
                    , H.td [] [ vec2View actor.pivot ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Sprite Direction" ]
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
              , H.tr []
                    [ H.th [] [ H.text "Sprite Atlas" ]
                    , H.td [] [ H.text actor.atlasUrl ]
                    ]

              --   , H.tr []
              --         [ H.th [ A.colspan 2 ] [ H.text "Game Logic" ]
              --         ]
              , H.tr []
                    [ H.th [] [ H.text "Visible?" ]
                    , H.td [] [ boolView actor.visible ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Interactive?" ]
                    , H.td [] [ boolView actor.interactive ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Room" ]
                    , H.td []
                        [ case actor.roomId of
                            Just id ->
                                H.text id

                            Nothing ->
                                H.span [ A.class "text-italic" ] [ H.text "None" ]
                        ]
                    ]
              ]
            , tagsView actor.tags
            , linksView actor.links
            ]
        )


roomSelectView : Actor -> { b | rooms : Zipper Room } -> Html msg
roomSelectView actor { rooms } =
    let
        setSelected other attrs =
            case actor.roomId of 
                Just id ->
                    A.selected (id == other) :: attrs
                Nothing ->
                    A.selected False :: attrs
    in
    H.tr [ A.class "form-group" ]
        [ H.td []
            [ H.label [ A.for "room" ]
                [ H.text "Room" ]
            ]
        , H.td [ A.class "" ]
            [ Keyed.node "select"
                [ A.class "", A.id "room" ]
                (rooms
                    |> Zipper.toList
                    |> List.map
                        (\r ->
                            ( r.id
                            , H.option (setSelected r.id [] )
                                [ H.text r.id ]
                            )
                        )
                        -- option (setSelected Nothing [] ) [ H.text "None" ]
                    
                )
            ]
        ]


roomView : Room -> Html msg
roomView room =
    H.table []
        [ H.tr []
            [ H.th [] [ H.text "Id" ]
            , H.td [] [ H.text room.id ]
            ]

        -- , H.tr []
        --     [ H.th [] [ H.text "Top Offset" ]
        --     , H.td [] [ H.text (toString room.top) ]
        --     ]
        -- , H.tr []
        --     [ H.th [] [ H.text "Left Offset" ]
        --     , H.td [] [ H.text (toString room.left) ]
        --     ]
        , H.tr []
            [ H.th [] [ H.text "Width" ]
            , H.td [] [ H.text (String.fromFloat room.width) ]
            ]
        , H.tr []
            [ H.th [] [ H.text "Height" ]
            , H.td [] [ H.text (String.fromFloat room.height) ]
            ]
        , H.tr []
            [ H.th [] [ H.text "Artwork" ]
            , H.td [] [ H.text room.artworkUrl ]
            ]
        ]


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


linksView : Links -> List (Html msg)
linksView links =
    links
        |> Dict.map
            (\link id ->
                H.tr []
                    [ H.td [ A.colspan 2 ] [ H.text (link ++ Entity.doubleRightArrow ++ id) ]
                    ]
            )
        |> Dict.toList
        |> List.map Tuple.second



-- HELPERS


vec2View : Vec2 -> Html msg
vec2View v =
    H.text <| Vector2.toString v


rectView : Rect -> Html msg
rectView { position, width, height } =
    H.text <| String.fromFloat position.x ++ ";" ++ String.fromFloat position.y ++ " " ++ "W" ++ String.fromFloat width ++ " " ++ "H" ++ String.fromFloat height


boolView : Bool -> Html msg
boolView value =
    H.text
        (if value then
            "Yes"

         else
            "No"
        )
