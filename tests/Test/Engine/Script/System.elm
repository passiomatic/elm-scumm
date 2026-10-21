module Test.Engine.Script.System exposing (suite)

import Dict
import Engine
import Engine.Actor as Actor
import Engine.Scene as Scene
import List.Zipper as Zipper
import Engine.Script.System as ScriptSystem
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (hostEffects)
import Zak exposing (Error, Problem(..), Value(..), World)
import Engine.Script as Script exposing (Game)
import Engine.Script.Actor as ScriptActor


{-| `define_actor`/`define_scene`/`define_object` are real Zak source now
(`Game/ActorHelpers.zak`/`SystemHelpers.zak`), not natives -- seeded
here via `DefineHelpersFixture.loadHelpers`, mirroring exactly how `Boot.zak`
itself pulls them in for real, using `DefineHelpersFixture`'s own
hand-synced mirror of that Zak source (`elm-test` can't fetch the real
files the way `Main.elm` does). Still seeded with `Engine.Script.System.natives`
(`_create_actor`, `_attach_scene`, `_register_global`, ...) and
`Engine.Script.Actor.natives` -- `define_actor`'s own Zak body calls
`Actor.set_hotspot`/`_create_actor`, so both must be in scope before the
import even runs.
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    let
        state0 =
            (Zak.init DefineHelpersFixture.emptyGame (ScriptSystem.natives ++ ScriptActor.natives) |> DefineHelpersFixture.seedScenes)
    in
    DefineHelpersFixture.loadHelpers state0


run : String -> Result Problem Value
run source =
    let
        state =
            worldWithDefineHelpers
    in
    Zak.run source state |> Result.map Tuple.first |> Result.mapError Zak.errorProblem


{-| Unlike `run`, keeps the final `State` around -- needed to assert on
the queued effects (`Zak.takeEffects`) after a `define_actor` call, the same reason
`Test.Engine.Actor`/`Test.Engine.Scene` have their own `runWithState`.
-}
runWithState : String -> Result Problem ( Value, World Game )
runWithState source =
    let
        state =
            worldWithDefineHelpers
    in
    Zak.run source state |> Result.mapError Zak.errorProblem



suite : Test
suite =
    describe "Engine.Script.System"
        [ describe "define_actor" <|
            [ test "stamps an engine id (characters from 1000) as _id, and the name as _key" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { health = 100 })\nreturn String.format(\"%d %s\", [a._id, a._key])"
                        |> Expect.equal (Ok (String "1000 Taylor"))
            , test "each character gets the next id, in definition order" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", {})\nlet b = define_actor(\"Coroner\", {})\nreturn b._id"
                        |> Expect.equal (Ok (Number 1001))
            , test "every other field on the table passes through untouched" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a.health"
                        |> Expect.equal (Ok (Number 100))
            , test "a hook function on the table is preserved and callable, self-style" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", {
                            health = 100,
                            talk_to = function(self):
                                return self.health
                            end
                        })
                        return a.talk_to(a)
                        """
                        |> Expect.equal (Ok (Number 100))
            , test "matches design/Bank.zak's own convention too: a verb_-prefixed hook works exactly the same way, since define_actor doesn't inspect field names at all" <|
                \_ ->
                    run """
                        let clock = define_actor("wall_clock", {
                            name = "clock",
                            verb_lookat = function(self):
                                return self.name
                            end
                        })
                        return clock.verb_lookat(clock)
                        """
                        |> Expect.equal (Ok (String "clock"))
            , test "the returned table is a real, ordinary Zak table -- dot-assignment to add yet another field later still works" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", { health = 100 })
                        a.mood = "grumpy"
                        return a.mood
                        """
                        |> Expect.equal (Ok (String "grumpy"))
            , test "wrong argument count is an ordinary WrongArgCount, free from calling define_actor like any other function" <|
                \_ ->
                    run "return define_actor(\"Taylor\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            , test "a non-table second argument is a TypeError -- define_actor is real Zak source now, Table.each raising it against the caller's own argument, not a bespoke Elm check" <|
                \_ ->
                    run "return define_actor(\"Taylor\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Table", got = Number 1 }))
            , test "puts the character in the game at once, with its table, then queues hide_default_layers' 11 set_layer_visible effects and set_hotspot, in that order -- set_hotspot gives every actor a real clickable region by default, matching the real _defineActor's own unconditional actorHotspot(...)/hideLayers() calls" <|
                \_ ->
                    case runWithState "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a" of
                        Ok ( a, state ) ->
                            ( Script.actor 1000 (Zak.game state) |> Maybe.map (\actor -> ( actor.name, actor.zakBehavior == Just a ))
                            , List.map .name (hostEffects state)
                            )
                                |> Expect.equal ( Just ( "Taylor", True ), List.repeat 11 "set_layer_visible" ++ [ "set_hotspot" ] )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "gets talk_color from _base_actor when the caller's table didn't set one" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", { health = 100 })
                        return a.talk_color
                        """
                        |> Expect.equal (Ok (String "#ffffff"))
            , test "the actor's own talk_color wins over _base_actor's" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", { talk_color = "#bd8cbfff" })
                        return a.talk_color
                        """
                        |> Expect.equal (Ok (String "#bd8cbfff"))
            , test "the caller's own field of the same name as a _base_actor field wins -- Table.each runs after the clone, overwriting the template's copy" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", { enter = function(self): return "mine" end })
                        return a.enter(a)
                        """
                        |> Expect.equal (Ok (String "mine"))
            , test "hide_default_layers is real and callable, matching its own real hidden-layer list" <|
                \_ ->
                    case
                        runWithState
                            """
                            let a = define_actor("Taylor", { health = 100 })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.map .args
                                |> Expect.equal
                                    ([ ( "foil_hat", False )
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
                                        |> List.map (\( layer, visible ) -> [ Number 1000, String layer, Bool visible ])
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an actor's own hide_default_layers override wins -- same override semantics as enter/talk_color" <|
                \_ ->
                    case
                        runWithState
                            """
                            let a = define_actor("Taylor", {
                                hide_default_layers = function(self):
                                    Actor.hide_layer(self, "only_this_one")
                                    return nil
                                end
                            })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "set_layer_visible", args = [ Number 1000, String "only_this_one", Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "calls the actor's own init(self) once defined, before define_actor returns" <|
                \_ ->
                    run """
                        let a = define_actor("Taylor", {
                            health = 100,
                            init = function(self):
                                self.health = self.health + 1
                                return nil
                            end
                        })
                        return a.health
                        """
                        |> Expect.equal (Ok (Number 101))
            , test "an actor with no init field defines cleanly, no extra call" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a.health"
                        |> Expect.equal (Ok (Number 100))
            , test "an init field that isn't a function is not called -- matches the real is_function(actor?.init) guard" <|
                \_ ->
                    run "let a = define_actor(\"Taylor\", { init = 100 })\nreturn a.init"
                        |> Expect.equal (Ok (Number 100))
            , test "an effect init() itself queues (e.g. its own say_line) lands after set_hotspot, in call order" <|
                \_ ->
                    case
                        runWithState
                            """
                            let a = define_actor("Taylor", {
                                init = function(self):
                                    Actor.say_line(self, "Hello!")
                                    return nil
                                end
                            })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.map .name (hostEffects state)
                                |> Expect.equal (List.repeat 11 "set_layer_visible" ++ [ "set_hotspot", "say_line" ])

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an error raised inside init() propagates out of the whole define_actor(...) call" <|
                \_ ->
                    run """
                        return define_actor("Taylor", {
                            init = function(self):
                                return 1 + "nope"
                            end
                        })
                        """
                        |> Expect.equal (Err (TypeError { expected = "Number", got = String "nope" }))
            , test "define_actor is not part of the language's own stdlib -- absent unless included (ActorHelpers.zak) or otherwise defined, unlike Math/String/print/type" <|
                \_ ->
                    (Zak.init () [] |> Zak.run "return define_actor(\"Taylor\", { health = 100 })" |> Result.map Tuple.first)
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (UndefinedName "define_actor"))
            ]
        , describe "define_scene -- currently a stub, exactly define_actor's shape" <|
            [ test "stamps the scene's engine id from the scene data (_scenes) as _id" <|
                \_ ->
                    run "let s = define_scene(\"Bank\", { music_pool = \"town\" })\nreturn s._id"
                        |> Expect.equal (Ok (Number 2))
            , test "stamps each nested object's id and its scene's id from the scene data, keeping its name as _key" <|
                \_ ->
                    run "let d = define_scene(\"Diner\", { radio = define_object(\"radio\", {}) })\nreturn String.format(\"%d %d %s\", [d.radio._id, d.radio._scene_id, d.radio._key])"
                        |> Expect.equal (Ok (String "3001 3 radio"))
            , test "the same object name in two scenes gets each scene's own id" <|
                \_ ->
                    run "let a = define_scene(\"Diner\", { radio = define_object(\"radio\", {}) })\nlet b = define_scene(\"Bank\", { radio = define_object(\"radio\", {}) })\nreturn String.format(\"%d %d\", [a.radio._id, b.radio._id])"
                        |> Expect.equal (Ok (String "3001 3100"))
            , test "an object the scene data doesn't have gets no id (and a warning)" <|
                \_ ->
                    run "let d = define_scene(\"Diner\", { ghost = define_object(\"ghost\", {}) })\nreturn Table.contains(d.ghost, \"_id\")"
                        |> Expect.equal (Ok (Bool False))
            , test "every other field on the table passes through untouched" <|
                \_ ->
                    run "let s = define_scene(\"Bank\", { music_pool = \"town\" })\nreturn s.music_pool"
                        |> Expect.equal (Ok (String "town"))
            , test "enter/exit hooks are preserved and callable, matching design/Bank.zak's own define_room(\"Bank\", { enter = function(self, from_door): ... end }) shape" <|
                \_ ->
                    run """
                        let bank = define_scene("Bank", {
                            enter = function(self, from_door):
                                return self.music_pool
                            end,
                            music_pool = "town"
                        })
                        return bank.enter(bank, nil)
                        """
                        |> Expect.equal (Ok (String "town"))
            , test "a nested define_object-shaped field is NOT flattened yet -- the stub does no object-flattening at all, it's still just a plain field on the returned table" <|
                \_ ->
                    run """
                        let bank = define_scene("Bank", {
                            wall_clock = {
                                name = "clock",
                                verb_lookat = function(self):
                                    return self.name
                                end
                            }
                        })
                        return bank.wall_clock.verb_lookat(bank.wall_clock)
                        """
                        |> Expect.equal (Ok (String "clock"))
            , test "wrong argument count is an ordinary WrongArgCount, same as define_actor" <|
                \_ ->
                    run "return define_scene(\"Bank\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            , test "a non-table second argument is a NotATable, same as define_actor -- nothing bespoke" <|
                \_ ->
                    run "return define_scene(\"Bank\", 1)"
                        |> Expect.equal (Err (NotATable (Number 1) "_id"))
            , test "define_scene is not part of the language's own stdlib either" <|
                \_ ->
                    (Zak.init () [] |> Zak.run "return define_scene(\"Bank\", { music_pool = \"town\" })" |> Result.map Tuple.first)
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (UndefinedName "define_scene"))
            ]
        , describe "define_object -- a real, distinct native (not an alias for define_actor), currently the same stub shape" <|
            [ test "stamps the given name onto the table as _key (its id comes from its scene, define_scene)" <|
                \_ ->
                    run "let o = define_object(\"hotDog1\", { name = \"hot dog\" })\nreturn o._key"
                        |> Expect.equal (Ok (String "hotDog1"))
            , test "every other field on the table passes through untouched" <|
                \_ ->
                    run "let o = define_object(\"hotDog1\", { name = \"hot dog\" })\nreturn o.name"
                        |> Expect.equal (Ok (String "hot dog"))
            , test "a verb_-prefixed hook is preserved and callable, matching Diner.zak's own nested define_object(...) shape" <|
                \_ ->
                    run """
                        let o = define_object("hotDog1", {
                            verb_lookat = function(self):
                                return "It's a hot dog."
                            end
                        })
                        return o.verb_lookat(o)
                        """
                        |> Expect.equal (Ok (String "It's a hot dog."))
            , test "wrong argument count is an ordinary WrongArgCount, same as define_actor/define_scene" <|
                \_ ->
                    run "return define_object(\"hotDog1\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            , test "a non-table second argument is an error -- nothing bespoke" <|
                \_ ->
                    -- The first thing define_object does is look for
                    -- `"is_door" in table` (doors start from `_base_door`),
                    -- before it stamps `_id`; `in` takes an array or a table.
                    run "return define_object(\"hotDog1\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Array or Table", got = Number 1 }))
            , test "define_object is not part of the language's own stdlib either" <|
                \_ ->
                    (Zak.init () [] |> Zak.run "return define_object(\"hotDog1\", { name = \"hot dog\" })" |> Result.map Tuple.first)
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (UndefinedName "define_object"))
            ]
        , describe "Thread.with_input_off(body), on _start_input_off" <|
            [ test "the caller waits for the body; input is off while the body runs, and back on when it ends" <|
                \_ ->
                    inputOffSteps [ 1, 0 ]
                        """
                        Thread.with_input_off(function():
                            log.value = "body"
                            Thread.wait_for(1)
                            log.value = "body done"
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( True, "body" ), ( False, "body done" ), ( False, "after" ) ]
            , test "the body runs as a thread of the input-off owner, not the caller's" <|
                \_ ->
                    let
                        ( _, started ) =
                            Engine.startGlobalThread callerOwner "caller" [] (inputOffWorld "Thread.with_input_off(function(): Thread.wait_for(1) end)")
                    in
                    ( Zak.hasThreads Engine.inputOffThreadsOwner started, Zak.threadCount started )
                        |> Expect.equal ( True, 2 )
            , test "a body that never waits never turns input off, and the caller carries on" <|
                \_ ->
                    inputOffSteps [ 0 ] "Thread.with_input_off(function(): log.value = \"body done\" end)\nlog.value = \"after\""
                        |> Expect.equal [ ( False, "body done" ), ( False, "after" ) ]
            , test "nested blocks don't wait for each other: input stays off until the outer one ends" <|
                \_ ->
                    inputOffSteps [ 1, 0, 0 ]
                        """
                        log.value = "start"
                        Thread.with_input_off(function():
                            Thread.with_input_off(function():
                                Thread.wait_for(1)
                                log.value = "inner done"
                            end)
                            log.value = "outer done"
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( True, "start" ), ( True, "inner done" ), ( False, "outer done" ), ( False, "after" ) ]
            , test "a body that fails after a wait turns input back on, and the caller carries on" <|
                \_ ->
                    inputOffSteps [ 1, 0 ]
                        """
                        Thread.with_input_off(function():
                            log.value = "body"
                            Thread.wait_for(1)
                            return missing
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( True, "body" ), ( False, "body" ), ( False, "after" ) ]
            , test "the threads the body starts keep input off, after the caller has carried on" <|
                \_ ->
                    inputOffSteps [ 0, 1, 1 ]
                        """
                        Thread.with_input_off(function():
                            Thread.start(function(): Thread.wait_for(2) end)
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( True, "" ), ( True, "after" ), ( True, "after" ), ( False, "after" ) ]
            , test "outside a thread it's an error: the caller has to wait" <|
                \_ ->
                    Zak.run "Thread.with_input_off(function(): return nil end)" (inputOffWorld "return nil")
                        |> Expect.err
            ]
        , describe "once(key, thing, default), the real ONCE" <|
            [ test "the first call gives thing, every later one nil" <|
                \_ ->
                    run "return String.format(\"%s %s %s\", [once(\"a\", \"B\"), once(\"a\", \"B\"), once(\"a\", \"B\")])"
                        |> Expect.equal (Ok (String "B nil nil"))
            , test "after the first call, the default if there is one" <|
                \_ ->
                    run "once(\"a\", true, false)\nreturn once(\"a\", true, false)"
                        |> Expect.equal (Ok (Bool False))
            , test "each key is its own once" <|
                \_ ->
                    run "once(\"a\", \"A\")\nreturn once(\"b\", \"B\")"
                        |> Expect.equal (Ok (String "B"))
            , test "a second line given with once is said the first time only (say_line skips nil)" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nlet look = function(): Actor.say_line(taylor, \"A\", once(\"look\", \"B\")) end\nlook()\nlook()\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects >> List.filter (\effect -> effect.name == "say_line") >> List.map .args)
                        |> Expect.equal (Ok [ [ Number 1000, String "A", String "B" ], [ Number 1000, String "A" ] ])
            ]
        , describe "_attach_scene, from define_scene" <|
            let
                diner =
                    Scene.make "Diner"

                defined =
                    worldWithDefineHelpers
                        |> Zak.updateGame (\g -> { g | scenes = Zipper.singleton { diner | id = 3 }, actors = Dict.singleton 3001 (Actor.make 3001 "radio") })
                        |> Zak.run "return define_scene(\"Diner\", { radio = define_object(\"radio\", { initial_state = \"on\" }) })"
                        |> Result.mapError Zak.errorProblem
            in
            [ test "gives the scene its table as it's defined" <|
                \_ ->
                    defined
                        |> Result.map (\( table, world ) -> (Zipper.current (Zak.game world).scenes).zakBehavior == Just table)
                        |> Expect.equal (Ok True)
            , test "gives each object its table, in its initial state, as the scene is defined" <|
                \_ ->
                    defined
                        |> Result.map
                            (\( table, world ) ->
                                Script.actor 3001 (Zak.game world)
                                    |> Maybe.map (\radio -> ( radio.zakBehavior == Zak.getField "radio" table world, radio.state ))
                            )
                        |> Expect.equal (Ok (Just ( True, Just "on" )))
            ]
        , describe "time(), the real gametime()" <|
            [ test "is 0 before the game sets it" <|
                \_ ->
                    run "return time()"
                        |> Expect.equal (Ok (Number 0))
            , test "gives back the game's time" <|
                \_ ->
                    Zak.run "return time()" (worldWithDefineHelpers |> Zak.updateGame (\g -> { g | gameTime = 4.25 }))
                        |> Result.map Tuple.first
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Ok (Number 4.25))
            , test "takes no arguments" <|
                \_ ->
                    run "return time(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            ]
        ]


{-| The owner the tests' `caller` runs under: an actor's action, as a
verb does.
-}
callerOwner : String
callerOwner =
    Engine.actionThreadsOwner 1000


{-| `worldWithDefineHelpers` (so `Thread.with_input_off` too), with a
`log` table and a global `caller` whose body is `callerBody` (any
indentation: it's re-indented to fit).
-}
inputOffWorld : String -> World Game
inputOffWorld callerBody =
    let
        source =
            "let log = { value = \"\" }\nlet caller = function():\n" ++ reindent callerBody ++ "\n    return nil\nend"

        reindent body =
            let
                bodyLines =
                    String.lines body |> List.filter (\line -> String.trim line /= "")

                margin =
                    bodyLines
                        |> List.map (\line -> String.length line - String.length (String.trimLeft line))
                        |> List.minimum
                        |> Maybe.withDefault 0
            in
            bodyLines |> List.map (\line -> "    " ++ String.dropLeft margin line) |> String.join "\n"
    in
    case Zak.run source (Tuple.second (Zak.takeEffects worldWithDefineHelpers)) of
        Ok ( _, world ) ->
            Tuple.second (Zak.takeEffects world)

        Err error ->
            Debug.todo ("test script failed to run: " ++ Zak.errorToString "" error ++ "\n" ++ source)


{-| Starts `caller` as a thread, as the engine starts a verb, then ticks
by each of `dts`: whether input is off and `log.value`, right after the
start and after each tick.
-}
inputOffSteps : List Float -> String -> List ( Bool, String )
inputOffSteps dts callerBody =
    let
        ( _, started ) =
            Engine.startGlobalThread callerOwner "caller" [] (inputOffWorld callerBody)

        step world =
            ( Engine.isInputLocked world
            , case Zak.getGlobal "log" world |> Maybe.andThen (\log -> Zak.getField "value" log world) of
                Just (String value) ->
                    value

                _ ->
                    "?"
            )
    in
    List.foldl
        (\dt ( steps, world ) ->
            let
                ( _, next ) =
                    Zak.tick dt world
            in
            ( steps ++ [ step next ], next )
        )
        ( [ step started ], started )
        dts
        |> Tuple.first
