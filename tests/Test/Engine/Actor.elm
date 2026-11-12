module Test.Engine.Actor exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color
import Dict
import Engine.Actor as Actor exposing (Actor)
import Engine.Animation as Animation exposing (Animation, Content(..), Layer, Playback(..))
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Pathfinding as Pathfinding
import Engine.Rect exposing (Rect)
import Engine.Scene as Scene
import Engine.Sound as Sound
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines, spoken, walkTarget)
import Test.Engine.HostEffects exposing (HostEffect, hostEffects)
import Time
import Zak exposing (Error, Problem(..), Value(..), World)


{-| The costume the costume tests dress Taylor in, the one the test game
has (`runWithNatives`).
-}
dancingCostume : Animation.Costume
dancingCostume =
    { sheet = "DeloresDancing", animations = [], size = Vector2.zero }


{-| `actor` in a costume of these animations, cut from no sheet, still
showing what it showed: what the animation tests need of it.
-}
wearing : List Animation -> Actor -> Actor
wearing animations actor =
    let
        keep =
            case Actor.animation actor of
                Just current ->
                    Actor.setAnimation current.name current.playback

                Nothing ->
                    identity
    in
    actor
        |> Actor.setCostume { sheet = "", animations = animations, size = Vector2.zero }
        |> keep


{-| What the actor shows now.
-}
shownBy : Actor -> Maybe Animation.Current
shownBy =
    Actor.animation


{-| How far the actor is shifted, if it's drawn: its offset.
-}
offsetOf : Actor -> Maybe Vec2
offsetOf actor =
    (Actor.save Dict.empty actor).offset


{-| An object numbered `id`, named `name`, from a scene's file, with no
art: it shows nothing.
-}
artless : Int -> String -> Actor
artless id name =
    Actor.sceneObject id
        (Scene.make "Diner")
        { name = name
        , kind = Scene.Default
        , position = vec2 0 0
        , usePosition = Nothing
        , hotspot = Nothing
        , useDirection = Nothing
        , zOrder = Nothing
        , animations = []
        , layer = Nothing
        }


{-| A minimal `Layer` for `visibleLayers` tests -- only `name` varies per
test, everything else is irrelevant to that function's own filtering
logic (it never reads `fps`/`frames`/`offsets`/`triggers`).
-}
testLayer : String -> Layer
testLayer name =
    { name = name, flags = Nothing, fps = Nothing, frames = [], offsets = [], triggers = [] }


{-| A fresh world seeded with both `Engine.Actor.natives` (the natives
under test) and `Engine.Natives.Game.natives` (`_create_actor`/
`_register_global`, needed by `define_actor`'s own Zak body) -- via
`initialWorld`/`runIncremental`, not `run`, since these tests need to
inspect the queued effects (`Zak.takeEffects`) afterward, not just a script's own return
value. `define_actor` itself is real Zak source now
(`shared/ActorHelpers.zak`), imported here via `DefineHelpersFixture`'s
hand-synced mirror (`elm-test` can't fetch the real file the way
`Main.elm` does) -- needed to build a fake actor argument for
`say_line`/`walk_to`.
-}
runWithState : String -> Result Problem ( Value, World Game )
runWithState =
    runWithNatives (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives)


{-| `runWithState` plus the `Scene.*` and `Sound.*` natives, for the door
tests (`exit_scene_from_door` calls `Scene.enter_from`, and opening and
closing play a sound).
-}
runWithScene : String -> Result Problem ( Value, World Game )
runWithScene =
    runWithNatives (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives)


{-| The objects the door and exit tests make by stamping their `_id`s by
hand (`doors.street._id = 3010`), in the game as the scene data's are.
-}
handStamped : Dict.Dict Int Actor
handStamped =
    -- Each in a scene the test game has, so going through one changes
    -- scene: the street door and the B exit on MainStreet (4), the Diner
    -- door in the Diner (3), the A exit on AStreet (1).
    [ ( 3010, 4 ), ( 3011, 3 ), ( 3020, 1 ), ( 3021, 4 ) ]
        |> List.map (\( id, sceneId ) -> ( id, Actor.object id "stamped" |> Actor.setScene sceneId ))
        |> Dict.fromList


{-| Taylor, as the game holds her after `let taylor = define_actor("Taylor",
{})` and `source`.
-}
taylorAfter : String -> Result Problem (Maybe Actor)
taylorAfter source =
    objectAfter 1000 ("let taylor = define_actor(\"Taylor\", {})\n" ++ source)


{-| The actor with this id, as the game holds it after `source`.
-}
objectAfter : Int -> String -> Result Problem (Maybe Actor)
objectAfter id source =
    runWithState (source ++ "\nreturn nil")
        |> Result.map (\( _, world ) -> Game.findActor id (Zak.game world))


{-| Where Taylor (1000) walks to after `source`, and where she stands and
faces once there (her motor run on to the end of a single-leg walk, the
test scenes having no walkboxes).
-}
walkAfter : String -> Result Problem ( Maybe Vec2, Maybe ( Vec2, Direction ) )
walkAfter source =
    runWithState (source ++ "\nreturn nil")
        |> Result.map
            (\( _, world ) ->
                ( walkTarget 1000 world
                , Game.findActor 1000 (Zak.game world)
                    |> Maybe.map (Actor.update 100 >> Tuple.second >> (\arrived -> ( arrived.position, Actor.shownDirection arrived )))
                )
            )


runWithNatives : List ( String, Zak.Native Game ) -> String -> Result Problem ( Value, World Game )
runWithNatives natives source =
    let
        state0 =
            Zak.init DefineHelpersFixture.testGame natives
                |> Zak.updateGame
                    (\g ->
                        { g
                            | actors = Dict.union g.actors handStamped
                            , soundLengths = sounds
                            , costumes = Dict.singleton "DeloresDancing" dancingCostume
                        }
                    )

        state1 =
            DefineHelpersFixture.loadHelpers state0
    in
    Zak.run source state1 |> Result.mapError Zak.errorProblem


{-| The sounds the door and inventory tests hear.
-}
sounds : Sound.Lengths
sounds =
    DefineHelpersFixture.soundLengths
        [ "objects/doors/door_open.mp3"
        , "objects/doors/door_close.mp3"
        , "sliding_open.mp3"
        , "sliding_close.mp3"
        , "objects/misc/pickup.mp3"
        ]


{-| The events playing in the game, in the order they started.
-}
playing : World Game -> List String
playing world =
    Sound.files (Zak.game world).sounds


suite : Test
suite =
    describe "The Actor.* natives (Engine.Natives.Actor): the walks and place still queue an Effect, the rest act on the game at once; every native is actor-first, matching Array/Table's own \"structure first\" convention)" <|
        [ describe "idOf (the `_id` define_actor stamps on an actor's Zak table)" <|
            let
                idAfter source =
                    runWithState source |> Result.map (\( value, world ) -> Actor.idOf world value)
            in
            [ test "reads back the id define_actor stamped on" <|
                \_ ->
                    idAfter "return define_actor(\"Taylor\", { health = 100 })"
                        |> Expect.equal (Ok (Just 1000))
            , test "Nothing for a table with no id field at all: not every table is an actor definition" <|
                \_ ->
                    idAfter "return { health = 100 }"
                        |> Expect.equal (Ok Nothing)
            , test "Nothing for a value that isn't a table at all" <|
                \_ ->
                    idAfter "return 1"
                        |> Expect.equal (Ok Nothing)
            ]
        , describe "Actor.define(name, table, costume) -- TWP's createActor, which DeloresDev's _defineActor calls with actor?.default_costume"
            [ test "define_actor dresses the character in its default_costume" <|
                \_ ->
                    objectAfter 1000 "define_actor(\"Taylor\", { default_costume = \"DeloresDancing\" })"
                        |> Result.map (Maybe.andThen Actor.sheet)
                        |> Expect.equal (Ok (Just dancingCostume.sheet))
            , test "with no costume, the character shows nothing until one is set" <|
                \_ ->
                    taylorAfter ""
                        |> Result.map (Maybe.andThen Actor.sheet)
                        |> Expect.equal (Ok (Just Animation.noCostume.sheet))
            , test "a costume the game doesn't have is an error" <|
                \_ ->
                    runWithState "return Actor.define(\"Taylor\", {}, \"DeloresFlying\")"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (Problem "the game has no costume DeloresFlying"))
            ]
        , describe "Scene.create_object(table, sheet, frame) -- TWP's createObject" <|
            let
                -- The fixture's scene objects end at 3203, so the
                -- objects scripts make start at 3204.
                createdAfter source =
                    runWithState source
                        |> Result.map (\( value, world ) -> Actor.idOf world value |> Maybe.andThen (\id -> Game.findActor id (Zak.game world)))

                found id world =
                    Game.findActor id (Zak.game world)

                returns source =
                    runWithState source |> Result.map Tuple.first
            in
            [ test "the table becomes a new object in the current scene, wearing the frame, at rest on it" <|
                \_ ->
                    createdAfter "return Scene.create_object({}, \"Inventory\", \"speck_of_dust_room\")"
                        |> Result.map
                            (Maybe.andThen
                                (\object ->
                                    Actor.sheet object
                                        |> Maybe.map
                                            (\sheet ->
                                                ( ( object.sceneId, Actor.isTemporary object )
                                                , sheet
                                                , Actor.animation object
                                                )
                                            )
                                )
                            )
                        |> Expect.equal
                            (Ok
                                (Just
                                    ( ( Just 5, True )
                                    , "Inventory"
                                    , Just { name = "default", playback = Settled }
                                    )
                                )
                            )
            , test "the table gets the object's id, its name (the frame's) and its scene's id" <|
                \_ ->
                    returns "let t = Scene.create_object({}, \"Inventory\", \"speck_of_dust_room\")\nreturn String.format(\"%d %s %d\", t._id, t._key, t._scene_id)"
                        |> Expect.equal (Ok (String "3204 speck_of_dust_room 5"))
            , test "a define_object table keeps its own name" <|
                \_ ->
                    returns "return Scene.create_object(define_object(\"speck\", {}), \"Inventory\", \"speck_of_dust_room\")._key"
                        |> Expect.equal (Ok (String "speck"))
            , test "leaving the scene takes away the objects made in it; ids go on counting" <|
                \_ ->
                    runWithState "Scene.create_object({}, \"Inventory\", \"a\")\nScene.show(Scene.define(\"Bank\", {}))\nScene.create_object({}, \"Inventory\", \"b\")\nreturn nil"
                        |> Result.map (\( _, world ) -> ( found 3204 world |> Maybe.map .name, found 3205 world |> Maybe.map (\object -> ( object.name, object.sceneId )) ))
                        |> Expect.equal (Ok ( Nothing, Just ( "b", Just 2 ) ))
            , test "a table that's already an actor's is an error" <|
                \_ ->
                    returns "let taylor = define_actor(\"Taylor\", {})\nreturn Scene.create_object(taylor, \"Inventory\", \"speck_of_dust_room\")"
                        |> Expect.equal (Err (Problem "Scene.create_object: the table is already an actor's (it has an _id)"))
            , test "wrong argument types" <|
                \_ ->
                    ( returns "return Scene.create_object(1, \"Inventory\", \"speck_of_dust_room\")"
                    , returns "return Scene.create_object({}, \"Inventory\", 2)"
                    )
                        |> Expect.equal
                            ( Err (TypeError { expected = "a table", got = Number 1 })
                            , Err (TypeError { expected = "String", got = Number 2 })
                            )
            ]
        , describe "Scene.actor_at(point) -- TWP's findObjectAt" <|
            let
                returns source =
                    runWithState source |> Result.map Tuple.first

                -- A made object, its hotspot 4 px around { x = 500, y = 500 }.
                speck =
                    "let speck = Scene.create_object({}, \"Inventory\", \"speck_of_dust_room\")\nActor.place(speck, { _id = 5 }, { x = 500, y = 500 })\nActor.set_hotspot(speck, { x = -4, y = -4 }, { x = 4, y = 4 })\n"

                -- A character whose hotspot holds { x = 800, y = 500 }.
                taylor =
                    "let taylor = define_actor(\"Taylor\", {})\nActor.place(taylor, { _id = 5 }, { x = 800, y = 500 })\nActor.set_hotspot(taylor, { x = -10, y = -40 }, { x = 10, y = 0 })\n"
            in
            [ test "the table of the actor whose hotspot holds the point" <|
                \_ ->
                    returns (speck ++ "return Scene.actor_at({ x = 502, y = 497 })._key")
                        |> Expect.equal (Ok (String "speck_of_dust_room"))
            , test "nil off every hotspot" <|
                \_ ->
                    returns (speck ++ "return Scene.actor_at({ x = 520, y = 500 })")
                        |> Expect.equal (Ok Nil)
            , test "a hidden actor doesn't count" <|
                \_ ->
                    returns (speck ++ "Actor.hide(speck)\nreturn Scene.actor_at({ x = 500, y = 500 })")
                        |> Expect.equal (Ok Nil)
            , test "a character counts, but not the selected one" <|
                \_ ->
                    ( returns (taylor ++ "return Scene.actor_at({ x = 800, y = 490 })._key")
                    , returns (taylor ++ "Actor.select(taylor)\nreturn Scene.actor_at({ x = 800, y = 490 })")
                    )
                        |> Expect.equal ( Ok (String "Taylor"), Ok Nil )
            , test "not a point is an error" <|
                \_ ->
                    returns "return Scene.actor_at(1)"
                        |> Expect.equal (Err (TypeError { expected = "a { x, y } point", got = Number 1 }))
            ]
        , describe "Actor.closest_reachable_point(actor, point) -- DeloresDev's clampInWalkbox" <|
            let
                returns source =
                    runWithState source |> Result.map Tuple.first

                -- Taylor's feet at { x = 5, y = 5 }: she has no costume.
                taylor =
                    "let taylor = define_actor(\"Taylor\", {})\nActor.place(taylor, { _id = 5 }, { x = 5, y = 5 })\n"

                -- Where Taylor's walk to { x = 1005, y = 1005 } would end,
                -- after `source`, with two walkboxes in scene 5 that don't
                -- connect: hers, around her feet, and one around the point.
                reachedAfter source =
                    runWithState (taylor ++ source ++ "\nreturn nil")
                        |> Result.map
                            (\( _, world ) ->
                                let
                                    square x y =
                                        { name = Nothing, polygon = [ vec2 x y, vec2 (x + 10) y, vec2 (x + 10) (y + 10), vec2 x (y + 10) ] }

                                    game =
                                        Zak.game world

                                    withWalkboxes =
                                        { game
                                            | scenes =
                                                Zipper.map
                                                    (\scene ->
                                                        if scene.id == 5 then
                                                            { scene | walkRegions = Pathfinding.regions [ square 0 0, square 1000 1000 ] }

                                                        else
                                                            scene
                                                    )
                                                    game.scenes
                                        }
                                in
                                Game.findActor 1000 withWalkboxes
                                    |> Maybe.andThen (\walker -> Game.closestReachablePoint walker (vec2 1005 1005) withWalkboxes)
                            )
            in
            [ test "a point in another region lands in the character's own, as a walk there would" <|
                \_ ->
                    reachedAfter ""
                        |> Expect.equal (Ok (Just (vec2 10 10)))
            , test "a character that ignores the walkboxes reaches the point itself" <|
                \_ ->
                    reachedAfter "Actor.ignore_walkboxes(taylor)"
                        |> Expect.equal (Ok (Just (vec2 1005 1005)))
            , test "the native gives the point as an { x, y } table" <|
                \_ ->
                    returns (taylor ++ "let p = Actor.closest_reachable_point(taylor, { x = 30, y = 40 })\nreturn String.format(\"%d %d\", p.x, p.y)")
                        |> Expect.equal (Ok (String "30 40"))
            , test "nil for an actor that isn't a character" <|
                \_ ->
                    returns "let speck = Scene.create_object({}, \"Inventory\", \"speck_of_dust_room\")\nreturn Actor.closest_reachable_point(speck, { x = 30, y = 40 })"
                        |> Expect.equal (Ok Nil)
            , test "not a point is an error" <|
                \_ ->
                    returns (taylor ++ "return Actor.closest_reachable_point(taylor, 1)")
                        |> Expect.equal (Err (TypeError { expected = "a { x, y } point", got = Number 1 }))
            ]
        , describe "Actor.say_line(actor, text)" <|
            [ test "makes the actor say the line, at once" <|
                \_ ->
                    taylorAfter "Actor.say_line(taylor, \"Hi there!\")"
                        |> Result.map (Maybe.map spoken)
                        |> Expect.equal (Ok (Just [ "Hi there!" ]))
            , test "several lines are said one after the other, nil lines dropped" <|
                \_ ->
                    taylorAfter "Actor.say_line(taylor, \"One\", nil, \"Two\", \"Three\")"
                        |> Result.map (Maybe.map spoken)
                        |> Expect.equal (Ok (Just [ "One", "Two", "Three" ]))
            , test "only nil lines say nothing" <|
                \_ ->
                    taylorAfter "Actor.say_line(taylor, nil, nil)"
                        |> Result.map (Maybe.map spoken)
                        |> Expect.equal (Ok (Just []))
            , test "an array of lines says its items, as TWP's sayLine takes them" <|
                \_ ->
                    taylorAfter "Actor.say_line(taylor, [\"One\", nil, \"Two\"])"
                        |> Result.map (Maybe.map spoken)
                        |> Expect.equal (Ok (Just [ "One", "Two" ]))
            , test "wrong line type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.say_line(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String or nil", got = Number 1 }))
            , test "a wrong type after a good line is still an error" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.say_line(taylor, \"Hi\", true)"
                        |> Expect.equal (Err (TypeError { expected = "String or nil", got = Bool True }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.say_line({ health = 100 }, \"Hi\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.say_line(\"Hi\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "talkColor (DeloresDev's base_actor.talkColor())" <|
            [ test "the actor table's talk_color" <|
                \_ ->
                    talkColorOf "return define_actor(\"Taylor\", { talk_color = \"#ff000080\" })"
                        |> Expect.equal (Ok (Color.rgba 1 0 0 (128 / 255)))
            , test "white without one" <|
                \_ ->
                    talkColorOf "return { }"
                        |> Expect.equal (Ok Color.white)
            ]
        , describe "walkSpeed (TWP's actorWalkSpeed)" <|
            [ test "the actor table's walk_speed" <|
                \_ ->
                    walkSpeedOf "return define_actor(\"Taylor\", { walk_speed = 57 })"
                        |> Expect.equal (Ok 57)
            , test "Motor.defaultWalkSpeed without one" <|
                \_ ->
                    walkSpeedOf "return { }"
                        |> Expect.equal (Ok Motor.defaultWalkSpeed)
            ]
        , describe "Actor.shut_up()" <|
            [ test "every actor stops talking, queued lines too" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nlet rob = define_actor(\"Rob\", {})\nActor.say_line(taylor, \"A\")\nActor.say_line(rob, \"B\", \"C\")\nActor.shut_up()\nreturn nil"
                        |> Result.map (Tuple.second >> lines)
                        |> Expect.equal (Ok [])
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.shut_up(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            ]
        , describe "Game.skipLines (the `.` key)" <|
            [ test "each actor talking in the current scene moves on one line; one elsewhere doesn't" <|
                \_ ->
                    runWithState
                        """
                        let taylor = define_actor("Taylor", {})
                        let rob = define_actor("Rob", {})
                        let sam = define_actor("Sam", {})
                        Actor.place(taylor, { _id = 5 }, { x = 10, y = 10 })
                        Actor.place(rob, { _id = 5 }, { x = 20, y = 10 })
                        Actor.place(sam, { _id = 3 }, { x = 10, y = 10 })
                        Actor.say_line(taylor, "A")
                        Actor.say_line(rob, "B", "C")
                        Actor.say_line(sam, "D", "E")
                        return nil
                        """
                        |> Result.map (Tuple.second >> Zak.updateGame Game.skipLines >> lines >> List.sort)
                        |> Expect.equal (Ok [ ( 1001, "C" ), ( 1002, "D" ) ])
            , test "Thread.wait_while_talking lets its thread go on once the last line is skipped" <|
                \_ ->
                    runWithNatives (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ ThreadNatives.natives)
                        """
                        let taylor = define_actor("Taylor", {})
                        Actor.place(taylor, { _id = 5 }, { x = 10, y = 10 })
                        let log = { value = "waiting" }
                        Thread.start(fn():
                            Actor.say_line(taylor, "A", "B")
                            Thread.wait_while_talking(taylor)
                            log.value = "done"
                        end)
                        return log
                        """
                        |> Result.map
                            (\( log, world ) ->
                                let
                                    after skips =
                                        List.foldl (\_ w -> Zak.updateGame Game.skipLines w |> Zak.tick 0 |> Tuple.second) world (List.range 1 skips)
                                            |> Zak.getField "value" log
                                in
                                ( after 1, after 2 )
                            )
                        |> Expect.equal (Ok ( Just (String "waiting"), Just (String "done") ))
            , describe "Thread.wait_while_talking() waits until nobody is talking" <|
                List.map
                    (\call ->
                        test call <|
                            \_ ->
                                runWithNatives (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ ThreadNatives.natives)
                                    ("""
                                    let taylor = define_actor("Taylor", {})
                                    let rob = define_actor("Rob", {})
                                    Actor.place(taylor, { _id = 5 }, { x = 10, y = 10 })
                                    Actor.place(rob, { _id = 5 }, { x = 20, y = 10 })
                                    let log = { value = "waiting" }
                                    Thread.start(fn():
                                        Actor.say_line(taylor, "A")
                                        Actor.say_line(rob, "B", "C")
                                        """ ++ call ++ """
                                        log.value = "done"
                                    end)
                                    return log
                                    """)
                                    |> Result.map
                                        (\( log, world ) ->
                                            let
                                                after skips =
                                                    List.foldl (\_ w -> Zak.updateGame Game.skipLines w |> Zak.tick 0 |> Tuple.second) world (List.range 1 skips)
                                                        |> Zak.getField "value" log
                                            in
                                            ( after 1, after 2 )
                                        )
                                    |> Expect.equal (Ok ( Just (String "waiting"), Just (String "done") ))
                    )
                    [ "Thread.wait_while_talking()", "Thread.wait_while_talking(nil)" ]
            ]
        , describe "Actor.walk_to(actor, target)" <|
            [ test "walks to the position at once" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", { health = 100 })\nActor.walk_to(taylor, { x = 10, y = 20 })"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Just (vec2 10 20)))
            , test "a target table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.walk_to(taylor, { nope = 1 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a { x, y } position, or an object or actor table (a direction only goes with a position)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a direction after a position: she turns to it on arrival" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", {})\nActor.walk_to(taylor, { x = 10, y = 20 }, \"Back\")"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( vec2 10 20, Back )))
            , test "an object target: to its use position, turning to its use direction" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", {})\nlet diner = define_scene(\"Diner\", { radio = define_object(\"radio\", {}), daveSpot1 = define_object(\"daveSpot1\", {}) })\nActor.set_use_position(diner.radio, diner.daveSpot1)\nActor.walk_to(taylor, diner.radio)"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( vec2 0 0, Front )))
            , test "an actor with a use position (its talk spot): onto it, turning to its use direction" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", {})\nlet diner = define_scene(\"Diner\", { daveSpot1 = define_object(\"daveSpot1\", {}) })\nlet rob = define_actor(\"Rob\", {})\nActor.place(rob, diner, { x = 100, y = 0 })\nActor.set_use_position(rob, diner.daveSpot1)\nActor.face(taylor, \"Left\")\nActor.walk_to(taylor, rob)"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( vec2 0 0, Front )))
            , test "an actor target with no use position: just short of the actor, facing it" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", {})\nlet diner = define_scene(\"Diner\", {})\nlet rob = define_actor(\"Rob\", {})\nActor.place(rob, diner, { x = 100, y = 0 })\nActor.face(taylor, \"Left\")\nActor.walk_to(taylor, rob)"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( vec2 70 0, Right )))
            , test "an object the game doesn't have is an error" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", {})\nActor.walk_to(taylor, { _id = 3999 })"
                        |> Expect.equal (Err (Problem "the game has no actor with id 3999"))
            , test "a direction with an object target is a TypeError: it only goes with a position" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", {})
                            let rob = define_actor("Rob", {})
                            return Actor.walk_to(taylor, rob, "Back")
                            """
                    of
                        Err (TypeError _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an unknown direction is a TypeError" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", {})
                            return Actor.walk_to(taylor, { x = 1, y = 2 }, "Up")
                            """
                    of
                        Err (TypeError { got }) ->
                            Expect.equal (String "Up") got

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.walk_to({ x = 1, y = 2 })"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.play_animation(actor, animation, loop=false) -- unifies what used to be play_animation/loop_animation, now that Zak has real default-argument support" <|
            [ test "plays the animation at once, from this frame's time, not looping by default" <|
                \_ ->
                    taylorAfter "Actor.play_animation(taylor, \"kick_back\")"
                        |> Result.map (Maybe.andThen shownBy)
                        |> Expect.equal (Ok (Just { name = "kick_back", playback = Playing { startTime = Time.millisToPosix 0, loop = False } }))
            , test "an explicit third argument loops it" <|
                \_ ->
                    taylorAfter "Actor.play_animation(taylor, \"flip_coin_front\", true)"
                        |> Result.map (Maybe.andThen shownBy)
                        |> Expect.equal (Ok (Just { name = "flip_coin_front", playback = Playing { startTime = Time.millisToPosix 0, loop = True } }))
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String", got = Number 1 }))
            , test "wrong third argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, \"kick_back\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.play_animation({ health = 100 }, \"kick_back\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count (too few)" <|
                \_ ->
                    runWithState "return Actor.play_animation(\"kick_back\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 1 }))
            , test "wrong argument count (too many)" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, \"kick_back\", true, 1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 4 }))
            ]
        , describe "Actor.set_state(object, state, instant=false) / Actor.state(object) -- DeloresDev's objectState" <|
            [ test "sets the object's state at once, playing the animation of the same name" <|
                \_ ->
                    objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.set_state(door, \"open\")"
                        |> Result.map (Maybe.map (\door -> ( Actor.state door, shownBy door )))
                        |> Expect.equal (Ok (Just ( Just "open", Just { name = "open", playback = Playing { startTime = Time.millisToPosix 0, loop = False } } )))
            , test "an explicit third argument shows the animation's end at once" <|
                \_ ->
                    objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.set_state(door, \"open\", true)"
                        |> Result.map (Maybe.andThen shownBy)
                        |> Expect.equal (Ok (Just { name = "open", playback = Settled }))
            , test "wrong third argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.set_state(door, \"open\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_state({ name = \"door\" }, \"open\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "Actor.state reads a state set in the same call at once, as DeloresDev's objectState does" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.set_state(door, \"open\")\nreturn Actor.state(door)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "open"))
            , test "Actor.state is nil for an object with no state" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.state(door)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok Nil)
            ]
        , describe "Actor.set_visible(object, visible) -- TWP's setVisible, DeloresDev's actorHidden/objectHidden" <|
            [ test "hides the object at once" <|
                \_ ->
                    objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.set_visible(door, false)"
                        |> Result.map (Maybe.map Actor.isVisible)
                        |> Expect.equal (Ok (Just False))
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.set_visible(door, 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_visible({ name = \"door\" }, false)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.set_visible(door)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , test "what changes how an actor looks refuses a spot or a trigger, which isn't drawn" <|
            \_ ->
                [ "Actor.hide(spot)"
                , "Actor.set_visible(spot, true)"
                , "Actor.set_offset(spot, { x = 1, y = 0 })"
                , "Actor.play_animation(spot, \"wave\")"
                ]
                    |> List.map (\call -> runWithState ("let spot = define_object(\"daveSpot1\", {})\nspot._id = 3002\nreturn " ++ call) |> Result.map Tuple.first)
                    |> Expect.equal
                        [ Err (Problem "Actor.hide: daveSpot1 isn't drawn")
                        , Err (Problem "Actor.set_visible: daveSpot1 isn't drawn")
                        , Err (Problem "Actor.set_offset: daveSpot1 isn't drawn")
                        , Err (Problem "Actor.play_animation: daveSpot1 isn't drawn")
                        ]
        , test "what changes how an actor is clicked refuses a spot, which isn't clicked, and is_interactive says it isn't" <|
            \_ ->
                [ "Actor.set_interactive(spot, true)"
                , "Actor.set_hotspot(spot, { x = 0, y = 0 }, { x = 1, y = 1 })"
                , "Actor.set_use_position(spot, spot)"
                , "Actor.is_interactive(spot)"
                ]
                    |> List.map (\call -> runWithState ("let spot = define_object(\"daveSpot1\", {})\nspot._id = 3002\nreturn " ++ call) |> Result.map Tuple.first)
                    |> Expect.equal
                        [ Err (Problem "Actor.set_interactive: daveSpot1 can't be clicked")
                        , Err (Problem "Actor.set_hotspot: daveSpot1 has no hotspot")
                        , Err (Problem "Actor.set_use_position: daveSpot1 can't be clicked")
                        , Ok (Bool False)
                        ]
        , test "only a character walks, talks, turns, changes costume and is selected: the natives that do refuse an object" <|
            \_ ->
                [ ( "Actor.walk_to", "Actor.walk_to(radio, { x = 1, y = 1 })" )
                , ( "Actor.walk_forward", "Actor.walk_forward(radio, 10)" )
                , ( "Actor.stop_walking", "Actor.stop_walking(radio)" )
                , ( "Actor.say_line", "Actor.say_line(radio, \"Hi\")" )
                , ( "Actor.face", "Actor.face(radio, \"Left\")" )
                , ( "Actor.lock_facing", "Actor.lock_facing(radio, \"Left\")" )
                , ( "Actor.unlock_facing", "Actor.unlock_facing(radio)" )
                , ( "Actor.remap_animations", "Actor.remap_animations(radio, {})" )
                , ( "Actor.set_layer_visible", "Actor.set_layer_visible(radio, \"blink\", true)" )
                , ( "Actor.show_layer", "Actor.show_layer(radio, \"blink\")" )
                , ( "Actor.hide_layer", "Actor.hide_layer(radio, \"blink\")" )
                , ( "Actor.ignore_walkboxes", "Actor.ignore_walkboxes(radio)" )
                , ( "Actor.set_costume", "Actor.set_costume(radio, \"DeloresDancing\")" )
                , ( "Actor.select", "Actor.select(radio)" )
                ]
                    |> List.map
                        (\( native, call ) ->
                            runWithState ("let radio = define_object(\"radio\", {})\nradio._id = 3001\nreturn " ++ call)
                                |> Result.map Tuple.first
                                |> Expect.equal (Err (Problem (native ++ ": radio isn't a character")))
                        )
                    |> (\expectations -> Expect.all (List.map always expectations) ())
        , test "asked of an object, is_walking and is_talking are false and facing is nil" <|
            \_ ->
                [ "Actor.is_walking(radio)", "Actor.is_talking(radio)", "Actor.facing(radio)" ]
                    |> List.map (\call -> runWithState ("let radio = define_object(\"radio\", {})\nradio._id = 3001\nreturn " ++ call) |> Result.map Tuple.first)
                    |> Expect.equal [ Ok (Bool False), Ok (Bool False), Ok Nil ]
        , test "place puts an object too, which doesn't turn" <|
            \_ ->
                objectAfter 3001 "let radio = define_object(\"radio\", {})\nradio._id = 3001\nActor.place(radio, Scene.define(\"Diner\", {}), { x = 5, y = 6 })"
                    |> Result.map (Maybe.map (\radio -> ( radio.sceneId, radio.position, Actor.shownDirection radio )))
                    |> Expect.equal (Ok (Just ( Just 3, vec2 5 6, Right )))
        , test "only an object or a prop has a state: set_state refuses a spot and a character, and state is nil for them" <|
            \_ ->
                [ "Actor.set_state(spot, \"open\")"
                , "Actor.set_state(taylor, \"open\")"
                , "Actor.state(spot)"
                , "Actor.state(taylor)"
                ]
                    |> List.map (\call -> runWithState ("let taylor = define_actor(\"Taylor\", {})\nlet spot = define_object(\"daveSpot1\", {})\nspot._id = 3002\nreturn " ++ call) |> Result.map Tuple.first)
                    |> Expect.equal
                        [ Err (Problem "Actor.set_state: daveSpot1 has no state")
                        , Err (Problem "Actor.set_state: Taylor has no state")
                        , Ok Nil
                        , Ok Nil
                        ]
        , test "a trigger has no use position: walking to it, placing at it, or copying it is an error" <|
            \_ ->
                [ "Actor.use_position(trigger)"
                , "Actor.walk_to(taylor, trigger)"
                , "Actor.place(taylor, Scene.define(\"MainStreet\", {}), trigger)"
                , "Actor.set_use_position(taylor, trigger)"
                ]
                    |> List.map (\call -> runWithState ("let taylor = define_actor(\"Taylor\", {})\nlet trigger = define_object(\"gasOffTrigger\", {})\ntrigger._id = 3201\nreturn " ++ call) |> Result.map Tuple.first)
                    |> Expect.equal
                        [ Err (Problem "Actor.use_position: gasOffTrigger has no use position")
                        , Err (Problem "Actor.walk_to: gasOffTrigger has no use position")
                        , Err (Problem "Actor.place: gasOffTrigger has no use position")
                        , Err (Problem "Actor.set_use_position: gasOffTrigger has no use position")
                        ]
        , describe "Actor.show(object) / Actor.hide(object)" <|
            [ test "hide hides the object, show shows it again" <|
                \_ ->
                    [ objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.hide(door)"
                    , objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.hide(door)\nActor.show(door)"
                    ]
                        |> List.map (Result.map (Maybe.map Actor.isVisible))
                        |> Expect.equal [ Ok (Just False), Ok (Just True) ]
            , test "an object the game doesn't have is an error" <|
                \_ ->
                    case runWithState "return Actor.hide({ name = \"door\" })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "they take the object only" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.show(door, true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 2 }))
            ]
        , describe "Actor.ignore_walkboxes(actor) -- DeloresDev's actorUseWalkboxSet(actor, NO)" <|
            [ test "from then on the actor ignores the walkboxes" <|
                \_ ->
                    taylorAfter "Actor.ignore_walkboxes(taylor)"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .ignoresWalkboxes))
                        |> Expect.equal (Ok (Just True))
            , test "it takes the actor only" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.ignore_walkboxes(door, false)"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 2 }))
            ]
        , describe "Actor.set_interactive(object, interactive) / Actor.is_interactive(object) -- DeloresDev's objectTouchable" <|
            [ test "makes the object untouchable at once" <|
                \_ ->
                    objectAfter 3001 "let door = define_object(\"door\", {})\ndoor._id = 3001\nActor.set_interactive(door, false)"
                        |> Result.map (Maybe.map Actor.isInteractive)
                        |> Expect.equal (Ok (Just False))
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.set_interactive(door, 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_interactive({ name = \"door\" }, false)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3001\nreturn Actor.set_interactive(door)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            , test "Actor.is_interactive on a table with no id is a TypeError: it reads the actor in the game, not a field (Test.Actor)" <|
                \_ ->
                    case runWithState "return Actor.is_interactive({ _is_interactive = false })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            ]
        , describe "Actor.set_offset(object, { x, y }, time = 0, curve = LINEAR) -- DeloresDev's objectOffset and objectOffsetTo" <|
            [ test "with no time, shifts the object at once" <|
                \_ ->
                    objectAfter 3001 "let fireball = define_object(\"fireball\", {})\nfireball._id = 3001\nActor.set_offset(fireball, { x = 20, y = -3 })"
                        |> Result.map (Maybe.andThen offsetOf)
                        |> Expect.equal (Ok (Just (vec2 20 -3)))
            , test "with a time and a curve, slides there over that time" <|
                \_ ->
                    objectAfter 3001 "let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nActor.set_offset(door, { x = -58, y = 0 }, 1.2, EASE_IN)"
                        |> Result.map (Maybe.map (\door -> ( offsetOf door, offsetOf (Actor.update 1.2 door |> Tuple.second) )))
                        |> Expect.equal (Ok (Just ( Just (vec2 0 0), Just (vec2 -58 0) )))
            , test "with a time and no curve, the slide is linear" <|
                \_ ->
                    objectAfter 3001 "let rat = define_object(\"rat\", {})\nrat._id = 3001\nActor.set_offset(rat, { x = 1, y = -1 }, 0.2)"
                        |> Result.map (Maybe.andThen (\rat -> Actor.update 0.1 rat |> Tuple.second |> offsetOf |> Maybe.map .x))
                        |> Result.withDefault Nothing
                        |> Maybe.withDefault 0
                        |> Expect.within (Expect.Absolute 0.001) 0.5
            , test "each curve has its shape: a quarter of the time in, linear is a quarter of the way, ease in t⁴, ease out 1 − (1 − t)⁴, ease in-out 8t⁴" <|
                \_ ->
                    [ "LINEAR", "EASE_IN", "EASE_OUT", "EASE_INOUT" ]
                        |> List.map
                            (\curve ->
                                objectAfter 3001 ("let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nActor.set_offset(door, { x = 100, y = 0 }, 1, " ++ curve ++ ")")
                                    |> Result.map (Maybe.andThen (\door -> Actor.update 0.25 door |> Tuple.second |> offsetOf |> Maybe.map .x))
                            )
                        |> Expect.equal (List.map (Just >> Ok) [ 25, 100 * 0.25 ^ 4, 100 * (1 - 0.75 ^ 4), 100 * 8 * 0.25 ^ 4 ])
            , test "a negative time is a Problem" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nreturn Actor.set_offset(door, { x = -58, y = 0 }, -1)" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a curve name it doesn't know is a Problem" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nreturn Actor.set_offset(door, { x = -58, y = 0 }, 1.2, \"swing\")" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a time that isn't a number is a TypeError" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nreturn Actor.set_offset(door, { x = -58, y = 0 }, EASE_IN)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a time in seconds" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a curve that isn't a name is a TypeError" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3001\nreturn Actor.set_offset(door, { x = -58, y = 0 }, 1.2, 3)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a curve (LINEAR, EASE_IN, EASE_OUT or EASE_INOUT)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an offset without x and y is a TypeError" <|
                \_ ->
                    case runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3001\nreturn Actor.set_offset(fireball, { x = 20 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an { x, y } offset" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an object argument with no id field is a TypeError" <|
                \_ ->
                    case runWithState "return Actor.set_offset({ name = \"fireball\" }, { x = 1, y = 2 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3001\nreturn Actor.set_offset(fireball)"
                        |> Expect.equal (Err (WrongArgCount { expected = 4, got = 1 }))
            ]
        , describe "Doors: define_object with is_door = true (shared/DoorHelpers.zak's base_door, ported from _initObject's door_verbs and exitRoomFromDoor)" <|
            let
                -- Two paired doors and a selected actor. A test that
                -- needs one open sets its state at once
                -- (`Actor.set_state(door, "open", true)`).
                setup =
                    """
                    let delores = define_actor("Delores", {})
                    Actor.select(delores)
                    let doors = {}
                    doors.street = define_object("street_door", { name = "door", is_door = true, verb_use_desc = "Leave the Diner", to_door = fn(): return doors.diner end })
                    doors.diner = define_object("diner_door", { name = "door", is_door = true, to_door = fn(): return doors.street end })
                    doors.street._id = 3010
                    doors.diner._id = 3011
                    """

                run body =
                    runWithScene (setup ++ body)

                doorEffects =
                    playing

                sceneOf id state =
                    Game.findActor id (Zak.game state) |> Maybe.andThen .sceneId

                stateOf id state =
                    Game.findActor id (Zak.game state) |> Maybe.andThen Actor.state

                returns body =
                    run body |> Result.map Tuple.first
            in
            [ test "a door starts closed, opened by default, and closes behind itself" <|
                \_ ->
                    returns "return String.format(\"%s %s %s\", doors.street.initial_state, doors.street.default_verb, String.from(doors.street.autoclose))"
                        |> Expect.equal (Ok (String "closed verb_open true"))
            , test "what a door sets itself wins over the base, verbs included" <|
                \_ ->
                    runWithScene "let d = define_object(\"d\", { is_door = true, autoclose = false, verb_open = fn(self, noun2 = nil): return \"mine\" end })\nreturn String.format(\"%s %s\", String.from(d.autoclose), d.verb_open(d))"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "false mine"))
            , test "an object that isn't a door is left as it was" <|
                \_ ->
                    runWithScene "let o = define_object(\"o\", { name = \"menu\" })\nreturn Table.contains(o, \"verb_open\")"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Bool False))
            , test "opening a closed door opens its pair too, plays the door sound, and both default to use" <|
                \_ ->
                    case run "doors.street.verb_open(doors.street)\nreturn String.format(\"%s %s\", doors.street.default_verb, doors.diner.default_verb)" of
                        Ok ( value, state ) ->
                            ( value, ( stateOf 3010 state, stateOf 3011 state ), doorEffects state )
                                |> Expect.equal
                                    ( String "verb_use verb_use"
                                    , ( Just "open", Just "open" )
                                    , [ "objects/doors/door_open.mp3" ]
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a door's own state_change runs when its pair opens it from the other side, and sees the new state" <|
                \_ ->
                    returns "let seen = []\ndoors.diner.state_change = fn(self):\n    Array.push(seen, Actor.state(self))\n    return nil\nend\ndoors.street.verb_open(doors.street)\nreturn String.join(seen, \",\")"
                        |> Expect.equal (Ok (String "open"))
            , test "a door's own state_change runs when it closes itself too" <|
                \_ ->
                    returns "let seen = []\nActor.set_state(doors.street, \"open\", true)\ndoors.street.state_change = fn(self):\n    Array.push(seen, Actor.state(self))\n    return nil\nend\ndoors.street.verb_close(doors.street)\nreturn String.join(seen, \",\")"
                        |> Expect.equal (Ok (String "closed"))
            , test "a no_animation door starts in its default state, defaults to use, and can't be opened or closed" <|
                \_ ->
                    runWithScene "let d = define_object(\"d\", { is_door = true, no_animation = true })\nd._id = 3002\nreturn String.format(\"%s %s %s %s\", d.initial_state, d.default_verb, String.from(d.can_open(d)), String.from(d.can_use(d)))"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "default verb_use false true"))
            , test "opening an already open door changes nothing" <|
                \_ ->
                    run "Actor.set_state(doors.street, \"open\", true)\ndoors.street.verb_open(doors.street)\nreturn nil"
                        |> Result.map (\( _, state ) -> ( stateOf 3011 state, doorEffects state ))
                        |> Expect.equal (Ok ( Nothing, [] ))
            , test "closing an open door closes its pair too, plays the door sound, and both default to open" <|
                \_ ->
                    case run "Actor.set_state(doors.street, \"open\", true)\ndoors.street.verb_close(doors.street)\nreturn String.format(\"%s %s\", doors.street.default_verb, doors.diner.default_verb)" of
                        Ok ( value, state ) ->
                            ( value, ( stateOf 3010 state, stateOf 3011 state ), doorEffects state )
                                |> Expect.equal
                                    ( String "verb_open verb_open"
                                    , ( Just "closed", Just "closed" )
                                    , [ "objects/doors/door_close.mp3" ]
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a door's own door_sound plays instead of the default one" <|
                \_ ->
                    run "doors.street.door_sound = { open = \"sliding_open.mp3\", close = \"sliding_close.mp3\" }\ndoors.street.verb_open(doors.street)\ndoors.street.verb_close(doors.street)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects)
                        |> Expect.equal (Ok [ "sliding_open.mp3", "sliding_close.mp3" ])
            , test "the can_* checks follow the door's state" <|
                \_ ->
                    returns "let d = doors.street\nlet closed = String.format(\"%s %s %s\", String.from(d.can_open(d)), String.from(d.can_close(d)), String.from(d.can_use(d)))\nActor.set_state(d, \"open\", true)\nreturn String.format(\"%s / %s %s %s\", closed, String.from(d.can_open(d)), String.from(d.can_close(d)), String.from(d.can_use(d)))"
                        |> Expect.equal (Ok (String "true false false / false true true"))
            , test "using a closed door does nothing" <|
                \_ ->
                    run "doors.street.verb_use(doors.street)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects)
                        |> Expect.equal (Ok [])
            , test "using an open door arrives through its pair, already open, one step into the scene, and the pair defaults to open again" <|
                \_ ->
                    case run "Actor.set_state(doors.street, \"open\", true)\ndoors.street.verb_use(doors.street)\nreturn doors.diner.default_verb" of
                        Ok ( value, state ) ->
                            -- The pair is at (0, 0), its use direction Right: she arrives
                            -- there facing Left, and steps 4 px that way.
                            ( value, Game.findActor 3011 (Zak.game state) |> Maybe.andThen shownBy, ( sceneOf 1000 state, walkTarget 1000 state ) )
                                |> Expect.equal
                                    ( String "verb_open"
                                    , Just { name = "open", playback = Settled }
                                    , ( Just 3, Just (vec2 -4 0) )
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a street exit arrives at the other exit with no state to open, and steps into the scene" <|
                \_ ->
                    run "let exits = {}\nexits.a = define_object(\"a_exit\", { name = \"A Street\", default_verb = \"verb_walk_to\", verb_walk_to = fn(self):\n    exit_scene_from_door(self, exits.b)\n    return nil\nend })\nexits.b = define_object(\"b_exit\", { name = \"Main Street\" })\nexits.a._id = 3020\nexits.b._id = 3021\nexits.a.verb_walk_to(exits.a)\nreturn nil"
                        |> Result.map (\( _, state ) -> ( sceneOf 1000 state, walkTarget 1000 state ))
                        |> Expect.equal (Ok ( Just 4, Just (vec2 -4 0) ))
            , test "hover: a street exit offers to walk there" <|
                \_ ->
                    returns "let exit = define_object(\"a_exit\", { name = \"A Street\", default_verb = \"verb_walk_to\", verb_walk_to = fn(self): return nil end })\nreturn Input.on_hover(exit)"
                        |> Expect.equal (Ok (String "Walk to A Street"))
            , test "hover: a closed door offers to open it, an open one says where it leads" <|
                \_ ->
                    returns "let closed = Input.on_hover(doors.street)\ndoors.street.default_verb = \"verb_use\"\nActor.set_state(doors.street, \"open\", true)\nreturn String.format(\"%s / %s\", closed, Input.on_hover(doors.street))"
                        |> Expect.equal (Ok (String "Open door / Leave the Diner"))
            ]
        , describe "Actor.set_costume(actor, costume)" <|
            [ test "the actor wears the costume at once" <|
                \_ ->
                    taylorAfter "Actor.set_costume(taylor, \"DeloresDancing\")"
                        |> Result.map (Maybe.andThen Actor.sheet)
                        |> Expect.equal (Ok (Just dancingCostume.sheet))
            , test "a costume the game doesn't have is an error" <|
                \_ ->
                    taylorAfter "Actor.set_costume(taylor, \"DeloresFlying\")"
                        |> Expect.equal (Err (Problem "the game has no costume DeloresFlying"))
            , test "the actor stands in it: an animation it was playing stops, as TWP's setCostume does" <|
                \_ ->
                    taylorAfter "Actor.play_animation(taylor, \"airpunch\")\nActor.set_costume(taylor, \"DeloresDancing\")"
                        |> Result.map (Maybe.andThen shownBy >> Maybe.map .name)
                        |> Expect.equal (Ok (Just "stand"))
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.set_costume(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String", got = Number 1 }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_costume({ health = 100 }, \"DeloresDancing\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.set_costume(\"DeloresDancing\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.lock_facing(actor, direction) / Actor.unlock_facing(actor) -- DeloresDev's actorLockFacing" <|
            [ test "lock_facing locks the facing at once" <|
                \_ ->
                    taylorAfter "Actor.lock_facing(taylor, \"Front\")"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .facingLock))
                        |> Expect.equal (Ok (Just Front))
            , test "unlock_facing unlocks it" <|
                \_ ->
                    taylorAfter "Actor.lock_facing(taylor, \"Front\")\nActor.unlock_facing(taylor)"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .facingLock))
                        |> Expect.equal (Ok Nothing)
            , test "an unrecognized direction is a TypeError" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.lock_facing(taylor, \"Sideways\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, for both" <|
                \_ ->
                    [ runWithState "return Actor.lock_facing({ health = 100 }, \"Front\")"
                    , runWithState "return Actor.unlock_facing({ health = 100 })"
                    ]
                        |> List.map
                            (\result ->
                                case result of
                                    Err (TypeError { expected }) ->
                                        expected

                                    _ ->
                                        "no TypeError"
                            )
                        |> Expect.equal [ "an actor table (with an id field)", "an actor table (with an id field)" ]
            , test "wrong argument counts" <|
                \_ ->
                    ( runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.lock_facing(taylor)"
                    , runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.unlock_facing(taylor, \"Front\")"
                    )
                        |> Expect.equal ( Err (WrongArgCount { expected = 2, got = 1 }), Err (WrongArgCount { expected = 1, got = 2 }) )
            ]
        , describe "Actor.remap_animations(actor, remaps) -- DeloresDev's actorRemapAnimation" <|
            [ test "sets the actor's remap at once" <|
                \_ ->
                    taylorAfter "Actor.remap_animations(taylor, { stand = \"climb_stand\", walk = \"climb_walk\" })"
                        |> Result.map (Maybe.map (Actor.save Dict.empty >> .animationRemap >> Maybe.map Dict.toList >> Maybe.withDefault []))
                        |> Expect.equal (Ok (Just [ ( "stand", "climb_stand" ), ( "walk", "climb_walk" ) ]))
            , test "a new table replaces the old one, and {} clears it" <|
                \_ ->
                    ( taylorAfter "Actor.remap_animations(taylor, { stand = \"a\", walk = \"b\" })\nActor.remap_animations(taylor, { walk = \"c\" })"
                    , taylorAfter "Actor.remap_animations(taylor, { stand = \"a\" })\nActor.remap_animations(taylor, {})"
                    )
                        |> Tuple.mapBoth (Result.map (Maybe.map (Actor.save Dict.empty >> .animationRemap >> Maybe.map Dict.toList >> Maybe.withDefault []))) (Result.map (Maybe.map (Actor.save Dict.empty >> .animationRemap >> Maybe.map Dict.toList >> Maybe.withDefault [])))
                        |> Expect.equal ( Ok (Just [ ( "walk", "c" ) ]), Ok (Just []) )
            , test "a name that isn't a string, or remaps that aren't a table, are TypeErrors" <|
                \_ ->
                    [ runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.remap_animations(taylor, { walk = 1 })"
                    , runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.remap_animations(taylor, \"walk\")"
                    ]
                        |> List.map
                            (\result ->
                                case result of
                                    Err (TypeError { expected }) ->
                                        expected

                                    _ ->
                                        "no TypeError"
                            )
                        |> Expect.equal [ "an animation name", "a table of animation names" ]
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.remap_animations(taylor)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.resolveAnimation: the remap, then the facing suffix" <|
            let
                flat name =
                    Animation name Nothing Nothing True (Frames []) Nothing []

                animations =
                    [ flat "climb_walk_back", flat "walk_back", flat "stand_back", flat "climb_stand_back" ]

                onLadder =
                    Actor.character 1000 "Hero"
                        |> Actor.setFacingLock (Just Back)
                        |> Actor.setAnimationRemap (Dict.fromList [ ( "walk", "climb_walk" ), ( "climb_walk", "walk" ) ])

                resolve actor name =
                    Actor.resolveAnimation actor name animations |> Maybe.map .name
            in
            [ test "a remapped name shows its remap, with the facing suffix after" <|
                \_ ->
                    resolve onLadder "walk"
                        |> Expect.equal (Just "climb_walk_back")
            , test "a name the remap doesn't have is left alone" <|
                \_ ->
                    resolve onLadder "stand"
                        |> Expect.equal (Just "stand_back")
            , test "one level only: a remapped name isn't remapped again" <|
                \_ ->
                    resolve onLadder "climb_walk"
                        |> Expect.equal (Just "walk_back")
            , test "an empty remap shows the usual animation" <|
                \_ ->
                    resolve (Actor.setAnimationRemap Dict.empty onLadder) "walk"
                        |> Expect.equal (Just "walk_back")
            ]
        , describe "Actor.face(actor, direction) -- folds actorTurnTo/actorFace into one instant facing change (design/Actor Functions.md)" <|
            [ test "turns the actor at once" <|
                \_ ->
                    taylorAfter "Actor.face(taylor, \"Back\")"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .direction))
                        |> Expect.equal (Ok (Just Back))
            , test "an unrecognized direction string is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.face(taylor, \"Sideways\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.face({ health = 100 }, \"Back\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.face(\"Back\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.set_use_position(actor, target) -- DeloresDev's actorUsePos(actor, spot)" <|
            [ test "copies the target's use place as a fixed one (a spot, here a stand-in table with the id of one the game has)" <|
                \_ ->
                    taylorAfter "Actor.set_use_position(taylor, { _id = 3002 })"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .usePlace))
                        |> Expect.equal (Ok (Just { position = vec2 0 0, facing = Front }))
            , test "a target with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.set_use_position(taylor, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a spot, an object or an actor (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_use_position({ health = 100 }, { _id = 3200 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count: the old position-and-direction form is gone" <|
                \_ ->
                    runWithState "return Actor.set_use_position({ _id = 1000 }, { x = 1, y = 2 }, \"Front\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
            ]
        , describe "Actor.use_position(actor) -- DeloresDev's objectUsePos and objectUseDir" <|
            [ test "a character with one: where it's used from, and the direction" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nActor.set_use_position(taylor, { _id = 3002 })\nlet use = Actor.use_position(taylor)\nreturn String.format(\"%s %s %s\", use.x, use.y, use.direction)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "0 0 Front"))
            , test "a character with none set: nil, it's walked up to instead" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.use_position(taylor)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok Nil)
            ]
        , describe "Actor.stop_walking(actor) -- mirrors silence's own \"remove a specific motor kind\" shape, against Walking instead of Talking" <|
            [ test "ends the walk where she is" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", { health = 100 })\nActor.walk_to(taylor, { x = 10, y = 20 })\nActor.stop_walking(taylor)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok Nothing)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.stop_walking({ health = 100 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.stop_walking()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Actor.walk_forward(actor, distance)" <|
            [ test "walks the distance the way she faces" <|
                \_ ->
                    walkAfter "let taylor = define_actor(\"Taylor\", { health = 100 })\nActor.face(taylor, \"Left\")\nActor.walk_forward(taylor, 50)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Just (vec2 -50 0)))
            , test "a non-number distance is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.walk_forward(taylor, "far")
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "Number" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.walk_forward({ health = 100 }, 50)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.walk_forward(50)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.set_hotspot(actor, top_left, bottom_right) -- closes a real gap: only JSON-driven objects got a real clickable hotspot before this, a define_actor'd actor was stuck at Rect.zero forever" <|
            [ test "sets the hotspot from its two corners, over define_actor's default one" <|
                \_ ->
                    taylorAfter "Actor.set_hotspot(taylor, { x = -10, y = -5 }, { x = 10, y = 40 })"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .hotspot))
                        |> Expect.equal (Ok (Just { x = -10, y = -5, width = 20, height = 45 }))
            , test "a corner table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.set_hotspot(taylor, { nope = 1 }, { x = 18, y = 70 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "two { x, y } corner tables" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_hotspot({ health = 100 }, { x = -18, y = 0 }, { x = 18, y = 70 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.set_hotspot({ x = -18, y = 0 }, { x = 18, y = 70 })"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Actor.set_layer_visible(actor, layer, visible) / Actor.show_layer(actor, layer) / Actor.hide_layer(actor, layer)" <|
            [ test "set_layer_visible hides and shows" <|
                \_ ->
                    [ taylorAfter "Actor.set_layer_visible(taylor, \"head1\", false)"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .hiddenLayers) >> Maybe.map (Set.member "head1"))
                    , taylorAfter "Actor.set_layer_visible(taylor, \"pirate_hat\", true)"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .hiddenLayers) >> Maybe.map (Set.member "pirate_hat"))
                    ]
                        |> Expect.equal [ Ok (Just True), Ok (Just False) ]
            , test "hide_layer hides" <|
                \_ ->
                    taylorAfter "Actor.hide_layer(taylor, \"head1\")"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .hiddenLayers) >> Maybe.map (Set.member "head1"))
                        |> Expect.equal (Ok (Just True))
            , test "show_layer shows" <|
                \_ ->
                    taylorAfter "Actor.show_layer(taylor, \"pirate_hat\")"
                        |> Result.map (Maybe.andThen (Actor.save Dict.empty >> .hiddenLayers) >> Maybe.map (Set.member "pirate_hat"))
                        |> Expect.equal (Ok (Just False))
            , test "an actor argument with no id field is a TypeError, not a crash (hide_layer)" <|
                \_ ->
                    case runWithState "return Actor.hide_layer({ health = 100 }, \"pirate_hat\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-Bool third argument is a TypeError (set_layer_visible)" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.set_layer_visible(taylor, \"pirate_hat\", 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "Bool" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-String second argument is a TypeError (hide_layer)" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.hide_layer(taylor, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "String" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "show_layer and hide_layer take no third argument" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.hide_layer(taylor, \"head1\", false)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
            , test "wrong argument count (set_layer_visible)" <|
                \_ ->
                    runWithState "return Actor.set_layer_visible(\"pirate_hat\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 1 }))
            ]
        , describe "Actor.setLayerVisible (backs set_layer_visible, show_layer, hide_layer)" <|
            [ test "visible = False adds the layer to hiddenLayers" <|
                \_ ->
                    Actor.character 1000 "Taylor"
                        |> Actor.setLayerVisible "pirate_hat" False
                        |> Actor.save Dict.empty
                        |> .hiddenLayers
                        |> Maybe.map (Set.member "pirate_hat")
                        |> Expect.equal (Just True)
            , test "visible = True removes it again" <|
                \_ ->
                    Actor.character 1000 "Taylor"
                        |> Actor.setLayerVisible "pirate_hat" False
                        |> Actor.setLayerVisible "pirate_hat" True
                        |> Actor.save Dict.empty
                        |> .hiddenLayers
                        |> Maybe.map (Set.member "pirate_hat")
                        |> Expect.equal (Just False)
            ]
        , describe "Actor.visibleLayers (pure -- which of a layered animation's own layers should draw, no SpriteSheet/WebGL involved)" <|
            [ test "a layer in hiddenLayers is excluded" <|
                \_ ->
                    let
                        actor =
                            Actor.character 1000 "Taylor" |> Actor.setLayerVisible "pirate_hat" False

                        layers =
                            [ testLayer "body", testLayer "pirate_hat" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                        |> Expect.equal [ "body" ]
            , test "blink is a plain layer: drawn unless hidden, whatever the actor does (the scripts toggle it, start_blinking)" <|
                \_ ->
                    let
                        actor =
                            Actor.character 1000 "Taylor" |> Actor.setAnimation "kick" Settled

                        layers =
                            [ testLayer "body", testLayer "blink" ]
                    in
                    ( Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                    , Actor.visibleLayers (Time.millisToPosix 0) (Actor.setLayerVisible "blink" False actor) layers
                        |> List.map (\( _, layer ) -> layer.name)
                    )
                        |> Expect.equal ( [ "body", "blink" ], [ "body" ] )
            , test "original list index is preserved through filtering, not the post-filter position" <|
                \_ ->
                    let
                        actor =
                            Actor.character 1000 "Taylor" |> Actor.setLayerVisible "head1" False

                        layers =
                            [ testLayer "body", testLayer "head1", testLayer "pirate_hat" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map Tuple.first
                        |> Expect.equal [ 0, 2 ]
            , describe "a talking actor's mouth (measured from DeloresDev: one of head1-head5 every 0.11 s, at random)" <|
                let
                    headLayers =
                        List.map (\n -> testLayer ("head" ++ String.fromInt n)) (List.range 1 6)

                    layers =
                        testLayer "body" :: headLayers

                    -- What DeloresDev's `hideDefaultLayers` leaves: head1 shown.
                    resting actor =
                        List.foldl (\n -> Actor.setLayerVisible ("head" ++ String.fromInt n) False) actor (List.range 2 6)

                    talking id =
                        Actor.character id "Taylor" |> resting |> Actor.say Color.white 1 "Hello there, how are you?" []

                    shown millis actor layerList =
                        Actor.visibleLayers (Time.millisToPosix millis) actor layerList
                            |> List.map (\( _, layer ) -> layer.name)

                    -- The head shown in each of `count` consecutive 110 ms slots.
                    headsOver count actor layerList =
                        List.range 0 (count - 1)
                            |> List.map (\slot -> shown (slot * 110 + 55) actor layerList |> List.filter (String.startsWith "head"))
                in
                [ test "exactly one head draws, and the body still does" <|
                    \_ ->
                        shown 500 (talking 1000) layers
                            |> Expect.all
                                [ List.member "body" >> Expect.equal True
                                , List.filter (String.startsWith "head") >> List.length >> Expect.equal 1
                                ]
                , test "only head1 to head5, each about a fifth of the time" <|
                    \_ ->
                        let
                            picks =
                                headsOver 500 (talking 1000) layers |> List.concat

                            share name =
                                toFloat (List.length (List.filter ((==) name) picks)) / 500
                        in
                        ( List.length picks, List.map share [ "head1", "head2", "head3", "head4", "head5", "head6" ] |> List.map (\s -> s > 0.12 && s < 0.28) )
                            |> Expect.equal ( 500, [ True, True, True, True, True, False ] )
                , test "the same head all through a slot" <|
                    \_ ->
                        List.map (\millis -> shown millis (talking 1000) layers) [ 2210, 2260, 2309 ]
                            |> (\all -> List.map ((==) (shown 2210 (talking 1000) layers)) all)
                            |> Expect.equal [ True, True, True ]
                , test "picked again from slot to slot, repeats allowed" <|
                    \_ ->
                        let
                            heads =
                                headsOver 200 (talking 1000) layers

                            changes =
                                List.map2 (/=) heads (List.drop 1 heads) |> List.filter identity |> List.length
                        in
                        -- An even pick out of five changes 80% of the time.
                        Expect.all [ Expect.greaterThan 140, Expect.lessThan 180 ] changes
                , test "two actors talking at once move their mouths differently" <|
                    \_ ->
                        headsOver 50 (talking 1000) layers |> Expect.notEqual (headsOver 50 (talking 1001) layers)
                , test "a head the animation lacks shows as head1" <|
                    \_ ->
                        let
                            fewer =
                                [ testLayer "body", testLayer "head1", testLayer "head2" ]

                            picks =
                                headsOver 200 (talking 1000) fewer |> List.concat
                        in
                        ( List.all (\name -> name == "head1" || name == "head2") picks
                        , List.length (List.filter ((==) "head1") picks) > 120
                        )
                            |> Expect.equal ( True, True )
                , test "head6 isn't a head: shown by the scripts, it draws next to the picked one" <|
                    \_ ->
                        let
                            withHead6 =
                                talking 1000 |> Actor.setLayerVisible "head6" True
                        in
                        headsOver 20 withHead6 layers
                            |> List.all (\heads -> List.length heads == 2 && List.member "head6" heads)
                            |> Expect.equal True
                , test "a silent actor shows the scripts' heads: head1" <|
                    \_ ->
                        shown 500 (Actor.character 1000 "Taylor" |> resting) layers
                            |> Expect.equal [ "body", "head1" ]
                , test "when the scripts hid head1 (another head set), the heads keep following hiddenLayers" <|
                    \_ ->
                        let
                            otherSet =
                                talking 1000 |> Actor.setLayerVisible "head1" False
                        in
                        shown 500 otherSet (layers ++ [ testLayer "head_nm1" ])
                            |> Expect.equal [ "body", "head_nm1" ]
                ]
            ]
        , describe "Actor.renderScale (the scene's scale curve applies by kind, not by the animation's shape)"
            [ test "a character follows the scene's scale" <|
                \_ ->
                    Actor.renderScale 0.6 (Actor.character 1000 "Taylor")
                        |> Expect.within (Expect.Absolute 0.0001) 0.6
            , test "a scene object always draws at 1" <|
                \_ ->
                    Actor.renderScale 0.6 (Actor.object 3000 "radio")
                        |> Expect.within (Expect.Absolute 0.0001) 1
            ]
        , describe "Actor.place(actor, scene, target) -- DeloresDev's actorAt(actor, room, pos|object|actor)" <|
            [ test "a position: she's in the scene there at once, facing as she did, and stops walking" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", {})\nActor.walk_to(taylor, { x = 90, y = 90 })\nActor.face(taylor, \"Left\")\nActor.place(taylor, diner, { x = 10, y = 20 })\nlet p = Actor.position(taylor)\nreturn String.format(\"%d %d %s\", p.x, p.y, Actor.is_walking(taylor))"
                        |> Expect.equal (Ok ( String "10 20 false", Just ( Just 3, vec2 10 20, Left ) ))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let diner = define_scene("Diner", {})
                            return Actor.place({ health = 100 }, diner, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a scene argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.place(taylor, { name = "nope" }, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a position table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            let diner = define_scene("Diner", {})
                            return Actor.place(taylor, diner, { nope = 1 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a { x, y } position, or an object, spot or actor table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a spot of that scene: at its position, facing its facing" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", { daveSpot1 = define_object(\"daveSpot1\", {}) })\nActor.face(taylor, \"Left\")\nActor.place(taylor, diner, diner.daveSpot1)\nreturn nil"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( Just 3, vec2 0 0, Front )))
            , test "another actor: at its use position too" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", { daveSpot1 = define_object(\"daveSpot1\", {}) })\nlet bob = define_actor(\"Bob\", {})\nActor.place(bob, diner, { x = 50, y = 60 })\nActor.set_use_position(bob, diner.daveSpot1)\nActor.place(taylor, diner, bob)\nreturn nil"
                        |> Result.map Tuple.second
                        |> Expect.equal (Ok (Just ( Just 3, vec2 0 0, Front )))
            , test "another actor with no use position is an error" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", {})\nlet bob = define_actor(\"Bob\", {})\nActor.place(bob, diner, { x = 50, y = 60 })\nActor.place(taylor, diner, bob)\nreturn nil"
                        |> Expect.equal (Err (Problem "Actor.place: Bob has no use position"))
            , test "a spot of another scene is a TypeError" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", {})\nActor.place(taylor, diner, { _id = 3002, _scene_id = 99 })\nreturn nil"
                        |> isTypeError "an object or spot of that same scene"
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.place(1, 2)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Actor.remove(actor) -- DeloresDev's actorAt(actor, Void, ...)" <|
            [ test "she's in no scene, no longer in_scene, and stops walking" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", {})\nActor.place(taylor, diner, { x = 10, y = 20 })\nActor.walk_to(taylor, { x = 90, y = 90 })\nActor.remove(taylor)\nreturn String.format(\"%s %s\", Actor.in_scene(taylor, diner), Actor.is_walking(taylor))"
                        |> Result.map (Tuple.mapSecond (Maybe.map (\( scene, _, _ ) -> scene)))
                        |> Expect.equal (Ok ( String "false false", Just Nothing ))
            , test "place puts her back" <|
                \_ ->
                    placeAfter "let diner = define_scene(\"Diner\", {})\nActor.place(taylor, diner, { x = 10, y = 20 })\nActor.remove(taylor)\nActor.place(taylor, diner, { x = 30, y = 40 })\nreturn Actor.in_scene(taylor, diner)"
                        |> Expect.equal (Ok ( Bool True, Just ( Just 3, vec2 30 40, Right ) ))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    runWithState "return Actor.remove({ health = 100 })"
                        |> isTypeError "an actor table (with an id field)"
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.remove()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , test "the Actor namespace is not part of the language's own stdlib -- absent unless a caller wires Engine.Actor.natives in, unlike Math/String/print/type" <|
            \_ ->
                (Zak.init () [] |> Zak.run "return Actor.say_line(nil, \"Hi\")" |> Result.map Tuple.first)
                    |> Result.mapError Zak.errorProblem
                    |> Expect.equal (Err (UndefinedName "Actor"))
        , describe "the current animation (Actor.animation): one, unless the actor shows nothing" <|
            let
                flat name loop =
                    Animation name Nothing Nothing loop (Frames []) Nothing []

                currentName actor =
                    shownBy actor |> Maybe.map .name
            in
            [ test "a character starts on a looping stand" <|
                \_ ->
                    shownBy (Actor.character 1000 "Taylor")
                        |> Expect.equal (Just { name = "stand", playback = Playing { startTime = Time.millisToPosix 0, loop = True } })
            , test "starting a walk plays walk, arriving plays stand again" <|
                \_ ->
                    let
                        walking =
                            Actor.character 1000 "Taylor" |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 10 0) Nothing

                        ( _, arrived ) =
                            walking |> Actor.update 1.0 |> Tuple.second |> Actor.update 1.0
                    in
                    ( currentName walking, currentName arrived )
                        |> Expect.equal ( Just "walk", Just "stand" )
            , test "stop_walking mid-walk goes back to stand" <|
                \_ ->
                    Actor.character 1000 "Taylor"
                        |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 10 0) Nothing
                        |> Actor.stopWalking
                        |> currentName
                        |> Expect.equal (Just "stand")
            , test "stop_walking when not walking leaves a played animation alone" <|
                \_ ->
                    Actor.character 1000 "Taylor"
                        |> Actor.setAnimation "kick" Settled
                        |> Actor.stopWalking
                        |> currentName
                        |> Expect.equal (Just "kick")
            , test "setState records the label and plays the animation of the same name" <|
                \_ ->
                    let
                        door =
                            Actor.object 3002 "door"
                                |> wearing [ flat "closed" False, flat "open" False ]
                                |> Actor.setAnimation "closed" Settled
                    in
                    Actor.setState "open" Settled door
                        |> (\a -> ( Actor.state a, shownBy a ))
                        |> Expect.equal ( Just "open", Just { name = "open", playback = Settled } )
            , describe "stateWarning (a state the object's costume has no animation for)"
                (let
                    poster =
                        Actor.object 3000 "poster" |> wearing [ flat "on" False, flat "off" False ]
                 in
                 [ test "a state its costume has: no warning" <|
                    \_ -> Actor.stateWarning "on" poster |> Expect.equal Nothing
                 , test "a state its costume lacks: a warning naming the art it has" <|
                    \_ ->
                        Actor.stateWarning "lit" poster
                            |> Expect.equal (Just "poster has no \"lit\" animation, so it shows nothing (its art has: on, off)")
                 , test "an object with no animations at all: its state is plain data, no warning" <|
                    \_ -> Actor.stateWarning "open" (Actor.object 3001 "exit") |> Expect.equal Nothing
                 ]
                )
            , test "setState to gone makes the object non-interactive, and another state doesn't undo it" <|
                \_ ->
                    let
                        bottle =
                            Actor.object 3003 "bottle" |> Actor.setState "gone" Settled
                    in
                    ( Actor.isInteractive bottle, Actor.isInteractive (Actor.setState "here" Settled bottle) )
                        |> Expect.equal ( False, False )
            , test "what each kind is: drawn (a character, an object, a prop), clickable (a character, an object)" <|
                \_ ->
                    [ Actor.character 1000 "Taylor", Actor.object 3001 "radio", Actor.prop 3002 "flies", Actor.spot 3003 "daveSpot1" Front, Actor.trigger 3004 "gasOffTrigger" Engine.Rect.zero ]
                        |> List.map (\actor -> ( Actor.isDrawn actor, Actor.isClickable actor ))
                        |> Expect.equal [ ( True, True ), ( True, True ), ( True, False ), ( False, False ), ( False, False ) ]
            , test "a prop keeps a state too, gone included; a character, a spot or a trigger has none" <|
                \_ ->
                    [ Actor.prop 3004 "dollEyes"
                    , Actor.character 1000 "Taylor"
                    , Actor.spot 3005 "daveSpot1" Front
                    , Actor.trigger 3006 "gasOffTrigger" Engine.Rect.zero
                    ]
                        |> List.map (Actor.setState "gone" Settled >> Actor.state)
                        |> Expect.equal [ Just "gone", Nothing, Nothing, Nothing ]
            , test "any other state leaves interactive alone" <|
                \_ ->
                    Actor.object 3002 "door"
                        |> Actor.setState "open" Settled
                        |> Actor.isInteractive
                        |> Expect.equal True
            , test "setState on an object showing nothing (no default art) shows that state" <|
                \_ ->
                    artless 3004 "poster"
                        |> Actor.setState "on" Settled
                        |> (\a -> ( Actor.state a, shownBy a ))
                        |> Expect.equal ( Just "on", Just { name = "on", playback = Settled } )
            ]
        , describe "Actor.settleIfFinished / Actor.isAnimating (TWP's Anim::disable and isAnimating)" <|
            let
                at ms =
                    Time.millisToPosix ms

                -- 3 frames at the 10 fps default: 300 ms to play through.
                flare loop =
                    Animation "flare" Nothing Nothing loop (Frames [ "a", "b", "c" ]) Nothing []

                layer fps frameCount =
                    Layer "layer" Nothing fps (List.repeat frameCount "f") [] []

                -- One frame at 10 fps (100 ms) and three at 4 fps (750 ms).
                layered =
                    Animation "layered" Nothing Nothing False (Layers [ layer Nothing 1, layer (Just 4) 3 ]) Nothing []

                gone =
                    Animation "gone" Nothing Nothing False (Frames []) Nothing []

                showing name loop =
                    Actor.object 3005 "fireball"
                        |> Actor.setAnimation name (Playing { startTime = at 1000, loop = loop })

                playback actor =
                    shownBy actor |> Maybe.map .playback
            in
            [ test "a non-looping animation keeps playing until played through, then settles" <|
                \_ ->
                    ( showing "flare" False |> wearing [ flare False ] |> Actor.settleIfFinished (at 1299) |> playback
                    , showing "flare" False |> wearing [ flare False ] |> Actor.settleIfFinished (at 1300) |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = False }), Just Settled )
            , test "a looping one never settles, asked to loop or authored to" <|
                \_ ->
                    ( showing "flare" True |> wearing [ flare False ] |> Actor.settleIfFinished (at 9000) |> playback
                    , showing "flare" False |> wearing [ flare True ] |> Actor.settleIfFinished (at 9000) |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = True }), Just (Playing { startTime = at 1000, loop = False }) )
            , test "a layered one settles once its slowest layer is done" <|
                \_ ->
                    ( showing "layered" False |> wearing [ layered ] |> Actor.settleIfFinished (at 1500) |> playback
                    , showing "layered" False |> wearing [ layered ] |> Actor.settleIfFinished (at 1750) |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = False }), Just Settled )
            , test "one with no frames, or a name the actor doesn't have, settles at once" <|
                \_ ->
                    ( showing "gone" False |> wearing [ gone ] |> Actor.settleIfFinished (at 1000) |> playback
                    , showing "missing" False |> wearing [ flare False ] |> Actor.settleIfFinished (at 1000) |> playback
                    )
                        |> Expect.equal ( Just Settled, Just Settled )
            , test "the name resolves with the facing suffix, as when drawing" <|
                \_ ->
                    Actor.character 1000 "Dave"
                        |> Actor.setDirection Front
                        |> Actor.setAnimation "cooking" (Playing { startTime = at 1000, loop = False })
                        |> wearing [ { gone | name = "cooking_front", content = Frames [ "a", "b", "c" ] } ]
                        |> Actor.settleIfFinished (at 1200)
                        |> playback
                        |> Expect.equal (Just (Playing { startTime = at 1000, loop = False }))
            , describe "triggersReached (which frames an animation that just replaced another fires)" <|
                let
                    -- `step` on the second of two frames, 100 ms each.
                    walk =
                        { gone | name = "walk_front", content = Frames [ "a", "b" ], triggers = [ Nothing, Just "step" ] }

                    walking =
                        Actor.character 1000 "Dave"
                            |> Actor.setDirection Front
                            |> Actor.setAnimation "walk" Animation.looping
                in
                [ test "the same animation as before fires the frame it moved on to" <|
                    \_ ->
                        walking
                            |> wearing [ walk ]
                            |> Actor.triggersReached (at 1050) (at 1110) (shownBy walking)
                            |> Expect.equal [ "step" ]
                , test "a shared-clock loop that just came in fires nothing on the frame it shows first" <|
                    \_ ->
                        walking
                            |> wearing [ walk ]
                            |> Actor.triggersReached (at 1050) (at 1110) (Just { name = "stand", playback = Animation.looping })
                            |> Expect.equal []
                , test "an animation played since before counts from its own start" <|
                    \_ ->
                        Actor.character 1000 "Dave"
                            |> Actor.setDirection Front
                            |> Actor.setAnimation "walk" (Playing { startTime = at 1000, loop = False })
                            |> wearing [ walk ]
                            |> Actor.triggersReached (at 1000) (at 1110) (Just { name = "stand", playback = Animation.looping })
                            |> Expect.equal [ "step" ]
                ]
            , test "isAnimating: playing is animating, settled isn't, nor stand, nor nothing" <|
                \_ ->
                    [ showing "flare" False
                    , showing "walk" True
                    , showing "flare" False |> Actor.setAnimation "flare" Settled
                    , showing "stand" True
                    , artless 3005 "flare"
                    ]
                        |> List.map Actor.isAnimating
                        |> Expect.equal [ True, True, False, False, False ]
            , test "Actor.is_animating is true at once after set_state and play_animation, false after an instant state or stand" <|
                \_ ->
                    runWithState
                        """
                        let fireball = define_object("fireball", {})
                        fireball._id = 3001
                        fireball._is_animating = false
                        let seen = {}
                        Actor.set_state(fireball, "flare_up_down")
                        seen.a = Actor.is_animating(fireball)
                        Actor.set_state(fireball, "gone", true)
                        seen.b = Actor.is_animating(fireball)
                        Actor.play_animation(fireball, "flare_loop", true)
                        seen.c = Actor.is_animating(fireball)
                        Actor.play_animation(fireball, "stand")
                        seen.d = Actor.is_animating(fireball)
                        return String.format("%s %s %s %s", String.from(seen.a), String.from(seen.b), String.from(seen.c), String.from(seen.d))
                        """
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "true false true false"))
            ]
        , describe "actorZOrder / objectZOrder (moved here from Engine.Scene -- only ever consumed here and in Main.elm; see Main.elm's own AnimationFrame refresh -- confirmed against real engines/twp source, 'actors typically have a sort order of their Y position')" <|
            [ test "actorZOrder reuses objectZOrder's own formula/offset, not a separate scheme" <|
                \_ ->
                    Actor.actorZOrder 180 100 |> Expect.equal (Actor.objectZOrder (180 - 100))
            , test "an actor at the very back of a scene keys under every real object zOrder for that scene's own height (holds up to sceneHeight; real zOrder never exceeds it in practice -- Diner's own real range is 44-168, well under its 180 height)" <|
                \_ ->
                    let
                        key =
                            Actor.actorZOrder 180 0
                    in
                    List.range 1 179
                        |> List.map Actor.objectZOrder
                        |> List.all (\objectKey -> key < objectKey)
                        |> Expect.equal True
            , test "an actor at the very front of any scene (y = sceneHeight) keys at or above every real object" <|
                \_ ->
                    let
                        key =
                            Actor.actorZOrder 180 180
                    in
                    List.range 1 200
                        |> List.map Actor.objectZOrder
                        |> List.all (\objectKey -> key >= objectKey)
                        |> Expect.equal True
            , test "the BookStore's top-shelf objects (zOrder up to 1555) key in front of the background and behind the foreground layers" <|
                \_ ->
                    [ Actor.objectZOrder 1555, Actor.objectZOrder -24 ]
                        -- The background keys 0, the nearest foreground layer 10001
                        -- (`Engine.Scene.layerZOrder`).
                        |> List.map (\key -> key > 0 && key < 10001)
                        |> Expect.equal [ True, True ]
            , test "Diner's own real numbers: an actor at Dave's authored spot (y = 104) draws behind kitchen (zOrder 74)" <|
                \_ ->
                    Actor.actorZOrder 180 104 |> Expect.lessThan (Actor.objectZOrder 74)
            , test "Diner's own real numbers: an actor further into the scene (y = 150) draws in front of kitchen (zOrder 74)" <|
                \_ ->
                    Actor.actorZOrder 180 150 |> Expect.greaterThan (Actor.objectZOrder 74)
            ]
        , describe "Input.on_hover(object) (shared/SystemHelpers.zak, ported from SystemHelpers.dinky -- the hover text / cursor sentence)" <|
            let
                hover body =
                    runWithState body |> Result.map Tuple.first
            in
            [ test "label + name, default_verb unset -> falls back to verb_look_at" <|
                \_ ->
                    hover """
                        let hotDog = { name = "hot dog", verb_look_at = fn(self): return nil end }
                        return Input.on_hover(hotDog)
                        """
                        |> Expect.equal (Ok (String "Look at hot dog"))
            , test "an explicit default_verb picks its own label" <|
                \_ ->
                    hover """
                        let radio = { name = "radio", default_verb = "verb_use", verb_use = fn(self): return nil end }
                        return Input.on_hover(radio)
                        """
                        |> Expect.equal (Ok (String "Use radio"))
            , test "<verb>_desc replaces the whole sentence" <|
                \_ ->
                    hover """
                        let door = { name = "door", default_verb = "verb_use", verb_use_desc = "Enter Diner", verb_use = fn(self): return nil end }
                        return Input.on_hover(door)
                        """
                        |> Expect.equal (Ok (String "Enter Diner"))
            , test "no name -> nil (nothing shown)" <|
                \_ ->
                    hover """
                        let thing = { verb_look_at = fn(self): return nil end }
                        return Input.on_hover(thing)
                        """
                        |> Expect.equal (Ok Nil)
            , test "a default verb the object doesn't have -> nil" <|
                \_ ->
                    hover """
                        let dave = { name = "Dave", default_verb = "verb_talk_to" }
                        return Input.on_hover(dave)
                        """
                        |> Expect.equal (Ok Nil)
            , test "can_<verb> saying no -> nil" <|
                \_ ->
                    hover """
                        let radio = { name = "radio", default_verb = "verb_use",
                            verb_use = fn(self): return nil end,
                            can_use = fn(self, noun2): return false end }
                        return Input.on_hover(radio)
                        """
                        |> Expect.equal (Ok Nil)
            , test "name can be a function of its object (real getValue)" <|
                \_ ->
                    hover """
                        let glass = { filled = true, verb_look_at = fn(self): return nil end,
                            name = fn(self):
                                if self.filled:
                                    return "glass of water"
                                end
                                return "empty glass"
                            end }
                        return Input.on_hover(glass)
                        """
                        |> Expect.equal (Ok (String "Look at glass of water"))
            , test "an object whose only verb is verb_walk_to hovers with it (registerVerbs' chain)" <|
                \_ ->
                    hover """
                        let exit = { name = "Main Street", verb_walk_to = fn(self): return nil end }
                        return Input.on_hover(exit)
                        """
                        |> Expect.equal (Ok (String "Walk to Main Street"))
            , test "a verb with no label (verb_instant's empty one) -> just the name, no leading space" <|
                \_ ->
                    hover """
                        let sign = { name = "sign", default_verb = "verb_instant", verb_instant = fn(self): return nil end }
                        return Input.on_hover(sign)
                        """
                        |> Expect.equal (Ok (String "sign"))
            ]
        , describe "default_verb(object) (shared/VerbHelpers.zak -- registerVerbs' fallback chain, then _clickedDownAt's checks)" <|
            let
                defaultVerb fields =
                    runWithState ("return default_verb(" ++ fields ++ ")") |> Result.map Tuple.first

                verb name =
                    name ++ " = fn(self): return nil end"
            in
            [ test "an explicit default_verb wins over the chain" <|
                \_ ->
                    defaultVerb ("{ default_verb = \"verb_use\", " ++ verb "verb_use" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "verb_use"))
            , test "no default_verb: verb_look_at comes before verb_walk_to" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_walk_to" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "verb_look_at"))
            , test "no default_verb: verb_examine, verb_read, verb_look_at_far and verb_instant are each picked on their own" <|
                \_ ->
                    [ "verb_examine", "verb_read", "verb_look_at_far", "verb_instant" ]
                        |> List.map (\name -> defaultVerb ("{ " ++ verb name ++ " }"))
                        |> Expect.equal [ Ok (String "verb_examine"), Ok (String "verb_read"), Ok (String "verb_look_at_far"), Ok (String "verb_instant") ]
            , test "no default_verb: verb_walk_to alone is picked" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_walk_to" ++ " }")
                        |> Expect.equal (Ok (String "verb_walk_to"))
            , test "a verb outside the chain is never picked without default_verb" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_use" ++ " }")
                        |> Expect.equal (Ok Nil)
            , test "no verbs at all -> nil" <|
                \_ ->
                    defaultVerb "{ name = \"thing\" }"
                        |> Expect.equal (Ok Nil)
            , test "an explicit default_verb the object doesn't have -> nil" <|
                \_ ->
                    defaultVerb "{ default_verb = \"verb_talk_to\" }"
                        |> Expect.equal (Ok Nil)
            , test "can_<verb> saying no -> nil" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_look_at" ++ ", can_look_at = fn(self, noun2): return false end }")
                        |> Expect.equal (Ok Nil)
            ]
        , describe "Input.verb_menu(object) (shared/VerbHelpers.zak -- the verb pop-up's rows, real openVerbsFor)" <|
            let
                -- Each row as "verb=label", joined with "|", so a whole
                -- menu compares as one string.
                rows fields =
                    runWithState
                        ("let text = \"\"\nfor row in Input.verb_menu("
                            ++ fields
                            ++ "):\n    text = String.format(\"%s|%s=%s\", text, row.verb, row.label)\nend\nreturn text"
                        )
                        |> Result.map Tuple.first

                verb name =
                    name ++ " = fn(self): return nil end"
            in
            [ test "rows follow master_verb_list order, not the table's" <|
                \_ ->
                    rows ("{ " ++ verb "verb_pick_up" ++ ", " ++ verb "verb_look_at" ++ ", " ++ verb "verb_walk_to" ++ " }")
                        |> Expect.equal (Ok (String "|verb_walk_to=Walk to|verb_look_at=Look at|verb_pick_up=Pick up"))
            , test "a can_<verb> saying no leaves that verb out" <|
                \_ ->
                    rows ("{ " ++ verb "verb_open" ++ ", " ++ verb "verb_close" ++ ", can_open = fn(self, noun2): return false end }")
                        |> Expect.equal (Ok (String "|verb_close=Close"))
            , test "two-noun verbs (verb_use_with_list) are never listed" <|
                \_ ->
                    rows ("{ " ++ verb "verb_give_to" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "|verb_look_at=Look at"))
            , test "<verb>_text replaces the label, and may be a function" <|
                \_ ->
                    rows ("{ " ++ verb "verb_use" ++ ", verb_use_text = \"Enter\", " ++ verb "verb_open" ++ ", verb_open_text = fn(self): return \"Pry\" end }")
                        |> Expect.equal (Ok (String "|verb_use=Enter|verb_open=Pry"))
            , test "fields that aren't functions, and _desc/_text fields, aren't verbs" <|
                \_ ->
                    rows "{ name = \"thing\", verb_look_at = \"not a function\", verb_use_desc = \"Enter Diner\" }"
                        |> Expect.equal (Ok (String ""))
            ]
        , describe "Inventory (shared/Inventory.zak, ported from InventoryHelpers.dinky -- items are plain Zak tables, owned per actor)" <|
            let
                run body =
                    runWithState body |> Result.map Tuple.first

                setup =
                    """
                    let hero = define_actor("Hero", {})
                    let sidekick = define_actor("Sidekick", {})
                    let key = Inventory.define("key", { icon = "jail_key", name = "key" })
                    """
            in
            [ test "Inventory.add adds the item to that actor's inventory" <|
                \_ ->
                    run (setup ++ "Inventory.add(key, hero)\nreturn Array.length(Inventory.of(hero))")
                        |> Expect.equal (Ok (Number 1))
            , test "picking up plays the pickup sound, unless silent" <|
                \_ ->
                    runWithState (setup ++ "Inventory.add(key, hero)\nInventory.add(key, sidekick, true)\nreturn nil")
                        |> Result.map (Tuple.second >> playing)
                        |> Expect.equal (Ok [ "objects/misc/pickup.mp3" ])
            , test "picking up the same item twice keeps one (the real pickupObject would duplicate it)" <|
                \_ ->
                    run (setup ++ "Inventory.add(key, hero)\nInventory.add(key, hero)\nreturn Array.length(Inventory.of(hero))")
                        |> Expect.equal (Ok (Number 1))
            , test "inventories are per actor" <|
                \_ ->
                    run (setup ++ "Inventory.add(key, hero)\nreturn String.format(\"%s %s\", String.from(Inventory.contains(key, hero)), String.from(Inventory.contains(key, sidekick)))")
                        |> Expect.equal (Ok (String "true false"))
            , test "Inventory.contains defaults to the current actor" <|
                \_ ->
                    run (setup ++ "Actor.select(hero)\nInventory.add(key)\nreturn Inventory.contains(key)")
                        |> Expect.equal (Ok (Bool True))
            , test "Inventory.remove takes it out again" <|
                \_ ->
                    run (setup ++ "Inventory.add(key, hero)\nInventory.remove(key, hero)\nreturn String.format(\"%d %s\", Array.length(Inventory.of(hero)), String.from(Inventory.contains(key, hero)))")
                        |> Expect.equal (Ok (String "0 false"))
            , test "Inventory.define without an icon is an error" <|
                \_ ->
                    case run "return Inventory.define(\"thing\", { name = \"thing\" })" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a failed assertion, got: " ++ Debug.toString other)
            , test "Inventory.items lists the actor's items with resolved icons -- a string, or a function of the item (real get_icon)" <|
                \_ ->
                    run
                        (setup
                            ++ """
                            let glass = Inventory.define("glass", { name = "glass", filled = true,
                                icon = fn(self):
                                    if self.filled:
                                        return "glass_with_water"
                                    end
                                    return "glass"
                                end })
                            Inventory.add(key, hero)
                            Inventory.add(glass, hero)
                            let items = Inventory.items(hero)
                            return String.format("%s %s", items[0].icon, items[1].icon)
                            """
                        )
                        |> Expect.equal (Ok (String "jail_key glass_with_water"))
            , test "a sentence about an inventory item runs its verb right away, without walking" <|
                \_ ->
                    runWithState
                        (setup
                            ++ """
                            let camera = Inventory.define("camera", { icon = "polaroid_camera", name = "camera", default_verb = "verb_check",
                                verb_check = fn(self):
                                    Actor.say_line(Actor.current(), "Ten shots left.")
                                    return nil
                                end })
                            Actor.select(hero)
                            Inventory.add(camera)
                            Input.on_click(camera)
                            return nil
                            """
                        )
                        |> Result.map (\( _, state ) -> ( lines state, walkTarget 1000 state ))
                        |> Expect.equal (Ok ( [ ( 1000, "Ten shots left." ) ], Nothing ))
            ]
        , describe "Actor.findAt (the frontmost interactive actor under the cursor, like engines/twp's objsAt/GetByZOrder)"
            [ test "Diner: hotDog1 (zsort 61) is in front of fireballsObject (zsort 96)" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "Diner: hotDog1 (zsort 61) is in front of hotDog2 (zsort 62)" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 303.5 79.5)) [ dinerHotDog1, dinerHotDog2 ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "Bank: bankKey (zsort 82) is in front of bankKeyHolder (zsort 85)" <|
                \_ ->
                    Actor.findAt Nothing
                        (always (vec2 486 62.5))
                        [ sceneObject 13 "bankKey" ( 486, 68 ) { x = -4, y = -7, width = 8, height = 12 } 82
                        , sceneObject 18 "bankKeyHolder" ( 504, 95 ) { x = -28, y = -38, width = 22, height = 7 } 85
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "bankKey")
            , test "MainStreet: wrench (zsort 83) is in front of toolbag (zsort 84)" <|
                \_ ->
                    Actor.findAt Nothing
                        (always (vec2 1304.5 142.5))
                        [ sceneObject 41 "wrench" ( 1308, 143 ) { x = -9, y = -6, width = 17, height = 11 } 83
                        , sceneObject 42 "toolbag" ( 1298, 148 ) { x = -14, y = -11, width = 26, height = 20 } 84
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "wrench")
            , test "Alleyway: box (zsort 74) is in front of boxStack (zsort 79), listed after it" <|
                \_ ->
                    Actor.findAt Nothing
                        (always (vec2 93.5 78.5))
                        [ sceneObject 5 "boxStack" ( 107, 65 ) { x = -20, y = -14, width = 31, height = 31 } 79
                        , sceneObject 6 "box" ( 96, 86 ) { x = -14, y = -11, width = 18, height = 18 } 74
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "box")
            , test "a character in front of an object wins over it" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ dinerCharacter 150, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "dave")
            , test "a character behind an object loses to it" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ dinerCharacter 40, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "the current actor is never picked; the object behind them is" <|
                \_ ->
                    Actor.findAt (Just (dinerCharacter 150).id) (always (vec2 299 75.5)) [ dinerCharacter 150, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "a non-interactive actor is skipped" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ Actor.setInteractive False dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "an actor that isn't visible is skipped" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ Actor.setVisible False dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "made visible again, it can be touched again: interactive was left alone" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 299 75.5)) [ dinerHotDog1 |> Actor.setVisible False |> Actor.setVisible True, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "on an equal zOrder, the higher id (later in the scene JSON) wins" <|
                \_ ->
                    Actor.findAt Nothing
                        (always (vec2 0 0))
                        [ sceneObject 1 "later" ( 0, 0 ) { x = -5, y = -5, width = 10, height = 10 } 50
                        , sceneObject 0 "earlier" ( 0, 0 ) { x = -5, y = -5, width = 10, height = 10 } 50
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "later")
            , test "nothing under the point gives Nothing" <|
                \_ ->
                    Actor.findAt Nothing (always (vec2 0 0)) [ dinerHotDog1, dinerFireballs ]
                        |> Expect.equal Nothing
            ]
        ]


{-| A promoted scene object as `Engine.Actor.sceneObject` builds it:
`index` is its place in the scene JSON's `objects` (its id is
`Actor.firstObjectId + index`), `zsort` its authored `zOrder`. Values in
the `findAt` tests are copied from `delores/Scenes/*.json`.
-}
sceneObject : Int -> String -> ( Float, Float ) -> Rect -> Int -> Actor
sceneObject index name ( x, y ) hotspot zsort =
    Actor.object (Actor.firstObjectId + index) name
        |> Actor.setPosition (vec2 x y)
        |> Actor.setHotspot hotspot
        |> Actor.setZOrder (Actor.objectZOrder zsort)


dinerHotDog1 : Actor
dinerHotDog1 =
    sceneObject 2 "hotDog1" ( 299, 76 ) { x = -5, y = -4, width = 10, height = 15 } 61


dinerHotDog2 : Actor
dinerHotDog2 =
    sceneObject 3 "hotDog2" ( 308, 76 ) { x = -5, y = -4, width = 10, height = 16 } 62


dinerFireballs : Actor
dinerFireballs =
    sceneObject 47 "fireballsObject" ( 240, 90 ) { x = -1, y = -37, width = 65, height = 26 } 96


{-| A character in the Diner (180 px high) whose feet are at `feetY`, with
a hotspot covering the fireballs point, keyed the way `Main` keys a
costumed actor every frame (`Actor.actorZOrder`).
-}
dinerCharacter : Float -> Actor
dinerCharacter feetY =
    Actor.character Actor.firstCharacterId "dave"
        |> Actor.setPosition (vec2 299 75.5)
        |> Actor.setHotspot { x = -10, y = -10, width = 20, height = 20 }
        |> Actor.setZOrder (Actor.actorZOrder 180 feetY)


{-| What `source` returns, after `let taylor = define_actor("Taylor", {})`,
and where Taylor (1000) is in the game after it: her scene, position and
direction.
-}
placeAfter : String -> Result Problem ( Value, Maybe ( Maybe Int, Vec2, Direction ) )
placeAfter source =
    runWithState ("let taylor = define_actor(\"Taylor\", {})\n" ++ source)
        |> Result.map
            (\( value, world ) ->
                ( value
                , Game.findActor 1000 (Zak.game world) |> Maybe.map (\taylor -> ( taylor.sceneId, taylor.position, Actor.shownDirection taylor ))
                )
            )


isTypeError : String -> Result Problem a -> Expect.Expectation
isTypeError expected result =
    case result of
        Err (TypeError error) ->
            Expect.equal expected error.expected

        _ ->
            Expect.fail "expected a TypeError"


{-| `Actor.talkColor` for an actor whose table the script returns.
-}
talkColorOf : String -> Result Problem Color.Color
talkColorOf source =
    runWithState source
        |> Result.map (\( table, state ) -> Actor.talkColor state (Actor.character 1000 "Taylor" |> Actor.setZakBehavior table))


{-| `Actor.walkSpeed` for an actor whose table the script returns.
-}
walkSpeedOf : String -> Result Problem Float
walkSpeedOf source =
    runWithState source
        |> Result.map (\( table, state ) -> Actor.walkSpeed state (Actor.character 1000 "Taylor" |> Actor.setZakBehavior table))


{-| The `lock_facing`/`unlock_facing` effects a script queues, after `let
taylor = define_actor("Taylor", {})`.
-}
lockFacingEffects : String -> Result Problem (List HostEffect)
lockFacingEffects source =
    runWithState ("let taylor = define_actor(\"Taylor\", {})\n" ++ source ++ "\nreturn nil")
        |> Result.map (\( _, state ) -> List.filter (\e -> e.name == "lock_facing" || e.name == "unlock_facing") (hostEffects state))
