module Test.Actor exposing (suite)

import AltMath.Vector2 as Vector2 exposing (vec2)
import AltMath.Vector2.Extra as Vector2
import Color
import Dict exposing (Dict)
import Engine exposing (ActorId, WorldChange(..))
import Engine.Actor as Actor exposing (Actor)
import Engine.Direction exposing (Direction(..))
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.Walkbox as Walkbox
import Expect
import List.Zipper as Zipper exposing (Zipper)
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (hostEffects)
import Time
import Zak exposing (Effect(..), Error, Problem(..), Value(..), World)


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
runWithState : String -> ( Value, World )
runWithState source =
    let
        state0 =
            (Zak.init (Natives.natives ++ Actor.natives) |> DefineHelpersFixture.seedScenes)

        state1 =
            DefineHelpersFixture.loadHelpers state0
    in
    case Zak.run source state1 of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| The part of `Main`'s model `callGlobal` (below) reads. `scenes` is a
single placeholder scene, only there so `_current_scene` has a scene to
stamp. `currentActorId` is Delores (1000).
-}
context : World -> Dict ActorId Actor -> { actors : Dict ActorId Actor, world : World, scenes : Zipper Scene, currentActorId : Maybe ActorId }
context world actors =
    { actors = actors, world = world, scenes = Zipper.singleton (Scene.make "TestScene"), currentActorId = Just 1000 }


{-| What `Main.callZak` does: stamps every actor's live state and the
current scene, then calls the Zak global `name` (`Engine.callGlobal`).
-}
callGlobal : String -> List Value -> { a | actors : Dict ActorId Actor, world : World, scenes : Zipper Scene } -> ( List WorldChange, World )
callGlobal name args ctx =
    ctx.world
        |> Actor.refreshLiveState ctx.actors
        |> Scene.stampCurrent (Zipper.current ctx.scenes)
        |> Engine.callGlobal name args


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
        CreateActor _ _ _ ->
            True

        ActorSetLayerVisible _ _ _ ->
            True

        ActorSetHotspot _ _ ->
            True

        _ ->
            False


{-| Delores, selected, acts on a target defined with `fields` (a Zak table
literal) through the engine-called `entryPoint`, which gets the target
followed by `extraArgs` (`_on_object_clicked` for a left click,
`_on_verb_chosen` for a pop-up row). Returns her table, the changes the
call queued, and the resulting state.
-}
clickTarget : String -> String -> List Value -> ( Value, List WorldChange, World )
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
                [ ( 1000, Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue )
                , ( 3006, Actor.make 3006 "Cash Register" |> Actor.setZakBehavior targetValue |> useOffset (vec2 50 0) Right )
                ]

        ( changes, world ) =
            callGlobal entryPoint (targetValue :: extraArgs) (context state0 actors)
    in
    ( heroValue, changes, world )


isWalk : WorldChange -> Bool
isWalk change =
    case change of
        ActorWalkToPosition _ _ _ ->
            True

        _ ->
            False


{-| The verb of `actor`'s pending sentence (`_exec.verb`), if any.
-}
pendingVerb : World -> Value -> Maybe Value
pendingVerb world actor =
    Zak.getField "_exec" actor world
        |> Maybe.andThen (\execValue -> Zak.getField "verb" execValue world)


{-| A `Relative` use place: `offset` from the actor, facing `facing`, as
an object's scene file gives it.
-}
useOffset : Vector2.Vec2 -> Direction -> Actor -> Actor
useOffset offset facing =
    Actor.setUsePlace (Actor.Relative { offset = offset, facing = facing })


suite : Test
suite =
    Test.concat [ runScriptSuite, reachSuite, motorsSuite, walkFacingSuite, approachSuite, offsetSuite, anchorSuite, queryStateSuite, walkboxPathfindingSuite, threadHelpersSuite ]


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
                            _call_verb(taylor, taylor, "verb_talk_to", nil)
                            return nil
                            """

                in
                hostEffects state
                    |> List.filter (\effect -> effect.name == "say_line")
                    |> List.map .args
                    |> Expect.equal [ [ Number 1000, String "Hello!" ] ]
        , test "_call_verb falls back to \"Nothing happens.\", said by the acting actor, when the target defines no matching verb function" <|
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
                            _call_verb(hero, taylor, "verb_look_at", nil)
                            return nil
                            """

                in
                hostEffects state
                    |> List.filter (\effect -> effect.name == "say_line")
                    |> List.map .args
                    |> Expect.equal [ [ Number 1000, String "Nothing happens." ] ]
        , test "a verb body raising an error becomes a ScriptError when dispatched through callGlobal, and world is left as it was right before the call" <|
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
                        Actor.make 1000 "Taylor" |> Actor.setZakBehavior value

                    actors =
                        Dict.singleton 1000 actor

                    ( changes, newWorld ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state actors)
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ ScriptError message ] ->
                                String.contains "is not defined" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                    , \_ ->
                        -- Not raw `state` any more: `callGlobal` refreshes every
                        -- actor's own live-state snapshot (`Actor.refreshLiveState`)
                        -- plus `_current_scene` (`Scene.stampCurrent`, against
                        -- `context`'s own placeholder `scenes`) *before* attempting to
                        -- dispatch at all -- a real, deliberate part of the state a
                        -- script runs against, not "effects the failed verb itself
                        -- queued" (which genuinely still don't survive an
                        -- error). So the guarantee is "unchanged from right
                        -- before the call", not "unchanged from the caller's own
                        -- original state".
                        newWorld
                            |> Expect.equal
                                (Actor.refreshLiveState actors state
                                    |> Scene.stampCurrent (Zipper.current (context state actors).scenes)
                                )
                    ]
                    ()
        , test "a verb body suspending directly (not inside Thread.start) becomes a ScriptError saying it can't wait there" <|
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
                        Actor.make 1000 "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state (Dict.singleton 1000 actor))
                in
                case changes of
                    [ ScriptError message ] ->
                        String.contains "a waiting call must be a statement on its own" message |> Expect.equal True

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
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    targetValue =
                        Zak.getField "target" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue

                    target =
                        Actor.make 3006 "Cash Register"
                            |> Actor.setZakBehavior targetValue
                            |> useOffset (vec2 50 0) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 3006, target ) ]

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
                            |> Maybe.andThen (\execValue -> Zak.getField "target" execValue newWorld)
                            |> Expect.equal (Just targetValue)
                    , \_ ->
                        changes |> List.member (ActorWalkToPosition 1000 (vec2 50 0) Nothing) |> Expect.equal True
                    ]
                    ()
        , test "_on_object_clicked, left click: runs the target's default verb through exec_sentence (the pending _exec and the walk)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ verb_look_at = function(self): return nil end }" "_on_object_clicked" []
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal (Just (String "verb_look_at"))
                    , \_ -> changes |> List.member (ActorWalkToPosition 1000 (vec2 50 0) Nothing) |> Expect.equal True
                    ]
                    ()
        , test "_on_object_clicked, left click with no usable default verb: does nothing at all -- no _exec, no walk (real _clickedDownAt)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ default_verb = \"verb_talk_to\" }" "_on_object_clicked" []
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal Nothing
                    , \_ -> changes |> List.any isWalk |> Expect.equal False
                    ]
                    ()
        , test "_on_verb_chosen: runs the chosen verb through exec_sentence, whatever the default verb (a verb pop-up row)" <|
            \_ ->
                let
                    ( heroValue, changes, world ) =
                        clickTarget "{ verb_look_at = function(self): return nil end, verb_pick_up = function(self): return nil end }" "_on_verb_chosen" [ String "verb_pick_up" ]
                in
                Expect.all
                    [ \_ -> pendingVerb world heroValue |> Expect.equal (Just (String "verb_pick_up"))
                    , \_ -> changes |> List.member (ActorWalkToPosition 1000 (vec2 50 0) Nothing) |> Expect.equal True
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
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.make 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.make 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Back

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callGlobal "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSetDirection 1000 Back, ActorSay 1001 "A friendly face." [] ]
                    , \_ ->
                        Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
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
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.make 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)

                    taylor =
                        Actor.make 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callGlobal "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSay 1000 "I can't reach that." [] ]
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "_on_actor_arrived dispatches verb_look_at (verb_not_close) even far from the target's own use_position, matching real DeloresDev's verb_not_close exemption" <|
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
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.make 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 1000 1000)

                    taylor =
                        Actor.make 1001 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1001, taylor ) ]

                    ( changes, newWorld ) =
                        callGlobal "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        List.filter (not << isDefineActorNoise) changes
                            |> Expect.equal [ ActorSetDirection 1000 Right, ActorSay 1001 "Too far to tell, but it's something." [] ]
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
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
                        Zak.getField "hero" combined state0 |> Maybe.withDefault Nil

                    taylorValue =
                        Zak.getField "taylor" combined state0 |> Maybe.withDefault Nil

                    hero =
                        Actor.make 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.setPosition (vec2 10 20)

                    taylor =
                        Actor.make 1000 "Taylor"
                            |> Actor.setZakBehavior taylorValue
                            |> useOffset (vec2 10 20) Right
                            |> Actor.setInteractive False

                    actors =
                        Dict.fromList [ ( 1000, hero ), ( 1000, taylor ) ]

                    ( changes, newWorld ) =
                        callGlobal "_on_actor_arrived" [ heroValue ] (context state0 actors)
                in
                Expect.all
                    [ \_ -> List.filter (not << isDefineActorNoise) changes |> Expect.equal []
                    , \_ -> Zak.getField "_exec" heroValue newWorld |> Expect.equal (Just Nil)
                    ]
                    ()
        , test "_on_actor_arrived is a no-op when the actor has no pending _exec at all (arriving from an ordinary walk, no verb queued)" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Delores\", {})"

                    hero =
                        Actor.make 1000 "Delores" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        callGlobal "_on_actor_arrived" [ value ] (context state0 (Dict.singleton 1000 hero))
                in
                List.filter (not << isDefineActorNoise) changes |> Expect.equal []
        , test "dispatching a verb through callGlobal stamps _current_scene onto the global frame with the current scene's own zakBehavior value" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_look_at = function(self): return nil end
                            })
                            """

                    ( sceneTable, state1 ) =
                        Zak.newTable [] state

                    scene =
                        Scene.make "Diner" |> Scene.setZakBehavior sceneTable

                    actor =
                        Actor.make 1000 "Taylor" |> Actor.setZakBehavior value

                    ( _, newWorld ) =
                        callGlobal "_call_verb"
                            [ value, value, String "verb_look_at", Nil ]
                            { actors = Dict.singleton 1000 actor
                            , world = state1
                            , scenes = Zipper.singleton scene
                            , currentActorId = Just 1000
                            }
                in
                Zak.getGlobal "_current_scene" newWorld
                    |> Expect.equal (Just sceneTable)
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
                result |> Expect.notEqual Nil
        , test "Actor.current() before anything has ever called Actor.select is a real UndefinedName error, not nil or a crash" <|
            \_ ->
                let
                    state1 =
                        (Zak.init (Natives.natives ++ Actor.natives) |> DefineHelpersFixture.seedScenes)
                in
                case Zak.run "return Actor.current()" state1 of
                    Err error ->
                        Zak.errorProblem error |> Expect.equal (UndefinedName "_current_actor")

                    other ->
                        Expect.fail ("expected UndefinedName \"_current_actor\", got: " ++ Debug.toString other)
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
                        Actor.make 1000 "Hero" |> Actor.walkTo (vec2 0 0) [] (vec2 10 0) (Just Back)

                    ( _, arrived ) =
                        Actor.update 1.0 walking
                in
                Expect.all
                    [ \_ -> walking.direction |> Expect.equal Right
                    , \_ -> arrived.direction |> Expect.equal Back
                    ]
                    ()
        , test "a walk with a facing to where the actor already stands turns it right away" <|
            \_ ->
                Actor.make 1000 "Hero"
                    |> Actor.walkTo (vec2 0 0) [] (vec2 0 0) (Just Left)
                    |> Expect.all
                        [ .direction >> Expect.equal Left
                        , Actor.isWalking >> Expect.equal False
                        ]
        ]


{-| Where `walk_to` goes for an object or actor target (TWP's
`Object::walk`). Zero-size costumes, so `absAnchor` is the position.
-}
approachSuite : Test
approachSuite =
    let
        spot =
            Actor.make 3005 "spot" |> Actor.setPosition (vec2 100 50)

        character =
            Actor.make 1001 "Dave" |> Actor.setPosition (vec2 100 50)
    in
    describe "Actor.approach"
        [ test "an object: its use position, facing its use direction" <|
            \_ ->
                Actor.approach (vec2 0 0) (vec2 0 0) (useOffset (vec2 5 2) Front spot)
                    |> Expect.equal { position = vec2 105 52, facing = Just Front }
        , test "a character approached from the left: 30 px short of its feet, facing right" <|
            \_ ->
                Actor.approach (vec2 20 50) (vec2 0 0) character
                    |> Expect.equal { position = vec2 70 50, facing = Just Right }
        , test "a character approached from the right: 30 px short, facing left" <|
            \_ ->
                Actor.approach (vec2 180 52) (vec2 0 0) character
                    |> Expect.equal { position = vec2 130 50, facing = Just Left }
        , test "a character approached from below: 15 px short, facing back" <|
            \_ ->
                Actor.approach (vec2 100 120) (vec2 0 0) character
                    |> Expect.equal { position = vec2 100 65, facing = Just Back }
        , test "a character approached from above: 15 px short, facing front" <|
            \_ ->
                Actor.approach (vec2 100 0) (vec2 0 0) character
                    |> Expect.equal { position = vec2 100 35, facing = Just Front }
        , test "already on top of a character: its feet, the walker's own facing kept" <|
            \_ ->
                Actor.approach (vec2 100.5 50) (vec2 0 0) character
                    |> Expect.equal { position = vec2 100 50, facing = Nothing }
        , test "resolveUsePlace (where place_at puts an actor): a spot's position plus its use offset, facing its use direction" <|
            \_ ->
                Actor.resolveUsePlace (vec2 0 0) (useOffset (vec2 5 2) Left spot)
                    |> Expect.equal { position = vec2 105 52, facing = Left }
        , test "resolveUsePlace on a character with none set: its feet, facing right" <|
            \_ ->
                Actor.resolveUsePlace (vec2 0 0) character
                    |> Expect.equal { position = vec2 100 50, facing = Right }
        , test "resolveUsePlace on a Fixed use place: the place as it is, wherever the actor is and whatever its offset" <|
            \_ ->
                character
                    |> Actor.setUsePlace (Actor.Fixed { position = vec2 252 120, facing = Back })
                    |> Actor.setPosition (vec2 300 90)
                    |> Actor.setOffset (vec2 7 7)
                    |> Actor.resolveUsePlace (vec2 20 60)
                    |> Expect.equal { position = vec2 252 120, facing = Back }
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
            Actor.make 3005 "fireball"
                |> Actor.setPosition (vec2 100 50)
                |> Actor.setHotspot { x = -5, y = -10, width = 10, height = 10 }
                |> Actor.setOffset (vec2 20 -3)
    in
    describe "Actor offset"
        [ test "moves the hotspot" <|
            \_ ->
                Actor.absHotspot fireball
                    |> Expect.equal { x = 115, y = 37, width = 10, height = 10 }
        , test "moves the use position (resolveUsePlace)" <|
            \_ ->
                (Actor.resolveUsePlace (vec2 0 0) (useOffset (vec2 5 2) Right fireball)).position
                    |> Expect.equal (vec2 125 49)
        , test "doesn't move the position, nor its anchor" <|
            \_ ->
                ( fireball.position, Actor.absAnchor (vec2 0 0) fireball )
                    |> Expect.equal ( vec2 100 50, vec2 100 50 )
        , test "a second offset replaces the first" <|
            \_ ->
                Actor.setOffset (vec2 -7 0) fireball
                    |> .offset
                    |> Expect.equal (vec2 -7 0)
        , test "placing into another scene clears it; into the same scene keeps it" <|
            \_ ->
                let
                    inScene3 =
                        Actor.setScene 3 fireball
                in
                ( (Actor.placeIntoScene (vec2 0 0) (vec2 10 10) Front 4 inScene3).offset
                , (Actor.placeIntoScene (vec2 0 0) (vec2 10 10) Front 3 inScene3).offset
                )
                    |> Expect.equal ( vec2 0 0, vec2 20 -3 )
        , test "the stamped _position is the unshifted one" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_object(\"fireball\", {})"

                    stamped =
                        Actor.refreshLiveState (Dict.singleton 3005 (Actor.setZakBehavior value fireball)) state
                in
                Zak.getField "_position" value stamped
                    |> Maybe.andThen (\position -> Zak.getField "x" position stamped)
                    |> Expect.equal (Just (Number 100))
        ]


{-| Covers the `Actor.motors` unification: `walkTo`/`say` each start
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
                    -- 10 px at 110 px/s: 5.5 px the first frame, the rest the second.
                    actor0 =
                        Actor.make 1000 "Hero" |> Actor.walkTo (vec2 0 0) [] (vec2 10 0) Nothing

                    ( arrived1, actor1 ) =
                        Actor.update 0.05 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 0.05 actor1
                in
                Expect.all
                    [ \_ -> Actor.isWalking actor0 |> Expect.equal True
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> Actor.isWalking actor1 |> Expect.equal True
                    , \_ -> arrived2 |> Expect.equal True
                    , \_ -> Actor.isWalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "a walk ends exactly on its target, never past it -- even with a frame long enough to overshoot (TWP's WalkTo)" <|
            \_ ->
                let
                    ( arrived, actor ) =
                        Actor.make 1000 "Hero"
                            |> Actor.walkTo (vec2 0 0) [] (vec2 10 3) Nothing
                            |> Actor.update 1.0
                in
                Expect.all
                    [ \_ -> arrived |> Expect.equal True
                    , \_ -> actor.position |> Expect.equal (vec2 10 3)
                    ]
                    ()
        , test "a frame that doesn't reach the target moves walkSpeed * dt toward it" <|
            \_ ->
                Actor.make 1000 "Hero"
                    |> Actor.walkTo (vec2 0 0) [] (vec2 100 0) Nothing
                    |> Actor.update 0.1
                    |> Tuple.second
                    |> .position
                    |> .x
                    |> Expect.within (Expect.Absolute 1.0e-6) 11
        , test "a multi-leg walk lands on every waypoint and turns toward the next one" <|
            -- An L-shaped route through two walkboxes sharing an edge:
            -- right along the first, then down into the second.
            \_ ->
                let
                    walkboxes =
                        [ { name = Nothing, polygon = [ vec2 0 0, vec2 20 0, vec2 20 10, vec2 0 10 ] }
                        , { name = Nothing, polygon = [ vec2 10 10, vec2 20 10, vec2 20 40, vec2 10 40 ] }
                        ]

                    walking =
                        Actor.make 1000 "Hero" |> Actor.walkTo (vec2 0 0) walkboxes (vec2 15 35) Nothing

                    run n ( done, current ) =
                        if done || n == 0 then
                            ( done, current )

                        else
                            run (n - 1) (Actor.update 0.02 current)

                    waypoints =
                        Actor.getWalking walking |> Maybe.map (\data -> data.target :: data.remaining) |> Maybe.withDefault []

                    ( arrived, final ) =
                        run 200 ( False, walking )
                in
                Expect.all
                    [ \_ -> List.length waypoints |> Expect.atLeast 2
                    , \_ -> arrived |> Expect.equal True
                    , \_ -> final.position |> Expect.equal (vec2 15 35)
                    ]
                    ()
        , test "say starts a Talking motor; the timeout expiring clears it, unreported since it's not the Walking motor" <|
            \_ ->
                let
                    actor0 =
                        Actor.make 1000 "Hero" |> Actor.say Color.white "Hi" []

                    ( arrived1, actor1 ) =
                        Actor.update 2.5 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 2.5 actor1
                in
                Expect.all
                    [ \_ -> Actor.isTalking actor0 |> Expect.equal True
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> Actor.isTalking actor1 |> Expect.equal True
                    , \_ -> arrived2 |> Expect.equal False
                    , \_ -> Actor.isTalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "say with queued lines says each in turn, talking throughout, until the last times out" <|
            \_ ->
                let
                    actor0 =
                        Actor.make 1000 "Hero" |> Actor.say Color.white "One" [ "Two" ]

                    actors =
                        List.foldl
                            (\_ acc ->
                                case acc of
                                    latest :: _ ->
                                        Tuple.second (Actor.update 2.5 latest) :: acc

                                    [] ->
                                        acc
                            )
                            [ actor0 ]
                            (List.range 1 4)
                            |> List.reverse
                in
                List.map talkingText actors
                    |> Expect.equal [ Just "One", Just "One", Just "Two", Just "Two", Nothing ]
        , test "a queued line keeps the color its first line started with" <|
            \_ ->
                let
                    red =
                        Color.rgb 1 0 0

                    ( _, actor1 ) =
                        Actor.make 1000 "Hero" |> Actor.say red "One" [ "Two" ] |> Actor.update 2.5

                    ( _, actor2 ) =
                        Actor.update 2.5 actor1

                    colorOf actor =
                        actor.motors
                            |> List.filterMap
                                (\motor ->
                                    case motor of
                                        Actor.Talking data ->
                                            Just ( data.text, data.color )

                                        _ ->
                                            Nothing
                                )
                in
                colorOf actor2
                    |> Expect.equal [ ( "Two", red ) ]
        , test "a new say replaces the line showing and drops the queued ones" <|
            \_ ->
                let
                    actor0 =
                        Actor.make 1000 "Hero"
                            |> Actor.say Color.white "One" [ "Two" ]
                            |> Actor.say Color.white "New" []

                    ( _, actor1 ) =
                        Actor.update 2.5 actor0

                    ( _, actor2 ) =
                        Actor.update 2.5 actor1
                in
                List.map talkingText [ actor0, actor1, actor2 ]
                    |> Expect.equal [ Just "New", Just "New", Nothing ]
        , test "walking and talking are tracked independently, and can be active at the same time" <|
            \_ ->
                let
                    actor0 =
                        -- 50 px at 110 px/s: 33 px the first frame, the rest the second.
                        Actor.make 1000 "Hero"
                            |> Actor.walkTo (vec2 0 0) [] (vec2 50 0) Nothing
                            |> Actor.say Color.white "Hi" []

                    ( arrived1, actor1 ) =
                        Actor.update 0.3 actor0

                    ( arrived2, actor2 ) =
                        Actor.update 0.3 actor1

                    ( arrived3, actor3 ) =
                        -- "Hi" lasts about 2.2 s: this runs its timeout out,
                        -- and the next update ends it.
                        Actor.update 2.5 actor2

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
        , test "a line lasts as long as TWP's setDuration says: (1.5 + 0.025 per character) / 0.7, at least 0.2 s" <|
            \_ ->
                [ "", "Hi", String.repeat 40 "x" ]
                    |> List.map Actor.lineDuration
                    |> List.map (\d -> round (d * 1000))
                    |> Expect.equal [ 2143, 2214, 3571 ]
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
                        Actor.make 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90) Nothing
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> List.isEmpty data.remaining)
                    |> Expect.equal (Just False)
        , test "walking that multi-leg path all the way through eventually arrives and stops, not stuck mid-route" <|
            \_ ->
                let
                    actor0 =
                        Actor.make 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90) Nothing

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
                        Actor.make 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 10) Nothing
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> data.remaining)
                    |> Expect.equal (Just [])
        , test "an actor with ignoresWalkboxes set walks a direct line straight through the same obstacle, unconstrained" <|
            \_ ->
                let
                    actor0 =
                        Actor.make 1000 "Hero"
                            |> Actor.setPosition (vec2 10 10)
                            |> Actor.setIgnoresWalkboxes True
                            |> Actor.walkTo (vec2 0 0) frameWalkboxes (vec2 90 90) Nothing
                in
                Actor.getWalking actor0
                    |> Maybe.map (\data -> ( data.remaining, data.target ))
                    |> Expect.equal (Just ( [], vec2 90 90 ))
        , test "the default actor is walkbox-constrained (ignoresWalkboxes is False) unless told otherwise" <|
            \_ ->
                Actor.make 1000 "Hero"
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
                Actor.make 1000 "Hero"
                    |> Actor.absAnchor (vec2 64 100)
                    |> Expect.equal (vec2 0 50)
        , test "walkTo aims the Walking motor's target so absAnchor will land exactly on the click target, not raw position -- feet at the target, not sprite-center" <|
            \_ ->
                let
                    actor =
                        Actor.make 1000 "Hero" |> Actor.walkTo (vec2 64 100) [] (vec2 100 200) Nothing
                in
                Actor.getWalking actor
                    |> Maybe.map .target
                    |> Expect.equal (Just (vec2 100 150))
        , test "placeIntoScene (instant, e.g. via a door) places position so absAnchor lands exactly on the target" <|
            \_ ->
                Actor.make 1000 "Hero"
                    |> Actor.placeIntoScene (vec2 64 100) (vec2 100 200) Front 3
                    |> Actor.absAnchor (vec2 64 100)
                    |> Expect.equal (vec2 100 200)
        , test "isCloseTo checks the resolved anchor point, not raw position" <|
            \_ ->
                let
                    target =
                        vec2 100 200

                    arrived =
                        Actor.make 1000 "Hero" |> Actor.placeIntoScene (vec2 64 100) target Front 3
                in
                Expect.all
                    [ \_ -> Actor.isCloseTo (vec2 64 100) target arrived |> Expect.equal True
                    , \_ -> Actor.isCloseTo (vec2 64 100) target (Actor.make 1000 "Hero") |> Expect.equal False
                    ]
                    ()
        , test "an actor with no costume (size (0,0)) sees no anchor adjustment at all" <|
            \_ ->
                Actor.make 1000 "Hero"
                    |> Actor.absAnchor (vec2 0 0)
                    |> Expect.equal (vec2 0 0)
        ]


{-| The query-state gap fix: `Actor.refreshLiveState` stamps a live
snapshot onto every actor's own `zakBehavior` table right before verb
dispatch (`Engine.callGlobal`), and `Actor.is_walking`/`is_talking`/
`position`/`facing`/`is_in_scene` (`Engine.Actor.natives`) are pure Zak
source reading those reserved fields back -- no new `Zak.nativeFunction` at
all for the queries themselves. See `design/Engine Implementation.md`'s
own write-up of the mechanism.
-}
queryStateSuite : Test
queryStateSuite =
    describe "Actor.refreshLiveState / the live-state query natives"
        [ test "a facing lock: walking still changes the real direction underneath, the shown one (and _direction) stays locked, and unlocking shows the real one" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Dave\", {})"

                    locked =
                        Actor.make 1000 "Dave"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 100 0)
                            |> Actor.setFacingLock (Just Front)
                            |> Actor.walkTo (vec2 100 0) [] (vec2 0 0) Nothing

                    stamped =
                        Actor.refreshLiveState (Dict.singleton 1000 locked) state
                in
                Expect.all
                    [ \_ -> locked.direction |> Expect.equal Left
                    , \_ -> Actor.shownDirection locked |> Expect.equal Front
                    , \_ -> Zak.getField "_direction" value stamped |> Expect.equal (Just (String "Front"))
                    , \_ -> Actor.shownDirection (Actor.setFacingLock Nothing locked) |> Expect.equal Left
                    ]
                    ()
        , test "stamps _position/_scene/_is_walking/_is_talking/_direction correctly for a walking, talking, scene-placed actor" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100) Nothing
                            |> Actor.say Color.white "Hi" []
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setScene 3
                            |> Actor.setDirection Back

                    newState =
                        Actor.refreshLiveState (Dict.singleton 1000 actor) state
                in
                Expect.all
                    [ \_ ->
                        Zak.getField "_position" value newState
                            |> Maybe.andThen (\posValue -> Zak.getField "x" posValue newState)
                            |> Expect.equal (Just (Number 10))
                    , \_ ->
                        Zak.getField "_position" value newState
                            |> Maybe.andThen (\posValue -> Zak.getField "y" posValue newState)
                            |> Expect.equal (Just (Number 20))
                    , \_ -> Zak.getField "_scene" value newState |> Expect.equal (Just (Number 3))
                    , \_ -> Zak.getField "_is_walking" value newState |> Expect.equal (Just (Bool True))
                    , \_ -> Zak.getField "_is_talking" value newState |> Expect.equal (Just (Bool True))
                    , \_ -> Zak.getField "_is_animating" value newState |> Expect.equal (Just (Bool True))
                    , \_ -> Zak.getField "_direction" value newState |> Expect.equal (Just (String "Back"))
                    ]
                    ()
        , test "_position reflects the actor's own costumeSize, anchor-adjusted, not raw actor.position -- confirms stampActor genuinely composes absAnchor with costumeSize, not just passing actor.position through (real bug this closes: Main.elm's actor.position is a sprite's center, not its feet, so a plain pass-through made every proximity check off by roughly half a costume's height)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make 1000 "Taylor"
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setZakBehavior value
                            -- Default anchor is (0.5, 1.0), bottom-center: a
                            -- 100px-tall costume's feet sit 50px below
                            -- `position`, same (10, 70) this test always
                            -- expected, now driven by the cached field
                            -- `stampActor` reads instead of a mock resolver.
                            |> (\a -> { a | costumeSize = Just (vec2 0 100) })

                    newState =
                        Actor.refreshLiveState (Dict.singleton 1000 actor) state
                in
                Expect.all
                    [ \_ ->
                        Zak.getField "_position" value newState
                            |> Maybe.andThen (\posValue -> Zak.getField "x" posValue newState)
                            |> Expect.equal (Just (Number 10))
                    , \_ ->
                        Zak.getField "_position" value newState
                            |> Maybe.andThen (\posValue -> Zak.getField "y" posValue newState)
                            |> Expect.equal (Just (Number 70))
                    ]
                    ()
        , test "stamps _state from the object's state label, nil when it has none" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_object(\"door\", {})"

                    door =
                        Actor.make 3002 "door" |> Actor.setZakBehavior value

                    stateField actor =
                        Actor.refreshLiveState (Dict.singleton 3002 actor) state
                            |> (\newState -> Zak.getField "_state" value newState)
                in
                ( stateField door, stateField (Actor.setState "open" Actor.Settled door) )
                    |> Expect.equal ( Just Nil, Just (String "open") )
        , test "stamps _is_interactive from the object's interactive flag" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_object(\"bankDoor\", {})"

                    door =
                        Actor.make 3005 "bankDoor" |> Actor.setZakBehavior value

                    stamped actor =
                        Actor.refreshLiveState (Dict.singleton 3005 actor) state
                            |> (\newState -> Zak.getField "_is_interactive" value newState)
                in
                ( stamped door, stamped (Actor.setInteractive False door) )
                    |> Expect.equal ( Just (Bool True), Just (Bool False) )
        , test "an actor with no zakBehavior at all is skipped -- no crash, state genuinely unchanged" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return nil"

                    actor =
                        Actor.make 1005 "Ghost"
                in
                Actor.refreshLiveState (Dict.singleton 1005 actor) state
                    |> Expect.equal state
        , test "refreshLiveState reuses the same _position/_use_position heap cell across repeated calls, not allocating a fresh one every time -- safe to call every tick, not just at click/arrival-dispatch time" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actorAt10 =
                        Actor.make 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 10 20)

                    state1 =
                        Actor.refreshLiveState (Dict.singleton 1000 actorAt10) state0

                    firstPositionValue =
                        Zak.getField "_position" value state1

                    actorAt99 =
                        actorAt10 |> Actor.setPosition (vec2 99 88)

                    state2 =
                        Actor.refreshLiveState (Dict.singleton 1000 actorAt99) state1

                    secondPositionValue =
                        Zak.getField "_position" value state2
                in
                Expect.all
                    [ \_ ->
                        -- The same table both times (two table references
                        -- are `==` exactly when they're the same table) --
                        -- the second stamp updated the first table in
                        -- place rather than making a new one per frame,
                        -- the concrete regression this test guards against.
                        firstPositionValue |> Expect.equal secondPositionValue
                    , \_ ->
                        secondPositionValue
                            |> Maybe.andThen (\posValue -> Zak.getField "x" posValue state2)
                            |> Expect.equal (Just (Number 99))
                    , \_ ->
                        secondPositionValue
                            |> Maybe.andThen (\posValue -> Zak.getField "y" posValue state2)
                            |> Expect.equal (Just (Number 88))
                    ]
                    ()
        , test "Actor.use_position reads the resolved use place: a Relative one from the actor's position, a Fixed one as it is" <|
            \_ ->
                let
                    ( value, state0 ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    useOf actor =
                        Actor.refreshLiveState (Dict.singleton 1000 actor) state0
                            |> Zak.run "let use = Actor.use_position(Taylor)\nreturn String.format(\"%d %d %s\", [use.x, use.y, use.direction])"
                            |> Result.map Tuple.first
                            |> Result.mapError Zak.errorProblem

                    taylor =
                        Actor.make 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.setPosition (vec2 10 20)
                in
                [ useOf (taylor |> useOffset (vec2 5 -2) Left)
                , useOf (taylor |> Actor.setUsePlace (Actor.Fixed { position = vec2 252 120, facing = Back }))
                ]
                    |> Expect.equal [ Ok (String "15 18 Left"), Ok (String "252 120 Back") ]
        , test "_scene is Nil for an actor with no sceneId (never placed)" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState "return define_actor(\"Taylor\", { health = 100 })"

                    actor =
                        Actor.make 1000 "Taylor" |> Actor.setZakBehavior value

                    newState =
                        Actor.refreshLiveState (Dict.singleton 1000 actor) state
                in
                Zak.getField "_scene" value newState |> Expect.equal (Just Nil)
        , test "Actor.is_walking/is_talking/facing/position read the live snapshot end to end, through a real verb dispatch" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talk_to = function(self):
                                    # Read before saying anything: say_line
                                    # sets is_talking at once.
                                    let walking = Actor.is_walking(self)
                                    let talking = Actor.is_talking(self)
                                    if walking:
                                        Actor.say_line(self, "walking")
                                    else:
                                        Actor.say_line(self, "not walking")
                                    end
                                    if talking:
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
                        Actor.make 1000 "Taylor"
                            |> Actor.setZakBehavior value
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100) Nothing
                            |> Actor.setPosition (vec2 10 20)
                            |> Actor.setDirection Back

                    ( changes, _ ) =
                        callGlobal "_call_verb" [ value, value, String "verb_talk_to", Nil ] (context state (Dict.singleton 1000 actor))
                in
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal
                        [ ActorSay 1000 "walking" []
                        , ActorSay 1000 "not talking" []
                        , ActorSay 1000 "Back" []
                        , ActorSay 1000 "10,20" []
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
                        Actor.make 1001 "Taylor" |> Actor.setZakBehavior taylorValue

                    coronerActor =
                        Actor.make 1000 "Coroner"
                            |> Actor.setZakBehavior coronerValue
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100) Nothing

                    actors =
                        Dict.fromList [ ( 1001, taylorActor ), ( 1000, coronerActor ) ]

                    ( changes, _ ) =
                        callGlobal "_call_verb" [ coronerValue, taylorValue, String "verb_talk_to", Nil ] (context state actors)
                in
                List.filter (not << isDefineActorNoise) changes
                    |> Expect.equal [ ActorSay 1001 "coroner walking" [] ]
        ]


{-| Delores, selected and standing, runs `verb` on a target through
`_call_verb` (as `_on_actor_arrived` does once she has arrived). `setup`
is Zak defining `target` (it can use `hero`). Returns the animations she
plays: those queued by the call itself (a started thread runs at once, up
to its first wait), then those `REACH_TIME` (0.25 s) later.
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

        actors =
            Dict.fromList
                [ ( 1000, Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue ) ]

        ( changes, dispatched ) =
            callGlobal "_call_verb" [ heroValue, targetValue, String verb, Nil ] (context state0 actors)

        first =
            List.filterMap
                (\change ->
                    case change of
                        ActorPlayAnimation _ name _ ->
                            Just name

                        _ ->
                            Nothing
                )
                changes

        animations state =
            Zak.takeEffects state
                |> Tuple.mapFirst
                    (List.filterMap
                        (\effect ->
                            case effect of
                                Effect "play_animation" [ _, String name, _ ] ->
                                    Just name

                                _ ->
                                    Nothing
                        )
                    )

        ( second, _ ) =
            Zak.tick 0.25 (Actor.refreshLiveState actors dispatched) |> Tuple.second |> animations
    in
    ( first, second )


object : String -> String
object fields =
    "let target = define_actor(\"CashRegister\", " ++ fields ++ ")"


reachSuite : Test
reachSuite =
    describe "The reach before a verb (Game/SystemHelpers.zak: _reach_for / _actor_quick_reach, real _callVerb + actorQuickReach)"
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
        , test "an inventory item: no reach" <|
            \_ ->
                reachAnimations "let target = define_inventory(\"key\", { icon = \"jail_key\", verb_use = function(self): return nil end })\npickup_object(target, hero)" "verb_use"
                    |> Expect.equal ( [], [] )
        , test "picking up the AStreet bottle's way: the item goes into the inventory and the object is gone" <|
            \_ ->
                let
                    ( combined, state0 ) =
                        runWithState
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let item = define_inventory("bottle", { icon = "bottle", name = "bottle" })
                            let bottle = define_actor("Bottle", {
                                reach = REACH_LOW,
                                verb_pick_up = function(self):
                                    pickup_object(item)
                                    Actor.set_state(self, GONE)
                                    return nil
                                end
                            })
                            return { hero = hero, bottle = bottle, item = item }
                            """

                    field name =
                        Zak.getField name combined state0 |> Maybe.withDefault Nil

                    actors =
                        Dict.fromList [ ( 1000, Actor.make 1000 "Delores" |> Actor.setZakBehavior (field "hero") ) ]

                    ( changes, pickedUp ) =
                        callGlobal "_call_verb" [ field "hero", field "bottle", String "verb_pick_up", Nil ] (context state0 actors)
                in
                Expect.all
                    [ \_ ->
                        changes
                            |> List.filter (not << isDefineActorNoise)
                            |> List.filterMap
                                (\change ->
                                    case change of
                                        ActorSetState _ state _ ->
                                            Just state

                                        _ ->
                                            Nothing
                                )
                            |> Expect.equal [ "gone" ]
                    , \_ ->
                        Engine.queryGlobal "in_inventory" [ field "item", field "hero" ] pickedUp
                            |> Result.map Tuple.first
                            |> Expect.equal (Ok (Bool True))
                    ]
                    ()
        ]


{-| `Thread.wait_while_walking`/`Thread.wait_while_talking` -- real content
in `Game/SystemHelpers.zak` extending the real, heap-backed `Thread`
table with two new fields (not native Elm code -- see that file's own
header). Drives the actual `refreshLiveState`-then-`tick` order
`Main.elm`'s own `tickZak` now uses every frame, rather than calling
`Zak.tick` alone, since that's the real mechanism these two
functions depend on to ever see a change.
-}
threadHelpersSuite : Test
threadHelpersSuite =
    describe "Thread.wait_while_walking / Thread.wait_while_talking (Game/SystemHelpers.zak: content extending the real Thread table)"
        [ test "wait_while_walking suspends while the actor's live _is_walking snapshot is true, and resumes once a later refresh shows it stopped" <|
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
                        Actor.make 1000 "Delores"
                            |> Actor.setZakBehavior heroValue
                            |> Actor.walkTo (vec2 0 0) [] (vec2 100 100) Nothing

                    ( _, dispatchState ) =
                        callGlobal "start_waiting" [ heroValue ] (context state0 (Dict.singleton 1000 walkingHero))

                    -- One frame later, still walking -- refreshLiveState (as
                    -- tickZak now does every frame) then tick: the loop must
                    -- re-suspend, not finish.
                    ( _, stillWaitingState ) =
                        Zak.tick 1.0 (Actor.refreshLiveState (Dict.singleton 1000 walkingHero) dispatchState)

                    stillWaiting =
                        Zak.getField "done" heroValue stillWaitingState

                    -- Next frame: the walk motor is gone (a fresh actor
                    -- record, never walked) -- refreshLiveState stamps
                    -- _is_walking = false before this tick runs.
                    stoppedHero =
                        Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue

                    ( _, resumedState ) =
                        Zak.tick 1.0 (Actor.refreshLiveState (Dict.singleton 1000 stoppedHero) stillWaitingState)

                    afterStopped =
                        Zak.getField "done" heroValue resumedState
                in
                Expect.all
                    [ \_ -> Expect.equal Nothing stillWaiting
                    , \_ -> Expect.equal (Just (Bool True)) afterStopped
                    ]
                    ()
        , test "walk_to then wait_while_walking waits, though the walk is only applied next frame" <|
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
                        Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue

                    standingState =
                        Actor.refreshLiveState (Dict.singleton 1000 standingHero) state0

                    ( _, dispatchState ) =
                        callGlobal "walk_and_wait" [ heroValue ] (context standingState (Dict.singleton 1000 standingHero))

                    -- The next refresh corrects the guess: still not
                    -- walking, so the wait ends.
                    ( _, resumedState ) =
                        Zak.tick 1.0 (Actor.refreshLiveState (Dict.singleton 1000 standingHero) dispatchState)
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
                        Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue

                    silentState =
                        Actor.refreshLiveState (Dict.singleton 1000 silentHero) state0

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
                        Actor.make 3005 "fireball"
                            |> Actor.setZakBehavior fireballValue
                            |> Actor.setAnimation "gone" Actor.Settled

                    flaring =
                        Actor.setAnimation "flare_up_down" (Actor.Playing { startTime = Time.millisToPosix 0, loop = False }) resting

                    settled =
                        Actor.setAnimation "flare_up_down" Actor.Settled resting

                    ( _, dispatchState ) =
                        callGlobal "flare_and_wait" [ fireballValue ] (context (Actor.refreshLiveState (Dict.singleton 3005 resting) state0) (Dict.singleton 3005 resting))

                    ( _, stillFlaringState ) =
                        Zak.tick 1.0 (Actor.refreshLiveState (Dict.singleton 3005 flaring) dispatchState)

                    ( _, settledState ) =
                        Zak.tick 1.0 (Actor.refreshLiveState (Dict.singleton 3005 settled) stillFlaringState)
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
                            [ ( 1000, Actor.make 1000 "Delores" |> Actor.setZakBehavior heroValue )
                            , ( 1001, Actor.make 1001 "Sandy" |> Actor.setZakBehavior otherValue )
                            ]

                    ( _, probedState ) =
                        callGlobal "probe" [ heroValue, otherValue ] (context (Actor.refreshLiveState actors state0) actors)
                in
                [ "a", "b", "c", "d", "e", "f", "g" ]
                    |> List.map (\name -> Zak.getField name heroValue probedState)
                    |> Expect.equal (List.map Just [ Bool True, Bool False, Bool True, Bool True, Bool True, Bool False, Bool True ])
        ]


{-| The line an actor is saying, if any.
-}
talkingText : Actor -> Maybe String
talkingText actor =
    actor.motors
        |> List.filterMap
            (\motor ->
                case motor of
                    Actor.Talking data ->
                        Just data.text

                    _ ->
                        Nothing
            )
        |> List.head
