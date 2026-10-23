module Engine.Trigger exposing (Crossing(..), Triggers, arm, disable, none, runCrossing, update)

{-| A scene's triggers: invisible zones (`kind: Trigger` objects) that run
script code when the selected actor walks in or out of them. See
`design/Triggers.md`.

`Triggers` holds the current scene's armed triggers, each with whether
the selected actor is inside it. Entering a scene arms them afresh
(`arm`), as DeloresDev's `_enterObject` does; the old scene's are dropped
without a leave, as TWP's `exitRoom` does. Each frame `update` reports
the triggers the actor has just walked into or out of (TWP's
`updateTriggers`), and `runCrossing` runs the trigger's own
`trigger_enter` or `trigger_leave`, as TWP's `callTrigger` runs its
enter or leave closure.
-}

import AltMath.Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId)
import Engine.Actor as Actor exposing (Actor)
import Engine.Rect as Rect
import Engine.Scene as Scene exposing (Scene)
import Set
import Zak exposing (World)


{-| The two methods a trigger's Zak table can have: what it does when
the selected actor walks in, and out.
-}
enterMethod : String
enterMethod =
    "trigger_enter"


leaveMethod : String
leaveMethod =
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
MainStreet's scaling zones, stay unarmed.

Every one starts outside, as TWP's `addTrigger` does: an actor who
arrives standing in one enters it on the first `update`.
-}
arm : World game -> Scene -> Dict ActorId Actor -> Triggers
arm world scene actors =
    let
        triggerNames =
            scene.objects
                |> List.filter (\object -> object.kind == Scene.Trigger)
                |> List.map .name
                |> Set.fromList

        hasCallback table =
            List.any (\field -> Zak.getField field table world /= Nothing) [ enterMethod, leaveMethod ]

        isArmed actor =
            Set.member actor.name triggerNames
                && (actor.zakBehavior |> Maybe.map hasCallback |> Maybe.withDefault False)
    in
    Actor.actorsInScene (Just scene.id) actors
        |> List.filter isArmed
        |> List.map (\actor -> ( actor.id, False ))
        |> Dict.fromList
        |> Triggers


{-| Stops a trigger reporting anything, until the scene is entered again
(`Scene.disable_trigger(trigger)`).
-}
disable : ActorId -> Triggers -> Triggers
disable id (Triggers armed) =
    Triggers (Dict.remove id armed)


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
(TWP's `callTrigger`). A trigger without the method, or a trigger or
actor with no Zak table, changes nothing. An error is logged.
-}
runCrossing : SceneId -> Dict ActorId Actor -> Actor -> Crossing -> World game -> World game
runCrossing sceneId actors actor crossing world =
    let
        ( triggerId, methodName ) =
            case crossing of
                Entered id ->
                    ( id, enterMethod )

                Left id ->
                    ( id, leaveMethod )
    in
    case ( Dict.get triggerId actors |> Maybe.andThen .zakBehavior, actor.zakBehavior ) of
        ( Just triggerValue, Just actorValue ) ->
            case Zak.getField methodName triggerValue world of
                Just fnValue ->
                    Engine.startThread (Engine.sceneThreadsOwner sceneId) fnValue [ triggerValue, actorValue ] world

                Nothing ->
                    world

        _ ->
            world

