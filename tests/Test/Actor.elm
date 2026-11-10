module Test.Actor exposing (suite)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Color
import Dict exposing (Dict)
import Ease
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Animation as Animation
import Engine.Boot as Boot
import Engine.Callback as Callback exposing (Callback)
import Engine.Camera as Camera
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Pathfinding as Pathfinding
import Engine.Rect as Rect
import Engine.Scene as Scene exposing (Scene)
import Engine.Sound as Sound
import Engine.Walkbox as Walkbox
import Expect
import List.Zipper as Zipper exposing (Zipper)
import Test exposing (Test, describe, test)
import Test.Engine.Calls as Calls
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (animationOf, directionOf, lines, logged, walkTarget)
import Test.Engine.HostEffects exposing (hostEffects)
import Time
import Zak exposing (Effect(..), Error, LogLevel(..), Problem(..), Value(..), World)


{-| A world with the natives these tests use, the thread waits included,
carrying a game with one placeholder scene and no actors yet.
-}
freshWorld : World Game
freshWorld =
    Zak.init DefineHelpersFixture.testGame
        (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives ++ ThreadNatives.natives)


{-| A fresh world seeded with both `Engine.Natives.Game.natives` (`_create_actor`/
`_register_global`, the two raw-heap primitives `define_actor`/
`define_scene` still need) and `Engine.Actor.natives` (`say_line`/
`shut_up`/`walk_to`, so a verb body can actually queue an effect) --
mirrors `Test.Engine.Actor`'s own `runWithState` helper. `define_actor`/
`define_scene`/`define_object`, and the click → walk → verb-dispatch
orchestration (`exec_sentence`/`Game.on_actor_arrived`/`_call_verb`) are all
real Zak source now (`shared/ActorHelpers.zak`/`SystemHelpers.zak`,
`shared/Helpers.zak`'s own `point`), imported here via
`DefineHelpersFixture`'s own hand-synced mirror (`elm-test` can't fetch
the real files the way `Main.elm` does).
-}
runWithState : String -> ( Value, World Game )
runWithState source =
    let
        state0 =
            freshWorld

        state1 =
            DefineHelpersFixture.loadHelpers state0
    in
    case Zak.run source state1 of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| The part of `Main`'s model `callGlobal` (below) reads.
`currentActorId` is Delores (1000).
-}
context : World Game -> Dict ActorId Actor -> { actors : Dict ActorId Actor, world : World Game, currentActorId : Maybe ActorId }
context world actors =
    { actors = actors, world = world, currentActorId = Just 1000 }


{-| Calls the Zak global `name` (`Test.Engine.Calls.callGlobal`), with
`ctx.actors` in the game, over the ones the scripts already made. Gives
back the errors the call logged, and the world after it.
-}
callGlobal : String -> List Value -> { a | actors : Dict ActorId Actor, world : World Game } -> ( List String, World Game )
callGlobal name args ctx =
    let
        called =
            ctx.world
                |> Zak.updateGame (\g -> { g | actors = Dict.union ctx.actors g.actors })
                |> Calls.callGlobal name args
    in
    ( logged LogError called, called )


{-| `callGlobal` on one of the game's handlers, such as
`Game.on_actor_arrived` or `Input.on_click`, as a plain call.
-}
callHandler : Callback -> List Value -> { a | actors : Dict ActorId Actor, world : World Game } -> ( List String, World Game )
callHandler callback args ctx =
    let
        called =
            case Callback.find callback ctx.world of
                Just fnValue ->
                    ctx.world
                        |> Zak.updateGame (\g -> { g | actors = Dict.union ctx.actors g.actors })
                        |> Calls.call fnValue args

                Nothing ->
                    Debug.todo "the game has no such handler"
    in
    ( logged LogError called, called )


{-| `world` with `actors` as its game's actors: what the `Actor.*`
questions read (`Engine.Natives.Actor`).
-}
withActors : List Actor -> World Game -> World Game
withActors actors =
    Zak.updateGame (\g -> { g | actors = Dict.fromList (List.map (\actor -> ( actor.id, actor )) actors) })


{-| What `source` returns, run with `actors` as the game's actors.
-}
askAbout : List Actor -> String -> World Game -> Result Problem Value
askAbout actors source world =
    Zak.run source (withActors actors world)
        |> Result.map Tuple.first
        |> Result.mapError Zak.errorProblem


{-| Delores, selected, acts on a target defined with `fields` (a Zak table
literal) through the engine-called `Input.entryPoint`, which gets the
target followed by `extraArgs` (`on_click` for a left click,
`on_verb_chosen` for a pop-up row). Returns her table, the changes the
call queued, and the resulting state.
-}
clickTarget : String -> String -> List Value -> ( Value, List String, World Game )
clickTarget fields entryPoint extraArgs =
    let
        ( combined, state0 ) =
            runWithState
                ("let hero = define_actor(\"Delores\", {})\nActor.select(hero)\nlet target = define_actor(\"CashRegister\", "
                    ++ fields
                    ++ ")\nreturn { hero = hero, target = target }"
                )

        heroValue =
            Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

        targetValue =
            Zak.getField "target" combined state0 |> Maybe.withDefault Nil

        actors =
            Dict.fromList
                [ ( 1000, Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue )
                , ( 1001, Actor.character 1001 "Cash Register" |> Actor.setZakBehavior targetValue |> useOffset (vec2 50 0) Right )
                ]

        ( changes, world ) =
            callHandler (Callback.Input entryPoint) (targetValue :: extraArgs) (context state0 actors)
    in
    ( heroValue, changes, world )


{-| The verb of `actor`'s pending sentence (`_exec.verb`), if any.
-}
pendingVerb : World Game -> Value -> Maybe Value
pendingVerb world actor =
    Zak.getField "_exec" actor world
        |> Maybe.andThen (\execValue -> Zak.getField "verb" execValue world)


{-| A `Relative` use place: `offset` from the actor, facing `facing`, as
an object's scene file gives it.
-}
useOffset : Vector2.Vec2 -> Direction -> Actor -> Actor
useOffset offset facing =
    Actor.setUsePlace (Actor.Relative { offset = offset, facing = facing })


{-| How far the actor is shifted, if it's drawn: its offset.
-}
offsetOf : Actor -> Maybe Vec2
offsetOf actor =
    (Actor.save Dict.empty actor).offset


suite : Test
suite =
    Test.concat [ runScriptSuite, checkVerbsSuite, useWithSuite, reachSuite, walkFacingSuite, approachSuite, offsetSuite, anchorSuite, queryStateSuite, inTriggerSuite, walkboxPathfindingSuite, actorWaitsSuite, idleSuite ]


{-| The warnings `check_verbs` gives for a table built from `fields` (a
Zak table literal), labeled "Thing".
-}
checkVerbs : String -> List String
checkVerbs fields =
    let
        ( value, world ) =
            runWithState ("return " ++ fields)
    in
    Calls.callGlobal "check_verbs" [ value, String "Thing" ] (Tuple.second (Zak.takeEffects world))
        |> logged LogWarning


checkVerbsSuite : Test
checkVerbsSuite =
    describe "check_verbs (shared/VerbHelpers.zak: real registerVerbs' warnings)"
        [ test "a verb missing from master_verb_list, like DeloresDev's own spelling, is flagged" <|
            \_ ->
                checkVerbs "{ default_verb = \"verb_lookat\", verb_lookat = function(self): return nil end }"
                    |> Expect.equal [ "Thing: verb verb_lookat isn't in master_verb_list" ]
        , test "a can_* guarding a verb missing from master_verb_list is flagged" <|
            \_ ->
                checkVerbs "{ verb_look_at = function(self): return nil end, can_pickup = function(self, noun2 = nil): return true end }"
                    |> Expect.equal [ "Thing: can_pickup guards verb_pickup, which isn't in master_verb_list" ]
        , test "verbs, but no default_verb and none of default_verb_chain" <|
            \_ ->
                checkVerbs "{ verb_kick = function(self): return nil end }"
                    |> Expect.equal [ "Thing has no default_verb, verb_instant, verb_walk_to, verb_look_at, verb_examine, or verb_read." ]
        , test "a default_verb the object doesn't define" <|
            \_ ->
                checkVerbs "{ default_verb = \"verb_talk_to\", verb_look_at = function(self): return nil end }"
                    |> Expect.equal [ "Default verb for Thing must be a defined verb." ]
        , test "a well-formed object gives none: its guard, `_text`/`_desc` labels and other fields aren't verbs" <|
            \_ ->
                checkVerbs "{ name = \"door\", verb_open = function(self): return nil end, can_open = function(self, noun2 = nil): return true end, verb_open_text = \"Enter\", verb_use_desc = \"Enter bank\", verb_look_at = function(self): return nil end }"
                    |> Expect.equal []
        , test "no verbs at all: its default_verb isn't checked, as in the real one" <|
            \_ ->
                checkVerbs "{ name = \"Natalie\", default_verb = \"verb_talk_to\" }"
                    |> Expect.equal []
        ]


{-| Delores (1000, selected, at (10, 20), facing front) and Taylor (1001, at (100, 20),
used from 10 px to his left), and Delores's items: the camera, the
bottle, the assignment and a `marker`. What each defines is what the
tests below need: the camera takes photos of anything without
`no_photo`; the bottle and Taylor both have `verb_give_to`, each
accepting the other; the bottle can be tossed anywhere and dropped in
nothing (no `can_drop_in`), and tossed only at the assignment.
`extra` runs last, before the named tables are returned.
-}
useWithSource : String -> String
useWithSource extra =
    """
    let hero = define_actor("Delores", {})
    Actor.select(hero)
    let taylor = define_actor("Taylor", {
        name = "Taylor",
        verb_give_to = function(self, noun2):
            Actor.say_line(self, "For me?")
            return nil
        end,
        can_give_to = function(self, noun2): return noun2._key == "bottle" end
    })
    let camera = Inventory.define("camera", {
        icon = "camera",
        name = "camera",
        verb_take_photo = function(self, noun2):
            Actor.say_line(Actor.current(), "Click.")
            return nil
        end,
        can_take_photo = function(self, noun2): return not Table.get_default(noun2, "no_photo", false) end
    })
    let bottle = Inventory.define("bottle", {
        icon = "bottle",
        name = "bottle",
        verb_give_to = function(self, noun2):
            Actor.say_line(Actor.current(), "Here.")
            return nil
        end,
        can_give_to = function(self, noun2): return noun2 == taylor end,
        verb_toss = function(self, noun2): return nil end,
        can_toss = function(self, noun2): return noun2._key == "assignment" end,
        verb_drop_in = function(self, noun2): return nil end
    })
    let assignment = Inventory.define("assignment", { icon = "tasks", name = "my assignment" })
    let marker = Inventory.define("marker", { icon = "marker", name = "marker", no_photo = true })
    Inventory.add(camera, hero)
    Inventory.add(bottle, hero)
    Inventory.add(assignment, hero)
    Inventory.add(marker, hero)
    """
        ++ extra
        ++ """
    return { hero = hero, taylor = taylor, camera = camera, bottle = bottle, assignment = assignment, marker = marker }
    """


{-| The world after `useWithSource` (plus `extra`, run after it), the
named tables, and the actors `callGlobal` stamps.
-}
useWith : String -> { world : World Game, value : String -> Value, actors : Dict ActorId Actor }
useWith extra =
    let
        ( combined, world ) =
            runWithState (useWithSource ("\n" ++ String.trim extra ++ "\n"))

        value name =
            Zak.getField name combined world |> Maybe.withDefault Nil
    in
    { world = Tuple.second (Zak.takeEffects world)
    , value = value
    , actors =
        Dict.fromList
            [ ( 1000, Actor.character 1000 "Delores" |> Actor.setZakBehavior (value "hero") |> Actor.setPosition (vec2 10 20) |> Actor.setDirection Front )
            , ( 1001, Actor.character 1001 "Taylor" |> Actor.setZakBehavior (value "taylor") |> Actor.setPosition (vec2 100 20) |> useOffset (vec2 -10 0) Left )
            ]
    }


{-| `_drop_sentence(item, target)`'s verb, the key of its `noun1`, and its
label, or `Nothing` for no sentence.
-}
dragSentence : String -> String -> Maybe ( String, String, String )
dragSentence item target =
    let
        ctx =
            useWith ""

        field name sentence world =
            Zak.getField name sentence world
    in
    case Calls.queryGlobal "_drop_sentence" [ ctx.value item, ctx.value target ] ctx.world of
        Ok ( Table sentence, world ) ->
            case ( Zak.getField "verb" (Table sentence) world, Zak.getField "noun1" (Table sentence) world |> Maybe.andThen (\noun1 -> field "_key" noun1 world), Zak.getField "label" (Table sentence) world ) of
                ( Just (String verb), Just (String owner), Just (String label) ) ->
                    Just ( verb, owner, label )

                _ ->
                    Nothing

        _ ->
            Nothing


{-| What `Inventory.on_drag(item, target)` gives back.
-}
onDrag : String -> String -> Maybe Value
onDrag item target =
    let
        ctx =
            useWith ""
    in
    Callback.query (\value _ -> Just value) (Callback.Inventory "on_drag") [ ctx.value item, ctx.value target ] ctx.world
        |> Tuple.first


{-| Drops `item` on `target` (`Inventory.on_drop`, as a thread, as the
engine runs it) and gives back the errors logged and the world.
-}
drop : String -> String -> String -> ( List String, World Game, { world : World Game, value : String -> Value, actors : Dict ActorId Actor } )
drop extra item target =
    let
        ctx =
            useWith extra

        world =
            ctx.world
                |> Zak.updateGame (\g -> { g | actors = Dict.union ctx.actors g.actors })
                |> Callback.run Boot.gameThreadsOwner (Callback.Inventory "on_drop") [ ctx.value item, ctx.value target ]
    in
    ( logged LogError world, world, ctx )


useWithSuite : Test
useWithSuite =
    describe "two-object verbs (Delores: _drop_sentence, Inventory.on_drag / on_drop)"
        [ test "_drop_sentence: an item whose verb accepts the target owns the sentence, labeled from the verb's template" <|
            \_ ->
                dragSentence "camera" "taylor"
                    |> Expect.equal (Just ( "verb_take_photo", "camera", "Take photo of Taylor" ))
        , test "_drop_sentence: the target is tried before the item, for the same verb" <|
            \_ ->
                dragSentence "bottle" "taylor"
                    |> Maybe.map (\( verb, owner, _ ) -> ( verb, owner ))
                    |> Expect.equal (Just ( "verb_give_to", "Taylor" ))
        , test "_drop_sentence: verbs are tried in verb_use_with_list order (give to before toss)" <|
            \_ ->
                -- Taylor refuses the camera's give_to: only the bottle's toss fits the assignment.
                ( dragSentence "bottle" "taylor" |> Maybe.map (\( verb, _, _ ) -> verb), dragSentence "bottle" "assignment" |> Maybe.map (\( verb, _, _ ) -> verb) )
                    |> Expect.equal ( Just "verb_give_to", Just "verb_toss" )
        , test "_drop_sentence: a verb with no can_* never fits, and a can_* that refuses doesn't either" <|
            \_ ->
                -- Onto the bottle, the marker could be dropped in (no can_drop_in) or tossed
                -- (refused); the camera refuses the marker (no_photo).
                ( dragSentence "marker" "bottle", dragSentence "camera" "marker" )
                    |> Expect.equal ( Nothing, Nothing )
        , test "Inventory.on_drag: the text of what the drop would do, or nil when it would do nothing" <|
            \_ ->
                ( onDrag "camera" "taylor", onDrag "camera" "marker" )
                    |> Expect.equal ( Just (String "Take photo of Taylor"), Just Nil )
        , test "Inventory.on_drop, an item onto a character: walks to the character, the item's verb pending with the item as noun1" <|
            \_ ->
                let
                    -- Taylor has no give_to of his own: only the bottle's fits.
                    ( _, world, ctx ) =
                        drop "taylor.can_give_to = nil\ntaylor.verb_give_to = nil" "bottle" "taylor"

                    exec name =
                        Zak.getField "_exec" (ctx.value "hero") world |> Maybe.andThen (\e -> Zak.getField name e world)
                in
                ( walkTarget 1000 world, ( exec "verb", exec "noun1", exec "walk_to" ) )
                    |> Expect.equal ( Just (vec2 90 20), ( Just (String "verb_give_to"), Just (ctx.value "bottle"), Just (ctx.value "taylor") ) )
        , test "Inventory.on_drop: the target runs the verb whenever it has one, even when only the item's can_* accepted (DeloresDev's dragInventory: the camera on Chuckie)" <|
            \_ ->
                let
                    -- Taylor refuses the bottle, the bottle accepts Taylor: the sentence is
                    -- the bottle's, but Taylor has a give_to, so his runs.
                    ( _, world, ctx ) =
                        drop "taylor.can_give_to = function(self, noun2): return false end" "bottle" "taylor"

                    exec name =
                        Zak.getField "_exec" (ctx.value "hero") world |> Maybe.andThen (\e -> Zak.getField name e world)
                in
                ( exec "noun1", exec "noun2" )
                    |> Expect.equal ( Just (ctx.value "taylor"), Just (ctx.value "bottle") )
        , test "Inventory.on_drop: a target with the verb and no can_* runs it, as real _callVerb allows (Chuckie's own take_photo)" <|
            \_ ->
                let
                    ( changes, world, _ ) =
                        drop "taylor.verb_take_photo = function(self, noun2):\nActor.say_line(self, \"No pictures!\")\nreturn nil\nend" "camera" "taylor"
                in
                ( changes, directionOf 1000 world, lines world )
                    |> Expect.equal ( [], Just Right, [ ( 1001, "No pictures!" ) ] )
        , test "Inventory.on_drop, a verb_no_walk_to verb: no walk, the actor turns to the noun in the scene and the verb runs" <|
            \_ ->
                let
                    ( changes, world, _ ) =
                        drop "" "camera" "taylor"
                in
                ( changes, directionOf 1000 world, lines world )
                    |> Expect.equal ( [], Just Right, [ ( 1000, "Click." ) ] )
        , test "Inventory.on_drop, two items: runs right away, no walk" <|
            \_ ->
                let
                    ( changes, world, _ ) =
                        drop "bottle.verb_toss = function(self, noun2): Actor.say_line(Actor.current(), \"Gone.\") end" "bottle" "assignment"
                in
                ( changes, lines world ) |> Expect.equal ( [], [ ( 1000, "Gone." ) ] )
        , test "Inventory.on_drop with no sentence does nothing" <|
            \_ ->
                let
                    ( changes, world, ctx ) =
                        drop "" "camera" "marker"
                in
                ( changes, Zak.getField "_exec" (ctx.value "hero") world, lines world )
                    |> Expect.equal ( [], Nothing, [] )
        , test "Game.on_actor_arrived for an item's verb: the distance is measured to the noun walked to, the actor reaches for it, then the item's verb runs with it" <|
            \_ ->
                let
                    ctx =
                        useWith "hero._exec = { verb = \"verb_give_to\", noun1 = bottle, noun2 = taylor, walk_to = taylor }"

                    actors =
                        Dict.update 1000 (Maybe.map (Actor.setPosition (vec2 90 20))) ctx.actors

                    ( changes, arrived ) =
                        callHandler (Callback.Game "on_actor_arrived") [ ctx.value "hero" ] (context ctx.world actors)
                in
                ( changes, ( directionOf 1000 arrived, animationOf 1000 arrived ), lines arrived )
                    |> Expect.equal ( [], ( Just Left, Just "reach_med" ), [ ( 1000, "Here." ) ] )
        , test "Game.on_actor_arrived: a pair that stopped fitting during the walk does nothing" <|
            \_ ->
                let
                    ctx =
                        useWith "hero._exec = { verb = \"verb_give_to\", noun1 = bottle, noun2 = taylor, walk_to = taylor }\nbottle.can_give_to = function(self, noun2): return false end"

                    actors =
                        Dict.update 1000 (Maybe.map (Actor.setPosition (vec2 90 20))) ctx.actors

                    ( changes, arrived ) =
                        callHandler (Callback.Game "on_actor_arrived") [ ctx.value "hero" ] (context ctx.world actors)
                in
                ( changes, directionOf 1000 arrived, lines arrived )
                    |> Expect.equal ( [], Just Left, [] )
        , test "Game.on_actor_arrived, talking to a character with no use position: within MIN_TALK_DIST of its feet the verb runs, and the actor keeps the facing its walk gave it" <|
            \_ ->
                let
                    ctx =
                        useWith "taylor.verb_talk_to = function(self): Actor.say_line(self, \"Hi.\") end\nhero._exec = { verb = \"verb_talk_to\", noun1 = taylor, noun2 = nil, walk_to = taylor }"

                    actors =
                        ctx.actors
                            |> Dict.update 1000 (Maybe.map (Actor.setPosition (vec2 70 20) >> Actor.setDirection Right))
                            |> Dict.insert 1001 (Actor.character 1001 "Taylor" |> Actor.setZakBehavior (ctx.value "taylor") |> Actor.setPosition (vec2 100 20))

                    ( changes, arrived ) =
                        callHandler (Callback.Game "on_actor_arrived") [ ctx.value "hero" ] (context ctx.world actors)
                in
                ( changes, directionOf 1000 arrived, lines arrived )
                    |> Expect.equal ( [], Just Right, [ ( 1001, "Hi." ) ] )
        , test "Game.on_actor_arrived, another verb on a character with no use position: from where talking would do, it's still out of reach (MIN_USE_DIST)" <|
            \_ ->
                let
                    ctx =
                        useWith "hero._exec = { verb = \"verb_give_to\", noun1 = bottle, noun2 = taylor, walk_to = taylor }"

                    actors =
                        ctx.actors
                            |> Dict.update 1000 (Maybe.map (Actor.setPosition (vec2 70 20)))
                            |> Dict.insert 1001 (Actor.character 1001 "Taylor" |> Actor.setZakBehavior (ctx.value "taylor") |> Actor.setPosition (vec2 100 20))

                    ( _, arrived ) =
                        callHandler (Callback.Game "on_actor_arrived") [ ctx.value "hero" ] (context ctx.world actors)
                in
                lines arrived
                    |> Expect.equal [ ( 1000, "I can't reach that." ) ]
        , test "face_toward: the larger distance picks the axis (TWP's getFacingToFaceTo), y pointing down" <|
            \_ ->
                let
                    ctx =
                        useWith ""

                    facing taylorAt =
                        let
                            actors =
                                Dict.update 1001 (Maybe.map (Actor.setPosition taylorAt)) ctx.actors
                        in
                        callGlobal "face_toward" [ ctx.value "hero", ctx.value "taylor" ] (context ctx.world actors)
                            |> Tuple.second
                            |> directionOf 1000
                in
                List.map facing [ vec2 100 20, vec2 -50 30, vec2 15 -40, vec2 0 90 ]
                    |> Expect.equal [ Just Right, Just Left, Just Back, Just Front ]
        ]


runScriptSuite : Test
runScriptSuite =
    describe "click → walk → react orchestration (shared/SystemHelpers.zak: exec_sentence / Game.on_actor_arrived / _call_verb)"
        [ test "_call_verb runs the matching verb function directly, with self = the target (not the acting actor)" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState
                            """
                            let taylor = define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    Actor.say_line(self, "Hello!")
                                    return nil
                                end
                            })
                            _call_verb(taylor, taylor, "verb_talk_to", nil)
                            return nil
                            """
                in
                lines state
                    |> Expect.equal [ ( 1000, "Hello!" ) ]
        , test "_call_verb says nothing and warns when the target has no such verb, as DeloresDev says nothing" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let taylor = define_actor("Taylor", {
                                default_verb = "verb_talk_to",
                                verb_talk_to = function(self): return nil end
                            })
                            _call_verb(hero, taylor, "verb_look_at", nil)
                            return nil
                            """
                in
                ( lines state, logged LogWarning state )
                    |> Expect.equal ( [], [ "_call_verb: Taylor has no verb_look_at" ] )
        , test "a verb body raising an error is logged as an error when dispatched through callGlobal, and world is left as it was right before the call" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self): return this_name_is_undefined end
                            })
                            """

                    actor =
                        Actor.character 1000 "Taylor" |> Actor.setZakBehavior value

                    actors =
                        Dict.singleton 1000 actor

                    ( changes, newWorld ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state actors)
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ message ] ->
                                String.contains "is not defined" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single logged error, got: " ++ Debug.toString other)
                    , \_ ->
                        -- Not raw `state` any more: `callGlobal` puts the actors
                        -- in the game *before* attempting to
                        -- dispatch at all -- a real, deliberate part of the
                        -- state a script runs against, not "effects the failed
                        -- verb itself queued" (which genuinely still don't
                        -- survive an error). So the guarantee is "unchanged
                        -- from right before the call", not "unchanged from the
                        -- caller's own original state", but for the error
                        -- it logs.
                        Zak.takeEffects newWorld
                            |> Tuple.second
                            |> Expect.equal
                                (state
                                    |> Zak.updateGame (\g -> { g | actors = Dict.union actors g.actors })
                                    |> Zak.takeEffects
                                    |> Tuple.second
                                )
                    ]
                    ()
        , test "a verb body suspending directly (not inside Thread.start) is logged as an error saying it can't wait there" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    Thread.wait_for(1.0)
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.character 1000 "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state (Dict.singleton 1000 actor))
                in
                case changes of
                    [ message ] ->
                        String.contains "a waiting call must be a statement on its own" message |> Expect.equal True

                    other ->
                        Expect.fail ("expected a single logged error, got: " ++ Debug.toString other)
        , test "exec_sentence stashes the pending verb on the selected actor's own _exec table (noun1 stored as a real table reference, matching real DeloresDev's actor._exec <- {verb, noun1, noun2}) and starts a walk toward noun1's use_position" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let target = define_actor("CashRegister", {})
                            return { hero = hero, target = target }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    targetValue =
                        Zak.getField "target" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue

                    target =
                        Actor.character 1001 "Cash Register"
                            |> Actor.setZakBehavior targetValue
                            |> useOffset (vec2 50 0) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, target ) ]

                    ( changes, newWorld ) =
                        callGlobal "exec_sentence" [ String "verb_look_at", targetValue, Nil ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        Zak.getField "_exec" heroValue newWorld
                            |> Maybe.andThen (\execValue -> Zak.getField "verb" execValue newWorld)
                            |> Expect.equal (Just (String "verb_look_at"))
                    , \_ ->
                        Zak.getField "_exec" heroValue newWorld
                            |> Maybe.andThen (\execValue -> Zak.getField "noun1" execValue newWorld)
                            |> Expect.equal (Just targetValue)
                    , \_ ->
                        walkTarget 1000 newWorld |> Expect.equal (Just (vec2 50 0))
                    ]
                    ()
        , test "Input.on_click, left click: runs the target's default verb through exec_sentence (the pending _exec and the walk)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ verb_look_at = function(self): return nil end }" "on_click" []
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal (Just (String "verb_look_at"))
                    , \_ -> walkTarget 1000 world |> Expect.equal (Just (vec2 50 0))
                    ]
                    ()
        , test "Input.on_click, left click with no usable default verb: does nothing at all -- no _exec, no walk (real _clickedDownAt)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ default_verb = \"verb_talk_to\" }" "on_click" []
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal Nothing
                    , \_ -> walkTarget 1000 world |> Expect.equal Nothing
                    ]
                    ()
        , test "Input.on_verb_chosen: runs the chosen verb through exec_sentence, whatever the default verb (a verb pop-up row)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ verb_look_at = function(self): return nil end, verb_pick_up = function(self): return nil end }" "on_verb_chosen" [ String "verb_pick_up" ]
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal (Just (String "verb_pick_up"))
                    , \_ -> walkTarget 1000 world |> Expect.equal (Just (vec2 50 0))
                    ]
                    ()
        , test "Game.on_actor_arrived faces the target, dispatches the verb (self = target), and clears _exec, once the actor's live position is within reach of the target's own use_position" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                verb_look_at = function(self):
                                    Actor.say_line(self, "A friendly face.")
                                    return nil
                                end
                            })
                            hero._exec = { verb = "verb_look_at", noun1 = taylor, noun2 = nil, walk_to = taylor }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.character 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Back

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callHandler (Callback.Game "on_actor_arrived") [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        ( changes, directionOf 1000 newWorld, lines newWorld )
                            |> Expect.equal ( [], Just Back, [ ( 1001, "A friendly face." ) ] )
                    , \_ ->
                        Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "Game.on_actor_arrived says \"I can't reach that.\" and doesn't dispatch the verb when still too far from the target's own use_position" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                default_verb = "verb_use",
                                verb_use = function(self): return nil end
                            })
                            hero._exec = { verb = "verb_use", noun1 = taylor, noun2 = nil, walk_to = taylor }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)

                    taylor =
                        Actor.character 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callHandler (Callback.Game "on_actor_arrived") [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        ( changes, lines newWorld )
                            |> Expect.equal ( [], [ ( 1000, "I can't reach that." ) ] )
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "Game.on_actor_arrived dispatches verb_look_at (verb_not_close) even far from the target's own use_position, matching real DeloresDev's verb_not_close exemption" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                verb_look_at = function(self):
                                    Actor.say_line(self, "Too far to tell, but it's something.")
                                    return nil
                                end
                            })
                            hero._exec = { verb = "verb_look_at", noun1 = taylor, noun2 = nil, walk_to = taylor }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)
                            |> Actor.setDirection Front

                    taylor =
                        Actor.character 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callHandler (Callback.Game "on_actor_arrived") [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        ( changes, directionOf 1000 newWorld, lines newWorld )
                            |> Expect.equal ( [], Just Right, [ ( 1001, "Too far to tell, but it's something." ) ] )
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "Game.on_actor_arrived skips dispatch entirely (no error, no say_line) when the target became untouchable while the actor was walking there" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                verb_look_at = function(self): return nil end
                            })
                            hero._exec = { verb = "verb_look_at", noun1 = taylor, noun2 = nil, walk_to = taylor }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.character 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right
                            |> Actor.setInteractive False

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callHandler (Callback.Game "on_actor_arrived") [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ -> ( changes, lines newWorld ) |> Expect.equal ( [], [] )
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "Game.on_actor_arrived is a no-op when the actor has no pending _exec at all (arriving from an ordinary walk, no verb queued)" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Delores\", {})"

                    hero =
                        Actor.character 1000 "Delores" |> Actor.setZakBehavior value

                    ( changes, arrived ) =
                        callHandler (Callback.Game "on_actor_arrived") [ value ] (context state0 (Dict.singleton 1000 hero))
                in
                ( changes, lines arrived ) |> Expect.equal ( [], [] )
        , test "Actor.select(actor) makes Actor.current() resolve to that same actor's own table afterward" <|
            \_ ->
                let
                    ( result, state ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            return Actor.current()
                            """

                    hero =
                        Zak.getGlobal "Delores" state
                in
                Just result |> Expect.equal hero
        , test "Actor.current() before anything has ever called Actor.select is an error, not nil or a crash" <|
            \_ ->
                Zak.run "return Actor.current()" freshWorld
                    |> Result.mapError Zak.errorProblem
                    |> Expect.equal (Err (Problem "Actor.current: no actor is selected yet (Actor.select)"))
        ]


{-| A walk's facing on arrival (`Actor.walkTo`'s `Maybe Direction`, TWP's
`WalkTo._facing`).
-}
walkFacingSuite : Test
walkFacingSuite =
    describe "Actor.walkTo's facing"
        [ test "a walk with a facing turns the actor to it on arrival, not before" <|
            \_ ->
                let
                    walking =
                        Actor.character 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 10 0) (Just Back)

                    ( _, arrived ) =
                        Actor.update 1.0 walking
                in
                Expect.all
                    [ \_ -> Actor.shownDirection walking |> Expect.equal Right
                    , \_ -> Actor.shownDirection arrived |> Expect.equal Back
                    ]
                    ()
        , test "a walk with a facing to where the actor already stands is still a walk: it turns, and arrives, on the next update" <|
            \_ ->
                let
                    walking =
                        Actor.character 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 0 0) (Just Left)

                    ( arrived, after ) =
                        Actor.update 0.016 walking
                in
                ( ( Actor.shownDirection walking, Actor.isWalking walking ), ( arrived, Actor.shownDirection after, Actor.isWalking after ) )
                    |> Expect.equal ( ( Right, True ), ( True, Left, False ) )
        ]


{-| Where `walk_to` goes for an door or actor target (TWP's
`Object::walk`). Zero-size costumes, so `absAnchor` is the position.
-}
approachSuite : Test
approachSuite =
    let
        door =
            Actor.object 3005 "door" |> Actor.setPosition (vec2 100 50)

        character =
            Actor.character 1001 "Dave" |> Actor.setPosition (vec2 100 50)
    in
    describe "Actor.approach"
        [ test "an door: its use position, facing its use direction" <|
            \_ ->
                Actor.approach (vec2 0 0) (useOffset (vec2 5 2) Front door)
                    |> Expect.equal (Just { position = vec2 105 52, facing = Just Front })
        , test "a character approached from the left: 30 px short of its feet, facing right" <|
            \_ ->
                Actor.approach (vec2 20 50) character
                    |> Expect.equal (Just { position = vec2 70 50, facing = Just Right })
        , test "a character approached from the right: 30 px short, facing left" <|
            \_ ->
                Actor.approach (vec2 180 52) character
                    |> Expect.equal (Just { position = vec2 130 50, facing = Just Left })
        , test "a character approached from below: 15 px short, facing back" <|
            \_ ->
                Actor.approach (vec2 100 120) character
                    |> Expect.equal (Just { position = vec2 100 65, facing = Just Back })
        , test "a character approached from above: 15 px short, facing front" <|
            \_ ->
                Actor.approach (vec2 100 0) character
                    |> Expect.equal (Just { position = vec2 100 35, facing = Just Front })
        , test "already on top of a character: its feet, the walker's own facing kept" <|
            \_ ->
                Actor.approach (vec2 100.5 50) character
                    |> Expect.equal (Just { position = vec2 100 50, facing = Nothing })
        , test "resolveUsePlace (where place puts an actor): an door's position plus its use offset, facing its use direction" <|
            \_ ->
                Actor.resolveUsePlace (useOffset (vec2 5 2) Left door)
                    |> Expect.equal (Just { position = vec2 105 52, facing = Left })
        , test "resolveUsePlace on a character with none set: none, it's walked up to instead" <|
            \_ ->
                Actor.resolveUsePlace character
                    |> Expect.equal Nothing
        , test "a character with a use position (its talk spot): onto it, facing its direction, not stopped short" <|
            \_ ->
                character
                    |> Actor.setUsePlace (Actor.Fixed { position = vec2 130 60, facing = Left })
                    |> Actor.approach (vec2 0 50)
                    |> Expect.equal (Just { position = vec2 130 60, facing = Just Left })
        , test "resolveUsePlace on a Fixed use place: the place as it is, wherever the actor is and whatever its offset" <|
            \_ ->
                character
                    |> Actor.setUsePlace (Actor.Fixed { position = vec2 252 120, facing = Back })
                    |> Actor.setPosition (vec2 300 90)
                    |> Actor.setOffset (vec2 7 7)
                    |> Actor.resolveUsePlace
                    |> Expect.equal (Just { position = vec2 252 120, facing = Back })
        , test "resolveUsePlace on a spot: its position, facing its facing" <|
            \_ ->
                Actor.spot 3006 "spot" Left
                    |> Actor.setPosition (vec2 40 80)
                    |> Actor.resolveUsePlace
                    |> Expect.equal (Just { position = vec2 40 80, facing = Left })
        , test "a prop and a trigger have no use place, so nothing walks to them" <|
            \_ ->
                [ Actor.prop 3007 "flies", Actor.trigger 3008 "gasOffTrigger" Rect.zero ]
                    |> List.map (\actor -> ( Actor.resolveUsePlace actor, Actor.approach (vec2 0 0) actor ))
                    |> Expect.equal [ ( Nothing, Nothing ), ( Nothing, Nothing ) ]
        ]


{-| `offset` (`Actor.set_offset`, DeloresDev's `objectOffset`): shifts
the hotspot and the use position, not the position scripts read, and is
cleared by a scene change (TWP's `Object::setRoom`). Zero-size costumes,
so `absAnchor` is the position.
-}
offsetSuite : Test
offsetSuite =
    let
        fireball =
            Actor.object 3005 "fireball"
                |> Actor.setPosition (vec2 100 50)
                |> Actor.setHotspot { x = -5, y = -10, width = 10, height = 10 }
                |> Actor.setOffset (vec2 20 -3)
    in
    describe "Actor offset"
        [ test "moves the hotspot" <|
            \_ ->
                Actor.absHotspot fireball
                    |> Expect.equal (Just { x = 115, y = 37, width = 10, height = 10 })
        , test "moves the use position (resolveUsePlace)" <|
            \_ ->
                Actor.resolveUsePlace (useOffset (vec2 5 2) Right fireball)
                    |> Maybe.map .position
                    |> Expect.equal (Just (vec2 125 49))
        , test "doesn't move the position, nor its anchor" <|
            \_ ->
                ( fireball.position, Actor.absAnchor fireball )
                    |> Expect.equal ( vec2 100 50, vec2 100 50 )
        , test "a second offset replaces the first" <|
            \_ ->
                Actor.setOffset (vec2 -7 0) fireball
                    |> offsetOf
                    |> Expect.equal (Just (vec2 -7 0))
        , test "placing into another scene clears it; into the same scene keeps it" <|
            \_ ->
                let
                    inScene3 =
                        Actor.setScene 3 fireball
                in
                ( offsetOf (Actor.placeIntoScene (vec2 10 10) (Just Front) 4 inScene3)
                , offsetOf (Actor.placeIntoScene (vec2 10 10) (Just Front) 3 inScene3)
                )
                    |> Expect.equal ( Just (vec2 0 0), Just (vec2 20 -3) )
        , test "placing into another scene also stops a slide under way" <|
            \_ ->
                Actor.setScene 3 fireball
                    |> Actor.slideOffset (vec2 -58 0) 1 Ease.linear
                    |> Actor.placeIntoScene (vec2 10 10) (Just Front) 4
                    |> Actor.update 0.5
                    |> Tuple.second
                    |> offsetOf
                    |> Expect.equal (Just (vec2 0 0))
        , test "Actor.position is the unshifted one" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3005\nreturn fireball"
                in
                state
                    |> Zak.setGlobal "fireball" value
                    |> askAbout [ Actor.setZakBehavior value fireball ] "return Actor.position(fireball).x"
                    |> Expect.equal (Ok (Number 100))
        ]


{-| Four strips tiling a "picture frame" around a real, unwalkable hole at
`(30,30)`-`(70,70)` -- the same fixture shape `Test.Engine.Pathfinding`
already uses, here exercising the whole `walkTo` -> `Actor.update` motor
loop end to end, not just `Engine.Pathfinding.findPath` in isolation.
-}
frameWalkboxes : List Walkbox.Walkbox
frameWalkboxes =
    [ { name = Nothing, polygon = [ vec2 0 0, vec2 100 0, vec2 100 30, vec2 0 30 ] }
    , { name = Nothing, polygon = [ vec2 0 70, vec2 100 70, vec2 100 100, vec2 0 100 ] }
    , { name = Nothing, polygon = [ vec2 0 30, vec2 30 30, vec2 30 70, vec2 0 70 ] }
    , { name = Nothing, polygon = [ vec2 70 30, vec2 100 30, vec2 100 70, vec2 70 70 ] }
    ]


{-| Steps `Actor.update` with a small, fixed `dt` until the actor stops
walking (or `budget` ticks run out, whichever comes first) -- `budget` is
generous relative to any real leg length here, so hitting it (rather than
naturally stopping) is itself a real failure signal a test below checks
for.
-}
walkUntilStopped : Int -> Actor -> Actor
walkUntilStopped budget actor =
    if budget <= 0 || not (Actor.isWalking actor) then
        actor

    else
        walkUntilStopped (budget - 1) (Actor.update 0.05 actor |> Tuple.second)


walkboxPathfindingSuite : Test
walkboxPathfindingSuite =
    describe "walkTo, routed through Engine.Pathfinding via a real walkbox obstacle" <|
        [ test "a target on the far side of a real obstacle queues more than one leg" <|
            \_ ->
                let
                    actor0 =
                        Actor.character 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo Motor.defaultWalkSpeed (Pathfinding.regions frameWalkboxes) (vec2 90 90) Nothing
                in
                Actor.walkRoute actor0
                    |> List.length
                    |> Expect.atLeast 2
        , test "walking that multi-leg path all the way through eventually arrives and stops, not stuck mid-route" <|
            \_ ->
                let
                    actor0 =
                        Actor.character 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo Motor.defaultWalkSpeed (Pathfinding.regions frameWalkboxes) (vec2 90 90) Nothing

                    finalActor =
                        walkUntilStopped 2000 actor0
                in
                Expect.all
                    [ \_ -> Actor.isWalking finalActor |> Expect.equal False
                    , \_ -> Vector2.distance finalActor.position (vec2 90 90) |> Expect.lessThan 10
                    ]
                    ()
        , test "a direct target with no obstacle in the way still queues just one leg (no needless detour)" <|
            \_ ->
                let
                    actor0 =
                        Actor.character 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo Motor.defaultWalkSpeed (Pathfinding.regions frameWalkboxes) (vec2 90 10) Nothing
                in
                Actor.walkRoute actor0
                    |> List.length
                    |> Expect.equal 1
        , test "an actor with ignoresWalkboxes set walks a direct line straight through the same obstacle, unconstrained" <|
            \_ ->
                let
                    actor0 =
                        Actor.character 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.ignoreWalkboxes
                            |> Actor.walkTo Motor.defaultWalkSpeed (Pathfinding.regions frameWalkboxes) (vec2 90 90) Nothing
                in
                Actor.walkRoute actor0
                    |> Expect.equal [ vec2 90 90 ]
        , test "the default actor is walkbox-constrained (ignoresWalkboxes is False) unless told otherwise" <|
            \_ ->
                (Actor.save Dict.empty (Actor.character 1000 "Hero")).ignoresWalkboxes
                    |> Expect.equal (Just False)
        ]


{-| Exercises `Actor.defaultAnchor` (the feet, 45px below the center)
against a real costume size (`delores/SpriteSheets/Delores.json`'s own, uniform
across all 414 frames: `64x100`) -- confirms the math worked out in the
anchor-rename plan: a walk/click target lands the actor's _feet_, not its
sprite-center, and `(0,0)` (no costume) stays a no-op, matching this
project's behavior before the anchor was ever given a real value.
-}
anchorSuite : Test
anchorSuite =
    let
        hero =
            Actor.character 1000 "Hero"
                |> Actor.setCostume { sheet = "Hero", animations = [], size = vec2 64 100 }
    in
    describe "Actor.defaultAnchor (the feet, resolved against a real costume size)"
        [ test "a fresh actor's absAnchor sits on the art's ground line, 45px below its position" <|
            \_ ->
                hero
                    |> Actor.absAnchor
                    |> Expect.equal (vec2 0 45)
        , test "walkTo aims the Walking motor's target so absAnchor will land exactly on the click target, not raw position -- feet at the target, not sprite-center" <|
            \_ ->
                let
                    actor =
                        hero |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 200) Nothing
                in
                Actor.walkRoute actor
                    |> List.head
                    |> Expect.equal (Just (vec2 100 155))
        , test "placeIntoScene (instant, e.g. via a door) places position so absAnchor lands exactly on the target" <|
            \_ ->
                hero
                    |> Actor.placeIntoScene (vec2 100 200) (Just Front) 3
                    |> Actor.absAnchor
                    |> Expect.equal (vec2 100 200)
        , test "isCloseTo checks the resolved anchor point, not raw position" <|
            \_ ->
                let
                    target =
                        vec2 100 200

                    arrived =
                        hero |> Actor.placeIntoScene target (Just Front) 3
                in
                Expect.all
                    [ \_ -> Actor.isCloseTo target arrived |> Expect.equal True
                    , \_ -> Actor.isCloseTo target hero |> Expect.equal False
                    ]
                    ()
        , test "an actor with no costume (size (0,0)) sees no anchor adjustment at all" <|
            \_ ->
                Actor.character 1000 "Hero"
                    |> Actor.absAnchor
                    |> Expect.equal (vec2 0 0)
        ]


{-| The `Actor.*` questions: `position`, `facing`, `in_scene`,
`use_position`, `is_interactive`, `is_walking`, `is_talking`,
`is_animating` and `state` read the actor in the game
(`Engine.Natives.Actor`).
-}
queryStateSuite : Test
queryStateSuite =
    describe "The Actor.* questions"
        [ test "a facing lock: walking still changes the real direction underneath, the shown one (and Actor.facing) stays locked, and unlocking shows the real one" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Dave\", {})"

                    locked =
                        Actor.character 1000 "Dave"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 100 0)
                            |> Actor.setFacingLock (Just Front)
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 0 0) Nothing
                in
                Expect.all
                    [ \_ -> (Actor.save Dict.empty locked).direction |> Expect.equal (Just Left)
                    , \_ -> Actor.shownDirection locked |> Expect.equal Front
                    , \_ -> askAbout [ locked ] "return Actor.facing(Dave)" state |> Expect.equal (Ok (String "Front"))
                    , \_ -> Actor.shownDirection (Actor.setFacingLock Nothing locked) |> Expect.equal Left
                    ]
                    ()
        , test "a walking, talking, scene-placed actor: every question reads the game" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.character 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 100) Nothing
                            |> Actor.say Color.white 1 "Hi" []
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setScene 3
                            |> Actor.setDirection Back
                in
                askAbout [ actor ] "let p = Actor.position(Taylor)\nreturn String.format(\"%d %d %s %s %s %s %s %s\", [p.x, p.y, Actor.in_scene(Taylor, { _id = 3 }), Actor.in_scene(Taylor, { _id = 4 }), Actor.facing(Taylor), Actor.is_walking(Taylor), Actor.is_talking(Taylor), Actor.is_animating(Taylor)])" state
                    |> Expect.equal (Ok (String "10 20 true false Back true true true"))
        , test "Actor.position is the actor's feet: its position anchor-adjusted for its costume's size, not the sprite's center (every proximity check would be off by about half a costume's height otherwise)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    -- The default anchor puts a 100px-tall costume's
                    -- feet 45px below `position`, at (10, 65).
                    actor =
                        Actor.character 1000 "Taylor"
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setZakBehavior value
                            |> Actor.setCostume { sheet = "taylor", animations = [], size = vec2 0 100 }
                in
                state
                    |> askAbout [ actor ] "let p = Actor.position(Taylor)\nreturn String.format(\"%d %d\", [p.x, p.y])"
                    |> Expect.equal (Ok (String "10 65"))
        , test "Actor.state reads the object's state label, nil when it has none" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn door"

                    door =
                        Actor.object 3002 "door" |> Actor.setZakBehavior value

                    stateOf actor =
                        state
                            |> Zak.setGlobal "door" value
                            |> askAbout [ actor ] "return Actor.state(door)"
                in
                ( stateOf door, stateOf (Actor.setState "open" Animation.Settled door) )
                    |> Expect.equal ( Ok Nil, Ok (String "open") )
        , test "Actor.is_interactive reads the object's interactive flag" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "let bankDoor = define_object(\"bankDoor\", {})\nbankDoor._id = 3005\nreturn bankDoor"

                    door =
                        Actor.object 3005 "bankDoor" |> Actor.setZakBehavior value

                    ask actor =
                        state
                            |> Zak.setGlobal "bankDoor" value
                            |> askAbout [ actor ] "return Actor.is_interactive(bankDoor)"
                in
                ( ask door, ask (Actor.setInteractive False door) )
                    |> Expect.equal ( Ok (Bool True), Ok (Bool False) )
        , test "Actor.position gives a new table on every call: one a script keeps doesn't change as the actor moves on" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    taylor =
                        Actor.character 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 10 20)
                in
                state0
                    |> withActors [ taylor ]
                    |> Zak.run "let kept = Actor.position(Taylor)\nreturn nil"
                    |> Result.mapError Zak.errorProblem
                    |> Result.andThen (Tuple.second >> askAbout [ Actor.setPosition (vec2 99 88) taylor ] "return String.format(\"%d %d\", [kept.x, Actor.position(Taylor).x])")
                    |> Expect.equal (Ok (String "10 99"))
        , test "Actor.use_position reads the resolved use place: a Relative one from the actor's position, a Fixed one as it is" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    useOf actor =
                        askAbout [ actor ] "let use = Actor.use_position(Taylor)\nreturn String.format(\"%d %d %s\", [use.x, use.y, use.direction])" state0

                    taylor =
                        Actor.character 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 10 20)
                in
                [ useOf (taylor |> useOffset (vec2 5 -2) Left)
                , useOf (taylor |> Actor.setUsePlace (Actor.Fixed { position = vec2 252 120, facing = Back }))
                ]
                    |> Expect.equal [ Ok (String "15 18 Left"), Ok (String "252 120 Back") ]
        , test "Actor.in_scene is false for an actor in no scene (never placed)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"
                in
                askAbout [ Actor.character 1000 "Taylor" |> Actor.setZakBehavior value ] "return Actor.in_scene(Taylor, { _id = 3 })" state
                    |> Expect.equal (Ok (Bool False))
        , test "a question on an actor the game doesn't have is an error, as TWP's natives fail when sqactor finds none" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"
                in
                askAbout [] "return Actor.position(Taylor)" state
                    |> Expect.equal (Err (Problem "the game has no actor with id 1000"))
        , test "Actor.is_walking/is_talking/facing/position read the flags and the game end to end, through a real verb dispatch" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                default_verb = "verb_talk_to",
                                verb_talk_to = function(self):
                                    # Read before saying anything: say_line
                                    # makes it talk at once.
                                    let walking = Actor.is_walking(self)
                                    let talking = Actor.is_talking(self)
                                    let pos = Actor.position(self)
                                    Actor.say_line(self, "Hi")
                                    self.seen = String.format("%s %s %s %s %d,%d", [walking, talking, Actor.is_talking(self), Actor.facing(self), pos.x, pos.y])
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.character 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 100) Nothing
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setDirection Back

                    ( _, called ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state (Dict.singleton 1000 actor))
                in
                Zak.getField "seen" value called
                    |> Expect.equal (Just (String "true false true Back 10,20"))
        , test "querying another actor's own live state, by its own global binding rather than self/noun2, reflects that actor's real data -- proves the refresh covers the whole dict" <|
            \_ ->
                let
                    ( combined, state ) =
                        runWithState
                            """
                            let coroner = define_actor("Coroner", { health = 100 })
                            let taylor = define_actor("Taylor", {
                                default_verb = "verb_talk_to",
                                verb_talk_to = function(self):
                                    if Actor.is_walking(coroner):
                                        Actor.say_line(self, "coroner walking")
                                    else:
                                        Actor.say_line(self, "coroner not walking")
                                    end
                                    return nil
                                end
                            })
                            return { taylor = taylor, coroner = coroner }
                            """

                    taylorValue =
                        Zak.getField "taylor" combined state |> Maybe.withDefault Nil

                    coronerValue =
                        Zak.getField "coroner" combined state |> Maybe.withDefault Nil

                    taylorActor =
                        Actor.character 1001 "Taylor" |> Actor.setZakBehavior taylorValue

                    coronerActor =
                        Actor.character 1000 "Coroner"
                            |> Actor.setZakBehavior coronerValue
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 100) Nothing

                    actors =
                        Dict.fromList [ ( 1001, taylorActor ), ( 1000, coronerActor ) ]

                    ( _, called ) =
                        callGlobal "_call_verb" [ coronerValue, taylorValue, String "verb_talk_to", Nil ] (context state actors)
                in
                lines called
                    |> Expect.equal [ ( 1001, "coroner walking" ) ]
        ]


{-| `Actor.in_trigger(actor, trigger)`, on the actors in the game. The
trigger is the SheriffsOffice's `inJailTrigger`: at
(300, 90) with the hotspot `((96,-25),(206,-17))`, so (396, 65) to
(506, 73) in the scene.
-}
inTriggerSuite : Test
inTriggerSuite =
    let
        -- The trigger's zone, relative to its position.
        zone =
            { x = 96, y = -25, width = 110, height = 8 }

        -- Taylor's feet at `feet` (no costume, so her position) in scene
        -- `scene`; the trigger in scene 3, then `adjust`ed.
        inTrigger feet scene adjust =
            let
                ( _, state ) =
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nlet trigger = define_actor(\"inJailTrigger\", {})\nreturn nil"

                global name =
                    Zak.getGlobal name state |> Maybe.withDefault Nil

                taylor =
                    Actor.character 1000 "Taylor"
                        |> Actor.setZakBehavior (global "taylor")
                        |> Actor.setPosition feet
                        |> Actor.setScene scene

                trigger =
                    Actor.trigger 1001 "inJailTrigger" zone
                        |> Actor.setZakBehavior (global "trigger")
                        |> Actor.setPosition (vec2 300 90)
                        |> Actor.setScene 3
                        |> adjust
            in
            askAbout [ taylor, trigger ] "return Actor.in_trigger(taylor, trigger)" state

        run source =
            Zak.run source (Tuple.second (runWithState "return nil"))
                |> Result.map Tuple.first
                |> Result.mapError Zak.errorProblem
    in
    describe "Actor.in_trigger(actor, trigger)"
        [ test "feet inside the trigger's hotspot" <|
            \_ ->
                inTrigger (vec2 450 70) 3 identity
                    |> Expect.equal (Ok (Bool True))
        , test "feet outside it" <|
            \_ ->
                inTrigger (vec2 450 80) 3 identity
                    |> Expect.equal (Ok (Bool False))
        , test "feet on its edge are outside, as for the trigger callbacks (Rect.isPointInside)" <|
            \_ ->
                inTrigger (vec2 396 70) 3 identity
                    |> Expect.equal (Ok (Bool False))
        , test "an actor in another scene is never in it, wherever she stands" <|
            \_ ->
                inTrigger (vec2 450 70) 4 identity
                    |> Expect.equal (Ok (Bool False))
        , test "anything but a trigger is an error" <|
            \_ ->
                inTrigger (vec2 450 70)
                    3
                    (\trigger ->
                        Actor.object trigger.id trigger.name
                            |> (trigger.zakBehavior |> Maybe.map Actor.setZakBehavior |> Maybe.withDefault identity)
                            |> Actor.setPosition trigger.position
                            |> Actor.setScene 3
                            |> Actor.setHotspot zone
                    )
                    |> Expect.equal (Err (Problem "Actor.in_trigger: inJailTrigger isn't a trigger"))
        , test "actors the game doesn't have are an error" <|
            \_ ->
                run "return Actor.in_trigger({ _id = 1500 }, { _id = 1501 })"
                    |> Expect.equal (Err (Problem "the game has no actor with id 1500"))
        , test "an actor that isn't a table is a TypeError" <|
            \_ ->
                run "let trigger = define_actor(\"inJailTrigger\", {})\nreturn Actor.in_trigger(1, trigger)"
                    |> Expect.equal (Err (TypeError { expected = "an actor table (with an id field)", got = Number 1 }))
        , test "wrong argument count" <|
            \_ ->
                run "return Actor.in_trigger()"
                    |> Expect.equal (Err (WrongArgCount { expected = 2, got = 0 }))
        ]


{-| Delores, selected and standing, runs `verb` on a target through
`_call_verb` (as `Game.on_actor_arrived` does once she has arrived). `setup`
is Zak defining `target` (it can use `hero`). Returns the animation she
plays because of the call itself (a started thread runs at once, up to
its first wait), then the one she plays `REACH_TIME` (0.25 s) later, each
only if it changed.
-}
reachAnimations : String -> String -> ( List String, List String )
reachAnimations setup verb =
    let
        ( combined, state0 ) =
            runWithState
                ("let hero = define_actor(\"Delores\", {})\nActor.select(hero)\n"
                    ++ setup
                    ++ "\nreturn { hero = hero, target = target }"
                )

        heroValue =
            Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

        targetValue =
            Zak.getField "target" combined state0 |> Maybe.withDefault Nil

        standing =
            Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue

        ( _, dispatched ) =
            callGlobal "_call_verb" [ heroValue, targetValue, String verb, Nil ] (context state0 (Dict.singleton 1000 standing))

        ( _, later ) =
            Zak.tick 0.25 dispatched

        animation world =
            Game.findActor 1000 (Zak.game world) |> Maybe.andThen Actor.animation

        changedTo before after =
            if animation after /= before then
                animation after |> Maybe.map .name |> Maybe.map List.singleton |> Maybe.withDefault []

            else
                []
    in
    ( changedTo (Actor.animation standing) dispatched, changedTo (animation dispatched) later )


object : String -> String
object fields =
    "let target = define_actor(\"CashRegister\", " ++ fields ++ ")"


reachSuite : Test
reachSuite =
    describe "The reach before a verb (shared/SystemHelpers.zak / ActorHelpers.zak: _reach_for / actor_quick_reach, real _callVerb + actorQuickReach)"
        [ test "a reach verb on an object with reach = REACH_LOW plays reach_low, then stand after REACH_TIME" <|
            \_ ->
                reachAnimations (object "{ reach = REACH_LOW, verb_pick_up = function(self): return nil end }") "verb_pick_up"
                    |> Expect.equal ( [ "reach_low" ], [ "stand" ] )
        , test "an object with no reach field gets REACH_MED" <|
            \_ ->
                reachAnimations (object "{ verb_open = function(self): return nil end }") "verb_open"
                    |> Expect.equal ( [ "reach_med" ], [ "stand" ] )
        , test "REACH_HIGH plays reach_high" <|
            \_ ->
                reachAnimations (object "{ reach = REACH_HIGH, verb_pull_down = function(self): return nil end }") "verb_pull_down"
                    |> Tuple.first
                    |> Expect.equal [ "reach_high" ]
        , test "REACH_NONE: no reach at all" <|
            \_ ->
                reachAnimations (object "{ reach = REACH_NONE, verb_open = function(self): return nil end }") "verb_open"
                    |> Expect.equal ( [], [] )
        , test "a verb in verb_no_reach (verb_look_at): no reach" <|
            \_ ->
                reachAnimations (object "{ reach = REACH_LOW, verb_look_at = function(self): return nil end }") "verb_look_at"
                    |> Expect.equal ( [], [] )
        , test "actor_stop_reach cuts the reach short: what the verb plays next isn't replaced by stand" <|
            \_ ->
                reachAnimations (object "{ verb_open = function(self):\n    actor_stop_reach(Actor.current())\n    Actor.play_animation(Actor.current(), \"zap\")\n    return nil\nend }") "verb_open"
                    |> Expect.equal ( [ "zap" ], [] )
        , test "an inventory item: no reach" <|
            \_ ->
                reachAnimations "let target = Inventory.define(\"key\", { icon = \"jail_key\", verb_use = function(self): return nil end })\nInventory.add(target, hero)" "verb_use"
                    |> Expect.equal ( [], [] )
        , test "picking up the AStreet bottle's way: the item goes into the inventory and the object is gone" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let item = Inventory.define("bottle", { icon = "bottle", name = "bottle" })
                            let bottle = define_object("bottle", {
                                reach = REACH_LOW,
                                verb_pick_up = function(self):
                                    Inventory.add(item)
                                    Actor.set_state(self, GONE)
                                    return nil
                                end
                            })
                            bottle._id = 3001
                            return { hero = hero, bottle = bottle, item = item }
                            """

                    field name =
                        Zak.getField name combined state0 |> Maybe.withDefault Nil

                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.character 1000 "Delores" |> Actor.setZakBehavior (field "hero") )
                            , ( 3001, Actor.object 3001 "bottle" |> Actor.setZakBehavior (field "bottle") )
                            ]

                    ( _, pickedUp ) =
                        callGlobal "_call_verb" [ field "hero", field "bottle", String "verb_pick_up", Nil ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        Game.findActor 3001 (Zak.game pickedUp)
                            |> Maybe.andThen Actor.state
                            |> Expect.equal (Just "gone")
                    , \_ ->
                        Zak.getGlobal "Inventory" pickedUp
                            |> Maybe.andThen (\inventory -> Zak.getField "contains" inventory pickedUp)
                            |> Maybe.map (\contains -> Zak.call contains [ field "item", field "hero" ] pickedUp |> Result.map Tuple.first)
                            |> Expect.equal (Just (Ok (Bool True)))
                    ]
                    ()
        ]


{-| One frame's tick, with these actors in the game, where the waits read
them.
-}
tickWith : Dict ActorId Actor -> Float -> World Game -> ( List Zak.Error, World Game )
tickWith actors dt world =
    Zak.tick dt (Zak.updateGame (\g -> { g | actors = actors }) world)


{-| `Thread.wait_while_walking`, `wait_while_talking` and
`wait_while_animating` (`Engine.Natives.Thread`): their conditions read the
actors in the game (`tickWith`).
-}
actorWaitsSuite : Test
actorWaitsSuite =
    describe "Thread.wait_while_walking / wait_while_talking / wait_while_animating"
        [ test "wait_while_walking waits while the actor walks, and the thread carries on once it has stopped" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let start_waiting = function(self):
                                Thread.start(function():
                                    Thread.wait_while_walking(self)
                                    self.done = true
                                end)
                                return nil
                            end
                            return { hero = hero, start_waiting = start_waiting }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    walkingHero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 100) Nothing

                    ( _, dispatchState ) =
                        callGlobal "start_waiting" [ heroValue ] (context state0 (Dict.singleton 1000 walkingHero))

                    -- One frame later, still walking: the thread keeps
                    -- waiting.
                    ( _, stillWaitingState ) =
                        tickWith (Dict.singleton 1000 walkingHero) 1.0 dispatchState

                    stillWaiting =
                        Zak.getField "done" heroValue stillWaitingState

                    -- Next frame: the walk motor is gone (a fresh actor
                    -- record, never walked).
                    stoppedHero =
                        Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue

                    ( _, resumedState ) =
                        tickWith (Dict.singleton 1000 stoppedHero) 1.0 stillWaitingState

                    afterStopped =
                        Zak.getField "done" heroValue resumedState
                in
                Expect.all
                    [ \_ -> Expect.equal Nothing stillWaiting
                    , \_ -> Expect.equal (Just (Bool True)) afterStopped
                    ]
                    ()
        , test "a wait on an actor the game doesn't have ends" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let start_waiting = function(self):
                                Thread.start(function():
                                    Thread.wait_while_walking(self)
                                    self.done = true
                                end)
                                return nil
                            end
                            return { hero = hero, start_waiting = start_waiting }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    walkingHero =
                        Actor.character 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.walkTo Motor.defaultWalkSpeed [] (vec2 100 100) Nothing

                    ( _, dispatchState ) =
                        callGlobal "start_waiting" [ heroValue ] (context state0 (Dict.singleton 1000 walkingHero))

                    -- The game no longer has her.
                    ( _, resumedState ) =
                        tickWith Dict.empty 1.0 dispatchState
                in
                Zak.getField "done" heroValue resumedState
                    |> Expect.equal (Just (Bool True))
        , test "wait_while_walking waits at least until the next frame, when a walk_to just before is under way" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let walk_and_wait = function(self):
                                Thread.start(function():
                                    Actor.walk_to(self, { x = 10, y = 20 })
                                    Thread.wait_while_walking(self)
                                    self.done = true
                                end)
                                return nil
                            end
                            return { hero = hero, walk_and_wait = walk_and_wait }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    -- Never walked: the snapshot says not walking.
                    standingHero =
                        Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue

                    standingState =
                        state0

                    ( _, dispatchState ) =
                        callGlobal "walk_and_wait" [ heroValue ] (context standingState (Dict.singleton 1000 standingHero))

                    -- The walk never happened (the actor here never
                    -- walks): the wait ends on the next frame.
                    ( _, resumedState ) =
                        tickWith (Dict.singleton 1000 standingHero) 1.0 dispatchState
                in
                Expect.all
                    [ \_ -> Expect.equal Nothing (Zak.getField "done" heroValue dispatchState)
                    , \_ -> Expect.equal (Just (Bool True)) (Zak.getField "done" heroValue resumedState)
                    ]
                    ()
        , test "say_line then wait_while_talking waits, though the line is only applied next frame" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let say_and_wait = function(self):
                                Thread.start(function():
                                    Actor.say_line(self, "Hi.")
                                    Thread.wait_while_talking(self)
                                    self.done = true
                                end)
                                return nil
                            end
                            return { hero = hero, say_and_wait = say_and_wait }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    silentHero =
                        Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue

                    silentState =
                        state0

                    ( _, dispatchState ) =
                        callGlobal "say_and_wait" [ heroValue ] (context silentState (Dict.singleton 1000 silentHero))
                in
                Expect.equal Nothing (Zak.getField "done" heroValue dispatchState)
        , test "set_state then wait_while_animating waits until the animation settles" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let fireball = define_object("fireball", {})
                            fireball._id = 3005
                            let flare_and_wait = function(self):
                                Thread.start(function():
                                    Actor.set_state(self, "flare_up_down")
                                    Thread.wait_while_animating(self)
                                    self.done = true
                                end)
                                return nil
                            end
                            return { fireball = fireball, flare_and_wait = flare_and_wait }
                            """

                    fireballValue =
                        Zak.getField "fireball" combined state0 |> Maybe.withDefault Nil

                    -- Resting: settled, not animating.
                    resting =
                        Actor.object 3005 "fireball"
                            |> Actor.setZakBehavior fireballValue
                            |> Actor.setAnimation "gone" Animation.Settled

                    flaring =
                        Actor.setAnimation "flare_up_down" (Animation.Playing { startTime = Time.millisToPosix 0, loop = False }) resting

                    settled =
                        Actor.setAnimation "flare_up_down" Animation.Settled resting

                    ( _, dispatchState ) =
                        callGlobal "flare_and_wait" [ fireballValue ] (context state0 (Dict.singleton 3005 resting))

                    ( _, stillFlaringState ) =
                        tickWith (Dict.singleton 3005 flaring) 1.0 dispatchState

                    ( _, settledState ) =
                        tickWith (Dict.singleton 3005 settled) 1.0 stillFlaringState
                in
                Expect.all
                    [ \_ -> Expect.equal Nothing (Zak.getField "done" fireballValue dispatchState)
                    , \_ -> Expect.equal Nothing (Zak.getField "done" fireballValue stillFlaringState)
                    , \_ -> Expect.equal (Just (Bool True)) (Zak.getField "done" fireballValue settledState)
                    ]
                    ()
        , test "the walking and talking natives set is_walking/is_talking at once" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let other = define_actor("Sandy", {})
                            let probe = function(self, other):
                                Actor.walk_to(self, { x = 1, y = 2 })
                                self.a = Actor.is_walking(self)
                                Actor.stop_walking(self)
                                self.b = Actor.is_walking(self)
                                Actor.walk_to(self, { x = 1, y = 2 }, "Left")
                                self.c = Actor.is_walking(self)
                                Actor.stop_walking(self)
                                Actor.walk_to(self, other)
                                self.d = Actor.is_walking(self)
                                Actor.stop_walking(self)
                                Actor.walk_forward(self, 10)
                                self.e = Actor.is_walking(self)
                                Actor.say_line(self, nil)
                                self.f = Actor.is_talking(self)
                                Actor.say_line(self, "Hi.")
                                self.g = Actor.is_talking(self)
                                return nil
                            end
                            return { hero = hero, other = other, probe = probe }
                            """

                    heroValue =
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    otherValue =
                        Zak.getField "other" combined state0 |> Maybe.withDefault Nil

                    actors =
                        Dict.fromList
                            [ ( 1000, Actor.character 1000 "Delores" |> Actor.setZakBehavior heroValue )
                            , ( 1001, Actor.character 1001 "Sandy" |> Actor.setZakBehavior otherValue )
                            ]

                    ( _, probedState ) =
                        callGlobal "probe" [ heroValue, otherValue ] (context state0 actors)
                in
                [ "a", "b", "c", "d", "e", "f", "g" ]
                    |> List.map (\name -> Zak.getField name heroValue probedState)
                    |> Expect.equal (List.map Just [ Bool True, Bool False, Bool True, Bool True, Bool True, Bool False, Bool True ])
        ]


{-| `start_actor_idle` (`shared/IdleHelpers.zak`): Delores, in the
current scene and facing front unless `setup` turns her, with one idle
animation, `"wave"`, every second or so (`idle_time = 2`). `setup` runs
after she's defined (`hero`) and before her idles start; `hold` is a
function that waits a long time, to turn input off with. Gives back her
animation after `seconds` of frames, `Game.time()` running along.
-}
idleAfter : Float -> String -> (Value -> World Game -> World Game) -> Maybe String
idleAfter seconds setup prepare =
    let
        ( combined, state0 ) =
            runWithState
                ("define_scene(\"TestScene\", {})\n"
                    ++ "let hero = define_actor(\"Delores\", { idle_time = 2, idle_animations = [\"wave\"] })\n"
                    ++ "Actor.face(hero, FRONT)\n"
                    ++ setup
                    ++ "\nreturn { hero = hero, hold = function(): Thread.wait_for(100) end }"
                )

        field name =
            Zak.getField name combined state0 |> Maybe.withDefault Nil

        inScene =
            state0 |> Zak.updateGame (\g -> { g | actors = Dict.update 1000 (Maybe.map (Actor.setScene 5)) g.actors })

        ( _, started ) =
            callGlobal "start_actor_idle" [ field "hero" ] { actors = Dict.empty, world = prepare (field "hold") inScene }

        frame world =
            world
                |> Zak.updateGame (\g -> { g | gameTime = g.gameTime + 0.1 })
                |> Zak.tick 0.1
                |> Tuple.second
    in
    List.foldl (\_ world -> frame world) started (List.range 1 (round (seconds * 10)))
        |> animationOf 1000


idleSuite : Test
idleSuite =
    describe "Idle animations (shared/IdleHelpers.zak: start_actor_idle, real startActorIdle)"
        [ test "an actor standing around plays one of its idle animations" <|
            \_ ->
                idleAfter 3 "" (\_ world -> world)
                    |> Expect.equal (Just "wave")
        , test "nothing plays facing away from the camera" <|
            \_ ->
                idleAfter 3 "Actor.face(hero, BACK)" (\_ world -> world)
                    |> Expect.notEqual (Just "wave")
        , test "nothing plays right after the actor arrived somewhere" <|
            \_ ->
                idleAfter 3 "hero._arrived_time = 10" (\_ world -> world)
                    |> Expect.notEqual (Just "wave")
        , test "nothing plays while input is off" <|
            \_ ->
                idleAfter 3
                    ""
                    (\hold world ->
                        case Zak.startThread Game.inputOffThreadsOwner hold [] world of
                            Ok ( _, held ) ->
                                held

                            Err _ ->
                                Debug.todo "couldn't turn input off"
                    )
                    |> Expect.notEqual (Just "wave")
        , test "an actor with no idle_animations doesn't idle" <|
            \_ ->
                idleAfter 3 "Table.remove(hero, \"idle_animations\")" (\_ world -> world)
                    |> Expect.notEqual (Just "wave")
        ]
