module Test.Engine.Load exposing (suite)

import Dict
import Engine.Load as Load
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value(..))


{-| Runs `source` against a fresh world seeded with `Engine.Natives.natives`
(via `initialWorld`/`runIncremental`, not `run` — `run` discards `State`,
and reading a defined actor back out needs it), returning the `( Value,
State )` pair `Engine.Load`'s own functions expect. `Debug.todo` on a
parse/runtime failure is fine here: every case below is a fixed, known-good
script, so a failure would be a bug in the test itself, not something a
caller of `Engine.Load` needs to handle.
-}
runWorld : String -> ( Value, State )
runWorld source =
    let
        ( env, state1 ) =
            I.initialWorld Natives.natives
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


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
            , test "Nothing for a record with no id field at all -- not every record is an actor definition" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return { health = 100 }"
                    in
                    Load.actorId state value |> Expect.equal Nothing
            , test "Nothing for a value that isn't a record at all" <|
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
            [ test "every top-level field on a define_scene-returned record, Bank.zak-style nested objects and all" <|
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
                        |> Expect.equal [ "bank_teller", "id", "music_pool", "wall_clock" ]
            , test "a nested object-shaped field reads back as its own VRecord, ready for Dict.get by name" <|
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
                        Just (VRecord id) ->
                            Load.fields state (VRecord id)
                                |> Dict.keys
                                |> Expect.equal [ "verb_lookat" ]

                        other ->
                            Expect.fail ("expected a VRecord, got " ++ Debug.toString other)
            , test "Dict.empty for a value that isn't a record at all" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWorld "return 1"
                    in
                    Load.fields state value |> Expect.equal Dict.empty
            ]
        ]
