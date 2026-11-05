module Engine.Trigger exposing (Crossing(..), Triggers, arm, disable, enable, none, runCrossing, update)

{-| A scene's triggers: invisible zones (`kind: Trigger` objects) that run
script code when the selected actor walks in or out of them. See
`design/Triggers.md`.

`Triggers` holds the current scene's armed triggers, each with whether
the selected actor is inside it. Entering a scene arms them afresh
(`arm`), as DeloresDev's `_enterObject` does, but the ones a script
disabled (`Scene.disabledTriggers`); the old scene's are dropped without a
leave, as TWP's `exitRoom` does. Each frame `update` reports
the triggers the actor has just walked into or out of (TWP's
`updateTriggers`), and `runCrossing` runs the trigger's own
`trigger_enter` or `trigger_leave`, as TWP's `callTrigger` runs its
enter or leave closure.

-}

import AltMath.Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Callback as Callback
import Engine.Rect as Rect
import Engine.Scene as Scene exposing (Scene, SceneId)
import Set
import Zak exposing (World)


{-| The two hooks a trigger's Zak table can have: what it does when
the selected actor walks in, and out.
-}
enterHook : String
enterHook =
    "trigger_enter"


leaveHook : String
leaveHook =
    "trigger_leave"


{-| Each armed trigger, by its object's id, and whether the selected
actor is inside it.
-}
type Triggers
    = Triggers (Dict ActorId Bool)


{-| The selected actor has just walked into or out of a trigger.
-}
type Crossing
    = Entered ActorId
    | Left ActorId


none : Triggers
none =
    Triggers Dict.empty


{-| The triggers `scene` arms on entry: its `Trigger` objects whose Zak
table has a `trigger_enter` or `trigger_leave` (DeloresDev's `_enterObject`
arms the ones with `triggerEnter`/`triggerLeave`). The others, like
MainStreet's scaling zones, stay unarmed, and so do the ones a script
disabled. A disable outlasts the visit, unlike DeloresDev's and TWP's,
where entering a room arms its triggers again: DeloresDev's `once` keeps
its trigger off with a field of the trigger's (`trigger_on`) that its
`_enterObject` reads.

Every one starts outside, as TWP's `addTrigger` does: an actor who
arrives standing in one enters it on the first `update`.

-}
arm : World game -> Scene -> Dict ActorId Actor -> Triggers
arm world scene actors =
    Actor.actorsInScene (Just scene.id) actors
        |> List.filter (isArmable world scene)
        |> List.map (\actor -> ( actor.id, False ))
        |> Dict.fromList
        |> Triggers


{-| Whether `arm` arms `actor` in `scene`: a `Trigger` object of the
scene, not disabled, whose Zak table has a `trigger_enter` or
`trigger_leave`.
-}
isArmable : World game -> Scene -> Actor -> Bool
isArmable world scene actor =
    let
        triggerNames =
            scene.objects
                |> List.filter (\object -> object.kind == Scene.Trigger)
                |> List.map .name
                |> Set.fromList

        hasHook table =
            List.any (\hook -> Callback.find (Callback.Hook table hook) world /= Nothing) [ enterHook, leaveHook ]
    in
    actor.sceneId
        == Just scene.id
        && Set.member actor.name triggerNames
        && not (Set.member actor.name scene.disabledTriggers)
        && (actor.zakBehavior |> Maybe.map hasHook |> Maybe.withDefault False)


{-| Stops an armed trigger reporting anything, until it's enabled again
(`Scene.disable_trigger(trigger)`). It forgets whether the actor was
inside, and runs no leave. That it stays off when its scene is entered
again is the scene's record (`Scene.enableTrigger`).
-}
disable : ActorId -> Triggers -> Triggers
disable id (Triggers armed) =
    Triggers (Dict.remove id armed)


{-| Arms `trigger` again after `disable` (`Scene.enable_trigger(trigger)`),
with the actor outside it, as `arm` does on entry: an actor standing in it
enters it on the next `update`. TWP's `enableTrigger` keeps the trigger's
old inside state instead; ours is gone with `disable`
(`design/Triggers.md`, "Decisions").

A trigger already armed keeps its state, so enabling it twice enters it
once. One `arm` wouldn't arm, of another scene, with no callback or still
disabled in `scene`, isn't armed now either.

-}
enable : World game -> Scene -> Actor -> Triggers -> Triggers
enable world scene trigger (Triggers armed) =
    if Dict.member trigger.id armed || not (isArmable world scene trigger) then
        Triggers armed

    else
        Triggers (Dict.insert trigger.id False armed)


{-| Tests the selected actor's `feet` (`Actor.absAnchor`) against every
armed trigger's hotspot, and reports the ones that changed since the last
call: a trigger reports once on the way in and once on the way out, never
while the actor stays on one side.
-}
update : Vec2 -> Dict ActorId Actor -> Triggers -> ( List Crossing, Triggers )
update feet actors (Triggers armed) =
    let
        step id wasInside ( crossings, inside ) =
            let
                isInside =
                    Dict.get id actors
                        |> Maybe.map (Actor.absHotspot >> Rect.isPointInside feet)
                        |> Maybe.withDefault wasInside

                crossing =
                    if isInside && not wasInside then
                        [ Entered id ]

                    else if wasInside && not isInside then
                        [ Left id ]

                    else
                        []
            in
            ( crossings ++ crossing, Dict.insert id isInside inside )
    in
    Dict.foldl step ( [], Dict.empty ) armed
        |> Tuple.mapSecond Triggers


{-| Runs what a trigger does when `actor` crosses it: its own
`trigger_enter(self, actor)` on the way in, `trigger_leave(self, actor)`
on the way out (DeloresDev's `triggerEnter`/`triggerLeave`), as a thread
of the scene `sceneId`, so it can wait and stops when the scene is left
(TWP's `callTrigger`). A trigger without the hook, or a trigger or
actor with no Zak table, changes nothing. An error is logged.
-}
runCrossing : SceneId -> Dict ActorId Actor -> Actor -> Crossing -> World game -> World game
runCrossing sceneId actors actor crossing world =
    let
        ( triggerId, hook ) =
            case crossing of
                Entered id ->
                    ( id, enterHook )

                Left id ->
                    ( id, leaveHook )
    in
    case ( Dict.get triggerId actors |> Maybe.andThen .zakBehavior, actor.zakBehavior ) of
        ( Just triggerValue, Just actorValue ) ->
            Callback.run (Scene.sceneThreadsOwner sceneId) (Callback.Hook triggerValue hook) [ triggerValue, actorValue ] world

        _ ->
            world
