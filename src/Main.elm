module Main exposing (main)

import Browser
import Dict exposing (Dict)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events as E exposing (onClick)
import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel exposing (WorldModel)
import NarrativeEngine.Syntax.EntityParser as EntityParser
import World


{-| A "component" that adds a name and description to an entity.
-}
type alias DescriptionComponent a =
    { a | name : String, description : String }


{-| Our concrete entity, complete with our custom component (you could add additional
components in this same way if desired.
-}
type alias MyEntity =
    WorldModel.NarrativeComponent (DescriptionComponent {})


{-| Our model holds our world model, as well as any other state needed for the game.
In this simple example, the only other state we have is our story text.
-}
type alias Model =
    { worldModel : EntityParser.ParsedWorldModel (DescriptionComponent {})
    , story : String
    , verb : Verb
    }



-- TODO
-- type Model a =
--     Loading
--     | Playing { worldModel : WorldModel a, story : String }


initialModel : Model
initialModel =
    { worldModel = World.world
    , story = "You are a (mostly) brave adventurer, searching the lands for bags of gold.  You have climbed this mountain and arrived at the mouth of a cave."
    , verb = Walk
    }


{-| We only track a single message - interacting with an entity. But you could have
other messages as well if desired.
-}
type Msg
    = InteractWith WorldModel.ID
    | VerbClicked Verb


type Verb
    = Walk
    | Look
    | Use
    | Talk



-- a couple of helpers to lookup name/description info from an entity ID


getDescription : WorldModel.ID -> WorldModel (DescriptionComponent {}) -> String
getDescription entityID worldModel_ =
    Dict.get entityID worldModel_
        |> Maybe.map .description
        |> Maybe.withDefault ("ERROR can't find description for " ++ entityID)


getName : WorldModel.ID -> WorldModel (DescriptionComponent {}) -> String
getName entityID worldModel_ =
    Dict.get entityID worldModel_
        |> Maybe.map .name
        |> Maybe.withDefault ("ERROR can't find name for " ++ entityID)


{-| We update our game whenever the player clicks on an entity. We need to check if
any of our rules triggered, and if so, we need to apply the changes, and set the new
story text.
-}
update : Msg -> Model -> Model
update msg model =
    case msg of
        InteractWith entityID ->
            case ( model.worldModel, World.rules ) of
                ( Ok worldModel, Ok rules ) ->
                    case Rules.findMatchingRule entityID rules worldModel of
                        Just ( ruleID, { changes, narrative } ) ->
                            -- we could change something else in the model based on the
                            -- matched RuleID, but in this case we just log it to help with
                            -- debuggin
                            let
                                debug =
                                    Debug.log "Matched rule: " ruleID
                            in
                            { model
                              -- Make a Result again
                                | worldModel = Ok <| WorldModel.applyChanges changes entityID worldModel
                                , story = narrative
                            }

                        Nothing ->
                            -- no rule matched, so lets just show the description of the
                            -- entity that the player interacted with
                            { model | story = getDescription entityID worldModel }

                ( _, _ ) ->
                    model

        VerbClicked newVerb ->
            { model | verb = newVerb }


view model =
    case model.worldModel of
        Ok world ->
            playingView model.story model.verb world

        Err _ ->
            div [] [ text "Error loading entities/rules" ]


{-| You can build your view how ever you want, querying the world model as needed.
Here we just build a very simple example.
-}
playingView : String -> Verb -> WorldModel (DescriptionComponent {}) -> Html Msg
playingView story verb worldModel =
    let
        -- we can get links and stats directly
        currentLocation =
            WorldModel.getLink "PLAYER" "location" worldModel
                |> Maybe.withDefault "ERROR"

        fearLevel =
            WorldModel.getStat "PLAYER" "fear" worldModel
                |> Maybe.map String.fromInt
                |> Maybe.withDefault "ERROR can't find PLAYER's fear stat"

        -- we can query the world model as needed
        inventory =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "item", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match "PLAYER" [])) ]) worldModel

        locations =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "location" ]) worldModel
                |> List.filter (\( locationID, _ ) -> locationID /= currentLocation)

        items =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "item", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match currentLocation [])) ]) worldModel

        characters =
            WorldModel.query (WorldModel.MatchAny [ WorldModel.HasTag "character", WorldModel.HasLink "location" (WorldModel.SpecificLink (WorldModel.Match currentLocation [])) ]) worldModel

        -- we can also assert against the world model
        isQuestComplete =
            False

        -- WorldModel.HasStat "bagsOfGoldCollected" GT 0
    in
    div [ A.class "location"]
        [ h1 [] [ text <| "You are currently located in the " ++ getName currentLocation worldModel ]
        , p [] [ text <| getDescription currentLocation worldModel ]
        , H.div [ A.style "position" "relative" ] [
            img [ A.class "location__artwork", A.src (locationArtworkUrl currentLocation), A.alt ""] []
            , stripView verb inventory
        ]
        -- , div [ style "flex" "1 1 auto", style "font-size" "2em", style "padding" "0 2em" ]
        --     [ em [] [ text story ]
        --     , if isQuestComplete then
        --         p [] [ strong [] [ text "Congratulations, you win!" ] ]

        --       else
        --         -- render nothing
        --         text "-"
        --     ]
        , div []
            [ div [ style "flex" "0 0 auto" ]
                [ h3 [] [ text <| "Fear level: " ++ fearLevel ]
                -- , h3 [] [ text "You have:" ]
                -- , div [] <| List.map entityView inventory
                , h3 [] [ text "You see the following items:" ]
                , div [] <| List.map entityView items
                , h3 [] [ text "You see the following characters:" ]
                , div [] <| List.map entityView characters
                , h3 [] [ text "Places near by:" ]
                , div [] <| List.map entityView locations
                ]
            ]
        ]


locationArtworkUrl location =
    Debug.log "URL" ("art/" ++ String.toLower location ++ ".jpg")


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
        (List.concat [
            verbsView verb
            , invertoryView inventory
        ])

verbsView current =
    List.map
        (\( tagger, icon, label ) ->
            H.button
                [ A.type_ "button"
                , A.class "strip__verb"
                , onClick <| VerbClicked tagger
                ]
                [ H.img [ A.src ("art/ui/" ++ icon), A.width 80, A.height 80, A.alt "" ] [], text label ]
        )
        verbs

invertoryView inventory = 
    List.map
        (\(  ( id, item ) ) ->
            H.button
                [ A.type_ "button"
                , A.class "strip__item"
                , E.onClick <| InteractWith id
                ]
                [ text item.name  ]
        )
        inventory



{-| This simply uses our name/descriptions component to show the name of the entity.
-}
entityView : ( WorldModel.ID, MyEntity ) -> Html Msg
entityView ( id, { name, description } ) =
    li [ onClick <| InteractWith id, style "cursor" "pointer" ] [ text name ]


main : Program () Model Msg
main =
    Browser.sandbox
        { init = initialModel
        , view = view
        , update = update
        }
