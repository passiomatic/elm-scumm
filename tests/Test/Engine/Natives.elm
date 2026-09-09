module Test.Engine.Natives exposing (suite)

import Dict
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime as Runtime exposing (RuntimeError(..), Value(..))


run : String -> Result Error Value
run source =
    I.run Natives.natives source |> Result.mapError dropRuntimePosition


dropRuntimePosition : Error -> Error
dropRuntimePosition error =
    case error of
        RuntimeError e ->
            RuntimeError (Runtime.dropPosition e)

        SyntaxError _ ->
            error


suite : Test
suite =
    describe "Engine.Natives"
        [ describe "define_actor" <|
            [ test "stamps the given name onto the record as id" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a.id"
                        |> Expect.equal (Ok (VString "Taylor"))
            , test "every other field on the record passes through untouched" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a.health"
                        |> Expect.equal (Ok (VNumber 100))
            , test "a hook function on the record is preserved and callable, self-style, matching design/Overview.md's own example" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", {
                            health = 100,
                            talk_to = function(self):
                                return self.health
                            end,
                        })
                        return a.talk_to(a)
                        """
                        |> Expect.equal (Ok (VNumber 100))
            , test "matches design/Bank.zak's own convention too: a verb_-prefixed hook works exactly the same way, since define_actor doesn't inspect field names at all" <|
                \_ ->
                    run """
                        let clock = define_actor("wall_clock", {
                            name = "clock",
                            verb_lookat = function(self):
                                return self.name
                            end,
                        })
                        return clock.verb_lookat(clock)
                        """
                        |> Expect.equal (Ok (VString "clock"))
            , test "the returned record is a real, ordinary Zak record -- dot-assignment to add yet another field later still works, matching design/Overview.md's own point about this" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", { health = 100 })
                        a.mood = "grumpy"
                        return a.mood
                        """
                        |> Expect.equal (Ok (VString "grumpy"))
            , test "wrong argument count is an ordinary WrongArgCount, free from calling define_actor like any other function" <|
                \_ ->
                    run "return define_actor(\"Taylor\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "a non-record second argument is a NotARecord, from the plain `record.id = name` assignment inside define_actor -- nothing bespoke" <|
                \_ ->
                    run "return define_actor(\"Taylor\", 1)"
                        |> Expect.equal (Err (RuntimeError (NotARecord (VNumber 1) "id")))
            , test "define_actor is not part of the language's own stdlib -- absent unless a caller wires Engine.Natives.natives in, unlike Math/String/print/type" <|
                \_ ->
                    I.run Dict.empty "return define_actor(\"Taylor\", { health = 100 })"
                        |> Result.mapError dropRuntimePosition
                        |> Expect.equal (Err (RuntimeError (UndefinedName "define_actor")))
            ]
        , describe "define_scene (design/Engine Implementation.md's define_room, renamed to match Engine.Scene) -- currently a stub, exactly define_actor's shape" <|
            [ test "stamps the given name onto the record as id" <|
                \_ ->
                    run "let s = define_scene(\"Bank\", { music_pool = \"town\" })\nreturn s.id"
                        |> Expect.equal (Ok (VString "Bank"))
            , test "every other field on the record passes through untouched" <|
                \_ ->
                    run "let s = define_scene(\"Bank\", { music_pool = \"town\" })\nreturn s.music_pool"
                        |> Expect.equal (Ok (VString "town"))
            , test "enter/exit hooks are preserved and callable, matching design/Bank.zak's own define_room(\"Bank\", { enter = function(self, from_door): ... end }) shape" <|
                \_ ->
                    run """
                        let bank = define_scene("Bank", {
                            enter = function(self, from_door):
                                return self.music_pool
                            end,
                            music_pool = "town",
                        })
                        return bank.enter(bank, nil)
                        """
                        |> Expect.equal (Ok (VString "town"))
            , test "a nested define_object-shaped field is NOT flattened yet -- the stub does no object-flattening at all, it's still just a plain field on the returned record" <|
                \_ ->
                    run """
                        let bank = define_scene("Bank", {
                            wall_clock = {
                                name = "clock",
                                verb_lookat = function(self):
                                    return self.name
                                end,
                            },
                        })
                        return bank.wall_clock.verb_lookat(bank.wall_clock)
                        """
                        |> Expect.equal (Ok (VString "clock"))
            , test "wrong argument count is an ordinary WrongArgCount, same as define_actor" <|
                \_ ->
                    run "return define_scene(\"Bank\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "a non-record second argument is a NotARecord, same as define_actor -- nothing bespoke" <|
                \_ ->
                    run "return define_scene(\"Bank\", 1)"
                        |> Expect.equal (Err (RuntimeError (NotARecord (VNumber 1) "id")))
            , test "define_scene is not part of the language's own stdlib either" <|
                \_ ->
                    I.run Dict.empty "return define_scene(\"Bank\", { music_pool = \"town\" })"
                        |> Result.mapError dropRuntimePosition
                        |> Expect.equal (Err (RuntimeError (UndefinedName "define_scene")))
            ]
        ]
