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
`define_scene`/`define_object` themselves are real Zak source now
(`Game/ActorHelpers.zak`/`SystemHelpers.zak`), imported here via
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
                I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource state0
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
`runScript`'s widened context needs `actors`/`zakState`/`rooms`/
`currentActorId`, matching its own type signature. `rooms` is a single
placeholder scene, not anything any of these tests actually inspect -- it
only exists so `runScript`/`dispatchVerb`'s own `_current_scene` stamp
(`Engine.Actor.stampCurrentScene`) has *some* real `Zipper Scene` to read
via `Zipper.current`, the same "present but not the point of this test"
role `zakState` itself already plays in most of these cases.
`currentActorId` is hardcoded to `Just "Delores"` -- the same fixed value
every one of these tests implicitly assumed back when `Actor.heroId` was
a hardcoded Elm constant, now made explicit instead.
-}
context : State -> Dict String Actor -> { actors : Dict String Actor, zakState : State, rooms : Zipper Scene, currentActorId : Maybe ActorId }
context zakState actors =
    { actors = actors, zakState = zakState, rooms = Zipper.singleton (Scene.make "TestRoom"), currentActorId = Just "Delores" }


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
    Test.concat [ runScriptSuite, motorsSuite, anchorSuite, queryStateSuite, walkboxPathfindingSuite ]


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
                    |> Expect.equal [ ActorSay "Taylor" "Hello!" ]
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
                changes |> Expect.equal [ ActorSay "Delores" "Nothing happens." ]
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
                changes |> Expect.equal [ ActorSay "Delores" "Nothing happens." ]
        , test "a verb body raising a RuntimeError becomes a ScriptError, and zakState is left as it was right before the verb itself ran" <|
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
                        Actor.runScript Verb.talk_to Nothing actor (context state actors)
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ ScriptError message ] ->
                                String.contains "UndefinedName" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                    , \_ ->
                        -- Not raw `state` any more: `runScript` now refreshes every
                        -- actor's own live-state snapshot (`Actor.refreshLiveState`)
                        -- plus `current_scene` (`Actor.stampCurrentScene`, against
                        -- `context`'s own placeholder `rooms`) *before* attempting to
                        -- dispatch at all -- a real, deliberate part of the state a
                        -- script runs against, not "effects the failed verb itself
                        -- queued" (which genuinely still don't survive a
                        -- RuntimeError). So the guarantee is now "unchanged from
                        -- right before the verb ran", not "unchanged from the
                        -- caller's own original state".
                        newZakState
                            |> Expect.equal
                                (Actor.refreshLiveState actors state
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
                        Actor.runScript Verb.talk_to Nothing actor (context state (Dict.singleton "Taylor" actor))
                in
                case changes of
                    [ ScriptError message ] ->
                        String.contains "SuspendedNotAllowed" message |> Expect.equal True

                    other ->
                        Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
        , test "a real room target defers dispatch entirely: runScript doesn't run the verb yet, just queues a pendingVerb (via ActorUpdate) and starts the walk" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    target =
                        Actor.make "CashRegister" "Cash Register"
                            |> Actor.setRoom "Diner"
                            |> Actor.setUsePosition (vec2 50 0)

                    hero =
                        Actor.make "Delores" "Delores" |> Actor.setRoom "Diner"

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "CashRegister", target ) ]

                    ( changes, newZakState ) =
                        Actor.runScript Verb.look_at Nothing target (context state actors)
                in
                case changes of
                    [ ActorUpdate updatedActorId setPending, ActorWalkTo walkActorId walkTarget ] ->
                        Expect.all
                            [ \_ -> updatedActorId |> Expect.equal "Delores"
                            , \_ -> walkActorId |> Expect.equal "Delores"
                            , \_ -> walkTarget |> Expect.equal (Actor.absUsePosition target)
                            , \_ ->
                                (setPending hero).pendingVerb
                                    |> Expect.equal (Just { verb = Verb.look_at, noun2 = Nothing, targetId = "CashRegister" })
                            , \_ -> newZakState |> Expect.equal state
                            ]
                            ()

                    other ->
                        Expect.fail ("expected [ActorUpdate, ActorWalkTo], got: " ++ Debug.toString other)
        , test "resolvePendingVerb re-fetches the live target, dispatches the verb, faces it, and clears pendingVerb" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_look_at = function(self):
                                    Actor.say_line(self, "A friendly face.")
                                    return nil
                                end
                            })
                            """

                    target =
                        Actor.make "Taylor" "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setRoom "Diner"
                            |> Actor.setUseDirection Back

                    pending =
                        { verb = Verb.look_at, noun2 = Nothing, targetId = "Taylor" }

                    hero =
                        Actor.make "Delores" "Delores"
                            |> Actor.setRoom "Diner"
                            |> (\a -> { a | pendingVerb = Just pending })

                    actors =
                        Dict.fromList [ ( "Delores", hero ), ( "Taylor", target ) ]

                    ( changes, resolvedModel ) =
                        Actor.resolvePendingVerb "Delores" pending (context state actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSetDirection "Delores" Back, ActorSay "Taylor" "A friendly face." ]
                    , \_ ->
                        Actor.get "Delores" resolvedModel.actors
                            |> Maybe.andThen .pendingVerb
                            |> Expect.equal Nothing
                    ]
                    ()
        , test "resolvePendingVerb silently drops the pending verb if the target no longer resolves (e.g. it left the room)" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    pending =
                        { verb = Verb.look_at, noun2 = Nothing, targetId = "Gone" }

                    hero =
                        Actor.make "Delores" "Delores" |> (\a -> { a | pendingVerb = Just pending })

                    actors =
                        Dict.singleton "Delores" hero

                    ( changes, resolvedModel ) =
                        Actor.resolvePendingVerb "Delores" pending (context state actors)
                in
                Expect.all
                    [ \_ -> changes |> Expect.equal []
                    , \_ ->
                        Actor.get "Delores" resolvedModel.actors
                            |> Maybe.andThen .pendingVerb
                            |> Expect.equal Nothing
                    ]
                    ()
        , test "a verb dispatch stamps _current_scene onto the global frame with the current room's own zakBehavior value" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    room =
                        Scene.make "Diner" |> Scene.setZakBehavior (VTable 999)

                    actor =
                        Actor.make "Taylor" "Taylor"

                    ( _, newZakState ) =
                        Actor.runScript Verb.look_at
                            Nothing
                            actor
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
`Main.elm`'s `pendingVerb` resolution is the one thing that needs to know
when that happens; nothing needs an equivalent signal for `Talking`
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
dispatch (`Engine.Actor.runScript`), and `Actor.walking?`/`talking?`/
`position`/`facing`/`in_room?` (`Engine.Actor.natives`) are pure Zak
source reading those reserved fields back -- no new `NativeFunction` at
all for the queries themselves. See `design/Engine Implementation.md`'s
own write-up of the mechanism.
-}
queryStateSuite : Test
queryStateSuite =
    describe "Actor.refreshLiveState / the live-state query natives"
        [ test "stamps _x/_y/_room/_walking?/_talking?/_direction correctly for a walking, talking, room-placed actor" <|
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
                        Actor.refreshLiveState (Dict.singleton "Taylor" actor) state
                in
                Expect.all
                    [ \_ -> Load.readField newState value "_x" |> Expect.equal (Just (VNumber 10))
                    , \_ -> Load.readField newState value "_y" |> Expect.equal (Just (VNumber 20))
                    , \_ -> Load.readField newState value "_room" |> Expect.equal (Just (VString "Diner"))
                    , \_ -> Load.readField newState value "_walking?" |> Expect.equal (Just (VBool True))
                    , \_ -> Load.readField newState value "_talking?" |> Expect.equal (Just (VBool True))
                    , \_ -> Load.readField newState value "_direction" |> Expect.equal (Just (VString "Back"))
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
                Actor.refreshLiveState (Dict.singleton "Ghost" actor) state
                    |> Expect.equal state
        , test "_room is VNil for an actor with no roomId (never placed)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    newState =
                        Actor.refreshLiveState (Dict.singleton "Taylor" actor) state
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
                        Actor.runScript Verb.talk_to Nothing actor (context state (Dict.singleton "Taylor" actor))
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
                        Actor.runScript Verb.talk_to Nothing taylorActor (context state actors)
                in
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal [ ActorSay "Taylor" "coroner walking" ]
        ]
