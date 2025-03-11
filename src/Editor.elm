module Editor exposing
    ( Config
    , Drag(..)
    , Model
    , dragging
    , initModel
    , logError
    , logScript
    , pickerView
    , setActor
    , setDrag
    , view
    )

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Links, Room, RoomId, Tags, Verb, WorldChange(..))
import Fx exposing (Fx)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A exposing (..)
import Html.Entity as Entity
import Html.Events as E
import Html.Keyed as Keyed
import List.Zipper as Zipper exposing (Zipper)
import Phosphor
import Set exposing (Set)
import Verb


maxHistory =
    20


maxStringLength =
    60


{-| Editor internal messages.
-}
type Msg
    = ToggleMode
    | AddActor
    | DownloadSaveGame


type alias Config msg =
    { toggle : msg
    , download : msg
    , add : ActorId -> msg
    , updateString : (String -> Actor -> Actor) -> ActorId -> String -> msg
    , updateVec2 : (Vec2 -> Actor -> Actor) -> ActorId -> Vec2 -> msg
    , updateDirection : (Direction -> Actor -> Actor) -> ActorId -> Direction -> msg
    , updateBool : (Bool -> Actor -> Actor) -> ActorId -> Bool -> msg
    }


type
    Drag
    -- Adding
    = Dragging ActorId Vec2
    | None


type alias Model =
    { currentActorId : Maybe ActorId
    , transcript : List ( String, List WorldChange )
    , drag : Drag
    }


initModel =
    { currentActorId = Nothing
    , transcript = []
    , drag = None
    }


dragging model =
    model.drag /= None


setActor : Maybe ActorId -> Model -> Model
setActor maybeId model =
    { model | currentActorId = maybeId }


logScript : String -> List WorldChange -> Model -> Model
logScript name changes model =
    { model | transcript = ( name, changes ) :: model.transcript }


logError : WorldChange -> Model -> Model
logError change model =
    { model | transcript = ( "Script Error", [ change ] ) :: model.transcript }


setDrag : Drag -> Model -> Model
setDrag value model =
    { model | drag = value }



-- VIEW


view : Config msg -> { a | actors : Dict ActorId Actor, rooms : Zipper Room, editor : Model, editing : Bool } -> Html msg
view config { actors, rooms, editor, editing } =
    H.aside [ A.classList [ ( "inspector", True ), ( "inspector--editing", editing ) ] ]
        [ H.div [ A.class "inspector__header" ]
            (if editing then
                [ H.h2 [] [ H.text "Inspector" ]
                , H.button [ A.id "btn-add-actor", A.type_ "button", A.attribute "popovertarget" "picker", A.title "Add actor", A.style "margin-left" "auto", A.class "btn" ] [ addIcon ]
                , H.button [ A.id "btn-download", A.type_ "button", A.title "Download game state as JSON file", A.class "btn", E.onClick config.download ] [ downloadIcon ]
                , H.button [ A.id "btn-resume", A.type_ "button", A.title "Resume game", A.class "btn", E.onClick config.toggle ] [ playIcon ]
                ]

             else
                [ H.h2 [] [ H.text "Play" ]
                , H.button [ A.id "btn-edit", A.type_ "button", A.title "Start editing", A.class "btn", E.onClick config.toggle ] [ pauseIcon ]
                ]
            )
        , H.div [ A.class "inspector__body" ]
            [ case editor.currentActorId of
                Just actorId ->
                    let
                        actor =
                            Actor.getSafe actorId actors
                    in
                    H.section []
                        [ H.h2 [] [ H.text "Actor" ]
                        , if editing then
                            editActorView actor rooms config

                          else
                            actorView actor rooms
                        ]

                Nothing ->
                    H.section []
                        [ H.h2 [] [ H.text "Room" ]
                        , roomView (Zipper.current rooms)
                        ]
            , H.section [ A.class "section__script" ]
                [ H.h2 [] [ H.text "Transcript" ]
                , H.dl [ A.class "transcript" ] (List.map transcriptView (List.take maxHistory editor.transcript))
                ]
            ]
        ]


transcriptView : ( String, List WorldChange ) -> Html msg
transcriptView ( name, changes ) =
    H.div []
        (H.dt [] [ H.text name ]
            :: List.map
                transcriptViewHelp
                changes
        )


transcriptViewHelp : WorldChange -> Html msg
transcriptViewHelp change =
    H.dd []
        (case change of
            ActorSay id text _ ->
                [ H.text (id ++ " say: ")
                , H.text text
                ]

            ActorWalkTo id position wait ->
                [ H.text (id ++ " walk to ")
                , vec2View position
                , H.text ", wait "
                , boolView wait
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

            ScriptError message ->
                [ H.span [ A.class "text-red-dark text-bold" ] [ H.text message ]
                ]

            StartFx fx ->
                [ H.span [ A.class "text-italic" ] [ H.text ("Fx: " ++ Fx.name fx) ]
                ]
        )


pickerView : Config msg -> List Actor -> Html msg
pickerView config actors =
    --H.div [ A.class "picker", A.id "picker", A.attribute "anchor" "true", A.attribute "popover" "true" ]
    H.div [ A.class "picker", A.id "picker", A.attribute "popover" "true" ]
        [ H.div [ A.class "picker__body" ]
            (H.h2 [] [ H.text "Add Actor" ]
                :: List.map (\a -> H.button [ A.class "btn", E.onClick (config.add a.id) ] [ H.text a.name ]) actors
            )
        ]


actorView : Actor -> Zipper Room -> Html msg
actorView actor rooms =
    let
        description =
            if String.length actor.description > maxStringLength then
                String.left maxStringLength actor.description ++ "..."

            else
                actor.description

        spriteIndex =
            Zipper.current actor.sprites
                |> Tuple.first
                |> String.fromInt
    in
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
                    [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Graphics" ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Position" ]
                    , H.td [] [ vec2View actor.position ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "zOrder" ]
                    , H.td [] [ H.text (String.fromFloat actor.zOrder) ]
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
                    [ H.th [] [ H.text "Allow Scaling" ]
                    , H.td [] [ boolView actor.allowsScaling ]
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
              , H.tr []
                    [ H.th [] [ H.text "Sprite Index" ]
                    , H.td [] [ H.text spriteIndex ]
                    ]

              --   , H.tr []
              --         [ H.th [] [ H.text "Sprite Atlas" ]
              --         , H.td []
              --             [ if String.startsWith "data:" actor.atlasUrl then
              --                 H.span [ A.class "text-italic" ] [ H.text "default" ]
              --               else
              --                 H.text actor.atlasUrl
              --             ]
              --         ]
              , H.tr []
                    [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Game Logic" ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Description/Look At" ]
                    , H.td [] [ H.text description ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Text Color" ]
                    , H.td [] [ colorView actor.textColor ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Default Verb" ]
                    , H.td [] [ H.text (Verb.name actor.defaultVerb) ]
                    ]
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


editActorView : Actor -> Zipper Room -> Config msg -> Html msg
editActorView actor rooms config =
    let
        spriteIndex =
            Zipper.current actor.sprites
                |> Tuple.first
                |> String.fromInt
    in
    H.table [ A.class "form" ]
        (List.concat
            [ [ H.tr []
                    [ H.th [] [ H.text "Id" ]
                    , H.td [] [ H.text actor.id ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "name" ] [ H.text "Name" ] ]
                    , H.td [] [ H.input [ A.id "name", A.size 20, A.value actor.name, E.onInput (config.updateString Actor.setName actor.id) ] [] ]
                    ]
              , H.tr []
                    [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Graphics" ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "position-x" ] [ H.text "Position" ] ]
                    , H.td [ A.class "group" ]
                        [ H.input [ A.id "position-x", A.size 8, A.value (String.fromFloat actor.position.x) ] []
                        , H.input [ A.id "position-y", A.size 8, A.value (String.fromFloat actor.position.y) ] []
                        ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "zOrder" ]
                    , H.td [] [ H.text (String.fromFloat actor.zOrder) ]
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
                    [ H.th [] [ H.label [ A.for "scaling" ] [ H.text "Allow Scaling?" ] ]
                    , H.td [] [ H.input [ A.type_ "checkbox", A.checked actor.allowsScaling, A.id "scaling", E.onCheck (config.updateBool Actor.setAllowsScaling actor.id) ] [] ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "direction" ] [ H.text "Direction" ] ]

                    -- , H.td [] [ directionSelectView  (config.updateDirection Actor.setDirection actor.id) actor.direction "direction" Direction.directions ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Use Position" ]
                    , H.td [] [ vec2View actor.usePosition ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "use-direction" ] [ H.text "Use Direction" ] ]

                    -- , H.td [] [ directionSelectView  (config.updateDirection Actor.setUseDirection actor.id) actor.useDirection "use-direction" Direction.directions ]
                    , H.td [] [ H.text (Direction.name actor.useDirection) ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Sprite Index" ]
                    , H.td [] [ H.text spriteIndex ]
                    ]

              --   , H.tr []
              --         [ H.th [] [ H.text "Sprite Atlas" ]
              --         , H.td []
              --             [ H.text
              --                 (if String.startsWith "data:" actor.atlasUrl then
              --                     "default"
              --                  else
              --                     actor.atlasUrl
              --                 )
              --             ]
              --         ]
              , H.tr []
                    [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Game Logic" ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "description" ] [ H.text "Description/Look At" ] ]
                    , H.td [] [ H.input [ A.id "description", A.size 20, A.value actor.description, E.onInput (config.updateString Actor.setDescription actor.id) ] [] ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "default-verb" ] [ H.text "Default Verb" ] ]
                    , H.td [] [ verbSelectView actor.defaultVerb "default-verb" Verb.verbs ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "visible" ] [ H.text "Visible?" ] ]
                    , H.td [] [ H.input [ A.type_ "checkbox", A.checked actor.visible, A.id "visible", E.onCheck (config.updateBool Actor.setVisible actor.id) ] [] ]
                    ]
              , H.tr []
                    [ H.th [] [ H.label [ A.for "interactive" ] [ H.text "Interactive?" ] ]
                    , H.td [] [ H.input [ A.type_ "checkbox", A.checked actor.interactive, A.id "interactive", E.onCheck (config.updateBool Actor.setInteractive actor.id) ] [] ]
                    ]
              , H.tr []
                    [ H.th [] [ H.text "Room" ]
                    , H.td []
                        [ roomSelectView actor rooms
                        ]
                    ]
              ]
            , tagsView actor.tags
            , linksView actor.links
            ]
        )


roomSelectView : Actor -> Zipper Room -> Html msg
roomSelectView actor rooms =
    let
        setSelected other attrs =
            case actor.roomId of
                Just id ->
                    A.selected (id == other) :: attrs

                Nothing ->
                    A.selected False :: attrs
    in
    Keyed.node "select"
        [ A.id "room" ]
        (rooms
            |> Zipper.toList
            |> List.map
                (\r ->
                    ( r.id
                    , H.option (setSelected r.id [])
                        [ H.text r.id ]
                    )
                )
         -- @@TODO
         -- option (setSelected Nothing [] ) [ H.text "None" ]
         -- option (setSelected (Just room.inventoryId)  [] ) [ H.text room.inventoryId ]
        )


verbSelectView : Verb -> String -> List Verb -> Html msg
verbSelectView verb id options =
    let
        setSelected other attrs =
            A.selected (verb == other) :: attrs
    in
    Keyed.node "select"
        [ A.id id ]
        (options
            |> List.map
                (\v ->
                    ( Verb.name v
                    , H.option (setSelected v [])
                        [ H.text (Verb.name v) ]
                    )
                )
        )


directionSelectView : Direction -> String -> List Direction -> Html msg
directionSelectView dir id options =
    let
        -- converter s =
        --     -- JD.decodeString Direction.codec.decoder  s
        --     -- Debug.log "new dir" s
        --     msg East
        setSelected other attrs =
            A.selected (dir == other) :: attrs
    in
    Keyed.node "select"
        [ A.id id ]
        (options
            |> List.map
                (\d ->
                    ( Direction.name d
                    , H.option (setSelected d [])
                        [ H.text (Direction.name d) ]
                    )
                )
        )


roomView : Room -> Html msg
roomView room =
    H.table []
        [ H.tr []
            [ H.th [] [ H.text "Id" ]
            , H.td [] [ H.text room.id ]
            ]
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
    if Set.isEmpty tags then
        [ H.text "" ]

    else
        H.tr []
            [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Tags" ]
            ]
            :: (tags
                    |> Set.toList
                    |> List.map
                        (\tag ->
                            H.tr []
                                [ H.td [ A.colspan 2, A.class "text-info" ] [ H.text ("#" ++ tag) ]
                                ]
                        )
               )


linksView : Links -> List (Html msg)
linksView links =
    if Dict.isEmpty links then
        [ H.text "" ]

    else
        H.tr []
            [ H.th [ A.colspan 2, A.class "text-bold" ] [ H.text "Links" ]
            ]
            :: (links
                    |> Dict.map
                        (\link id ->
                            H.tr []
                                [ H.td [ A.colspan 2, A.class "text-info" ] [ H.text (link ++ Entity.doubleRightArrow ++ id) ]
                                ]
                        )
                    |> Dict.toList
                    |> List.map Tuple.second
               )



-- HELPERS


colorView v =
    H.div [ A.class "swatch", A.style "background-color" (Color.toCssString v) ] []


vec2View : Vec2 -> Html msg
vec2View v =
    H.text <| Vector2.toString v


vec2Converter : String -> Float -> Float
vec2Converter s other =
    String.toFloat s
        |> Maybe.withDefault 0


rectView : Rect -> Html msg
rectView { position, width, height } =
    H.text <|
        String.fromFloat position.x
            ++ ";"
            ++ String.fromFloat position.y
            ++ " "
            ++ "W"
            ++ String.fromFloat width
            ++ " "
            ++ "H"
            ++ String.fromFloat height


boolView : Bool -> Html msg
boolView value =
    H.text
        (if value then
            "Yes"

         else
            "No"
        )



-- https://discourse.elm-lang.org/t/implementing-select-onchange-ideas-to-avoid-dummy-defaults/10103/3?u=passiomatic
-- viewSelect onSelected selectedValue options =
--     Html.select
--         [ Html.Events.on
--             "change"
--             (Html.Events.targetValue
--                 |> Decode.andThen
--                     (\indexText ->
--                         case String.toInt indexText |> Maybe.andThen (\index -> List.getAt index options) of
--                             Just option ->
--                                 Decode.succeed (onSelected option.value)

--                             Nothing ->
--                                 Decode.fail "Index not found"
--                     )
--             )
--         ]
--         (options
--             |> List.indexedMap
--                 (\index option ->
--                     Html.option
--                         [ Html.Attributes.value (String.fromInt index)
--                         , Html.Attributes.selected (option.value == selectedValue)
--                         ]
--                         [ Html.text option.name ]
--                 )
--         )

-- ICONS


playIcon =
    Phosphor.play Phosphor.Bold
        |> Phosphor.toHtml []


pauseIcon =
    Phosphor.pause Phosphor.Bold
        |> Phosphor.toHtml []


downloadIcon =
    Phosphor.fileArrowDown Phosphor.Bold
        |> Phosphor.toHtml []


addIcon =
    Phosphor.plus Phosphor.Bold
        |> Phosphor.toHtml []


infoIcon =
    Phosphor.info Phosphor.Bold
        |> Phosphor.toHtml []
