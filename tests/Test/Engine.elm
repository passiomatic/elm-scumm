module Test.Engine exposing (suite)

import AltMath.Vector2 as Vector2
import Color
import Engine exposing (WorldChange(..))
import Engine.Actor as Actor
import Engine.Curve as Curve
import Engine.Direction exposing (Direction(..))
import Engine.Natives as Natives
import Engine.SceneFx as SceneFx
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak exposing (Effect(..), LogLevel(..), Value(..), World)
import Engine.Script exposing (Game)
import Engine.Script.Actor as ScriptActor


{-| A fresh world seeded with `Engine.Natives.natives` (`_create_actor`/
`_register_global`) and `Engine.Actor.natives` (`define_actor`'s own Zak
source calls `Actor.set_hotspot` -- even a bare `define_actor(...)` call
needs the `Actor` namespace in scope), with `define_actor`/`define_scene`/
`define_object` themselves imported from `DefineHelpersFixture`'s
hand-synced mirror of `Game/ActorHelpers.zak`/`SystemHelpers.zak`
(real Zak source now, not natives -- `elm-test` can't fetch the real
files the way `Main.elm` does).
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    let
        state0 =
            (Zak.init DefineHelpersFixture.emptyGame (Natives.natives ++ ScriptActor.natives) |> DefineHelpersFixture.seedScenes)
    in
    DefineHelpersFixture.loadHelpers state0


{-| Runs `source` against `worldWithDefineHelpers`, returning its value
and the world. `Debug.todo` on a parse/runtime failure is fine here: every
case below is a fixed, known-good script, so a failure would be a bug in
the test itself.
-}
runWorld : String -> ( Value, World Game )
runWorld source =
    let
        state1 =
            worldWithDefineHelpers
    in
    case Zak.run source state1 of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| Same as `runWorld` -- kept as its own name since the `toWorldChange`
end-to-end tests below (which call `Actor.say_line`/`walk_to`/`shut_up`,
and, to build a fake actor argument for them, `define_actor`) already
referenced it under this name.
-}
runWorldWithActor : String -> ( Value, World Game )
runWorldWithActor source =
    runWorld source


{-| Every `WorldChange` `define_actor`'s own Zak source (`Engine.Natives`)
unconditionally queues for a freshly-defined `"Taylor"`, before anything
the script itself does -- `CreateActor`, `hide_default_layers`'s 11
`ActorSetLayerVisible` calls (in its own real, authored order), then
`ActorSetHotspot`. Factored out once rather than repeated inline across
every end-to-end test below, all of which `define_actor("Taylor", ...)`
first.
-}
defineActorDefaults : Value -> List WorldChange
defineActorDefaults taylor =
    CreateActor 1000 "Taylor" taylor
        :: List.map (\( layer, visible ) -> ActorSetLayerVisible 1000 layer visible)
            [ ( "foil_hat", False )
            , ( "pirate_hat", False )
            , ( "splash", False )
            , ( "eyes_left", False )
            , ( "eyes_right", False )
            , ( "head1", True )
            , ( "head2", False )
            , ( "head3", False )
            , ( "head4", False )
            , ( "head5", False )
            , ( "head6", False )
            ]
        ++ [ ActorSetHotspot 1000 { x = -18, y = -25, width = 36, height = 70 } ]


suite : Test
suite =
    describe "Engine (ids in Zak, toWorldChange)"
        [ describe "startThread / startGlobalThread" <|
            let
                world =
                    Zak.init DefineHelpersFixture.emptyGame (Natives.natives ++ ScriptActor.natives)
                        |> DefineHelpersFixture.seedScenes
                        |> DefineHelpersFixture.loadHelpers
                        |> (\loaded ->
                                Zak.run
                                    """
                                    let waits = function():
                                        Debug.log("before")
                                        Thread.wait_for(1)
                                        Debug.log("after")
                                        return nil
                                    end
                                    let fails = function():
                                        return missing
                                    end
                                    """
                                    loaded
                                    |> Result.map Tuple.second
                                    |> Result.withDefault loaded
                           )
                        |> Zak.takeEffects
                        |> Tuple.second

                logs changes =
                    List.filterMap
                        (\change ->
                            case change of
                                ScriptLog _ message ->
                                    Just message

                                _ ->
                                    Nothing
                        )
                        changes
            in
            [ test "what the function queues before its first wait comes back as changes, and it waits as a thread of its owner" <|
                \_ ->
                    let
                        ( changes, started ) =
                            Engine.startGlobalThread "scene:3" "waits" [] world
                    in
                    ( logs changes, Zak.hasThreads "scene:3" started, Zak.hasThreads "game" started )
                        |> Expect.equal ( [ "before" ], True, False )
            , test "an error becomes a ScriptError, and a missing global too" <|
                \_ ->
                    let
                        isError change =
                            case change of
                                ScriptError _ ->
                                    True

                                _ ->
                                    False
                    in
                    [ Engine.startGlobalThread "game" "fails" [] world, Engine.startGlobalThread "game" "nowhere" [] world ]
                        |> List.map (Tuple.first >> List.map isError)
                        |> Expect.equal [ [ True ], [ True ] ]
            , test "the owners the engine names are distinct per scene and per actor" <|
                \_ ->
                    [ Engine.gameThreadsOwner, Engine.sceneThreadsOwner 3, Engine.sceneThreadsOwner 4, Engine.actionThreadsOwner 1000, Engine.inputOffThreadsOwner ]
                        |> Expect.equal [ "game", "scene:3", "scene:4", "action:1000", "input_off" ]
            ]
        , describe "queryField" <|
            let
                worldWith source =
                    Zak.run source (Zak.init () [])
                        |> Result.map Tuple.second
                        |> Result.withDefault (Zak.init () [])

                query world =
                    Engine.queryField "Inventory" "view" [ Number 2 ] world
                        |> Maybe.map (Result.map Tuple.first)
            in
            [ test "calls the function in the global table's field, and gives back its value" <|
                \_ ->
                    worldWith "const Inventory = { view = function(n): return n * 10 end }"
                        |> query
                        |> Expect.equal (Just (Ok (Number 20)))
            , test "without the global table, it's Nothing: the game doesn't have that part" <|
                \_ ->
                    worldWith "const Items = {}"
                        |> query
                        |> Expect.equal Nothing
            , test "a table without the field, or a field that isn't a function, is an error" <|
                \_ ->
                    [ worldWith "const Inventory = {}", worldWith "const Inventory = { view = 3 }" ]
                        |> List.map (query >> Maybe.map (Result.toMaybe >> (==) Nothing))
                        |> Expect.equal [ Just True, Just True ]
            ]
        , describe "actorId" <|
            [ test "reads back the id define_actor stamped on, the real round-trip Engine.Natives.define_actor promises" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return define_actor(\"Taylor\", { health = 100 })"
                    in
                    Engine.actorId state value |> Expect.equal (Just 1000)
            , test "Nothing for a table with no id field at all -- not every table is an actor definition" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return { health = 100 }"
                    in
                    Engine.actorId state value |> Expect.equal Nothing
            , test "Nothing for a value that isn't a table at all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return 1"
                    in
                    Engine.actorId state value |> Expect.equal Nothing
            ]
        , describe "toWorldChange (pure -- a hand-built Effect, no script needed)" <|
            [ test "set_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_visible" [ Number 3002, Bool False ])
                        |> Expect.equal (Just (ActorSetVisible 3002 False))
            , test "say_line" <|
                \_ ->
                    Engine.toWorldChange (Effect "say_line" [ Number 1000, String "Hi" ])
                        |> Expect.equal (Just (ActorSay 1000 "Hi" []))
            , test "say_line with several lines" <|
                \_ ->
                    Engine.toWorldChange (Effect "say_line" [ Number 1000, String "One", String "Two", String "Three" ])
                        |> Expect.equal (Just (ActorSay 1000 "One" [ "Two", "Three" ]))
            , test "say_line with a non-string line" <|
                \_ ->
                    Engine.toWorldChange (Effect "say_line" [ Number 1000, String "One", Number 2 ])
                        |> Expect.equal Nothing
            , test "walk_to_position" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_position" [ Number 1000, Number 10, Number 20 ])
                        |> Expect.equal (Just (ActorWalkToPosition 1000 (Vector2.vec2 10 20) Nothing))
            , test "walk_to_position with a direction" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_position" [ Number 1000, Number 10, Number 20, String "Back" ])
                        |> Expect.equal (Just (ActorWalkToPosition 1000 (Vector2.vec2 10 20) (Just Back)))
            , test "walk_to_object" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_to_object" [ Number 1000, Number 3001 ])
                        |> Expect.equal (Just (ActorWalkToObject 1000 3001))
            , test "flash" <|
                \_ ->
                    Engine.toWorldChange (Effect "flash" [ String "#ffffffff", Number 0.25 ])
                        |> Expect.equal (Just (StartFx (SceneFx.flash Color.white 0.25)))
            , test "flash with a bad color" <|
                \_ ->
                    Engine.toWorldChange (Effect "flash" [ String "white", Number 0.25 ])
                        |> Expect.equal Nothing
            , test "set_ambient_light" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_ambient_light" [ Number 3, String "#97b3a5" ])
                        |> Expect.equal (Just (SceneSetAmbientLight 3 (Color.rgb255 0x97 0xB3 0xA5)))
            , test "set_ambient_light with a bad color" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_ambient_light" [ Number 3, String "green" ])
                        |> Expect.equal Nothing
            , test "enable_light" <|
                \_ ->
                    Engine.toWorldChange (Effect "enable_light" [ Number 3, Number 1, Bool False ])
                        |> Expect.equal (Just (SceneEnableLight 3 1 False))
            , test "set_scene_layer_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_scene_layer_visible" [ Number 4, Number -1, Bool True ])
                        |> Expect.equal (Just (SceneSetLayerVisible 4 -1 True))
            , test "set_scene_walkbox_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_scene_walkbox_visible" [ Number 6, String "jail_door", Bool False ])
                        |> Expect.equal (Just (SceneSetWalkboxVisible 6 "jail_door" False))
            , test "shut_up" <|
                \_ ->
                    Engine.toWorldChange (Effect "shut_up" [])
                        |> Expect.equal (Just SilenceAllActors)
            , test "enter_scene" <|
                \_ ->
                    Engine.toWorldChange (Effect "enter_scene" [ Number 1000, Number 3000 ])
                        |> Expect.equal (Just (SceneEnterFrom 1000 3000))
            , test "play_animation, loop = False" <|
                \_ ->
                    Engine.toWorldChange (Effect "play_animation" [ Number 1000, String "kick_back", Bool False ])
                        |> Expect.equal (Just (ActorPlayAnimation 1000 "kick_back" False))
            , test "play_animation, loop = True" <|
                \_ ->
                    Engine.toWorldChange (Effect "play_animation" [ Number 1000, String "flip_coin_front", Bool True ])
                        |> Expect.equal (Just (ActorPlayAnimation 1000 "flip_coin_front" True))
            , test "create_actor" <|
                \_ ->
                    let
                        ( value, _ ) =
                            runWorld "return { health = 100 }"
                    in
                    Engine.toWorldChange (Effect "create_actor" [ Number 1000, String "Taylor", value ])
                        |> Expect.equal (Just (CreateActor 1000 "Taylor" value))
            , test "select_actor" <|
                \_ ->
                    Engine.toWorldChange (Effect "select_actor" [ Number 1000 ])
                        |> Expect.equal (Just (SelectActor 1000))
            , test "place_at_position" <|
                \_ ->
                    Engine.toWorldChange (Effect "place_at_position" [ Number 1000, Number 3, Number 10, Number 20 ])
                        |> Expect.equal (Just (ActorPlaceAtPosition 1000 3 (Vector2.vec2 10 20) Nothing))
            , test "place_at_object" <|
                \_ ->
                    Engine.toWorldChange (Effect "place_at_object" [ Number 1000, Number 3, Number 3002 ])
                        |> Expect.equal (Just (ActorPlaceAtObject 1000 3 3002))
            , test "set_costume" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_costume" [ Number 1000, String "DeloresDancingAnimation" ])
                        |> Expect.equal (Just (ActorSetCostume 1000 "DeloresDancingAnimation"))
            , test "face" <|
                \_ ->
                    Engine.toWorldChange (Effect "face" [ Number 1000, String "Back" ])
                        |> Expect.equal (Just (ActorSetDirection 1000 Back))
            , test "face with an unrecognized direction string is Nothing, not a crash -- the native's own validation already means this doesn't happen in practice" <|
                \_ ->
                    Engine.toWorldChange (Effect "face" [ Number 1000, String "Sideways" ])
                        |> Expect.equal Nothing
            , test "lock_facing and unlock_facing" <|
                \_ ->
                    [ Engine.toWorldChange (Effect "lock_facing" [ Number 1000, String "Front" ])
                    , Engine.toWorldChange (Effect "unlock_facing" [ Number 1000 ])
                    , Engine.toWorldChange (Effect "lock_facing" [ Number 1000, String "Sideways" ])
                    ]
                        |> Expect.equal [ Just (ActorLockFacing 1000 (Just Front)), Just (ActorLockFacing 1000 Nothing), Nothing ]
            , test "use_position: the actor, and the target its use place comes from" <|
                \_ ->
                    Engine.toWorldChange (Effect "use_position" [ Number 1000, Number 3200 ])
                        |> Expect.equal (Just (ActorSetUsePosition 1000 3200))
            , test "stop_walking" <|
                \_ ->
                    Engine.toWorldChange (Effect "stop_walking" [ Number 1000 ])
                        |> Expect.equal (Just (ActorStopWalking 1000))
            , test "walk_forward" <|
                \_ ->
                    Engine.toWorldChange (Effect "walk_forward" [ Number 1000, Number 50 ])
                        |> Expect.equal (Just (ActorWalkForward 1000 50))
            , test "set_hotspot -- the two corners become a Rect, width/height computed from their difference" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_hotspot" [ Number 1000, Number -18, Number 0, Number 18, Number 70 ])
                        |> Expect.equal (Just (ActorSetHotspot 1000 { x = -18, y = 0, width = 36, height = 70 }))
            , test "set_offset" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_offset" [ Number 3005, Number -58, Number 0, Number 1.2, String "ease_in" ])
                        |> Expect.equal (Just (ActorSetOffset 3005 (Vector2.vec2 -58 0) 1.2 Curve.EaseIn))
            , test "set_offset with a curve it doesn't know is nothing" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_offset" [ Number 3005, Number -58, Number 0, Number 1.2, String "swing" ])
                        |> Expect.equal Nothing
            , test "set_layer_visible" <|
                \_ ->
                    Engine.toWorldChange (Effect "set_layer_visible" [ Number 1000, String "pirate_hat", Bool False ])
                        |> Expect.equal (Just (ActorSetLayerVisible 1000 "pirate_hat" False))
            , test "an unrecognized name is Nothing, not an error -- nothing left running to raise one against" <|
                \_ ->
                    Engine.toWorldChange (Effect "fly_to_the_moon" [])
                        |> Expect.equal Nothing
            , test "a recognized name with the wrong argument shape is also Nothing, not a crash" <|
                \_ ->
                    Engine.toWorldChange (Effect "say_line" [ Number 1000 ])
                        |> Expect.equal Nothing
            , test "a script's log line becomes a ScriptLog, keeping its level" <|
                \_ ->
                    Engine.toWorldChange (Log LogWarning "careful")
                        |> Expect.equal (Just (ScriptLog LogWarning "careful"))
            ]
        , describe "toWorldChange, end to end -- the one test that proves the whole bridge, not just its two halves in isolation" <|
            [ test "Actor.say_line drains into an ActorSay WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.say_line(taylor, "Hi there!")
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSay 1000 "Hi there!" [] ])
            , test "Actor.walk_to drains into an ActorWalkToPosition WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.walk_to(taylor, { x = 10, y = 20 })
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorWalkToPosition 1000 (Vector2.vec2 10 20) Nothing ])
            , test "Actor.shut_up drains into a SilenceAllActors WorldChange" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWorldWithActor "Actor.shut_up()\nreturn nil"

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal [ SilenceAllActors ]
            , test "Actor.play_animation drains into an ActorPlayAnimation WorldChange, loop defaulting to False, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.play_animation(taylor, "kick_back")
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorPlayAnimation 1000 "kick_back" False ])
            , test "Actor.play_animation(actor, name, true) drains into an ActorPlayAnimation WorldChange, loop = True, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.play_animation(taylor, "flip_coin_front", true)
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorPlayAnimation 1000 "flip_coin_front" True ])
            , test "Actor.set_costume drains into an ActorSetCostume WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.set_costume(taylor, "DeloresDancingAnimation")
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetCostume 1000 "DeloresDancingAnimation" ])
            , test "Actor.face drains into an ActorSetDirection WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.face(taylor, "Back")
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetDirection 1000 Back ])
            , test "Actor.set_use_position drains into an ActorSetUsePosition WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.set_use_position(taylor, { _id = 3200 })
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetUsePosition 1000 3200 ])
            , test "Actor.stop_walking drains into an ActorStopWalking WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.stop_walking(taylor)
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorStopWalking 1000 ])
            , test "Actor.walk_forward drains into an ActorWalkForward WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.walk_forward(taylor, 50)
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorWalkForward 1000 50 ])
            , test "Actor.hide_layer drains into an ActorSetLayerVisible WorldChange, alongside the create_actor/hide_default_layers/set_hotspot effects define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.hide_layer(taylor, "pirate_hat")
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetLayerVisible 1000 "pirate_hat" False ])
            , test "define_actor drains into a CreateActor WorldChange -- Engine.Natives.defineActor pushing its own create_actor effect" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor "let taylor = define_actor(\"Taylor\", { health = 100 })\nreturn taylor"

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor)
            , test "Actor.place_at drains into an ActorPlaceAtPosition WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                let diner = define_scene("Diner", {})
                                Actor.place_at(taylor, diner, { x = 10, y = 20 })
                                return taylor
                                """

                        ( effects, _ ) =
                            Zak.takeEffects state
                    in
                    List.filterMap Engine.toWorldChange effects
                        |> Expect.equal
                            (defineActorDefaults taylor
                                -- define_scene adds the seeded Diner objects the script left out
                                ++ [ ActorSetInteractive 3002 False, ActorSetInteractive 3000 False, ActorSetInteractive 3001 False ]
                                ++ [ ActorPlaceAtPosition 1000 3 (Vector2.vec2 10 20) Nothing ]
                            )
            ]
        ]
