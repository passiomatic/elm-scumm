module Test.Engine.Boot exposing (suite)

import Actor
import Dict
import Engine.Actor as EngineActor
import Engine.Boot as Boot
import Engine.Load as Load
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (Value(..))


suite : Test
suite =
    describe "Engine.Boot.attachBehaviors"
        [ test "Sheriff and Hero both end up with a zakBehavior whose _id matches, and Sheriff's verb_talkto is callable" <|
            \_ ->
                let
                    ( env, state ) =
                        I.initialWorld (Dict.union Natives.natives EngineActor.natives)

                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case Boot.attachBehaviors env state actors of
                    Ok ( newActors, newState ) ->
                        case ( Dict.get "$Hero" newActors, Dict.get "Sheriff" newActors ) of
                            ( Just hero, Just sheriff ) ->
                                Expect.all
                                    [ \_ -> hero.zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "$Hero")
                                    , \_ -> sheriff.zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "Sheriff")
                                    , \_ ->
                                        sheriff.zakBehavior
                                            |> Maybe.andThen (\v -> Load.readField newState v "verb_talkto")
                                            |> Expect.notEqual Nothing
                                    ]
                                    ()

                            _ ->
                                Expect.fail "expected both $Hero and Sheriff to survive attachBehaviors"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "an actor id in the dict but not defined by Boot.zak's source is left with zakBehavior = Nothing" <|
            \_ ->
                let
                    ( env, state ) =
                        I.initialWorld (Dict.union Natives.natives EngineActor.natives)

                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            , ( "Bear", Actor.make "Bear" "Bear" )
                            ]
                in
                case Boot.attachBehaviors env state actors of
                    Ok ( newActors, _ ) ->
                        Dict.get "Bear" newActors
                            |> Maybe.map .zakBehavior
                            |> Expect.equal (Just Nothing)

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "an actor id Boot.zak's source defines with no matching entry in the given actors dict is silently ignored" <|
            \_ ->
                let
                    ( env, state ) =
                        I.initialWorld (Dict.union Natives.natives EngineActor.natives)

                    -- Neither "$Hero" nor "Sheriff" present at all.
                    actors =
                        Dict.singleton "Note" (Actor.make "Note" "Note")
                in
                case Boot.attachBehaviors env state actors of
                    Ok ( newActors, _ ) ->
                        Expect.all
                            [ \_ -> Dict.size newActors |> Expect.equal 1
                            , \_ -> Dict.get "Note" newActors |> Maybe.map .zakBehavior |> Expect.equal (Just Nothing)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        ]
