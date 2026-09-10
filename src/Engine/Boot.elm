module Engine.Boot exposing (attachBehaviors, sources)

{-| Runs every compiled-in Zak source in `sources` once, at boot, into one
shared world, then attaches whatever it defined to the matching Elm
`Actor`/`Room` values -- the last missing piece of "the Zak path":
`Actor.zakDispatch`/`Verb.zakField`/`Engine.Actor`'s natives, and now
`Room.runEnter`/`runExit`, have all been live and tested, but nothing ever
actually populated a real actor's or room's `zakBehavior` in the running
game until this module.

Deliberately a separate module from `Engine.Load` rather than an addition
to it: `Engine.Load`'s own doc is explicit that it "needs nothing from
`Zak.Interpreter` itself" -- it only ever reads state something else
already produced. This module *runs* scripts
(`Zak.Interpreter.runIncremental`), a different, one-time boot-time
responsibility; keeping it separate preserves `Engine.Load`'s existing
purity boundary instead of blurring it.
-}

import Actor
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Room, RoomId)
import Engine.Load as Load
import List.Zipper as Zipper exposing (Zipper)
import Room
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env(..), State)


{-| `src/Game/Boot.zak` and `src/Game/Diner.zak`'s own functional content
(their `let`s, not their header commentary -- comments don't change
interpreter behavior, so they're not duplicated here), run in order into
the same shared world. Keep each in sync by hand with its real file until
the real per-file HTTP loader (`design/Engine Implementation.md`'s "Web
loading strategy") replaces this entirely -- a deliberate, temporary
duplication, not an oversight: the smallest possible slice that proves
parse/run/harvest/attach/dispatch actually fires in the live game,
without also building a fetch pipeline.
-}
sources : List String
sources =
    [ """
    let Hero = define_actor("$Hero", {})

    let Sheriff = define_actor("Sheriff", {
        verb_talkto = function(self):
            Thread.start(function():
                Actor.say_line("Busy day, uh?", Hero)
                Thread.wait_for(1.4)
                Actor.say_line("Get lost. We don't like strangers here.", self)
            end)
            return nil
        end
    })
    """
    , """
    let Diner = define_scene("Diner", {
        enter = function(self, from_door):
            Actor.say_line("Something smells delicious.", Hero)
            return nil
        end,
        exit = function(self):
            return nil
        end
    })
    """
    ]


{-| Runs every source in `sources`, in order, into the given world
(`env`/`state`, as returned by `Zak.Interpreter.initialWorld` and threaded
through every `runIncremental` call since), then attaches whatever got
defined to the matching Elm `Actor` (by id) or `Room` (by id) via
`Actor.setZakBehavior`/`Room.setZakBehavior`.

No `return`-ed manifest needed: every top-level `let` any of `sources`
writes lands in the one heap-backed frame `env` points to (`Env frameId
_`) -- reading `state.heap` at that id back out, after running everything,
gives every top-level name defined so far, filtered down to real
actor/scene tables via the already-existing `Engine.Load.actorId`. Each
entry is checked against the actors `Dict` first, then against the rooms
`Zipper` -- the same `_id` stamp is used by both `define_actor` and
`define_scene`, so nothing here needs to know in advance which kind of
thing a given name turns out to be.

An id `sources` defines with no matching Elm actor or room, or an
actor/room with no matching Zak definition, is left exactly as it was --
same "structural presence, no hard error" precedent
`Engine.Load.toWorldChange` already follows for effects.
-}
attachBehaviors : Env -> State -> Dict ActorId Actor -> Zipper Room -> Result Interpreter.Error ( Dict ActorId Actor, Zipper Room, State )
attachBehaviors env state actors rooms =
    runAll env state sources
        |> Result.map (\finalState -> attachAll env finalState actors rooms)


runAll : Env -> State -> List String -> Result Interpreter.Error State
runAll env state remaining =
    case remaining of
        [] ->
            Ok state

        source :: rest ->
            Interpreter.runIncremental env state source
                |> Result.andThen (\( _, state1 ) -> runAll env state1 rest)


attachAll : Env -> State -> Dict ActorId Actor -> Zipper Room -> ( Dict ActorId Actor, Zipper Room, State )
attachAll env state actors rooms =
    case env of
        Env frameId _ ->
            let
                worldFrame =
                    Dict.get frameId state.heap |> Maybe.withDefault Dict.empty

                ( newActors, newRooms ) =
                    Dict.foldl
                        (\_ value ( accActors, accRooms ) ->
                            case Load.actorId state value of
                                Just id ->
                                    if Dict.member id accActors then
                                        ( Dict.update id (Maybe.map (Actor.setZakBehavior value)) accActors, accRooms )

                                    else
                                        ( accActors, updateRoomById id (Room.setZakBehavior value) accRooms )

                                Nothing ->
                                    ( accActors, accRooms )
                        )
                        ( actors, rooms )
                        worldFrame
            in
            ( newActors, newRooms, state )


updateRoomById : RoomId -> (Room -> Room) -> Zipper Room -> Zipper Room
updateRoomById id fn rooms =
    Zipper.map
        (\room ->
            if room.id == id then
                fn room

            else
                room
        )
        rooms
