module Engine.Script.Actor exposing (natives)

{-| The `Actor` namespace. The questions a script asks about an actor
(`position`, `facing`, `in_scene`, `in_trigger`, `use_position`,
`is_interactive`) read the actor in the game, as TWP's `actorlib.cpp`
reads its `Actor` objects. The rest are still `Engine.Actor`'s
`actionNatives`, which queue an effect, until they move up here one by
one (`design/TWP-like Model.md`, B.4).
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Engine.Actor as Actor exposing (Actor)
import Engine.Direction as Direction
import Engine.Rect as Rect
import Engine.Script as Script exposing (Game)
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Actor"
      , Zak.nativeTable
            (Actor.actionNatives
                ++ [ ( "position", Zak.nativeFunction (onActor position) )
                   , ( "facing", Zak.nativeFunction (onActor facing) )
                   , ( "use_position", Zak.nativeFunction (onActor usePosition) )
                   , ( "is_interactive", Zak.nativeFunction (onActor isInteractive) )
                   , ( "in_scene", Zak.nativeFunction inScene )
                   , ( "in_trigger", Zak.nativeFunction inTrigger )
                   ]
            )
      )
    ]


{-| A native on one actor, answered from the actor the game holds for it
(`Script.gameActor`).
-}
onActor : (Actor -> World Game -> ( Value, World Game )) -> List Value -> World Game -> Result Problem ( Value, World Game )
onActor answer args world =
    case args of
        [ value ] ->
            Script.gameActor world value
                |> Result.map (\actor -> answer actor world)

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Actor.position(actor)`: where the actor is in its scene, as a
`{ x, y }` table (`feet`). A new table on every call, so a script can keep
one while the actor moves on.
-}
position : Actor -> World Game -> ( Value, World Game )
position actor =
    let
        point =
            feet actor
    in
    Zak.newTable [ ( "x", Number point.x ), ( "y", Number point.y ) ]


{-| `Actor.facing(actor)`: the direction it's shown facing, its lock if it
has one (`Actor.shownDirection`).
-}
facing : Actor -> World Game -> ( Value, World Game )
facing actor =
    Tuple.pair (String (Direction.name (Actor.shownDirection actor)))


{-| `Actor.use_position(actor)`: where another actor stands to use it, and
the direction it faces there, as a new `{ x, y, direction }` table
(`Actor.resolveUsePlace`): the point the engine itself uses for `place_at`
and doors, TWP's `objectUsePos` and `objectUseDir`.
-}
usePosition : Actor -> World Game -> ( Value, World Game )
usePosition actor =
    let
        use =
            Actor.resolveUsePlace (costumeSize actor) actor
    in
    Zak.newTable
        [ ( "x", Number use.position.x )
        , ( "y", Number use.position.y )
        , ( "direction", String (Direction.name use.facing) )
        ]


{-| `Actor.is_interactive(object)`: whether the player can act on it, TWP's
`objectTouchable`.
-}
isInteractive : Actor -> World Game -> ( Value, World Game )
isInteractive actor =
    Tuple.pair (Bool actor.interactive)


{-| `Actor.in_scene(actor, scene)`: whether the actor is in that scene.
-}
inScene : List Value -> World Game -> Result Problem ( Value, World Game )
inScene args world =
    case args of
        [ actorValue, sceneValue ] ->
            Result.map2 (\actor sceneId -> ( Bool (actor.sceneId == Just sceneId), world ))
                (Script.gameActor world actorValue)
                (Script.sceneArg world sceneValue)

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Actor.in_trigger(actor, trigger)`, DeloresDev's `isActorInTrigger`:
whether the actor's feet are inside the trigger's hotspot, where it is in
the scene (`Actor.absHotspot`), as TWP's `actorInTrigger` tests them
(`actorlib.cpp:306`, `Object::contains`). By the same rule as the trigger
callbacks (`Engine.Trigger.update`, `Rect.isPointInside`), but for any
actor, and any trigger, armed or not, as in TWP.

Unlike TWP, an actor in another scene than the trigger's, or in none, is
never in it: positions in two scenes can't be compared.
-}
inTrigger : List Value -> World Game -> Result Problem ( Value, World Game )
inTrigger args world =
    case args of
        [ actorValue, triggerValue ] ->
            Result.map2
                (\actor trigger ->
                    let
                        sameScene =
                            actor.sceneId /= Nothing && actor.sceneId == trigger.sceneId
                    in
                    ( Bool (sameScene && Rect.isPointInside (feet actor) (Actor.absHotspot trigger)), world )
                )
                (Script.gameActor world actorValue)
                (Script.gameActor world triggerValue)

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Where an actor stands: a character's feet (`Actor.absAnchor`, with its
costume's size), an object's own position, since it has no costume.
-}
feet : Actor -> Vec2
feet actor =
    Actor.absAnchor (costumeSize actor) actor


costumeSize : Actor -> Vec2
costumeSize actor =
    Maybe.withDefault (vec2 0 0) actor.costumeSize
