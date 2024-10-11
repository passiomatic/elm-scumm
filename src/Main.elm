module Main exposing (main)

-- import NarrativeEngine.Syntax.EntityParser as EntityParser

import Browser
import Canvas exposing (..)
import Canvas.Settings exposing (..)
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Game exposing (DescriptionComponent, GameEntity, GameRule)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events as E exposing (onClick)
import NarrativeEngine.Core.Rules as Rules exposing (Rules)
import NarrativeEngine.Core.WorldModel as WorldModel exposing (ChangeEntity(..), ChangeWorld(..), LinkTarget(..), WorldModel)
import NarrativeEngine.Debug as Debug
import NarrativeEngine.Syntax.Helpers as Helpers
import World


type alias PlayingModel =
    { world : WorldModel (DescriptionComponent {})
    , rules : Rules { narrative : String }
    , story : String
    , verb : Verb
    , textures : Dict String Texture
    , debugState : Debug.State
    }


playerID =
    "PLAYER"


type Model
    = Error Helpers.ParseErrors
    | Playing PlayingModel


init : () -> ( Model, Cmd Msg )
init flags =
    case ( World.world, World.rules ) of
        ( Ok world, Ok rules ) ->
            ( Playing
                { world = world
                , rules = rules
                , story = "You are a (mostly) brave adventurer, searching the lands for bags of gold.  You have climbed this mountain and arrived at the mouth of a cave."
                , verb = Walk
                , textures = Dict.empty
                , debugState = Debug.init
                }
            , Cmd.none
            )

        ( Err entityErrors, Ok _ ) ->
            ( Error entityErrors, Cmd.none )

        ( Ok _, Err rulesErrors ) ->
            ( Error rulesErrors, Cmd.none )

        ( Err entityErrors, Err rulesErrors ) ->
            ( Error <| List.concat [ entityErrors, rulesErrors ], Cmd.none )


{-| We only track a single message - interacting with an entity. But you could have
other messages as well if desired.
-}
type Msg
    = InteractWith WorldModel.ID
    | VerbClicked Verb
    | DebugSeachWorldModel String
    | TextureLoaded String (Maybe Texture)


type Verb
    = Walk
    | Look
    | Use
    | Talk


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Playing model_ ->
            playingUpdate msg model_

        Error _ ->
            ( model, Cmd.none )


{-| We update our game whenever the player clicks on an entity. We need to check if
any of our rules triggered, and if so, we need to apply the changes, and set the new
story text.
-}
playingUpdate : Msg -> PlayingModel -> ( Model, Cmd Msg )
playingUpdate msg model =
    case msg of
        InteractWith entityID ->
            case Rules.findMatchingRule entityID model.rules model.world of
                Just ( ruleID, { changes, narrative } ) ->
                    -- we could change something else in the model based on the
                    -- matched RuleID, but in this case we just log it to help with
                    -- debuggin
                    let
                        -- debug =
                        --     Debug.log "Matched rule: " ruleID
                        newDebugState =
                            (Debug.setLastMatchedRuleId ruleID >> Debug.setLastInteractionId entityID) model.debugState
                    in
                    ( Playing
                        { model
                          -- Make a Result again
                            | world = WorldModel.applyChanges changes entityID model.world
                            , debugState = newDebugState
                            , story = narrative
                        }
                    , Cmd.none
                    )

                Nothing ->
                    let
                        newDebugState =
                            (Debug.setLastMatchedRuleId "**No matching rule**" >> Debug.setLastInteractionId entityID) model.debugState
                    in
                    ( Playing
                        { model
                          -- | story = Game.getDescription entityID model.world
                            | debugState = newDebugState
                        }
                    , Cmd.none
                    )

        VerbClicked newVerb ->
            let
                changes =
                    [ Update playerID
                        [ RemoveTag <| verbTag model.verb
                        , AddTag <| verbTag newVerb
                        , SetLink "verb" (SpecificLinkTarget (verbTag2 newVerb))
                        ]
                    ]
            in
            ( Playing
                { model
                    | world = WorldModel.applyChanges changes playerID model.world
                    , verb = newVerb
                }
            , Cmd.none
            )

        DebugSeachWorldModel text ->
            let
                newDebugState =
                    Debug.updateSearch text model.debugState
            in
            ( Playing { model | debugState = newDebugState }, Cmd.none )

        TextureLoaded name maybeTexture ->
            let
                newTextures =
                    case maybeTexture of
                        Just texture ->
                            Dict.insert name texture model.textures

                        Nothing ->
                            Debug.log ("Cannot find texture " ++ name) model.textures
            in
            ( Playing { model | textures = newTextures }, Cmd.none )


verbTag verb =
    case verb of
        Look ->
            "looking"

        Walk ->
            "walking"

        Use ->
            "using"

        Talk ->
            "talking"


verbTag2 verb =
    case verb of
        Look ->
            "VERB_LOOK"

        Walk ->
            "VERB_WALK"

        Use ->
            "VERB_USE"

        Talk ->
            "VERB_LOOK"


view model =
    case model of
        Playing model_ ->
            playingView model_

        Error parseErrors ->
            Helpers.parseErrorsView parseErrors


{-| You can build your view how ever you want, querying the world model as needed.
Here we just build a very simple example.
-}
playingView : PlayingModel -> Html Msg
playingView model =
    let
        -- we can get links and stats directly
        currentLocation =            
            WorldModel.getLink playerID "location" model.world
                |> Maybe.withDefault "**ERROR**: could now find player current location"

        -- fearLevel =
        --     WorldModel.getStat playerID "fear" world
        --         |> Maybe.map String.fromInt
        --         |> Maybe.withDefault "ERROR can't find PLAYER's fear stat"
        -- we can query the world model as needed
        inventory =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "item", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match "PLAYER" [])) ]) model.world

        -- locations =
        --     WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "location" ]) world
        --         |> List.filter (\( locationID, _ ) -> locationID /= currentLocation)
        items =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "item", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match currentLocation [])) ]) model.world

        -- verbs =
        --     WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "verb" ]) world
        -- characters =
        --     WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "character", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match currentLocation [])) ]) world
        -- WorldModel.HasStat "bagsOfGoldCollected" GT 0
    in
    div [ A.class "" ]
        [ H.div [ A.class "location" ]
            [ H.div [ A.class "location__notice" ]
                [ H.text model.story ]

            -- , img [ A.class "location__artwork", A.src (locationArtworkUrl currentLocation), A.width 1344, A.height 768, A.alt "" ] []
            , sceneView model

            -- , stripView model.verb inventory
            ]
        , div []
            [ div [ style "flex" "0 0 auto" ]
                [ -- , h3 [] [ text "You have:" ]
                  -- , div [] <| List.map entityView inventory
                  h3 [] [ H.text "You see the following items:" ]
                , div [] <| List.map entityView items

                -- , h3 [] [ text "You see the following characters:" ]
                -- , div [] <| List.map entityView characters
                -- , h3 [] [ text "Places near by:" ]
                -- , div [] <| List.map entityView locations
                ]
            ]
        , H.div [ A.class "narrative-debug-bar" ] [ Debug.debugBar DebugSeachWorldModel model.world model.debugState ]
        ]


renderLocation : Maybe String -> Dict String Texture -> Renderable
renderLocation maybeName textures =
    case maybeName of
        Just name ->
            case Dict.get name textures of
                Just texture ->
                    Canvas.group []
                        [ Canvas.texture [] ( 0, 0 ) texture
                        , renderLabel name
                        ]

                Nothing ->
                    Canvas.shapes [ fill Color.purple ] [ rect ( 0, 0 ) canvasWidth canvasHeight ]

        Nothing ->
            Canvas.shapes [ fill Color.purple ] [ rect ( 0, 0 ) canvasWidth canvasHeight ]



-- Texture.sprite
--     { x = 0
--     , y = 0
--     , width = canvasWidth
--     , height = canvasHeight
--     }
--     texture


canvasHeight : number
canvasHeight =
    756


canvasWidth : number
canvasWidth =
    1344


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        maybeLocationID =
            WorldModel.getLink playerID "location" model.world
    in
    Canvas.toHtmlWith
        { width = canvasWidth
        , height = canvasHeight
        , textures = World.textures TextureLoaded
        }
        [ A.class "location__artwork" ]
        [ renderLocation maybeLocationID model.textures ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Canvas.Settings.fill Color.white
        ]
        ( 8, canvasHeight - 12 )
        text


verbs =
    [ ( Walk, "walk.png", "Walk To" )
    , ( Look, "look.png", "Look At" )
    , ( Use, "use.png", "Use/Grab" )
    , ( Talk, "talk.png", "Talk To" )
    ]


stripView verb inventory =
    H.div
        [ A.class "strip"
        ]
        (List.concat
            [ verbsView verb
            , inventoryView inventory
            ]
        )


verbsView current =
    List.map
        (\( tagger, icon, label ) ->
            H.button
                [ A.type_ "button"
                , A.classList
                    [ ( "strip__verb", True )
                    , ( "current", tagger == current )
                    ]
                , onClick <| VerbClicked tagger
                ]
                [ H.img [ A.src ("art/ui/" ++ icon), A.width 80, A.height 80, A.alt "" ] [], H.text label ]
        )
        verbs


inventoryView inventory =
    List.map
        (\( id, item ) ->
            H.button
                [ A.type_ "button"
                , A.class "strip__item"
                , E.onClick <| InteractWith id
                ]
                [ H.text item.name ]
        )
        inventory


{-| This simply uses our name/descriptions component to show the name of the entity.
-}
entityView : ( WorldModel.ID, GameEntity ) -> Html Msg
entityView ( id, { name } ) =
    li [ onClick <| InteractWith id, style "cursor" "pointer" ] [ H.text name ]


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.none


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
