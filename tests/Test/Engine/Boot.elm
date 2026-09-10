module Test.Engine.Boot exposing (suite)

import Actor
import Dict
import Engine.Actor as EngineActor
import Engine.Boot as Boot
import Engine.Load as Load
import Engine.Natives as Natives
import Expect
import List.Zipper as Zipper
import Room
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (Value(..))


{-| A fresh world plus a `Zipper Room` containing just a bare "Diner" room
(no matching Elm-side Zak behavior test needs the room's own other fields).
-}
freshWorld actors =
    let
        ( env, state ) =
            I.initialWorld (Dict.union Natives.natives EngineActor.natives)

        rooms =
            Zipper.singleton (Room.make "Diner")
    in
    Boot.attachBehaviors env state actors rooms


suite : Test
suite =
    describe "Engine.Boot.attachBehaviors"
        [ test "Sheriff and Hero both end up with a zakBehavior whose _id matches, and Sheriff's verb_talkto is callable" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok ( newActors, _, newState ) ->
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
        , test "an actor id in the dict but not defined by any source is left with zakBehavior = Nothing" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            , ( "Bear", Actor.make "Bear" "Bear" )
                            ]
                in
                case freshWorld actors of
                    Ok ( newActors, _, _ ) ->
                        Dict.get "Bear" newActors
                            |> Maybe.map .zakBehavior
                            |> Expect.equal (Just Nothing)

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "an actor id a source defines with no matching entry in the given actors dict is silently ignored" <|
            \_ ->
                let
                    -- Neither "$Hero" nor "Sheriff" present at all.
                    actors =
                        Dict.singleton "Note" (Actor.make "Note" "Note")
                in
                case freshWorld actors of
                    Ok ( newActors, _, _ ) ->
                        Expect.all
                            [ \_ -> Dict.size newActors |> Expect.equal 1
                            , \_ -> Dict.get "Note" newActors |> Maybe.map .zakBehavior |> Expect.equal (Just Nothing)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "the Diner room (matched by id, not by Dict ActorId) ends up with a zakBehavior whose enter field is callable" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok ( _, newRooms, newState ) ->
                        let
                            diner =
                                Zipper.current newRooms
                        in
                        case diner.zakBehavior of
                            Just dinerValue ->
                                Expect.all
                                    [ \_ -> Load.actorId newState dinerValue |> Expect.equal (Just "Diner")
                                    , \_ -> Load.readField newState dinerValue "enter" |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected the Diner room to have a zakBehavior after attachBehaviors"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "calling the Diner room's enter hook via Room.runEnter queues a say_line effect" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok ( _, newRooms, newState ) ->
                        let
                            diner =
                                Zipper.current newRooms

                            ( changes, _ ) =
                                Room.runEnter diner Actor.heroId newState
                        in
                        changes |> Expect.notEqual []

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        ]
