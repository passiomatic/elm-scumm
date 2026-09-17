module Test.Engine.Boot exposing (suite)

import AltMath.Vector2 as Vector2
import Dict exposing (Dict)
import Engine.Actor as Actor
import Engine.Boot as Boot exposing (BootError(..))
import Engine.Geometry as Geometry
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime as Runtime exposing (RuntimeError(..), Value(..))


{-| The synthetic sources this test's own assertions need -- deliberately
NOT the real `Boot.zak`/`Diner.zak` content (now fetched at runtime, per
`Engine.Boot`'s own doc, rather than compiled in): a unit test for
`attachBehaviors`'s attach/harvest logic shouldn't depend on the real
game's actual dialogue, just on there being a `$Hero`/`Sheriff` actor and
a `Diner` scene shaped the way the assertions below expect.

Keyed by short name, matching `Engine.Boot.sourceFiles`' own convention --
`"Boot.zak"` is the one `attachBehaviors` actually runs; it `import`s
`"Diner.zak"` itself (proving the same cross-file "later file sees an
earlier file's globals" property the old, external `sourceUrls` list
used to guarantee externally), and defines the now-required `main`.
-}
testSources : Dict String String
testSources =
    Dict.fromList
        [ ( "Boot.zak"
          , """
            let Hero = define_actor("$Hero", {})

            let Sheriff = define_actor("Sheriff", {
                verb_talkto = function(self):
                    Thread.start(function():
                        Actor.say_line(Hero, "Busy day, uh?")
                        Thread.wait_for(1.4)
                        Actor.say_line(self, "Get lost. We don't like strangers here.")
                    end)
                    return nil
                end
            })

            import("Diner.zak")

            let main = function(): return nil end
            """
          )
        , ( "Diner.zak"
          , """
            let Diner = define_scene("Diner", {
                enter = function(self, from_door):
                    Actor.say_line(Hero, "Something smells delicious.")
                    return nil
                end,
                exit = function(self):
                    return nil
                end,
                hotDog1 = define_object("hotDog1", {
                    verb_lookat = function(self):
                        Actor.say_line(Hero, "It's a hot dog.")
                        return nil
                    end
                })
            })
            """
          )
        ]


{-| A fresh world plus a `Zipper Scene` containing just a bare "Diner" scene
(no matching Elm-side Zak behavior test needs the scene's own other fields).
-}
freshWorld actors =
    let
        ( env, state ) =
            I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives testSources)))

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
        , test "define_actor genuinely creates a real actor even with no matching entry in the given actors dict -- create_actor, not a match-by-id-only mechanism" <|
            \_ ->
                let
                    -- Neither "$Hero" nor "Sheriff" present beforehand -- both are
                    -- still defined by testSources' own define_actor calls, so
                    -- Engine.Natives.defineActor's create_actor effect (drained and
                    -- applied by this module's own applyBootChange) creates them
                    -- regardless, exactly as it would for the real game's own
                    -- Boot.zak/Diner.zak (see this module's own doc).
                    actors =
                        Dict.singleton "Note" (Actor.make "Note" "Note")
                in
                case freshWorld actors of
                    Ok ( newActors, _, newState ) ->
                        Expect.all
                            [ \_ -> Dict.size newActors |> Expect.equal 3
                            , \_ -> Dict.get "Note" newActors |> Maybe.map .zakBehavior |> Expect.equal (Just Nothing)
                            , \_ -> Dict.get "$Hero" newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "$Hero")
                            , \_ -> Dict.get "Sheriff" newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "Sheriff")
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a boot-defined actor gets a real, non-zero hotspot -- regression test for a real bug: applyBootChange originally had no ActorSetHotspot branch, silently dropping define_actor's own default set_hotspot effect at boot (only Main.elm's live applyChangesHelp handled it), so every boot-defined actor kept Actor.make's zero-size hotspot despite define_actor visibly 'setting' one" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok ( newActors, _, _ ) ->
                        Dict.get "Sheriff" newActors
                            |> Maybe.map .hotspot
                            |> Expect.notEqual (Just Geometry.rectZero)

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a boot-defined actor's hiddenLayers matches the real hide_default_layers baseline -- proves Engine.Boot.applyBootChange actually applies ActorSetLayerVisible at boot too, not just ActorSetHotspot (the exact same class of bug just fixed for hotspots)" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( "$Hero", Actor.make "$Hero" "The hero" )
                            , ( "Sheriff", Actor.make "Sheriff" "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok ( newActors, _, _ ) ->
                        Dict.get "Sheriff" newActors
                            |> Maybe.map .hiddenLayers
                            |> Expect.equal
                                (Just
                                    (Set.fromList
                                        [ "foil_hat", "pirate_hat", "splash", "eyes_left", "eyes_right", "head2", "head3", "head4", "head5", "head6" ]
                                    )
                                )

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
        , test "create_actor + actor_at together: a freshly-defined actor with no pre-existing entry at all ends up placed in a real room, at a real position -- the real create_actor/actor_at boot flow, matching Coroner's own Diner.zak/Boot.zak setup" <|
            \_ ->
                let
                    sources =
                        Dict.fromList
                            [ ( "Boot.zak"
                              , """
                                let Coroner = define_actor("Coroner", { name = "Coroner" })
                                let Diner = define_scene("Diner", {})

                                import("Extra.zak")

                                let main = function(): return nil end
                                """
                              )
                            , ( "Extra.zak"
                              , """
                                Actor.actor_at(Coroner, Diner, { x = 330, y = 140 })
                                """
                              )
                            ]

                    ( env, state ) =
                        I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives sources)))

                    rooms =
                        Zipper.singleton (Scene.make "Diner")
                in
                case Boot.attachBehaviors sources env state Dict.empty rooms of
                    Ok ( newActors, _, newState ) ->
                        case Dict.get "Coroner" newActors of
                            Just coroner ->
                                Expect.all
                                    [ \_ -> coroner.zakBehavior |> Maybe.andThen (Load.actorId newState) |> Expect.equal (Just "Coroner")
                                    , \_ -> coroner.roomId |> Expect.equal (Just "Diner")
                                    , \_ -> coroner.position |> Expect.equal (Vector2.vec2 330 140)
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected Coroner to have been created by define_actor's own create_actor effect"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , describe "import/main -- the load model that replaced the old, order-sensitive sourceUrls list" <|
            [ test "main() is required: a Boot.zak with no main fails the same way any undefined name would, not a silent no-op (matches the real reference architecture -- SystemHelpers.dinky's own _main() is just a bare main() call, no special-cased diagnostic)" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak" "let x = 1"

                        ( env, state ) =
                            I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives sources)))

                        rooms =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources env state Dict.empty rooms of
                        Err (ScriptError (I.RuntimeError runtimeError)) ->
                            Runtime.dropPosition runtimeError |> Expect.equal (UndefinedName "main")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping UndefinedName \"main\", got: " ++ Debug.toString other)
            , test "bootFile itself missing from the fetched map fails with BootFileNotFound, not a crash" <|
                \_ ->
                    let
                        ( env, state ) =
                            I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives Dict.empty)))

                        rooms =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    Boot.attachBehaviors Dict.empty env state Dict.empty rooms
                        |> Expect.equal (Err BootFileNotFound)
            , test "importing a path with no matching entry in the fetched map is a real ImportNotFound, not a silent no-op" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                import("Nonexistent.zak")
                                let main = function(): return nil end
                                """

                        ( env, state ) =
                            I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives sources)))

                        rooms =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources env state Dict.empty rooms of
                        Err (ScriptError (I.RuntimeError runtimeError)) ->
                            Runtime.dropPosition runtimeError |> Expect.equal (ImportNotFound "Nonexistent.zak")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping ImportNotFound, got: " ++ Debug.toString other)
            , test "main() is really called, and its own effects are applied through the same boot pipeline as everything import(...)ed" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                let main = function():
                                    let extra = define_actor("Extra", {})
                                    return nil
                                end
                                """

                        ( env, state ) =
                            I.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives sources)))

                        rooms =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources env state Dict.empty rooms of
                        Ok ( newActors, _, newState ) ->
                            Dict.get "Extra" newActors
                                |> Maybe.andThen .zakBehavior
                                |> Maybe.andThen (Load.actorId newState)
                                |> Expect.equal (Just "Extra")

                        Err err ->
                            Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
            ]
        ]
