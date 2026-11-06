module Test.Engine.Natives.Game exposing (suite)

import Dict
import Engine.Actor as Actor
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Scene as Scene
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines, spoken)
import Test.Engine.HostEffects exposing (hostEffects)
import Zak exposing (Error, Problem(..), Value(..), World)


{-| `define_actor`/`define_scene`/`define_object` are real Zak source now
(`Shared/ActorHelpers.zak`/`SystemHelpers.zak`), not natives -- seeded
here via `DefineHelpersFixture.loadHelpers`, mirroring exactly how `Boot.zak`
itself pulls them in for real, using `DefineHelpersFixture`'s own
hand-synced mirror of that Zak source (`elm-test` can't fetch the real
files the way `Main.elm` does). Still seeded with `Engine.Natives.Game.natives`
(`_create_actor`, `_attach_scene`, `_register_global`, ...) and
`Engine.Natives.Actor.natives` -- `define_actor`'s own Zak body calls
`Actor.set_hotspot`/`_create_actor`, so both must be in scope before the
import even runs.
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    let
        state0 =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives)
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
    describe "Engine.Natives.Game"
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
            , test "puts the character in the game at once, with its table, its default layers hidden and its default hotspot, matching the real _defineActor's own unconditional actorHotspot(...)/hideLayers() calls, and queues nothing" <|
                \_ ->
                    case runWithState "let a = define_actor(\"Taylor\", { health = 100 })\nreturn a" of
                        Ok ( a, state ) ->
                            ( Game.findActor 1000 (Zak.game state) |> Maybe.map (\actor -> ( actor.name, actor.zakBehavior == Just a, Actor.target actor |> Maybe.map .hotspot ))
                            , hostEffects state
                            )
                                |> Expect.equal ( Just ( "Taylor", True, Just { x = -18, y = -25, width = 36, height = 70 } ), [] )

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
                    runWithState "let a = define_actor(\"Taylor\", { health = 100 })\nreturn nil"
                        |> Result.map (\( _, state ) -> Game.findActor 1000 (Zak.game state) |> Maybe.andThen Actor.character |> Maybe.map .hiddenLayers)
                        |> Expect.equal (Ok (Just (Set.fromList [ "foil_hat", "pirate_hat", "splash", "blink", "eyes_left", "eyes_right", "head2", "head3", "head4", "head5", "head6" ])))
            , test "start_blinking shows blink once in 3 to 4 seconds, for a quarter of a second; starting it again leaves one loop" <|
                \_ ->
                    let
                        blinking world =
                            Game.findActor 1000 (Zak.game world)
                                |> Maybe.andThen Actor.character
                                |> Maybe.map (\actor -> not (Set.member "blink" actor.hiddenLayers))
                                |> Maybe.withDefault False

                        -- The times, in steps of 0.05 s, the blink is shown.
                        shownAt world =
                            List.range 1 90
                                |> List.foldl
                                    (\step ( w, shown ) ->
                                        let
                                            ( _, next ) =
                                                Zak.tick 0.05 w
                                        in
                                        ( next
                                        , if blinking next then
                                            shown ++ [ toFloat step * 0.05 ]

                                          else
                                            shown
                                        )
                                    )
                                    ( world, [] )
                                |> Tuple.second
                    in
                    case runWithState "let a = define_actor(\"Taylor\", {})\nActor.show_layer(a, \"blink\")\nstart_blinking(a)\nstart_blinking(a)\nreturn nil" of
                        Ok ( _, world ) ->
                            let
                                shown =
                                    shownAt world

                                first =
                                    List.head shown |> Maybe.withDefault 0
                            in
                            Expect.all
                                [ \_ -> Expect.equal ( False, 1 ) ( blinking world, Zak.threadCount world )
                                , \_ -> Expect.atLeast 3 first
                                , \_ -> Expect.atMost 4.05 first
                                , \_ -> Expect.equal True (List.length shown >= 4 && List.length shown <= 6)
                                , \_ -> Expect.within (Expect.Absolute 0.3) first (List.reverse shown |> List.head |> Maybe.withDefault 0)
                                ]
                                ()

                        Err problem ->
                            Expect.fail (Debug.toString problem)
            , test "an actor's own hide_default_layers override wins -- same override semantics as enter/talk_color" <|
                \_ ->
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
                        |> Result.map (\( _, state ) -> Game.findActor 1000 (Zak.game state) |> Maybe.andThen Actor.character |> Maybe.map .hiddenLayers)
                        |> Expect.equal (Ok (Just (Set.singleton "only_this_one")))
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
            , test "init() runs once the character is in the game, so what it does acts on it" <|
                \_ ->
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
                        |> Result.map (Tuple.second >> lines)
                        |> Expect.equal (Ok [ ( 1000, "Hello!" ) ])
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
            , test "Actor.define with a name that isn't a string is a TypeError" <|
                \_ ->
                    run "return Actor.define(1, {})"
                        |> Expect.equal (Err (TypeError { expected = "String", got = Number 1 }))
            , test "define_actor is not part of the language's own stdlib -- absent unless included (ActorHelpers.zak) or otherwise defined, unlike Math/String/print/type" <|
                \_ ->
                    (Zak.init () [] |> Zak.run "return define_actor(\"Taylor\", { health = 100 })" |> Result.map Tuple.first)
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (UndefinedName "define_actor"))
            ]
        , describe "define_scene, on Scene.define" <|
            [ test "stamps the scene's engine id as _id" <|
                \_ ->
                    run "let s = define_scene(\"Bank\", { music_pool = \"town\" })\nreturn s._id"
                        |> Expect.equal (Ok (Number 2))
            , test "stamps each nested object's id and its scene's id, keeping its name as _key" <|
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
            , test "a non-table second argument is Scene.define's TypeError" <|
                \_ ->
                    run "return define_scene(\"Bank\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "a table", got = Number 1 }))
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
                    -- `"is_door" in table` (doors start from `base_door`),
                    -- before it stamps `_id`; `in` takes an array or a table.
                    run "return define_object(\"hotDog1\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Array or Table", got = Number 1 }))
            , test "define_object is not part of the language's own stdlib either" <|
                \_ ->
                    (Zak.init () [] |> Zak.run "return define_object(\"hotDog1\", { name = \"hot dog\" })" |> Result.map Tuple.first)
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (UndefinedName "define_object"))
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
                    let
                        saidAfter looks =
                            runWithState ("let taylor = define_actor(\"Taylor\", {})\nlet look = function(): Actor.say_line(taylor, \"A\", once(\"look\", \"B\")) end\n" ++ String.repeat looks "look()\n" ++ "return nil")
                                |> Result.map (\( _, state ) -> Game.findActor 1000 (Zak.game state) |> Maybe.map spoken)
                    in
                    ( saidAfter 1, saidAfter 2 )
                        |> Expect.equal ( Ok (Just [ "A", "B" ]), Ok (Just [ "A" ]) )
            ]
        , describe "Scene.define, from define_scene" <|
            let
                diner =
                    Scene.make "Diner"

                defined =
                    worldWithDefineHelpers
                        |> Zak.updateGame (\g -> { g | scenes = Zipper.singleton { diner | id = 3 }, actors = Dict.insert 3001 (Actor.make Actor.objectKind 3001 "radio" |> Actor.setScene 3) g.actors })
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
                                Game.findActor 3001 (Zak.game world)
                                    |> Maybe.map (\radio -> ( radio.zakBehavior == Zak.getField "radio" table world, Actor.state radio ))
                            )
                        |> Expect.equal (Ok (Just ( True, Just "on" )))
            ]
        , describe "Game.time(), the real gametime()" <|
            [ test "is 0 before the game sets it" <|
                \_ ->
                    run "return Game.time()"
                        |> Expect.equal (Ok (Number 0))
            , test "gives back the game's time" <|
                \_ ->
                    Zak.run "return Game.time()" (worldWithDefineHelpers |> Zak.updateGame (\g -> { g | gameTime = 4.25 }))
                        |> Result.map Tuple.first
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Ok (Number 4.25))
            , test "takes no arguments" <|
                \_ ->
                    run "return Game.time(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            ]
        , describe "Game.is_input_off()" <|
            [ test "is false when nothing has turned input off" <|
                \_ ->
                    run "return Game.is_input_off()"
                        |> Expect.equal (Ok (Bool False))
            , test "takes no arguments" <|
                \_ ->
                    run "return Game.is_input_off(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            ]
        , describe "Game.save(), and when a save may be taken (Engine.Game.canSave)" <|
            [ test "asks for a save, and returns nil at once" <|
                \_ ->
                    runWithState "return Game.save()"
                        |> Result.map (\( value, world ) -> ( value, (Zak.game world).saveRequested ))
                        |> Expect.equal (Ok ( Nil, True ))
            , test "takes no arguments" <|
                \_ ->
                    run "return Game.save(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            , test "a save may be taken in a scene, with nothing holding the input" <|
                \_ ->
                    Game.canSave worldWithDefineHelpers
                        |> Expect.equal True
            , test "none is taken before the game is in a scene" <|
                \_ ->
                    worldWithDefineHelpers
                        |> Zak.updateGame (\game -> { game | scenes = Zipper.singleton Scene.void })
                        |> Game.canSave
                        |> Expect.equal False
            , test "none is taken while a Thread.with_input_off block runs" <|
                \_ ->
                    Zak.run "return function(): Thread.wait_for(1) end" worldWithDefineHelpers
                        |> Result.andThen (\( block, world ) -> Zak.startThread Game.inputOffThreadsOwner block [] world)
                        |> Result.map (\( _, world ) -> Game.canSave world)
                        |> Expect.equal (Ok False)
            ]
        ]
