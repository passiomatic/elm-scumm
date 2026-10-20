module Test.Engine.Boot exposing (compileYacksSuite, suite)

import AltMath.Vector2 as Vector2
import Dict exposing (Dict)
import Engine exposing (ActorId, WorldChange(..))
import Engine.Actor as Actor exposing (Actor)
import Engine.Animation as Animation exposing (Animation, Content(..), Playback(..))
import Engine.Boot as Boot exposing (BootError)
import Engine.Rect as Rect
import Engine.Natives as Natives
import Engine.Scene as Scene
import Engine.Sound as Sound
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak exposing (Error, Problem(..), Value(..))


{-| `Engine.Boot.attachBehaviors` no longer applies the `WorldChange`s a
`.zak` boot chain queues (`CreateActor`/`ActorPlaceAtPosition`/`ActorSetHotspot`/
`ActorSetLayerVisible`/`ActorSetIgnoresWalkboxes`) itself -- that's now
`Main.elm`'s own `applyChangesHelp`'s job, the exact same function live
gameplay already uses (see `Engine.Boot`'s own doc for why the module
used to keep its own separate copy of this, and why that was a real,
already-bitten source of bugs). `Main.applyChangesHelp` isn't exposed
(`Main` only exposes `main`), so this test module keeps a small,
test-only mirror of just the subset `attachBehaviors`' own boot-time
tests actually exercise -- not a production reimplementation, just enough
to turn a `List WorldChange` back into a `Dict ActorId Actor` for
assertions.
-}
applyTestChanges : List WorldChange -> Dict ActorId Actor -> Dict ActorId Actor
applyTestChanges changes actors =
    List.foldl applyTestChange actors changes


{-| `define_actor`/`define_scene`/`define_object` are real Zak source now
(`Game/ActorHelpers.zak`/`SystemHelpers.zak`), fetched like any other
`.zak` file -- every synthetic `sources`/`testSources` dict below that
calls them needs these two entries too (via `DefineHelpersFixture`'s own
hand-synced mirror, since `elm-test` can't fetch the real files the way
`Main.elm` does), and its own synthetic `"Boot.zak"` content needs to
`include` them before `main()` runs, exactly like the real one does.
-}
defineHelperFiles : List ( String, String )
defineHelperFiles =
    [ ( "Helpers.zak", DefineHelpersFixture.helpersSource )
    , ( "Sounds.zak", DefineHelpersFixture.soundsSource )
    , ( "SoundHelpers.zak", DefineHelpersFixture.soundHelpersSource )
    , ( "ActorHelpers.zak", DefineHelpersFixture.actorHelpersSource )
    , ( "SystemHelpers.zak", DefineHelpersFixture.systemHelpersSource )
    , ( "InventoryHelpers.zak", DefineHelpersFixture.inventoryHelpersSource )
    ]


applyTestChange : WorldChange -> Dict ActorId Actor -> Dict ActorId Actor
applyTestChange change actors =
    case change of
        CreateActor id name value ->
            Dict.insert id (Actor.make id name |> Actor.setZakBehavior value) actors

        ActorPlaceAtPosition actorId sceneId pos _ ->
            Dict.update actorId (Maybe.map (\a -> { a | sceneId = Just sceneId, position = pos })) actors

        ActorPlaceAtObject actorId sceneId targetId ->
            case Dict.get targetId actors of
                Just target ->
                    let
                        use =
                            Actor.resolveUsePlace (Vector2.vec2 0 0) target
                    in
                    applyTestChange (ActorPlaceAtPosition actorId sceneId use.position (Just use.facing)) actors

                Nothing ->
                    actors

        ActorSetHotspot actorId rect ->
            Dict.update actorId (Maybe.map (Actor.setHotspot rect)) actors

        ActorSetLayerVisible actorId layer visible ->
            Dict.update actorId (Maybe.map (Actor.setLayerVisible layer visible)) actors

        ActorSetIgnoresWalkboxes actorId ignoresWalkboxes ->
            Dict.update actorId (Maybe.map (Actor.setIgnoresWalkboxes ignoresWalkboxes)) actors

        ActorSetInteractive actorId interactive ->
            Dict.update actorId (Maybe.map (Actor.setInteractive interactive)) actors

        _ ->
            actors


{-| The synthetic sources this test's own assertions need -- deliberately
NOT the real `Boot.zak`/`Diner.zak` content (now fetched at runtime, per
`Engine.Boot`'s own doc, rather than compiled in): a unit test for
`attachBehaviors`'s attach/harvest logic shouldn't depend on the real
game's actual dialogue, just on there being a `$Hero`/`Sheriff` actor and
a `Diner` scene shaped the way the assertions below expect.

Keyed by relative-to-`Game/` path, matching `Manifest.sources`' own
convention -- `"Boot.zak"` is the one `attachBehaviors` actually runs;
it `include`s `"Scenes/Diner.zak"` itself (proving both the same
cross-file "later file sees an earlier file's globals" property the
old, external `sourceUrls` list used to guarantee externally, *and*
that a subfolder file's own include call names its real path, matching
`Game/Boot.zak`'s own real `include("Scenes/Diner.zak")`), and defines
the now-required `main`.

`define_actor`/`define_scene` bind their own result into the global frame
themselves (`Engine.Natives`' own `bindGlobal`) -- matching the real
`Boot.zak`/`Diner.zak`, every actor/scene here is defined from *inside* a
function called from `main`, not via a bare top-level `let`. That's not
just style: a bare top-level `let Sheriff = define_actor(...)` would have
`let`'s own binding and `bindGlobal`'s land in the very same frame (the
global one), so the second one to run collides with the first
(`AlreadyDefined "Sheriff"`) -- nesting inside a function sidesteps that
entirely, since the function's own `let` lands in its own call frame, not
the global one.
-}
testSources : Dict String String
testSources =
    Dict.fromList
        (defineHelperFiles
            ++ [ ( "Boot.zak"
                 , """
            include("Helpers.zak")
            include("Sounds.zak")
            include("SoundHelpers.zak")
            include("ActorHelpers.zak")
            include("SystemHelpers.zak")
            include("InventoryHelpers.zak")

            let defineActors = function():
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
                return nil
            end

            include("Scenes/Diner.zak")

            let main = function():
                defineActors()
                defineDiner()
                return nil
            end
            """
                 )
               , ( "Scenes/Diner.zak"
                 , """
            let defineDiner = function():
                let Diner = define_scene("Diner", {
                    enter = function(self, from_door):
                        Actor.say_line(Sheriff, "Something smells delicious.")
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
                    }),
                    radio = define_object("radio", { initial_state = "on" })
                })
                return nil
            end
            """
                 )
               ]
        )


{-| A fresh world plus a `Zipper Scene` containing just a bare "Diner" scene
(no matching Elm-side Zak behavior test needs the scene's own other fields).
-}
freshWorld actors =
    let
        state =
            (Zak.init (Natives.natives ++ Actor.natives ++ Sound.natives ++ Boot.natives testSources) |> DefineHelpersFixture.seedScenes)

        scenes =
            Zipper.singleton (Scene.make "Diner")
    in
    Boot.attachBehaviors testSources state actors scenes


suite : Test
suite =
    describe "Engine.Boot.attachBehaviors"
        [ test "Sheriff and Hero both end up with a zakBehavior whose _id matches, and Sheriff's verb_talkto is callable" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors

                            newState =
                                result.state
                        in
                        case ( Dict.get 1000 newActors, Dict.get 1001 newActors ) of
                            ( Just hero, Just sheriff ) ->
                                Expect.all
                                    [ \_ -> hero.zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 1000)
                                    , \_ -> sheriff.zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 1001)
                                    , \_ ->
                                        sheriff.zakBehavior
                                            |> Maybe.andThen (\v -> Zak.getField "verb_talkto" v newState)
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
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            , ( 1003, Actor.make 1003 "Bear" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        applyTestChanges result.changes result.actors
                            |> Dict.get 1003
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
                        Dict.singleton 1004 (Actor.make 1004 "Note")
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors

                            newState =
                                result.state
                        in
                        Expect.all
                            [ \_ -> Dict.size newActors |> Expect.equal 3
                            , \_ -> Dict.get 1004 newActors |> Maybe.map .zakBehavior |> Expect.equal (Just Nothing)
                            , \_ -> Dict.get 1000 newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 1000)
                            , \_ -> Dict.get 1001 newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 1001)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a boot-defined actor gets a real, non-zero hotspot -- regression test for a real bug: applyBootChange originally had no ActorSetHotspot branch, silently dropping define_actor's own default set_hotspot effect at boot (only Main.elm's live applyChangesHelp handled it), so every boot-defined actor kept Actor.make's zero-size hotspot despite define_actor visibly 'setting' one" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        applyTestChanges result.changes result.actors
                            |> Dict.get 1001
                            |> Maybe.map .hotspot
                            |> Expect.notEqual (Just Rect.zero)

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a boot-defined actor's hiddenLayers matches the real hide_default_layers baseline -- proves Engine.Boot.applyBootChange actually applies ActorSetLayerVisible at boot too, not just ActorSetHotspot (the exact same class of bug just fixed for hotspots)" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        applyTestChanges result.changes result.actors
                            |> Dict.get 1001
                            |> Maybe.map .hiddenLayers
                            |> Expect.equal
                                (Just
                                    (Set.fromList
                                        [ "foil_hat", "pirate_hat", "splash", "eyes_left", "eyes_right", "head2", "head3", "head4", "head5", "head6" ]
                                    )
                                )

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "the Diner scene (matched by id, not by Dict ActorId) ends up with a zakBehavior whose enter field is callable" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            diner =
                                Zipper.current result.scenes

                            newState =
                                result.state
                        in
                        case diner.zakBehavior of
                            Just dinerValue ->
                                Expect.all
                                    [ \_ -> Engine.sceneId newState dinerValue |> Expect.equal (Just 3)
                                    , \_ -> Zak.getField "enter" dinerValue newState |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected the Diner scene to have a zakBehavior after attachBehaviors"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "calling the Diner scene's enter hook via Scene.runEnter queues a say_line effect" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            diner =
                                Zipper.current result.scenes

                            ( sayLineChanges, _ ) =
                                Scene.runEnter diner result.state
                        in
                        sayLineChanges
                            |> List.any
                                (\change ->
                                    case change of
                                        ActorSay _ "Something smells delicious." _ ->
                                            True

                                        _ ->
                                            False
                                )
                            |> Expect.equal True

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a define_object nested inside the Diner scene's own table (not a top-level let) still attaches, by recursing into the scene's fields" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            , ( 3000, Actor.make 3000 "hotDog1" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors

                            newState =
                                result.state
                        in
                        case Dict.get 3000 newActors of
                            Just hotDog1 ->
                                Expect.all
                                    [ \_ -> hotDog1.zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 3000)
                                    , \_ ->
                                        hotDog1.zakBehavior
                                            |> Maybe.andThen (\v -> Zak.getField "verb_lookat" v newState)
                                            |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected hotDog1 to survive attachBehaviors"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "an object in the scene data that the script didn't define still gets a table in its scene, with its name and ids, and can't be clicked" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            , ( 3000, Actor.make 3000 "hotDog1" )
                            , ( 3002, Actor.make 3002 "daveSpot1" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors

                            field name value =
                                Zak.getField name value result.state

                            spotTable =
                                Dict.get 3002 newActors |> Maybe.andThen .zakBehavior
                        in
                        Expect.all
                            [ \_ -> spotTable |> Maybe.andThen (Engine.actorId result.state) |> Expect.equal (Just 3002)
                            , \_ -> spotTable |> Maybe.andThen (field "_key") |> Expect.equal (Just (String "daveSpot1"))
                            , \_ -> spotTable |> Maybe.andThen (field "_scene_id") |> Expect.equal (Just (Number 3))
                            , \_ -> Dict.get 3002 newActors |> Maybe.map .interactive |> Expect.equal (Just False)
                            , \_ -> Dict.get 3000 newActors |> Maybe.map .interactive |> Expect.equal (Just True)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "a definition's initial_state sets the object's state and settles it on that animation" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            , ( 3001, Actor.make 3001 "radio" )
                            , ( 3000, Actor.make 3000 "hotDog1" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors
                        in
                        Expect.all
                            [ \_ ->
                                Dict.get 3001 newActors
                                    |> Maybe.map (\radio -> ( radio.state, radio.animation ))
                                    |> Expect.equal (Just ( Just "on", Just { name = "on", playback = Settled } ))
                            , \_ ->
                                Dict.get 3000 newActors
                                    |> Maybe.map .state
                                    |> Expect.equal (Just Nothing)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "an initial_state authored to loop keeps looping (the Diner's hot dogs), one that isn't settles, one the art lacks warns" <|
            \_ ->
                let
                    animation name loop =
                        Animation name Nothing Nothing loop (Frames []) Nothing []

                    entry name animations =
                        { name = name
                        , kind = Scene.Default
                        , position = Vector2.vec2 0 0
                        , usePosition = Nothing
                        , hotspot = Nothing
                        , useDirection = Nothing
                        , zOrder = Nothing
                        , animations = animations
                        , layer = Nothing
                        , usepos2 = Nothing
                        , usedir2 = Nothing
                        }

                    diner =
                        Scene.make "Diner"

                    scenes =
                        Zipper.singleton
                            { diner
                                | id = 3
                                , objects =
                                    [ entry "hotDog1" [ animation "state0" True ]
                                    , entry "radio" [ animation "off" False, animation "on" False ]
                                    , entry "daveSpot1" [ animation "on" False, animation "off" False ]
                                    ]
                            }

                    inDiner actor =
                        { actor | sceneId = Just 3 }

                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.make 1000 "The hero" )
                            , ( 1001, Actor.make 1001 "Sheriff" )
                            , ( 3000, Actor.make 3000 "hotDog1" |> inDiner )
                            , ( 3001, Actor.make 3001 "radio" |> inDiner )
                            , ( 3002, Actor.make 3002 "daveSpot1" |> inDiner )
                            ]

                    state =
                        Zak.init (Natives.natives ++ Actor.natives ++ Sound.natives ++ Boot.natives hotDogSources) |> DefineHelpersFixture.seedScenes

                    hotDogSources =
                        Dict.insert "Scenes/Diner.zak"
                            """
                            let defineDiner = function():
                                let Diner = define_scene("Diner", {
                                    hotDog1 = define_object("hotDog1", { initial_state = "state0" }),
                                    radio = define_object("radio", { initial_state = "on" }),
                                    daveSpot1 = define_object("daveSpot1", { initial_state = "lit" })
                                })
                                return nil
                            end
                            """
                            testSources
                in
                case Boot.attachBehaviors hotDogSources state actors scenes of
                    Ok result ->
                        Expect.all
                            [ \_ ->
                                [ 3000, 3001 ]
                                    |> List.map (\id -> Dict.get id result.actors |> Maybe.andThen .animation)
                                    |> Expect.equal
                                        [ Just { name = "state0", playback = Animation.looping }
                                        , Just { name = "on", playback = Settled }
                                        ]
                            , \_ ->
                                -- An initial_state its art has no animation for: a warning.
                                result.changes
                                    |> List.filter
                                        (\change ->
                                            case change of
                                                ScriptLog _ message ->
                                                    String.contains "daveSpot1 has no \"lit\" animation" message

                                                _ ->
                                                    False
                                        )
                                    |> List.length
                                    |> Expect.equal 1
                            ]
                            ()

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , test "create_actor + place_at together: a freshly-defined actor with no pre-existing entry at all ends up placed in a real scene, at a real position -- the real create_actor/place_at boot flow, matching Coroner's own Diner.zak/Boot.zak setup" <|
            \_ ->
                let
                    sources =
                        Dict.fromList
                            (defineHelperFiles
                                ++ [ ( "Boot.zak"
                              , """
                                include("Helpers.zak")
                                include("ActorHelpers.zak")
                                include("SystemHelpers.zak")
                                include("InventoryHelpers.zak")

                                let defineCoroner = function():
                                    let Coroner = define_actor("Coroner", { name = "Coroner" })
                                    return nil
                                end

                                let defineDiner = function():
                                    let Diner = define_scene("Diner", {})
                                    return nil
                                end

                                include("Extra.zak")

                                let main = function():
                                    defineCoroner()
                                    defineDiner()
                                    placeCoroner()
                                    return nil
                                end
                                """
                              )
                                   , ( "Extra.zak"
                              , """
                                let placeCoroner = function():
                                    Actor.place_at(Coroner, Diner, { x = 330, y = 140 })
                                    return nil
                                end
                                """
                                     )
                                   ]
                            )

                    state =
                        (Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives sources) |> DefineHelpersFixture.seedScenes)

                    scenes =
                        Zipper.singleton (Scene.make "Diner")
                in
                case Boot.attachBehaviors sources state Dict.empty scenes of
                    Ok result ->
                        let
                            newActors =
                                applyTestChanges result.changes result.actors

                            newState =
                                result.state
                        in
                        case Dict.get 1000 newActors of
                            Just coroner ->
                                Expect.all
                                    [ \_ -> coroner.zakBehavior |> Maybe.andThen (Engine.actorId newState) |> Expect.equal (Just 1000)
                                    , \_ -> coroner.sceneId |> Expect.equal (Just 3)
                                    , \_ -> coroner.position |> Expect.equal (Vector2.vec2 330 140)
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected Coroner to have been created by define_actor's own create_actor effect"

                    Err err ->
                        Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
        , describe "include/main -- the load model that replaced the old, order-sensitive sourceUrls list" <|
            [ test "every game native resolves: a world built with the same natives as Main.initPlaying queues no log, so no native expression is broken" <|
                \_ ->
                    Zak.init (Natives.natives ++ Actor.natives ++ Scene.natives ++ Boot.natives testSources)
                        |> Zak.takeEffects
                        |> Tuple.first
                        |> Expect.equal []
            , test "main() is required: a Boot.zak with no main fails the same way any undefined name would, not a silent no-op (matches the real reference architecture -- SystemHelpers.dinky's own _main() is just a bare main() call, no special-cased diagnostic)" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak" "let x = 1"

                        state =
                            (Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives sources) |> DefineHelpersFixture.seedScenes)

                        scenes =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources state Dict.empty scenes of
                        Err (Boot.ScriptError error) ->
                            Zak.errorProblem error |> Expect.equal (UndefinedName "main")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping UndefinedName \"main\", got: " ++ Debug.toString other)
            , test "bootFile itself missing from the fetched map fails with BootFileNotFound, not a crash" <|
                \_ ->
                    let
                        state =
                            (Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives Dict.empty) |> DefineHelpersFixture.seedScenes)

                        scenes =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    Boot.attachBehaviors Dict.empty state Dict.empty scenes
                        |> Expect.equal (Err Boot.BootFileNotFound)
            , test "including a path with no matching entry in the fetched map is a real IncludeNotFound, not a silent no-op" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                include("Nonexistent.zak")
                                let main = function(): return nil end
                                """

                        state =
                            (Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives sources) |> DefineHelpersFixture.seedScenes)

                        scenes =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources state Dict.empty scenes of
                        Err (Boot.ScriptError error) ->
                            Zak.errorProblem error |> Expect.equal (IncludeNotFound "Nonexistent.zak")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping IncludeNotFound, got: " ++ Debug.toString other)
            , test "main() runs as a thread the game owns: it can wait, and what it queues before waiting is boot's" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                let main = function():
                                    Debug.log("before")
                                    Thread.wait_for(1)
                                    Debug.log("after")
                                    return nil
                                end
                                """

                        state =
                            Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives sources) |> DefineHelpersFixture.seedScenes

                        logged change =
                            case change of
                                ScriptLog _ message ->
                                    Just message

                                _ ->
                                    Nothing
                    in
                    case Boot.attachBehaviors sources state Dict.empty (Zipper.singleton (Scene.make "Diner")) of
                        Ok result ->
                            ( List.filterMap logged result.changes, Zak.hasThreads Engine.gameThreadsOwner result.state )
                                |> Expect.equal ( [ "before" ], True )

                        Err error ->
                            Expect.fail ("expected boot to succeed, got: " ++ Debug.toString error)
            , test "main() is really called, and its own effects are applied through the same boot pipeline as everything include(...)d" <|
                \_ ->
                    let
                        sources =
                            Dict.fromList
                                (defineHelperFiles
                                    ++ [ ( "Boot.zak"
                                         , """
                                include("Helpers.zak")
                                include("ActorHelpers.zak")
                                include("SystemHelpers.zak")
                                include("InventoryHelpers.zak")

                                let main = function():
                                    let extra = define_actor("Extra", {})
                                    return nil
                                end
                                """
                                         )
                                       ]
                                )

                        state =
                            (Zak.init (Natives.natives ++ Actor.natives ++ Boot.natives sources) |> DefineHelpersFixture.seedScenes)

                        scenes =
                            Zipper.singleton (Scene.make "Diner")
                    in
                    case Boot.attachBehaviors sources state Dict.empty scenes of
                        Ok result ->
                            applyTestChanges result.changes result.actors
                                |> Dict.get 1000
                                |> Maybe.andThen .zakBehavior
                                |> Maybe.andThen (Engine.actorId result.state)
                                |> Expect.equal (Just 1000)

                        Err err ->
                            Expect.fail ("attachBehaviors failed: " ++ Debug.toString err)
            ]
        ]


compileYacksSuite : Test
compileYacksSuite =
    describe "Engine.Boot.compileYacks"
        [ test "a .yack becomes the Zak that adds it to `Yacks`, under its file's name; a .zak stays as it is" <|
            \_ ->
                Boot.compileYacks (Dict.fromList [ ( "Boot.zak", "main()" ), ( "Yacks/Willie.yack", "=== start ===\nWillie: \"Hi.\"\n" ) ])
                    |> Result.map (Dict.map (\_ source -> String.left 29 source))
                    |> Expect.equal (Ok (Dict.fromList [ ( "Boot.zak", "main()" ), ( "Yacks/Willie.yack", "Table.set(Yacks, \"Willie\", { " ) ]))
        , test "the compiled conversation runs as Zak, and a script reads it as `Yacks.Willie`" <|
            \_ ->
                Boot.compileYacks (Dict.fromList [ ( "Yacks/Willie.yack", "=== start ===\nWillie: \"Hi.\"\n" ) ])
                    |> Result.toMaybe
                    |> Maybe.andThen (Dict.get "Yacks/Willie.yack")
                    |> Maybe.andThen
                        (\source ->
                            Zak.run "const Yacks = {}" (Zak.init [])
                                |> Result.andThen (\( _, world ) -> Zak.run source world)
                                |> Result.andThen (\( _, world ) -> Zak.run "return Yacks.Willie.name" world)
                                |> Result.toMaybe
                                |> Maybe.map Tuple.first
                        )
                    |> Expect.equal (Just (String "Willie"))
        , test "a .yack with mistakes fails, naming the file and the line" <|
            \_ ->
                Boot.compileYacks (Dict.fromList [ ( "Yacks/Willie.yack", "=== start ===\n-> nowhere\n" ) ])
                    |> Expect.equal (Err "Yacks/Willie.yack:\n\nYack error at line 2:\n\n    -> nowhere\n\nThere's no label named `nowhere`.")
        ]
