module Test.Actor exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Dict exposing (Dict)
import Engine exposing (Actor, WorldChange(..))
import Engine.Actor as Actor
import Engine.Direction exposing (Direction(..))
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Verb
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value(..))


{-| A fresh world seeded with both `Engine.Natives.natives` (`define_actor`,
needed to build a fake Zak-defined actor table) and `Engine.Actor.natives`
(`say_line`/`shut_up`/`walk_to`, so a verb body can actually queue an
effect) -- mirrors `Test.Engine.Actor`'s own `runWithState` helper.
-}
runWithState : String -> ( Value, State )
runWithState source =
    let
        ( env, state1 ) =
            I.initialWorld (Dict.union Natives.natives Actor.natives)
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| A bare `Actor.make`-built actor, with `zakState` supplied separately --
`runScript`'s widened context needs both `actors` and `zakState`, matching
its own new type signature.
-}
context : State -> Dict String Actor -> { actors : Dict String Actor, zakState : State }
context zakState actors =
    { actors = actors, zakState = zakState }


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
    Test.concat [ runScriptSuite, motorsSuite, anchorSuite ]


runScriptSuite : Test
runScriptSuite =
    describe "Actor.runScript (Zak-first, Elm-closure fallback)"
        [ test "a Zak-defined verb function runs instead of the Elm closure" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    Actor.say_line(self, "Hello!")
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.runScript Verb.talk_to Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                -- define_actor above also queues its own create_actor/
                -- hide_default_layers/set_hotspot effects (Engine.Natives.
                -- define_actor), still pending on `state` when runScript
                -- drains them alongside whatever the verb itself queues --
                -- filtered out here, this test is only about the verb's own
                -- effect.
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal [ ActorSay "Taylor" "Hello!" False ]
        , test "zakBehavior = Nothing still runs the old Elm closure -- zero regression for every existing actor" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    actor =
                        Actor.make "Taylor" "Taylor"

                    ( changes, _ ) =
                        Actor.runScript Verb.look_at Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                changes |> Expect.equal [ ActorSay Actor.heroId "Nothing happens." True ]
        , test "a Zak table that doesn't define the invoked verb falls back to the Elm closure too, not an error" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self): return nil end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.runScript Verb.look_at Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                changes |> Expect.equal [ ActorSay Actor.heroId "Nothing happens." True ]
        , test "a verb body raising a RuntimeError becomes a ScriptError, and zakState is left as it was before the call" <|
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

                    ( changes, newZakState ) =
                        Actor.runScript Verb.talk_to Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ ScriptError message ] ->
                                String.contains "UndefinedName" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                    , \_ -> newZakState |> Expect.equal state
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
                        Actor.runScript Verb.talk_to Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                case changes of
                    [ ScriptError message ] ->
                        String.contains "SuspendedNotAllowed" message |> Expect.equal True

                    other ->
                        Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
        ]


{-| Covers the `Actor.motors` unification: `walkTo`/`setBalloon` each start
their own motor independently, `update` clears a motor (and reports a -1
runlock) only once it naturally completes, and -- the actual point of the
redesign -- an actor can have both a `Walking` and a `Talking` motor active
at once, each completing on its own schedule.
-}
motorsSuite : Test
motorsSuite =
    describe "Actor motors (walking/talking)"
        [ test "walkTo starts a Walking motor; arriving clears it and reports a -1 runlock" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero" |> Actor.walkTo (vec2 0 0) (vec2 10 0)

                    ( runlock1, actor1 ) =
                        Actor.update 1.0 actor0

                    ( runlock2, actor2 ) =
                        Actor.update 1.0 actor1
                in
                Expect.all
                    [ \_ -> Actor.isWalking actor0 |> Expect.equal True
                    , \_ -> runlock1 |> Expect.equal 0
                    , \_ -> Actor.isWalking actor1 |> Expect.equal True
                    , \_ -> runlock2 |> Expect.equal -1
                    , \_ -> Actor.isWalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "setBalloon starts a Talking motor; the timeout expiring clears it and reports a -1 runlock" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero" |> Actor.setBalloon "Hi" False

                    ( runlock1, actor1 ) =
                        Actor.update 1.0 actor0

                    ( runlock2, actor2 ) =
                        Actor.update 1.0 actor1
                in
                Expect.all
                    [ \_ -> Actor.isTalking actor0 |> Expect.equal True
                    , \_ -> runlock1 |> Expect.equal 0
                    , \_ -> Actor.isTalking actor1 |> Expect.equal True
                    , \_ -> runlock2 |> Expect.equal -1
                    , \_ -> Actor.isTalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "walking and talking are tracked independently, and can be active at the same time" <|
            \_ ->
                let
                    actor0 =
                        Actor.make "hero" "Hero"
                            |> Actor.walkTo (vec2 0 0) (vec2 10 0)
                            |> Actor.setBalloon "Hi" False

                    ( runlock1, actor1 ) =
                        Actor.update 0.3 actor0

                    ( runlock2, actor2 ) =
                        Actor.update 0.3 actor1

                    ( runlock3, actor3 ) =
                        Actor.update 0.3 actor2

                    ( runlock4, actor4 ) =
                        Actor.update 0.3 actor3
                in
                Expect.all
                    [ \_ -> ( Actor.isWalking actor0, Actor.isTalking actor0 ) |> Expect.equal ( True, True )
                    , \_ -> runlock1 |> Expect.equal 0
                    , \_ -> ( Actor.isWalking actor1, Actor.isTalking actor1 ) |> Expect.equal ( True, True )
                    , \_ -> runlock2 |> Expect.equal -1
                    , \_ -> ( Actor.isWalking actor2, Actor.isTalking actor2 ) |> Expect.equal ( False, True )
                    , \_ -> runlock3 |> Expect.equal 0
                    , \_ -> ( Actor.isWalking actor3, Actor.isTalking actor3 ) |> Expect.equal ( False, True )
                    , \_ -> runlock4 |> Expect.equal -1
                    , \_ -> ( Actor.isWalking actor4, Actor.isTalking actor4 ) |> Expect.equal ( False, False )
                    ]
                    ()
        ]


{-| Exercises `Actor.anchor`'s default `(0.5, 1.0)` (bottom-center/"feet")
against a real costume size (`SpriteSheets/Delores.json`'s own, uniform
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
                        Actor.make "hero" "Hero" |> Actor.walkTo (vec2 64 100) (vec2 100 200)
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
