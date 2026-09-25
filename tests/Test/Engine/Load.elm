module Test.Engine.Load exposing (suite)

import AltMath.Vector2 as Vector2
import Dict
import Engine exposing (WorldChange(..))
import Engine.Actor as Actor
import Engine.Direction exposing (Direction(..))
import Engine.Load as Load
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak.Interpreter as I
import Zak.Runtime exposing (Env, State, Value(..))


{-| A fresh world seeded with `Engine.Natives.natives` (`_create_actor`/
`_register_global`) and `Engine.Actor.natives` (`define_actor`'s own Zak
source calls `Actor.set_hotspot` -- even a bare `define_actor(...)` call
needs the `Actor` namespace in scope), with `define_actor`/`define_scene`/
`define_object` themselves imported from `DefineHelpersFixture`'s
hand-synced mirror of `Game/ActorHelpers.zak`/`SystemHelpers.zak`
(real Zak source now, not natives -- `elm-test` can't fetch the real
files the way `Main.elm` does).
-}
worldWithDefineHelpers : ( Env, State )
worldWithDefineHelpers =
    let
        ( env, state0 ) =
            I.initialWorld (Dict.union Natives.natives Actor.natives)
    in
    case
        I.importSource "Helpers.zak" DefineHelpersFixture.helpersSource state0
            |> Result.andThen (\( _, s ) -> I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource s)
            |> Result.andThen (\( _, state1 ) -> I.importSource "SystemHelpers.zak" DefineHelpersFixture.systemHelpersSource state1)
            |> Result.andThen (\( _, state1 ) -> I.importSource "InventoryHelpers.zak" DefineHelpersFixture.inventoryHelpersSource state1)
    of
        Ok ( _, state2 ) ->
            ( env, state2 )

        Err err ->
            Debug.todo ("DefineHelpersFixture failed to import: " ++ Debug.toString err)


{-| Runs `source` against `worldWithDefineHelpers`, returning the
`( Value, State )` pair `Engine.Load`'s own functions expect. `Debug.todo`
on a parse/runtime failure is fine here: every case below is a fixed,
known-good script, so a failure would be a bug in the test itself, not
something a caller of `Engine.Load` needs to handle.
-}
runWorld : String -> ( Value, State )
runWorld source =
    let
        ( env, state1 ) =
            worldWithDefineHelpers
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| Same as `runWorld` -- kept as its own name since the `toWorldChange`
end-to-end tests below (which call `Actor.say_line`/`walk_to`/`shut_up`,
and, to build a fake actor argument for them, `define_actor`) already
referenced it under this name.
-}
runWorldWithActor : String -> ( Value, State )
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
    CreateActor "Taylor" taylor
        :: List.map (\( layer, visible ) -> ActorSetLayerVisible "Taylor" layer visible)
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
        ++ [ ActorSetHotspot "Taylor" { x = -18, y = -20, width = 36, height = 70 } ]


suite : Test
suite =
    describe "Engine.Load"
        [ describe "actorId" <|
            [ test "reads back the id define_actor stamped on, the real round-trip Engine.Natives.define_actor promises" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return define_actor(\"Taylor\", { health = 100 })"
                    in
                    Load.actorId state value |> Expect.equal (Just "Taylor")
            , test "Nothing for a table with no id field at all -- not every table is an actor definition" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return { health = 100 }"
                    in
                    Load.actorId state value |> Expect.equal Nothing
            , test "Nothing for a value that isn't a table at all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return 1"
                    in
                    Load.actorId state value |> Expect.equal Nothing
            ]
        , describe "readField" <|
            [ test "reads any field back, not just id -- the same access define_actor's own Zak callers get via dot syntax, just from Elm" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return define_actor(\"Taylor\", { health = 100 })"
                    in
                    Load.readField state value "health" |> Expect.equal (Just (VNumber 100))
            , test "Nothing for a field that was never set" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return define_actor(\"Taylor\", { health = 100 })"
                    in
                    Load.readField state value "mood" |> Expect.equal Nothing
            ]
        , describe "fields" <|
            [ test "every top-level field on a define_scene-returned table, Bank.zak-style nested objects and all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld
                                """
                                return define_scene("Bank", {
                                    music_pool = "bank_music",
                                    wall_clock = { verb_lookat = function(self): return 1 end },
                                    bank_teller = { verb_talk_to = function(self): return 2 end }
                                })
                                """
                    in
                    Load.fields state value
                        |> Dict.keys
                        |> Expect.equal [ "_id", "bank_teller", "music_pool", "wall_clock" ]
            , test "a nested object-shaped field reads back as its own VTable, ready for Dict.get by name" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld
                                """
                                return define_scene("Bank", {
                                    wall_clock = { verb_lookat = function(self): return 1 end }
                                })
                                """
                    in
                    case Dict.get "wall_clock" (Load.fields state value) of
                        Just (VTable id) ->
                            Load.fields state (VTable id)
                                |> Dict.keys
                                |> Expect.equal [ "verb_lookat" ]

                        other ->
                            Expect.fail ("expected a VTable, got " ++ Debug.toString other)
            , test "Dict.empty for a value that isn't a table at all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return 1"
                    in
                    Load.fields state value |> Expect.equal Dict.empty
            ]
        , describe "toWorldChange (pure -- a hand-built Effect, no script needed)" <|
            [ test "say_line" <|
                \_ ->
                    Load.toWorldChange { name = "say_line", args = [ VString "Taylor", VString "Hi" ] }
                        |> Expect.equal (Just (ActorSay "Taylor" "Hi"))
            , test "walk_to" <|
                \_ ->
                    Load.toWorldChange { name = "walk_to", args = [ VString "Taylor", VNumber 10, VNumber 20 ] }
                        |> Expect.equal (Just (ActorWalkTo "Taylor" (Vector2.vec2 10 20)))
            , test "shut_up" <|
                \_ ->
                    Load.toWorldChange { name = "shut_up", args = [] }
                        |> Expect.equal (Just SilenceAllActors)
            , test "enter_scene" <|
                \_ ->
                    Load.toWorldChange { name = "enter_scene", args = [ VString "Delores", VString "MainStreetDoor" ] }
                        |> Expect.equal (Just (ChangeRoom "Delores" "MainStreetDoor"))
            , test "play_animation, loop = False" <|
                \_ ->
                    Load.toWorldChange { name = "play_animation", args = [ VString "Taylor", VString "kick_back", VBool False ] }
                        |> Expect.equal (Just (ActorPlayAnimation "Taylor" "kick_back" False))
            , test "play_animation, loop = True" <|
                \_ ->
                    Load.toWorldChange { name = "play_animation", args = [ VString "Taylor", VString "flip_coin_front", VBool True ] }
                        |> Expect.equal (Just (ActorPlayAnimation "Taylor" "flip_coin_front" True))
            , test "create_actor" <|
                \_ ->
                    let
                        ( value, _ ) =
                            runWorld "return { health = 100 }"
                    in
                    Load.toWorldChange { name = "create_actor", args = [ VString "Taylor", value ] }
                        |> Expect.equal (Just (CreateActor "Taylor" value))
            , test "select_actor" <|
                \_ ->
                    Load.toWorldChange { name = "select_actor", args = [ VString "Delores" ] }
                        |> Expect.equal (Just (SelectActor "Delores"))
            , test "actor_at" <|
                \_ ->
                    Load.toWorldChange { name = "actor_at", args = [ VString "Taylor", VString "Diner", VNumber 10, VNumber 20 ] }
                        |> Expect.equal (Just (ActorPlaceAt "Taylor" "Diner" (Vector2.vec2 10 20)))
            , test "set_costume" <|
                \_ ->
                    Load.toWorldChange { name = "set_costume", args = [ VString "Taylor", VString "DeloresDancingAnimation" ] }
                        |> Expect.equal (Just (ActorSetCostume "Taylor" "DeloresDancingAnimation"))
            , test "face" <|
                \_ ->
                    Load.toWorldChange { name = "face", args = [ VString "Taylor", VString "Back" ] }
                        |> Expect.equal (Just (ActorSetDirection "Taylor" Back))
            , test "face with an unrecognized direction string is Nothing, not a crash -- the native's own validation already means this doesn't happen in practice" <|
                \_ ->
                    Load.toWorldChange { name = "face", args = [ VString "Taylor", VString "Sideways" ] }
                        |> Expect.equal Nothing
            , test "use_position" <|
                \_ ->
                    Load.toWorldChange { name = "use_position", args = [ VString "Taylor", VNumber 10, VNumber 20, VString "Front" ] }
                        |> Expect.equal (Just (ActorSetUsePosition "Taylor" (Vector2.vec2 10 20) Front))
            , test "stop_walking" <|
                \_ ->
                    Load.toWorldChange { name = "stop_walking", args = [ VString "Taylor" ] }
                        |> Expect.equal (Just (ActorStopWalking "Taylor"))
            , test "walk_forward" <|
                \_ ->
                    Load.toWorldChange { name = "walk_forward", args = [ VString "Taylor", VNumber 50 ] }
                        |> Expect.equal (Just (ActorWalkForward "Taylor" 50))
            , test "set_hotspot -- the two corners become a Rect, width/height computed from their difference" <|
                \_ ->
                    Load.toWorldChange { name = "set_hotspot", args = [ VString "Taylor", VNumber -18, VNumber 0, VNumber 18, VNumber 70 ] }
                        |> Expect.equal (Just (ActorSetHotspot "Taylor" { x = -18, y = 0, width = 36, height = 70 }))
            , test "set_layer_visible" <|
                \_ ->
                    Load.toWorldChange { name = "set_layer_visible", args = [ VString "Taylor", VString "pirate_hat", VBool False ] }
                        |> Expect.equal (Just (ActorSetLayerVisible "Taylor" "pirate_hat" False))
            , test "an unrecognized name is Nothing, not an error -- nothing left running to raise one against" <|
                \_ ->
                    Load.toWorldChange { name = "fly_to_the_moon", args = [] }
                        |> Expect.equal Nothing
            , test "a recognized name with the wrong argument shape is also Nothing, not a crash" <|
                \_ ->
                    Load.toWorldChange { name = "say_line", args = [ VString "Taylor" ] }
                        |> Expect.equal Nothing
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSay "Taylor" "Hi there!" ])
            , test "Actor.walk_to drains into an ActorWalkTo WorldChange, alongside the create_actor effect define_actor already queues" <|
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorWalkTo "Taylor" (Vector2.vec2 10 20) ])
            , test "Actor.shut_up drains into a SilenceAllActors WorldChange" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWorldWithActor "Actor.shut_up()\nreturn nil"

                        ( effects, _ ) =
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorPlayAnimation "Taylor" "kick_back" False ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorPlayAnimation "Taylor" "flip_coin_front" True ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetCostume "Taylor" "DeloresDancingAnimation" ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetDirection "Taylor" Back ])
            , test "Actor.set_use_position drains into an ActorSetUsePosition WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                Actor.set_use_position(taylor, { x = 10, y = 20 }, "Front")
                                return taylor
                                """

                        ( effects, _ ) =
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetUsePosition "Taylor" (Vector2.vec2 10 20) Front ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorStopWalking "Taylor" ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorWalkForward "Taylor" 50 ])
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
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorSetLayerVisible "Taylor" "pirate_hat" False ])
            , test "define_actor drains into a CreateActor WorldChange -- Engine.Natives.defineActor pushing its own create_actor effect" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor "let taylor = define_actor(\"Taylor\", { health = 100 })\nreturn taylor"

                        ( effects, _ ) =
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor)
            , test "Actor.actor_at drains into an ActorPlaceAt WorldChange, alongside the create_actor effect define_actor already queues" <|
                \_ ->
                    let
                        ( taylor, state ) =
                            runWorldWithActor
                                """
                                let taylor = define_actor("Taylor", { health = 100 })
                                let diner = define_scene("Diner", {})
                                Actor.actor_at(taylor, diner, { x = 10, y = 20 })
                                return taylor
                                """

                        ( effects, _ ) =
                            I.drainEffects state
                    in
                    List.filterMap Load.toWorldChange effects
                        |> Expect.equal (defineActorDefaults taylor ++ [ ActorPlaceAt "Taylor" "Diner" (Vector2.vec2 10 20) ])
            ]
        ]
