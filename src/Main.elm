module Main exposing (main)

import Browser
import Dict exposing (Dict)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events as E exposing (onClick)
import NarrativeEngine.Core.Rules as Rules
import NarrativeEngine.Core.WorldModel as WorldModel exposing (ChangeEntity(..), ChangeWorld(..), WorldModel)
import NarrativeEngine.Debug as Debug
import NarrativeEngine.Syntax.EntityParser as EntityParser
import NarrativeEngine.Syntax.Helpers as Helpers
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
    , debugState : Debug.State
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
    , debugState = Debug.init
    }


{-| We only track a single message - interacting with an entity. But you could have
other messages as well if desired.
-}
type Msg
    = InteractWith WorldModel.ID
    | VerbClicked Verb
    | DebugSeachWorldModel String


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
                                -- debug =
                                --     Debug.log "Matched rule: " ruleID

                                newDebugState =
                                    (Debug.setLastMatchedRuleId ruleID >> Debug.setLastInteractionId entityID) model.debugState
                            in
                            { model
                                -- Make a Result again
                                | worldModel = Ok <| WorldModel.applyChanges changes entityID worldModel
                                , debugState = newDebugState
                                , story = narrative
                            }

                        Nothing ->
                            let
                                newDebugState =
                                    (Debug.setLastMatchedRuleId "**No matching rule**" >> Debug.setLastInteractionId entityID) model.debugState
                            in
                            { model
                                | story = getDescription entityID worldModel
                                , debugState = newDebugState
                            }

                ( _, _ ) ->
                    model

        VerbClicked newVerb ->
            case model.worldModel of
                Ok worldModel ->
                    let
                        changes =
                            [ Update "PLAYER"
                                [ RemoveTag <| verbTag model.verb
                                , AddTag <| verbTag newVerb
                                ]
                            ]
                    in
                    { model
                        | worldModel = Ok <| WorldModel.applyChanges changes "PLAYER" worldModel
                        , verb = newVerb
                    }

                Err _ ->
                    model

        DebugSeachWorldModel text ->
            let
                newDebugState =
                    Debug.updateSearch text model.debugState
            in
            { model | debugState = newDebugState }
        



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


view model =
    case model.worldModel of
        Ok world ->
            playingView model.story model.verb world model.debugState

        Err parseErrors ->
            Helpers.parseErrorsView parseErrors


{-| You can build your view how ever you want, querying the world model as needed.
Here we just build a very simple example.
-}
playingView : String -> Verb -> WorldModel (DescriptionComponent {}) -> Debug.State -> Html Msg
playingView story verb worldModel debugState =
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
    div [ A.class "" ]
        [ h1 [] [ text <| "" ++ getName currentLocation worldModel ]
        , p [] [ text <| getDescription currentLocation worldModel ]
        , H.div [ A.class "location" ]
            [ H.div [ A.class "location__notice" ]
                [ text story ]
            , img [ A.class "location__artwork", A.src (locationArtworkUrl currentLocation), A.alt "" ] []
            , stripView verb inventory
            ]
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
        , H.div [ A.class "narrative-debug-bar"] [ Debug.debugBar DebugSeachWorldModel worldModel debugState ]
        ]


locationArtworkUrl location =
    "art/" ++ String.toLower location ++ ".jpg"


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
                [ H.img [ A.src ("art/ui/" ++ icon), A.width 80, A.height 80, A.alt "" ] [], text label ]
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
                [ text item.name ]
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
