module Test.Engine.Boot exposing (suite)

import Dict
import Engine.Actor as Actor
import Engine.Boot as Boot
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene
import Expect
import List.Zipper as Zipper
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (Value(..))


{-| The synthetic sources this test's own assertions need -- deliberately
NOT the real `Boot.zak`/`Diner.zak` content (now fetched at runtime, per
`Engine.Boot`'s own doc, rather than compiled in): a unit test for
`attachBehaviors`'s attach/harvest logic shouldn't depend on the real
game's actual dialogue, just on there being a `$Hero`/`Sheriff` actor and
a `Diner` scene shaped the way the assertions below expect.
-}
testSources : List String
testSources =
    [ """
    let Hero = define_actor("$Hero", {})

    let Sheriff = define_actor("Sheriff", {
        verb_talkto = function(self):
            Thread.start(function():
                Actor.say_line("Busy day, uh?", Hero)
                Thread.wait_for(1.4)
                Actor.say_line("Get lost. We don't like strangers here.", self)
            end)
            return nil
        end
    })
    """
    , """
    let Diner = define_scene("Diner", {
        enter = function(self, from_door):
            Actor.say_line("Something smells delicious.", Hero)
            return nil
        end,
        exit = function(self):
            return nil
        end,
        hotDog1 = define_object("hotDog1", {
            verb_lookat = function(self):
                Actor.say_line("It's a hot dog.", Hero)
                return nil
            end
        })
    })
    """
    ]


{-| A fresh world plus a `Zipper Scene` containing just a bare "Diner" scene
(no matching Elm-side Zak behavior test needs the scene's own other fields).
-}
freshWorld actors =
    let
        ( env, state ) =
            I.initialWorld (Dict.union Natives.natives Actor.natives)

        rooms =
            Zipper.singleton (Scene.make "Diner")
    in
    Boot.attachBehaviors testSources env state actors rooms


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
        , test "calling the Diner room's enter hook via Scene.runEnter queues a say_line effect" <|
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
                                Scene.runEnter diner Actor.heroId newState
                        in
                        changes |> Expect.notEqual []

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a define_object nested inside the Diner scene's own table (not a top-level let) still attaches, by recursing into the scene's fields" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            , ( "hotDog1", Actor.make "hotDog1" "hotDog1" )
                            ]
                in
                case freshWorld actors of
                    Ok ( newActors, _, newState ) ->
                        case Dict.get "hotDog1" newActors of
                            Just hotDog1 ->
                                Expect.all
                                    [ \_ -> hotDog1.zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "hotDog1")
                                    , \_ ->
                                        hotDog1.zakBehavior
                                            |> Maybe.andThen (\v -> Load.readField newState v "verb_lookat")
                                            |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected hotDog1 to survive attachBehaviors"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        ]
