module Test.Actor exposing (suite)

import AltMath.Vector2 as Vector2 exposing (vec2)
import AltMath.Vector2.Extra as Vector2
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, WorldChange(..))
import Engine.Actor as Actor
import Engine.Direction exposing (Direction(..))
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.Walkbox as Walkbox
import Expect
import List.Zipper as Zipper exposing (Zipper)
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Verb
import Zak.Interpreter as I
import Zak.Runtime as Runtime exposing (RuntimeError(..), State, Value(..))


{-| A fresh world seeded with both `Engine.Natives.natives` (`_create_actor`/
`_register_global`, the two raw-heap primitives `define_actor`/
`define_scene` still need) and `Engine.Actor.natives` (`say_line`/
`shut_up`/`walk_to`, so a verb body can actually queue an effect) --
mirrors `Test.Engine.Actor`'s own `runWithState` helper. `define_actor`/
`define_scene`/`define_object`, and the click → walk → verb-dispatch
orchestration (`exec_sentence`/`_on_actor_arrived`/`_call_verb`) are all
real Zak source now (`Game/ActorHelpers.zak`/`SystemHelpers.zak`,
`Game/Helpers.zak`'s own `point`), imported here via
`DefineHelpersFixture`'s own hand-synced mirror (`elm-test` can't fetch
the real files the way `Main.elm` does).
-}
runWithState : String -> ( Value, State )
runWithState source =
    let
        ( env, state0 ) =
            I.initialWorld (Dict.union Natives.natives Actor.natives)

        state1 =
            case
                I.importSource "Helpers.zak" DefineHelpersFixture.helpersSource state0
                    |> Result.andThen (\( _, s ) -> I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource s)
                    |> Result.andThen (\( _, s ) -> I.importSource "SystemHelpers.zak" DefineHelpersFixture.systemHelpersSource s)
            of
                Ok ( _, s ) ->
                    s

                Err err ->
                    Debug.todo ("DefineHelpersFixture failed to import: " ++ Debug.toString err)
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| A bare `Actor.make`-built actor, with `zakState` supplied separately --
`Actor.callGlobal`'s widened context needs `actors`/`zakState`/`rooms`/
`currentActorId`, matching its own type signature (`currentActorId` isn't
read by `callGlobal` itself, but stays here as a superset field the
record still satisfies). `rooms` is a single placeholder scene, not
anything any of these tests actually inspect -- it only exists so
`callGlobal`'s own `_current_scene` stamp (`Engine.Actor.
stampCurrentScene`) has *some* real `Zipper Scene` to read via
`Zipper.current`, the same "present but not the point of this test" role
`zakState` itself already plays in most of these cases.
`currentActorId` is hardcoded to `Just "Delores"` -- the same fixed value
every one of these tests implicitly assumed back when `Actor.heroId` was
a hardcoded Elm constant, now made explicit instead.
-}
context : State -> Dict String Actor -> { actors : Dict String Actor, zakState : State, rooms : Zipper Scene, currentActorId : Maybe ActorId }
context zakState actors =
    { actors = actors, zakState = zakState, rooms = Zipper.singleton (Scene.make "TestRoom"), currentActorId = Just "Delores" }


{-| `Actor.refreshLiveState`/`Actor.callGlobal` both now take an explicit
"how do I resolve this actor's own live `_position`" function (see
`Main.elm`'s `resolveActorPosition` for the real one, anchor-adjusted
against a loaded costume's own pixel size -- not available to these
tests at all, no `PlayingModel`/asset dicts exist here). This reproduces
exactly what every one of these tests already assumed implicitly before
that parameter existed: `_position` is the actor's raw `position`,
unchanged.
-}
identityPosition : Actor -> Vector2.Vec2
identityPosition actor =
    actor.position


{-| `True` for every `WorldChange` `define_actor`'s own Zak source
(`Engine.Natives`) unconditionally queues for any actor it defines --
`CreateActor`, `hide_default_layers`'s 11 `ActorSetLayerVisible` calls,
and `ActorSetHotspot` -- so a test asserting on some *other* effect a
verb itself queued can filter these out without hand-matching every
exact layer name/hotspot rect.
-}
isDefineActorNoise : WorldChange -> Bool
isDefineActorNoise change =
    case change of
        CreateActor _ _ ->
            True

        ActorSetLayerVisible _ _ _ ->
            True

        ActorSetHotspot _ _ ->
            True

        _ ->
            False


suite : Test
suite =
    Test.concat [ runScriptSuite, motorsSuite, anchorSuite, queryStateSuite, walkboxPathfindingSuite, threadHelpersSuite ]


runScriptSuite : Test
runScriptSuite =
    describe "click → walk → react orchestration (Game/SystemHelpers.zak: exec_sentence / _on_actor_arrived / _call_verb)"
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
                            _call_verb(taylor, "verb_talk_to", nil)
                            return nil
                            """

                    ( effects, _ ) =
                        I.drainEffects state
                in
                effects
                    |> List.filter (\effect -> effect.name == "say_line")
                    |> List.map .args
                    |> Expect.equal [ [ VString "Taylor", VString "Hello!" ] ]
        , test "_call_verb falls back to \"Nothing happens.\", said by the current actor, when the target defines no matching verb function" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let taylor = define_actor("Taylor", {
                                verb_talk_to = function(self): return nil end
                            })
                            _call_verb(taylor, "verb_look_at", nil)
                            return nil
                            """

                    ( effects, _ ) =
                        I.drainEffects state
                in
                effects
                    |> List.filter (\effect -> effect.name == "say_line")
                    |> List.map .args
                    |> Expect.equal [ [ VString "Delores", VString "Nothing happens." ] ]
        , test "a verb body raising a RuntimeError becomes a ScriptError when dispatched through Actor.callGlobal, and zakState is left as it was right before the call" <|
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
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    actors =
                        Dict.singleton "Taylor" actor

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "_call_verb" [ value, VString Verb.talk_to, VNil ] (context state actors)
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ ScriptError message ] ->
                                String.contains "UndefinedName" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                    , \_ ->
                        -- Not raw `state` any more: `callGlobal` refreshes every
                        -- actor's own live-state snapshot (`Actor.refreshLiveState`)
                        -- plus `_current_scene` (`Actor.stampCurrentScene`, against
                        -- `context`'s own placeholder `rooms`) *before* attempting to
                        -- dispatch at all -- a real, deliberate part of the state a
                        -- script runs against, not "effects the failed verb itself
                        -- queued" (which genuinely still don't survive a
                        -- RuntimeError). So the guarantee is "unchanged from right
                        -- before the call", not "unchanged from the caller's own
                        -- original state".
                        newZakState
                            |> Expect.equal
                                (Actor.refreshLiveState identityPosition actors state
                                    |> Actor.stampCurrentScene (Zipper.current (context state actors).rooms)
                                )
                    ]
                    ()
        , test "a verb body suspending directly (not inside Thread.start) becomes a ScriptError wrapping SuspendedNotAllowed" <|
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
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.callGlobal identityPosition "_call_verb" [ value, VString Verb.talk_to, VNil ] (context state (Dict.singleton "Taylor" actor))
                in
                case changes of
                    [ ScriptError message ] ->
                        String.contains "SuspendedNotAllowed" message |> Expect.equal True

                    other ->
                        Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
        , test "exec_sentence stashes the pending verb on the selected actor's own _exec table (target stored as a real table reference, matching real DeloresDev's actor._exec <- {verb, noun1, noun2}) and starts a walk toward the target's use_position" <|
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
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    targetValue =
                        Load.readField state0 combined "target" |> Maybe.withDefault VNil

                    hero =
                        Actor.make "Delores" "Delores" |> Actor.setZakBehavior heroValue

                    target =
                        Actor.make "CashRegister" "Cash Register"
                            |> Actor.setZakBehavior targetValue
                            |> Actor.setUsePosition (vec2 50 0)

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "CashRegister", target ) ]

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "exec_sentence" [ VString Verb.look_at, targetValue, VNil ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        Load.readField newZakState heroValue "_exec"
                            |> Maybe.andThen (\execValue -> Load.readField newZakState execValue "verb")
                            |> Expect.equal (Just (VString Verb.look_at))
                    , \_ ->
                        Load.readField newZakState heroValue "_exec"
                            |> Maybe.andThen (\execValue -> Load.readField newZakState execValue "target")
                            |> Expect.equal (Just targetValue)
                    , \_ ->
                        changes |> List.member (ActorWalkTo "Delores" (vec2 50 0)) |> Expect.equal True
                    ]
                    ()
        , test "_on_actor_arrived faces the target, dispatches the verb (self = target), and clears _exec, once the actor's live position is within reach of the target's own use_position" <|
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
                            hero._exec = { verb = "verb_look_at", target = taylor, noun2 = nil }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    taylorValue =
                        Load.readField state0 combined "taylor" |> Maybe.withDefault VNil

                    hero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> Actor.setUsePosition (vec2 10 20)
                            |> Actor.setUseDirection Back

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "Taylor", taylor ) ]

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSetDirection "Delores" Back, ActorSay "Taylor" "A friendly face." ]
                    , \_ ->
                        Load.readField newZakState heroValue "_exec" |> Expect.equal (Just VNil)
                    ]
                    ()
        , test "_on_actor_arrived says \"I can't reach that.\" and doesn't dispatch the verb when still too far from the target's own use_position" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                verb_use = function(self): return nil end
                            })
                            hero._exec = { verb = "verb_use", target = taylor, noun2 = nil }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    taylorValue =
                        Load.readField state0 combined "taylor" |> Maybe.withDefault VNil

                    hero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)

                    taylor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> Actor.setUsePosition (vec2 10 20)

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "Taylor", taylor ) ]

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSay "Delores" "I can't reach that." ]
                    , \_ -> Load.readField newZakState heroValue "_exec" |> Expect.equal (Just VNil)
                    ]
                    ()
        , test "_on_actor_arrived dispatches verb_look_at (VERB_NOT_CLOSE) even far from the target's own use_position, matching real DeloresDev's verb_not_close exemption" <|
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
                            hero._exec = { verb = "verb_look_at", target = taylor, noun2 = nil }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    taylorValue =
                        Load.readField state0 combined "taylor" |> Maybe.withDefault VNil

                    hero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)

                    taylor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> Actor.setUsePosition (vec2 10 20)

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "Taylor", taylor ) ]

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSetDirection "Delores" Right, ActorSay "Taylor" "Too far to tell, but it's something." ]
                    , \_ -> Load.readField newZakState heroValue "_exec" |> Expect.equal (Just VNil)
                    ]
                    ()
        , test "_on_actor_arrived skips dispatch entirely (no ScriptError, no say_line) when the target became untouchable while the actor was walking there" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            let taylor = define_actor("Taylor", {
                                verb_look_at = function(self): return nil end
                            })
                            hero._exec = { verb = "verb_look_at", target = taylor, noun2 = nil }
                            return { hero = hero, taylor = taylor }
                            """

                    heroValue =
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    taylorValue =
                        Load.readField state0 combined "taylor" |> Maybe.withDefault VNil

                    hero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> Actor.setUsePosition (vec2 10 20)
                            |> Actor.setInteractive False

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "Taylor", taylor ) ]

                    ( changes, newZakState ) =
                        Actor.callGlobal identityPosition "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ -> List.filter (not << isDefineActorNoise) changes |> Expect.equal []
                    , \_ -> Load.readField newZakState heroValue "_exec" |> Expect.equal (Just VNil)
                    ]
                    ()
        , test "_on_actor_arrived is a no-op when the actor has no pending _exec at all (arriving from an ordinary bare-room walk, no verb queued)" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Delores\", {})"

                    hero =
                        Actor.make "Delores" "Delores" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.callGlobal identityPosition "_on_actor_arrived" [ value ] (context state0 (Dict.singleton "Delores" hero))
                in
                List.filter (not << isDefineActorNoise) changes |> Expect.equal []
        , test "dispatching a verb through Actor.callGlobal stamps _current_scene onto the global frame with the current room's own zakBehavior value" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_look_at = function(self): return nil end
                            })
                            """

                    room =
                        Scene.make "Diner" |> Scene.setZakBehavior (VTable 999)

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( _, newZakState ) =
                        Actor.callGlobal identityPosition "_call_verb"
                            [ value, VString Verb.look_at, VNil ]
                            { actors = Dict.singleton "Taylor" actor
                            , zakState = state
                            , rooms = Zipper.singleton room
                            , currentActorId = Just "Delores"
                            }
                in
                Dict.get 0 newZakState.heap
                    |> Maybe.andThen (Dict.get "_current_scene")
                    |> Expect.equal (Just (VTable 999))
        , test "Scene.enter_from(door) queues an enter_scene effect naming the live Actor.select-ed actor and the door's own id" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState
                            """
                            let door = define_actor("MainStreetDoor", {})
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            Scene.enter_from(door)
                            return door
                            """

                    ( effects, _ ) =
                        I.drainEffects state
                in
                effects
                    |> List.filter (\effect -> effect.name == "enter_scene")
                    |> List.map (\effect -> ( effect.name, effect.args ))
                    |> Expect.equal [ ( "enter_scene", [ VString "Delores", VString "MainStreetDoor" ] ) ]
        , test "Scene.enter_from(door) fails loudly if no actor has been selected yet -- a real RuntimeError, not a silent no-op" <|
            \_ ->
                let
                    ( env, state0 ) =
                        I.initialWorld (Dict.union Natives.natives Actor.natives)

                    state1 =
                        case
                            I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource state0
                                |> Result.andThen (\( _, s ) -> I.importSource "SystemHelpers.zak" DefineHelpersFixture.systemHelpersSource s)
                        of
                            Ok ( _, s ) ->
                                s

                            Err err ->
                                Debug.todo ("DefineHelpersFixture failed to import: " ++ Debug.toString err)
                in
                case
                    I.runIncremental env
                        state1
                        """
                        let door = define_actor("MainStreetDoor", {})
                        Scene.enter_from(door)
                        """
                of
                    Err (I.RuntimeError runtimeError) ->
                        Runtime.dropPosition runtimeError |> Expect.equal (UndefinedName "_current_actor")

                    other ->
                        Expect.fail ("expected a RuntimeError wrapping UndefinedName \"_current_actor\", got: " ++ Debug.toString other)
        , test "Actor.select(actor) makes Actor.current() resolve to that same actor's own table afterward" <|
            \_ ->
                let
                    ( result, _ ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            return Actor.current()
                            """
                in
                result |> Expect.notEqual VNil
        , test "Actor.current() before anything has ever called Actor.select is a real UndefinedName error, not nil or a crash" <|
            \_ ->
                let
                    ( env, state1 ) =
                        I.initialWorld (Dict.union Natives.natives Actor.natives)
                in
                case I.runIncremental env state1 "return Actor.current()" of
                    Err (I.RuntimeError runtimeError) ->
                        Runtime.dropPosition runtimeError |> Expect.equal (UndefinedName "_current_actor")

                    other ->
                        Expect.fail ("expected a RuntimeError wrapping UndefinedName \"_current_actor\", got: " ++ Debug.toString other)
        , test "Scene.current() returns whatever stampCurrentScene last stamped into _current_scene" <|
            \_ ->
                let
                    ( env, state1 ) =
                        I.initialWorld (Dict.union Natives.natives Actor.natives)

                    room =
                        Scene.make "Diner" |> Scene.setZakBehavior (VTable 999)

                    stampedState =
                        Actor.stampCurrentScene room state1
                in
                case I.runIncremental env stampedState "return Scene.current()" of
                    Ok ( VTable id, _ ) ->
                        VTable id |> Expect.equal (VTable 999)

                    other ->
                        Expect.fail ("expected Ok (VTable 999, _), got: " ++ Debug.toString other)
        ]


{-| Covers the `Actor.motors` unification: `walkTo`/`setBalloon` each start
their own motor independently, and -- the actual point of the redesign --
an actor can have both a `Walking` and a `Talking` motor active at once,
each completing on its own schedule. `update`'s own `Bool` return only
ever reports the `Walking` motor's own completion (`True` on arrival) --
`Main.elm`'s `_on_actor_arrived` dispatch is the one thing that needs to
know when that happens; nothing needs an equivalent signal for `Talking`
completing, so it isn't one.
-}
motorsSuite : Test
motorsSuite =
    describe "Actor motors (walking/talking)"
        [ test "walkTo starts a Walking motor; arriving clears it and reports arrived = True" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero" |> Actor.walkTo (vec2 0 0) [] (vec2 10 0)

                    ( arrived1, actor1 ) =
                        Actor.update 1.0 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 1.0 actor1
                in
                Expect.all
                    [ \_ -> Actor.isWalking actor0 |> Expect.equal True
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> Actor.isWalking actor1 |> Expect.equal True
                    , \_ -> arrived2 |> Expect.equal True
                    , \_ -> Actor.isWalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "setBalloon starts a Talking motor; the timeout expiring clears it, unreported since it's not the Walking motor" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero" |> Actor.setBalloon "Hi"

                    ( arrived1, actor1 ) =
                        Actor.update 1.0 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 1.0 actor1
                in
                Expect.all
                    [ \_ -> Actor.isTalking actor0 |> Expect.equal True
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> Actor.isTalking actor1 |> Expect.equal True
                    , \_ -> arrived2 |> Expect.equal False
                    , \_ -> Actor.isTalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "walking and talking are tracked independently, and can be active at the same time" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero"
                            |> Actor.walkTo (vec2 0 0) [] (vec2 10 0)
                            |> Actor.setBalloon "Hi"

                    ( arrived1, actor1 ) =
                        Actor.update 0.3 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 0.3 actor1

                    ( arrived3, actor3 ) =
                        Actor.update 0.3 actor2

                    ( arrived4, actor4 ) =
                        Actor.update 0.3 actor3
                in
                Expect.all
                    [ \_ -> ( Actor.isWalking actor0, Actor.isTalking actor0 ) |> Expect.equal ( True, True )
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> ( Actor.isWalking actor1, Actor.isTalking actor1 ) |> Expect.equal ( True, True )
                    , \_ -> arrived2 |> Expect.equal True
                    , \_ -> ( Actor.isWalking actor2, Actor.isTalking actor2 ) |> Expect.equal ( False, True )
                    , \_ -> arrived3 |> Expect.equal False
                    , \_ -> ( Actor.isWalking actor3, Actor.isTalking actor3 ) |> Expect.equal ( False, True )
                    , \_ -> arrived4 |> Expect.equal False
                    , \_ -> ( Actor.isWalking actor4, Actor.isTalking actor4 ) |> Expect.equal ( False, False )
                    ]
                    ()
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
                        Actor.make "hero" "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90)
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> List.isEmpty data.remaining)
                    |> Expect.equal (Just False)
        , test "walking that multi-leg path all the way through eventually arrives and stops, not stuck mid-route" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90)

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
                        Actor.make "hero" "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 10)
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> data.remaining)
                    |> Expect.equal (Just [])
        , test "an actor with ignoresWalkboxes set walks a direct line straight through the same obstacle, unconstrained" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.setIgnoresWalkboxes True
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90)
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> ( data.remaining, data.target ))
                    |> Expect.equal (Just ( [], vec2 90 90 ))
        , test "the default actor is walkbox-constrained (ignoresWalkboxes is False) unless told otherwise" <|
            \_ ->
                Actor.make "hero" "Hero"
                    |> .ignoresWalkboxes
                    |> Expect.equal False
        ]


{-| Exercises `Actor.anchor`'s default `(0.5, 1.0)` (bottom-center/"feet")
against a real costume size (`Game/SpriteSheets/Delores.json`'s own, uniform
across all 414 frames: `64x100`) -- confirms the math worked out in the
anchor-rename plan: a walk/click target lands the actor's *feet*, not its
sprite-center, and `(0,0)` (no costume) stays a no-op, matching this
project's behavior before the anchor was ever given a real value.
-}
anchorSuite : Test
anchorSuite =
    describe "Actor.anchor (default bottom-center, resolved against a real costume size)"
        [ test "a fresh actor's absAnchor sits half the costume's height below its position" <|
            \_ ->
                Actor.make "hero" "Hero"
                    |> Actor.absAnchor (vec2 64 100)
                    |> Expect.equal (vec2 0 50)
        , test "walkTo aims the Walking motor's target so absAnchor will land exactly on the click target, not raw position -- feet at the target, not sprite-center" <|
            \_ ->
                let
                    actor =
                        Actor.make "hero" "Hero" |> Actor.walkTo (vec2 64 100) [] (vec2 100 200)
                in
                Actor.getWalking actor
                    |> Maybe.map .target
                    |> Expect.equal (Just (vec2 100 150))
        , test "placeIntoRoom (instant, e.g. via a door) places position so absAnchor lands exactly on the target" <|
            \_ ->
                Actor.make "hero" "Hero"
                    |> Actor.placeIntoRoom (vec2 64 100) (vec2 100 200) Front "Diner"
                    |> Actor.absAnchor (vec2 64 100)
                    |> Expect.equal (vec2 100 200)
        , test "isCloseTo checks the resolved anchor point, not raw position" <|
            \_ ->
                let
                    target =
                        vec2 100 200

                    arrived =
                        Actor.make "hero" "Hero" |> Actor.placeIntoRoom (vec2 64 100) target Front "Diner"
                in
                Expect.all
                    [ \_ -> Actor.isCloseTo (vec2 64 100) target arrived |> Expect.equal True
                    , \_ -> Actor.isCloseTo (vec2 64 100) target (Actor.make "hero" "Hero") |> Expect.equal False
                    ]
                    ()
        , test "an actor with no costume (size (0,0)) sees no anchor adjustment at all" <|
            \_ ->
                Actor.make "hero" "Hero"
                    |> Actor.absAnchor (vec2 0 0)
                    |> Expect.equal (vec2 0 0)
        ]


{-| The query-state gap fix: `Actor.refreshLiveState` stamps a live
snapshot onto every actor's own `zakBehavior` table right before verb
dispatch (`Engine.Actor.callGlobal`), and `Actor.walking?`/`talking?`/
`position`/`facing`/`in_room?` (`Engine.Actor.natives`) are pure Zak
source reading those reserved fields back -- no new `NativeFunction` at
all for the queries themselves. See `design/Engine Implementation.md`'s
own write-up of the mechanism.
-}
queryStateSuite : Test
queryStateSuite =
    describe "Actor.refreshLiveState / the live-state query natives"
        [ test "stamps _position/_room/_walking?/_talking?/_direction correctly for a walking, talking, room-placed actor" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100)
                            |> Actor.setBalloon "Hi"
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setRoom "Diner"
                            |> Actor.setDirection Back

                    newState =
                        Actor.refreshLiveState identityPosition (Dict.singleton "Taylor" actor) state
                in
                Expect.all
                    [ \_ ->
                        Load.readField newState value "_position"
                            |> Maybe.andThen (\posValue -> Load.readField newState posValue "x")
                            |> Expect.equal (Just (VNumber 10))
                    , \_ ->
                        Load.readField newState value "_position"
                            |> Maybe.andThen (\posValue -> Load.readField newState posValue "y")
                            |> Expect.equal (Just (VNumber 20))
                    , \_ -> Load.readField newState value "_room" |> Expect.equal (Just (VString "Diner"))
                    , \_ -> Load.readField newState value "_walking?" |> Expect.equal (Just (VBool True))
                    , \_ -> Load.readField newState value "_talking?" |> Expect.equal (Just (VBool True))
                    , \_ -> Load.readField newState value "_direction" |> Expect.equal (Just (VString "Back"))
                    ]
                    ()
        , test "_position reflects resolvePosition's own output, not raw actor.position -- confirms the parameter is genuinely wired through, not accepted and ignored (real bug this closes: Main.elm's actor.position is a sprite's center, not its feet, so a plain pass-through made every proximity check off by roughly half a costume's height)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setZakBehavior value

                    -- A resolver that deliberately returns something other
                    -- than `actor.position` -- e.g. `Main.elm`'s own real
                    -- `resolveActorPosition`, an anchor-adjusted feet point.
                    resolveFeet a =
                        vec2 a.position.x (a.position.y + 50)

                    newState =
                        Actor.refreshLiveState resolveFeet (Dict.singleton "Taylor" actor) state
                in
                Expect.all
                    [ \_ ->
                        Load.readField newState value "_position"
                            |> Maybe.andThen (\posValue -> Load.readField newState posValue "x")
                            |> Expect.equal (Just (VNumber 10))
                    , \_ ->
                        Load.readField newState value "_position"
                            |> Maybe.andThen (\posValue -> Load.readField newState posValue "y")
                            |> Expect.equal (Just (VNumber 70))
                    ]
                    ()
        , test "an actor with no zakBehavior at all is skipped -- no crash, state genuinely unchanged" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return nil"

                    actor =
                        Actor.make "Ghost" "Ghost"
                in
                Actor.refreshLiveState identityPosition (Dict.singleton "Ghost" actor) state
                    |> Expect.equal state
        , test "refreshLiveState reuses the same _position/_use_position heap cell across repeated calls, not allocating a fresh one every time -- safe to call every tick, not just at click/arrival-dispatch time" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actorAt10 =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 10 20)

                    state1 =
                        Actor.refreshLiveState identityPosition (Dict.singleton "Taylor" actorAt10) state0

                    firstPositionValue =
                        Load.readField state1 value "_position"

                    actorAt99 =
                        actorAt10 |> Actor.setPosition (vec2 99 88)

                    state2 =
                        Actor.refreshLiveState identityPosition (Dict.singleton "Taylor" actorAt99) state1

                    secondPositionValue =
                        Load.readField state2 value "_position"
                in
                Expect.all
                    [ \_ ->
                        -- Same VTable id both times -- the second stamp
                        -- overwrote the first cell in place rather than
                        -- allocating a new one.
                        firstPositionValue |> Expect.equal secondPositionValue
                    , \_ ->
                        secondPositionValue
                            |> Maybe.andThen (\posValue -> Load.readField state2 posValue "x")
                            |> Expect.equal (Just (VNumber 99))
                    , \_ ->
                        secondPositionValue
                            |> Maybe.andThen (\posValue -> Load.readField state2 posValue "y")
                            |> Expect.equal (Just (VNumber 88))
                    , \_ ->
                        -- No new heap cells allocated on the second
                        -- stamp -- the concrete regression this test
                        -- guards against.
                        state2.nextId |> Expect.equal state1.nextId
                    ]
                    ()
        , test "_room is VNil for an actor with no roomId (never placed)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    newState =
                        Actor.refreshLiveState identityPosition (Dict.singleton "Taylor" actor) state
                in
                Load.readField newState value "_room" |> Expect.equal (Just VNil)
        , test "Actor.walking?/talking?/facing/position read the live snapshot end to end, through a real verb dispatch" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    if Actor.walking?(self):
                                        Actor.say_line(self, "walking")
                                    else:
                                        Actor.say_line(self, "not walking")
                                    end
                                    if Actor.talking?(self):
                                        Actor.say_line(self, "talking")
                                    else:
                                        Actor.say_line(self, "not talking")
                                    end
                                    Actor.say_line(self, Actor.facing(self))
                                    let pos = Actor.position(self)
                                    Actor.say_line(self, String.from(pos.x) ++ "," ++ String.from(pos.y))
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100)
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setDirection Back

                    ( changes, _ ) =
                        Actor.callGlobal identityPosition "_call_verb" [ value, VString Verb.talk_to, VNil ] (context state (Dict.singleton "Taylor" actor))
                in
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal
                        [ ActorSay "Taylor" "walking"
                        , ActorSay "Taylor" "not talking"
                        , ActorSay "Taylor" "Back"
                        , ActorSay "Taylor" "10,20"
                        ]
        , test "querying another actor's own live state, by its own global binding rather than self/noun2, reflects that actor's real data -- proves the refresh covers the whole dict" <|
            \_ ->
                let
                    ( combined, state ) =
                        runWithState
                            """
                            let coroner = define_actor("Coroner", { health = 100 })
                            let taylor = define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    if Actor.walking?(coroner):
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
                        Load.readField state combined "taylor" |> Maybe.withDefault VNil

                    coronerValue =
                        Load.readField state combined "coroner" |> Maybe.withDefault VNil

                    taylorActor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior taylorValue

                    coronerActor =
                        Actor.make "Coroner" "Coroner"
                            |> Actor.setZakBehavior coronerValue
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100)

                    actors =
                        Dict.fromList [ ( "Taylor", taylorActor ), ( "Coroner", coronerActor ) ]

                    ( changes, _ ) =
                        Actor.callGlobal identityPosition "_call_verb" [ taylorValue, VString Verb.talk_to, VNil ] (context state actors)
                in
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal [ ActorSay "Taylor" "coroner walking" ]
        ]


{-| `Thread.wait_while_walking`/`Thread.wait_while_talking` -- real content
in `Game/SystemHelpers.zak` extending the real, heap-backed `Thread`
table with two new fields (not native Elm code -- see that file's own
header). Drives the actual `refreshLiveState`-then-`tick` order
`Main.elm`'s own `tickZak` now uses every frame, rather than calling
`Interpreter.tick` alone, since that's the real mechanism these two
functions depend on to ever see a change.
-}
threadHelpersSuite : Test
threadHelpersSuite =
    describe "Thread.wait_while_walking / Thread.wait_while_talking (Game/SystemHelpers.zak: content extending the real Thread table)"
        [ test "wait_while_walking suspends while the actor's live _walking? snapshot is true, and resumes once a later refresh shows it stopped" <|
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
                        Load.readField state0 combined "hero" |> Maybe.withDefault VNil

                    walkingHero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100)

                    ( _, dispatchState ) =
                        Actor.callGlobal identityPosition "start_waiting" [ heroValue ] (context state0 (Dict.singleton "Delores" walkingHero))

                    -- One frame later, still walking -- refreshLiveState (as
                    -- tickZak now does every frame) then tick: the loop must
                    -- re-suspend, not finish.
                    ( stillWaitingState, _ ) =
                        I.tick 1.0 (Actor.refreshLiveState identityPosition (Dict.singleton "Delores" walkingHero) dispatchState)

                    stillWaiting =
                        Load.readField stillWaitingState heroValue "done"

                    -- Next frame: the walk motor is gone (a fresh actor
                    -- record, never walked) -- refreshLiveState stamps
                    -- _walking? = false before this tick runs.
                    stoppedHero =
                        Actor.make "Delores" "Delores" |> Actor.setZakBehavior heroValue

                    ( resumedState, _ ) =
                        I.tick 1.0 (Actor.refreshLiveState identityPosition (Dict.singleton "Delores" stoppedHero) stillWaitingState)

                    afterStopped =
                        Load.readField resumedState heroValue "done"
                in
                Expect.all
                    [ \_ -> Expect.equal Nothing stillWaiting
                    , \_ -> Expect.equal (Just (VBool True)) afterStopped
                    ]
                    ()
        ]
