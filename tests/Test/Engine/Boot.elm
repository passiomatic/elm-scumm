module Test.Engine.Boot exposing (suite)

import AltMath.Vector2 as Vector2
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Animation as Animation exposing (Animation, Content(..), Playback(..))
import Engine.Boot as Boot exposing (BootError)
import Engine.Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Rect as Rect
import Engine.Scene as Scene exposing (Scene)
import Engine.Sound as Sound
import Expect
import List.Zipper as Zipper exposing (Zipper)
import Set
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines)
import Zak exposing (Error, Problem(..), Value(..), World)


{-| `define_actor`/`define_scene`/`define_object` are real Zak source now
(`Shared/ActorHelpers.zak`/`SystemHelpers.zak`), fetched like any other
`.zak` file -- every synthetic `sources`/`testSources` dict below that
calls them needs these two entries too (via `DefineHelpersFixture`'s own
hand-synced mirror, since `elm-test` can't fetch the real files the way
`Main.elm` does), and its own synthetic `"Boot.zak"` content needs to
`include` them before `boot()` runs, exactly like the real one does.
-}
defineHelperFiles : List ( String, String )
defineHelperFiles =
    [ ( "Shared/Helpers.zak", DefineHelpersFixture.helpersSource )
    , ( "Sounds.zak", DefineHelpersFixture.soundsSource )
    , ( "Shared/SoundHelpers.zak", DefineHelpersFixture.soundHelpersSource )
    , ( "Shared/ActorHelpers.zak", DefineHelpersFixture.actorHelpersSource )
    , ( "Verbs.zak", DefineHelpersFixture.verbsSource )
    , ( "Shared/VerbHelpers.zak", DefineHelpersFixture.verbHelpersSource )
    , ( "Shared/SystemHelpers.zak", DefineHelpersFixture.systemHelpersSource )
    , ( "Shared/DoorHelpers.zak", DefineHelpersFixture.doorHelpersSource )
    , ( "Shared/YackHelpers.zak", DefineHelpersFixture.yackHelpersSource )
    , ( "Shared/IdleHelpers.zak", DefineHelpersFixture.idleHelpersSource )
    , ( "Shared/InventoryHelpers.zak", DefineHelpersFixture.inventoryHelpersSource )
    ]


{-| The synthetic sources this test's own assertions need -- deliberately
NOT the real `Boot.zak`/`Diner.zak` content (now fetched at runtime, per
`Engine.Boot`'s own doc, rather than compiled in): a unit test for
booting shouldn't depend on the real
game's actual dialogue, just on there being a `$Hero`/`Sheriff` actor and
a `Diner` scene shaped the way the assertions below expect.

Keyed by relative-to-`Delores/` path, matching `Manifest.sources`' own
convention -- `"Boot.zak"` is the one `Boot.run` actually runs;
it `include`s `"Scenes/Diner.zak"` itself (proving both the same
cross-file "later file sees an earlier file's globals" property the
old, external `sourceUrls` list used to guarantee externally, _and_
that a subfolder file's own include call names its real path, matching
`Delores/Boot.zak`'s own real `include("Scenes/Diner.zak")`), and defines
the now-required `boot`.

`define_actor`/`define_scene` bind their own result into the global frame
themselves (`_create_actor`, `_register_global`) -- matching the real
`Boot.zak`/`Diner.zak`, every actor/scene here is defined from _inside_ a
function called from `boot`, not via a bare top-level `let`. That's not
just style: a bare top-level `let Sheriff = define_actor(...)` would have
`let`'s own binding and `_create_actor`'s land in the very same frame (the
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
            include("Shared/Helpers.zak")
            include("Sounds.zak")
            include("Shared/SoundHelpers.zak")
            include("Shared/ActorHelpers.zak")
            include("Verbs.zak")
            include("Shared/VerbHelpers.zak")
            include("Shared/SystemHelpers.zak")
            include("Shared/DoorHelpers.zak")
            include("Shared/YackHelpers.zak")
            include("Shared/IdleHelpers.zak")
            include("Shared/InventoryHelpers.zak")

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

            let boot = function():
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


{-| Boots `testSources` in a fresh world whose game has `actors` and just a
bare "Diner" scene (no matching Elm-side Zak behavior test needs the
scene's own other fields).
-}
freshWorld actors =
    let
        state =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives ++ Boot.natives testSources)
    in
    bootInto testSources actors dinerScenes state


{-| The test game's scenes (`DefineHelpersFixture.testGame`), the player
in the Diner.
-}
dinerScenes : Zipper Scene
dinerScenes =
    Scene.find 3 DefineHelpersFixture.testGame.scenes
        |> Maybe.withDefault DefineHelpersFixture.testGame.scenes


{-| `Boot.run` on `world`, its game holding `actors` (over the scene
data's objects, `DefineHelpersFixture.testGame`) and `scenes` first: the
lines boot logged, and the actors, scenes and world after it.
-}
bootInto : Dict String String -> Dict ActorId Actor -> Zipper Scene -> World Game -> Result BootError { logs : List String, actors : Dict ActorId Actor, scenes : Zipper Scene, state : World Game }
bootInto sources actors scenes world =
    world
        |> Zak.updateGame (\g -> { g | actors = Dict.union actors g.actors, scenes = scenes })
        |> Boot.run sources
        |> Result.map
            (\booted ->
                { logs = logsOf booted
                , actors = (Zak.game booted).actors
                , scenes = (Zak.game booted).scenes
                , state = booted
                }
            )


{-| What `world` logged, in order.
-}
logsOf : World Game -> List String
logsOf world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Zak.Log _ message ->
                        Just message

                    Zak.Effect _ _ ->
                        Nothing
            )


suite : Test
suite =
    describe "Engine.Boot.run"
        [ test "Sheriff and Hero both end up with a zakBehavior whose _id matches, and Sheriff's verb_talkto is callable" <|
            \_ ->
                let
                    actors =
                        Dict.empty
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                result.actors

                            newState =
                                result.state
                        in
                        case ( Dict.get 1000 newActors, Dict.get 1001 newActors ) of
                            ( Just hero, Just sheriff ) ->
                                Expect.all
                                    [ \_ -> hero.zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 1000)
                                    , \_ -> sheriff.zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 1001)
                                    , \_ ->
                                        sheriff.zakBehavior
                                            |> Maybe.andThen (\v -> Zak.getField "verb_talkto" v newState)
                                            |> Expect.notEqual Nothing
                                    ]
                                    ()

                            _ ->
                                Expect.fail "expected both $Hero and Sheriff to survive the boot"

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "an actor the game has but no source defines is left with zakBehavior = Nothing" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 3999, Actor.make Actor.objectKind 3999 "bear" )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        result.actors
                            |> Dict.get 3999
                            |> Maybe.map .zakBehavior
                            |> Expect.equal (Just Nothing)

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "define_actor puts a new character in the game, with its table, the moment it's defined" <|
            \_ ->
                let
                    -- Neither "$Hero" nor "Sheriff" present beforehand --
                    -- testSources' own define_actor calls create both
                    -- (`_create_actor`), exactly as they do for the real
                    -- game's own Boot.zak/Diner.zak.
                    actors =
                        Dict.singleton 3998 (Actor.make Actor.objectKind 3998 "note")
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                result.actors

                            newState =
                                result.state
                        in
                        Expect.all
                            [ \_ -> Dict.values newActors |> List.filter Actor.isCharacter |> List.map .id |> Expect.equal [ 1000, 1001 ]
                            , \_ -> Dict.get 3998 newActors |> Maybe.map .zakBehavior |> Expect.equal (Just Nothing)
                            , \_ -> Dict.get 1000 newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 1000)
                            , \_ -> Dict.get 1001 newActors |> Maybe.andThen .zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 1001)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "a boot-defined actor gets a real, non-zero hotspot -- regression test for a real bug: applyBootChange originally had no ActorSetHotspot branch, silently dropping define_actor's own default set_hotspot effect at boot (only Main.elm's live applyChangesHelp handled it), so every boot-defined actor kept Actor.make's zero-size hotspot despite define_actor visibly 'setting' one" <|
            \_ ->
                let
                    actors =
                        Dict.empty
                in
                case freshWorld actors of
                    Ok result ->
                        result.actors
                            |> Dict.get 1001
                            |> Maybe.andThen Actor.target
                            |> Maybe.map .hotspot
                            |> Expect.notEqual (Just Rect.zero)

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "a boot-defined actor's hiddenLayers matches the real hide_default_layers baseline -- proves Engine.Boot.applyBootChange actually applies ActorSetLayerVisible at boot too, not just ActorSetHotspot (the exact same class of bug just fixed for hotspots)" <|
            \_ ->
                let
                    actors =
                        Dict.empty
                in
                case freshWorld actors of
                    Ok result ->
                        result.actors
                            |> Dict.get 1001
                            |> Maybe.andThen Actor.character
                            |> Maybe.map .hiddenLayers
                            |> Expect.equal
                                (Just
                                    (Set.fromList
                                        [ "foil_hat", "pirate_hat", "splash", "blink", "eyes_left", "eyes_right", "head2", "head3", "head4", "head5", "head6" ]
                                    )
                                )

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "the Diner scene (matched by id, not by Dict ActorId) ends up with a zakBehavior whose enter field is callable" <|
            \_ ->
                let
                    actors =
                        Dict.empty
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
                                    [ \_ -> Scene.idOf newState dinerValue |> Expect.equal (Just 3)
                                    , \_ -> Zak.getField "enter" dinerValue newState |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected the Diner scene to have a zakBehavior after the boot"

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "calling the Diner scene's enter hook via Scene.runEnter makes the Sheriff talk" <|
            \_ ->
                let
                    actors =
                        Dict.empty
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            diner =
                                Zipper.current result.scenes

                            entered =
                                Scene.runEnter diner result.state
                        in
                        lines entered
                            |> Expect.equal [ ( 1001, "Something smells delicious." ) ]

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "a define_object nested inside the Diner scene's own table (not a top-level let) still attaches, by recursing into the scene's fields" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 3000, Actor.make Actor.objectKind 3000 "hotDog1" |> Actor.setScene 3 )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                result.actors

                            newState =
                                result.state
                        in
                        case Dict.get 3000 newActors of
                            Just hotDog1 ->
                                Expect.all
                                    [ \_ -> hotDog1.zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 3000)
                                    , \_ ->
                                        hotDog1.zakBehavior
                                            |> Maybe.andThen (\v -> Zak.getField "verb_lookat" v newState)
                                            |> Expect.notEqual Nothing
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected hotDog1 to survive the boot"

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "an object in the scene data that the script didn't define still gets a table in its scene, with its name and ids, and can't be clicked" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 3000, Actor.make Actor.objectKind 3000 "hotDog1" |> Actor.setScene 3 )
                            , ( 3002, Actor.make Actor.objectKind 3002 "daveSpot1" |> Actor.setScene 3 )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                result.actors

                            field name value =
                                Zak.getField name value result.state

                            spotTable =
                                Dict.get 3002 newActors |> Maybe.andThen .zakBehavior
                        in
                        Expect.all
                            [ \_ -> spotTable |> Maybe.andThen (Actor.idOf result.state) |> Expect.equal (Just 3002)
                            , \_ -> spotTable |> Maybe.andThen (field "_key") |> Expect.equal (Just (String "daveSpot1"))
                            , \_ -> spotTable |> Maybe.andThen (field "_scene_id") |> Expect.equal (Just (Number 3))
                            , \_ -> Dict.get 3002 newActors |> Maybe.map Actor.isInteractive |> Expect.equal (Just False)
                            , \_ -> Dict.get 3000 newActors |> Maybe.map Actor.isInteractive |> Expect.equal (Just True)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "a definition's initial_state sets the object's state and settles it on that animation" <|
            \_ ->
                let
                    actors =
                        Dict.fromList
                            [ ( 3001, Actor.make Actor.objectKind 3001 "radio" |> Actor.setScene 3 )
                            , ( 3000, Actor.make Actor.objectKind 3000 "hotDog1" |> Actor.setScene 3 )
                            ]
                in
                case freshWorld actors of
                    Ok result ->
                        let
                            newActors =
                                result.actors
                        in
                        Expect.all
                            [ \_ ->
                                Dict.get 3001 newActors
                                    |> Maybe.map (\radio -> ( Actor.state radio, Actor.appearance radio |> Maybe.andThen .animation ))
                                    |> Expect.equal (Just ( Just "on", Just { name = "on", playback = Settled } ))
                            , \_ ->
                                Dict.get 3000 newActors
                                    |> Maybe.map Actor.state
                                    |> Expect.equal (Just Nothing)
                            ]
                            ()

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "an initial_state authored to loop keeps looping (the Diner's hot dogs), one that isn't settles, one the art lacks warns, and one on a trigger warns" <|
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
                        }

                    diner =
                        Scene.make "Diner"

                    trigger =
                        entry "gasOffTrigger" []

                    dinerWithObjects =
                        { diner
                            | id = 3
                            , objects =
                                [ entry "hotDog1" [ animation "state0" True ]
                                , entry "radio" [ animation "off" False, animation "on" False ]
                                , entry "daveSpot1" [ animation "on" False, animation "off" False ]
                                , { trigger | kind = Scene.Trigger }
                                ]
                        }

                    scenes =
                        Zipper.singleton dinerWithObjects

                    -- 3000 to 3003, as the game builds them.
                    actors =
                        dinerWithObjects.objects
                            |> List.indexedMap (\index object -> Actor.sceneObject (3000 + index) dinerWithObjects object)
                            |> List.map (\actor -> ( actor.id, actor ))
                            |> Dict.fromList

                    state =
                        Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives ++ Boot.natives hotDogSources)

                    hotDogSources =
                        Dict.insert "Scenes/Diner.zak"
                            """
                            let defineDiner = function():
                                let Diner = define_scene("Diner", {
                                    hotDog1 = define_object("hotDog1", { initial_state = "state0" }),
                                    radio = define_object("radio", { initial_state = "on" }),
                                    daveSpot1 = define_object("daveSpot1", { initial_state = "lit" }),
                                    gasOffTrigger = define_object("gasOffTrigger", { initial_state = "on" })
                                })
                                return nil
                            end
                            """
                            testSources
                in
                case bootInto hotDogSources actors scenes state of
                    Ok result ->
                        Expect.all
                            [ \_ ->
                                [ 3000, 3001 ]
                                    |> List.map (\id -> Dict.get id result.actors |> Maybe.andThen Actor.appearance |> Maybe.andThen .animation)
                                    |> Expect.equal
                                        [ Just { name = "state0", playback = Animation.looping }
                                        , Just { name = "on", playback = Settled }
                                        ]
                            , \_ ->
                                -- An initial_state its art has no animation for: a warning.
                                result.logs
                                    |> List.filter (String.contains "daveSpot1 has no \"lit\" animation")
                                    |> List.length
                                    |> Expect.equal 1
                            , \_ ->
                                -- A trigger has no state: a warning, and none set.
                                ( result.logs |> List.filter (String.contains "initial_state: gasOffTrigger has no state") |> List.length
                                , Dict.get 3003 result.actors |> Maybe.andThen Actor.state
                                )
                                    |> Expect.equal ( 1, Nothing )
                            ]
                            ()

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , test "create_actor + place_at together: a freshly-defined actor with no pre-existing entry at all ends up placed in a real scene, at a real position -- the real create_actor/place_at boot flow, matching Coroner's own Diner.zak/Boot.zak setup" <|
            \_ ->
                let
                    sources =
                        Dict.fromList
                            (defineHelperFiles
                                ++ [ ( "Boot.zak"
                                     , """
                                include("Shared/Helpers.zak")
                                include("Shared/ActorHelpers.zak")
                                include("Verbs.zak")
                                include("Shared/VerbHelpers.zak")
                                include("Shared/SystemHelpers.zak")
                                include("Shared/DoorHelpers.zak")
                                include("Shared/YackHelpers.zak")
                                include("Shared/IdleHelpers.zak")
                                include("Shared/InventoryHelpers.zak")

                                let defineCoroner = function():
                                    let Coroner = define_actor("Coroner", { name = "Coroner" })
                                    return nil
                                end

                                let defineDiner = function():
                                    let Diner = define_scene("Diner", {})
                                    return nil
                                end

                                include("Extra.zak")

                                let boot = function():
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
                        Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)

                    scenes =
                        dinerScenes
                in
                case bootInto sources Dict.empty scenes state of
                    Ok result ->
                        let
                            newActors =
                                result.actors

                            newState =
                                result.state
                        in
                        case Dict.get 1000 newActors of
                            Just coroner ->
                                Expect.all
                                    [ \_ -> coroner.zakBehavior |> Maybe.andThen (Actor.idOf newState) |> Expect.equal (Just 1000)
                                    , \_ -> coroner.sceneId |> Expect.equal (Just 3)
                                    , \_ -> coroner.position |> Expect.equal (Vector2.vec2 330 140)
                                    ]
                                    ()

                            Nothing ->
                                Expect.fail "expected Coroner to have been created by define_actor's own create_actor effect"

                    Err err ->
                        Expect.fail ("boot failed: " ++ Debug.toString err)
        , describe "compileYacks"
            [ test "every yack, by name" <|
                \_ ->
                    Boot.compileYacks (Dict.fromList [ ( "Willie", "=== start ===\nWillie: \"Hi\"\n" ), ( "Sandy", "=== start ===\n-> exit\n" ) ]) (Zak.init () [])
                        |> Result.map (Tuple.first >> Dict.keys)
                        |> Result.mapError (\_ -> ())
                        |> Expect.equal (Ok [ "Sandy", "Willie" ])
            , test "a yack's mistakes fail the boot, by its name and line" <|
                \_ ->
                    case Boot.compileYacks (Dict.fromList [ ( "Willie", "=== start ===\nWillie: \"Hi\" +\n-> start [1 <]\n" ) ]) (Zak.init () []) of
                        Err (Boot.YackErrors name errors) ->
                            ( name, List.map .line errors )
                                |> Expect.equal ( "Willie", [ 2, 3 ] )

                        _ ->
                            Expect.fail "expected YackErrors"
            ]
        , describe "include/boot -- the load model that replaced the old, order-sensitive sourceUrls list" <|
            [ test "every game native resolves: a world built with the same natives as Main.initPlaying queues no log, so no native expression is broken" <|
                \_ ->
                    Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives testSources)
                        |> Zak.takeEffects
                        |> Tuple.first
                        |> Expect.equal []
            , test "boot() is required: a Boot.zak with no boot fails the same way any undefined name would, not a silent no-op (as DeloresDev's _main() is just a bare main() call, no special-cased diagnostic)" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak" "let x = 1"

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)

                        scenes =
                            dinerScenes
                    in
                    case bootInto sources Dict.empty scenes state of
                        Err (Boot.ScriptError error) ->
                            Zak.errorProblem error |> Expect.equal (UndefinedName "boot")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping UndefinedName \"boot\", got: " ++ Debug.toString other)
            , test "bootFile itself missing from the fetched map fails with BootFileNotFound, not a crash" <|
                \_ ->
                    let
                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives Dict.empty)

                        scenes =
                            dinerScenes
                    in
                    bootInto Dict.empty Dict.empty scenes state
                        |> Expect.equal (Err Boot.BootFileNotFound)
            , test "including a path with no matching entry in the fetched map is a real IncludeNotFound, not a silent no-op" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                include("Nonexistent.zak")
                                let boot = function(): return nil end
                                """

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)

                        scenes =
                            dinerScenes
                    in
                    case bootInto sources Dict.empty scenes state of
                        Err (Boot.ScriptError error) ->
                            Zak.errorProblem error |> Expect.equal (IncludeNotFound "Nonexistent.zak")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping IncludeNotFound, got: " ++ Debug.toString other)
            , test "boot() runs as a thread the game owns: it can wait, and what it queues before waiting is boot's" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                let boot = function():
                                    Debug.log("before")
                                    Thread.wait_for(1)
                                    Debug.log("after")
                                    return nil
                                end
                                """

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)
                    in
                    case bootInto sources Dict.empty dinerScenes state of
                        Ok result ->
                            ( result.logs, Zak.hasThreads Boot.gameThreadsOwner result.state )
                                |> Expect.equal ( [ "before" ], True )

                        Err error ->
                            Expect.fail ("expected boot to succeed, got: " ++ Debug.toString error)
            , test "new_game() runs after boot(), as a thread the game owns: it can wait, and what it queues before waiting is applied" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak"
                                """
                                let boot = function():
                                    Debug.log("boot")
                                    return nil
                                end
                                let new_game = function():
                                    Debug.log("new game")
                                    Thread.wait_for(1)
                                    Debug.log("later")
                                    return nil
                                end
                                """

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)
                    in
                    case Boot.run sources state |> Result.andThen Boot.newGame of
                        Ok started ->
                            ( logsOf started, Zak.hasThreads Boot.gameThreadsOwner started )
                                |> Expect.equal ( [ "boot", "new game" ], True )

                        Err error ->
                            Expect.fail ("expected the boot and the new game to succeed, got: " ++ Debug.toString error)
            , test "new_game() is required too: a game with none fails the same way any undefined name would" <|
                \_ ->
                    let
                        sources =
                            Dict.singleton "Boot.zak" "let boot = function(): return nil end"

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)
                    in
                    case Boot.run sources state |> Result.andThen Boot.newGame of
                        Err (Boot.ScriptError error) ->
                            Zak.errorProblem error |> Expect.equal (UndefinedName "new_game")

                        other ->
                            Expect.fail ("expected a ScriptError wrapping UndefinedName \"new_game\", got: " ++ Debug.toString other)
            , test "boot() is really called, and its own effects are applied through the same boot pipeline as everything include(...)d" <|
                \_ ->
                    let
                        sources =
                            Dict.fromList
                                (defineHelperFiles
                                    ++ [ ( "Boot.zak"
                                         , """
                                include("Shared/Helpers.zak")
                                include("Shared/ActorHelpers.zak")
                                include("Verbs.zak")
                                include("Shared/VerbHelpers.zak")
                                include("Shared/SystemHelpers.zak")
                                include("Shared/DoorHelpers.zak")
                                include("Shared/YackHelpers.zak")
                                include("Shared/IdleHelpers.zak")
                                include("Shared/InventoryHelpers.zak")

                                let boot = function():
                                    let extra = define_actor("Extra", {})
                                    return nil
                                end
                                """
                                         )
                                       ]
                                )

                        state =
                            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ Boot.natives sources)

                        scenes =
                            dinerScenes
                    in
                    case bootInto sources Dict.empty scenes state of
                        Ok result ->
                            result.actors
                                |> Dict.get 1000
                                |> Maybe.andThen .zakBehavior
                                |> Maybe.andThen (Actor.idOf result.state)
                                |> Expect.equal (Just 1000)

                        Err err ->
                            Expect.fail ("boot failed: " ++ Debug.toString err)
            ]
        ]
