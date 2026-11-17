module Engine.Trigger exposing (Crossing(..), cross, reset, run)

{-| The rules of a scene's triggers: which ones the selected actor has
just walked into or out of (`cross`), and what each then runs (`run`),
as TWP's `updateTriggers` and `callTrigger` do. A trigger itself, its
zone and whether it's enabled, is an actor of its own kind
(`Engine.Actor.trigger`); the frame (`Engine.Game.step`) decides when, and
for whom.
-}

import AltMath.Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Callback as Callback
import Engine.Scene as Scene exposing (SceneId)
import Zak exposing (World)


{-| The two hooks a trigger's Zak table can have: what it does when the
selected actor walks in, and out (DeloresDev's `triggerEnter`/
`triggerLeave`).
-}
enterHook : String
enterHook =
    "trigger_enter"


leaveHook : String
leaveHook =
    "trigger_leave"


{-| The selected actor has just walked into the trigger with this id
(`Enter`, which runs its `trigger_enter`), or out of it (`Leave`, its
`trigger_leave`).
-}
type Crossing
    = Enter ActorId
    | Leave ActorId


{-| Tests `feet`, the selected actor's, against every trigger of the
scene `sceneId` that has a `trigger_enter` or `trigger_leave`
(DeloresDev's `_enterObject` arms only those; MainStreet's scaling zones
have neither), and reports the ones she has just walked into or out of
(`Engine.Actor.crossTrigger`, which skips a disabled one): once on the
way in and once on the way out, never while she stays on one side. Gives
the actors back with each trigger up to date.
-}
cross : World game -> Vec2 -> SceneId -> Dict ActorId Actor -> ( List Crossing, Dict ActorId Actor )
cross world feet sceneId actors =
    let
        hasHook table =
            List.any (\hook -> Callback.find (Callback.Hook table hook) world /= Nothing) [ enterHook, leaveHook ]

        armed actor =
            actor.sceneId == Just sceneId && (actor.zakBehavior |> Maybe.map hasHook |> Maybe.withDefault False)

        crossOne id actor ( crossings, updated ) =
            let
                crossing =
                    if armed actor then
                        Actor.crossTrigger feet actor

                    else
                        Nothing
            in
            case crossing of
                Just ( isInside, crossed ) ->
                    ( (if isInside then
                        Enter id

                       else
                        Leave id
                      )
                        :: crossings
                    , Dict.insert id crossed updated
                    )

                Nothing ->
                    ( crossings, updated )
    in
    Dict.foldl crossOne ( [], actors ) actors
        |> Tuple.mapFirst List.reverse


{-| The triggers of the scene `sceneId` with the selected actor outside
them, as on entering the scene (`Engine.Actor.resetTrigger`): every one
starts outside, as TWP's `addTrigger` does, so an actor who arrives
standing in one enters it on the first `cross`. Whether each is enabled
stays as it was.
-}
reset : SceneId -> Dict ActorId Actor -> Dict ActorId Actor
reset sceneId =
    Dict.map
        (\_ actor ->
            if actor.sceneId == Just sceneId then
                Actor.resetTrigger actor

            else
                actor
        )


{-| Runs what a trigger does when `actor` crosses it: its own
`trigger_enter(self, actor)` on the way in, `trigger_leave(self, actor)`
on the way out, as a thread of the scene `sceneId`, so it can wait and
stops when the scene is left (TWP's `callTrigger`). The trigger is looked
up by its id in `actors`. A trigger without the hook, or a trigger or
actor with no Zak table, changes nothing. An error is logged.
-}
run : SceneId -> Dict ActorId Actor -> Actor -> Crossing -> World game -> World game
run sceneId actors actor crossing world =
    let
        ( triggerId, hook ) =
            case crossing of
                Enter id ->
                    ( id, enterHook )

                Leave id ->
                    ( id, leaveHook )
    in
    case ( Dict.get triggerId actors |> Maybe.andThen .zakBehavior, actor.zakBehavior ) of
        ( Just triggerValue, Just actorValue ) ->
            Callback.run (Scene.sceneThreadsOwner sceneId) (Callback.Hook triggerValue hook) [ triggerValue, actorValue ] world

        _ ->
            world
