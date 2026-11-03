module Engine.Motor exposing
    ( Motors
    , Moving
    , Slider
    , Walker
    , defaultWalkSpeed
    , isTalking
    , isWalking
    , lineDuration
    , none
    , say
    , sayLine
    , setOffset
    , shutUp
    , skipLine
    , slide
    , stopWalking
    , update
    , walk
    , walkRoute
    )

{-| What an actor does over time: walking, talking and sliding its offset,
TWP's motors (`engines/twp/motor.cpp`). An actor has at most one of each
at once, and they can run together: Delores talks while she walks.

The functions take the actor fields they need as an extensible record
(`Walker`, `Slider`, `Moving`, or just `{ a | motors : Motors }`), so they work on
an `Engine.Actor.Actor` without this module importing it. What needs more
of the actor stays there: where a walk goes (`Engine.Actor.walkTo`, from
the costume's anchor and the scene's walkboxes, then `walk`), its speed
(`Engine.Actor.walkSpeed`) and a line's color (`Engine.Actor.talkColor`),
both from its Zak table, then `walk` and `say`.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Color exposing (Color)
import Ease exposing (Easing)
import Engine.Animation as Animation
import Engine.Direction exposing (Direction)



-- CONSTANTS


{-| How fast an actor walks without a `walk_speed` of its own
(`Engine.Actor.walkSpeed`), in scene pixels per second, the same in every
direction. DeloresDev keeps its speed inside the engine, so it was
measured from screen recordings of the real game: 62.5 px/s walking
sideways along MainStreet (both ways), and 62 px/s walking straight down
the Diner floor, about 61 px in 0.98 s. No sign of it changing with the
actor's scale. Raised to 86 px/s by hand afterwards, as the measured
speed felt too slow here.
-}
defaultWalkSpeed : Float
defaultWalkSpeed =
    86


{-| How much faster an actor walks while fast walking (`fastWalk`),
DeloresDev's `actorFastWalk`. DeloresDev keeps this inside the engine
too; the ratio is TWP's, whose `run(state)` (`DefineActors.nut`) raises
the walk speed from `(30, 15)` to `(70, 15)`. TWP only speeds up the
sideways part, but in DeloresDev walking down the Diner floor is faster
too, so here it applies in every direction, like the walk's own speed.
The walk animation keeps its pace, as in both games.
-}
fastWalkFactor : Float
fastWalkFactor =
    70 / 30


{-| Closer than this (scene pixels) counts as on the target: TWP's own
`d < 1.0`.
-}
arrivalDistance : Float
arrivalDistance =
    1



-- TYPES


{-| What an actor is doing over time: walking, talking, sliding, any of
them together, or nothing (`none`).
-}
type Motors
    = Motors
        { walking : Maybe Walking
        , talking : Maybe Talking
        , sliding : Maybe Sliding
        }


type alias Walking =
    { target : Vec2

    {- The rest of the route after `target`, in order -- `[]` for a
       single leg. `updateWalking` starts the next leg once the actor lands
       on `target`.
    -}
    , remaining : List Vec2

    {- The direction the actor turns to once the walk ends, if any
       (`Actor.walk_to`'s optional direction, or an object's use
       direction) -- TWP's `WalkTo._facing`.
    -}
    , facing : Maybe Direction

    {- Scene pixels per second, the actor's own speed when the walk
       started (`Engine.Actor.walkSpeed`).
    -}
    , speed : Float
    }


type alias Talking =
    { text : String
    , timeout : Float

    {- The lines still to say after `text`, in order -- `[]` for a single
       line. `updateTalking` starts the next one as soon as `text` times
       out -- TWP's `Talking._texts`.
    -}
    , queued : List String

    {- The line's text color, the actor's `talk_color` when the line
       started (`Engine.Actor.talkColor`).
    -}
    , color : Color

    {- The text speed when the line started (`Game.textSpeed`), for the
       queued lines' times too.
    -}
    , textSpeed : Float
    }


{-| A slide of the actor's offset (`slide`), from where it was when the
slide started to `to`, over `duration` seconds, spread out by `ease`;
`elapsed` seconds of it have gone by.
-}
type alias Sliding =
    { from : Vec2
    , to : Vec2
    , duration : Float
    , elapsed : Float
    , ease : Easing
    }


{-| The actor fields a walk reads and changes: where the actor is and
faces, whether it walks fast (`Engine.Actor.setFastWalk`, which a walk's
end turns off), and the animation it shows ("walk", then "stand").
-}
type alias Walker a =
    { a
        | motors : Motors
        , position : Vec2
        , direction : Direction
        , fastWalk : Bool
        , animation : Maybe Animation.Current
    }


{-| The actor fields a slide reads and changes: its offset, how far what's
drawn of it is shifted from its position (`Engine.Actor`'s `offset`).
-}
type alias Slider a =
    { a
        | motors : Motors
        , offset : Vec2
    }


{-| The actor fields every motor together reads and changes: `update`'s.
-}
type alias Moving a =
    { a
        | motors : Motors
        , position : Vec2
        , direction : Direction
        , fastWalk : Bool
        , animation : Maybe Animation.Current
        , offset : Vec2
    }


{-| Doing nothing: an actor's motors when it's made.
-}
none : Motors
none =
    Motors { walking = Nothing, talking = Nothing, sliding = Nothing }



-- UPDATE


{-| Advances every motor by `dt` seconds. The `Bool` is `True` on the
frame a walk ends -- `Main` then calls the Zak-side `_on_actor_arrived`
(`Shared/SystemHelpers.zak`), which runs the verb the walk was for. A line
ending needs no such signal: a script that waits for one polls
`Actor.is_talking`.
-}
update : Float -> Moving a -> ( Bool, Moving a )
update dt actor =
    let
        ( arrived, walked ) =
            updateWalking dt actor
    in
    ( arrived, walked |> updateTalking dt |> updateSliding dt )



-- WALKING


{-| Starts walking `route`, a list of points for the actor's `position`,
in order, at `speed` scene pixels per second, replacing any walk under
way. The actor turns toward the first leg and plays `"walk"`; at the end
it plays `"stand"` and turns to `facing`, if given (`updateWalking`).

Points it already stands on (closer than `arrivalDistance`) are dropped.
A walk to where it already is is still a walk, with no steps: it ends on
the next `update` like any other, playing `"stand"`, turning to `facing`
and reporting the arrival, as TWP's `Object::walk` always starts a
`WalkTo` motor (`engines/twp/object.cpp:818`). Unlike TWP, it doesn't play
`"walk"` for that frame, nor turn.

-}
walk : Float -> List Vec2 -> Maybe Direction -> Walker a -> Walker a
walk speed route facing actor =
    case dropReached actor.position route of
        [] ->
            setWalking (Just { target = actor.position, remaining = [], facing = facing, speed = speed }) actor

        firstLeg :: remaining ->
            { actor | direction = Vector2.toDirection (Vector2.direction firstLeg actor.position) }
                |> Animation.set "walk" Animation.looping
                |> setWalking (Just { target = firstLeg, remaining = remaining, facing = facing, speed = speed })


{-| Ends a walk under way where the actor is, back to `"stand"` and
normal speed (`Actor.stop_walking`). Does nothing when it isn't walking.
-}
stopWalking : Walker a -> Walker a
stopWalking actor =
    if isWalking actor then
        { actor | fastWalk = False }
            |> setWalking Nothing
            |> Animation.set "stand" Animation.looping

    else
        actor


isWalking : { a | motors : Motors } -> Bool
isWalking actor =
    walking actor /= Nothing


{-| The points the actor still has to walk through, the current leg's
target first; `[]` when it isn't walking. For the debug overlay.
-}
walkRoute : { a | motors : Motors } -> List Vec2
walkRoute actor =
    case walking actor of
        Just data ->
            data.target :: data.remaining

        Nothing ->
            []


{-| One frame of a walk, as TWP's `WalkTo::onUpdate` (`engines/twp/
motor.cpp`): the actor moves toward the leg's `target` at the walk's
`speed` (`fastWalkFactor` times that while fast walking), but never past it -- a
step that would reach it lands exactly on it instead. On the target, the
next waypoint in `remaining` starts a new leg (the actor turning toward
it, as `walk` does for the first one); with none left the walk ends,
fast walking with it, the actor turns to `facing` if there is one, and it
reports `True` (`update`'s own doc). So a walk always ends exactly on its
target, whatever the frame rate.
-}
updateWalking : Float -> Walker a -> ( Bool, Walker a )
updateWalking dt actor =
    case walking actor of
        Just data ->
            let
                toTarget =
                    Vector2.sub data.target actor.position

                distance =
                    Vector2.length toTarget

                speed =
                    if actor.fastWalk then
                        fastWalkFactor * data.speed

                    else
                        data.speed

                step =
                    dt * speed
            in
            if distance <= step || distance < arrivalDistance then
                let
                    onTarget =
                        { actor | position = data.target }
                in
                case data.remaining of
                    next :: rest ->
                        ( False
                        , { onTarget | direction = Vector2.toDirection (Vector2.direction next data.target) }
                            |> setWalking (Just { data | target = next, remaining = rest })
                        )

                    [] ->
                        ( True
                        , { onTarget | fastWalk = False }
                            |> setWalking Nothing
                            |> Animation.set "stand" Animation.looping
                            |> faceIfAny data.facing
                        )

            else
                ( False, { actor | position = Vector2.add actor.position (Vector2.scale (step / distance) toTarget) } )

        Nothing ->
            ( False, actor )


{-| The waypoints left once those the actor already stands on (closer
than `arrivalDistance`) are dropped -- a walk to where it already is
makes no walk at all, rather than a zero-length leg turning it toward
nowhere for a frame.
-}
dropReached : Vec2 -> List Vec2 -> List Vec2
dropReached position waypoints =
    case waypoints of
        next :: rest ->
            if Vector2.distance next position < arrivalDistance then
                dropReached position rest

            else
                waypoints

        [] ->
            []


faceIfAny : Maybe Direction -> { a | direction : Direction } -> { a | direction : Direction }
faceIfAny facing actor =
    case facing of
        Just direction ->
            { actor | direction = direction }

        Nothing ->
            actor


walking : { a | motors : Motors } -> Maybe Walking
walking actor =
    let
        (Motors motors) =
            actor.motors
    in
    motors.walking


setWalking : Maybe Walking -> { a | motors : Motors } -> { a | motors : Motors }
setWalking data actor =
    let
        (Motors motors) =
            actor.motors
    in
    { actor | motors = Motors { motors | walking = data } }



-- TALKING


{-| How long a line stays up, in seconds: 2.2 s plus 40 ms per character.

DeloresDev's own values for these (`sayLineBaseTime`, `sayLineCharTime`)
are compiled into its engine, so these are measured: recordings of its
opening and of a talk with Natalie, at the normal text speed, put 13
lines of 13 to 62 characters within 0.06 s of this. The one exception is
a line her yack builds with `format`, which ends 0.2 s early there.
The text speed (`say`) multiplies this, as DeloresDev's `sayLineSpeed`
does.

TWP's `TalkingBase::setDuration` has another formula,
`(1.5 + 0.025 * characters) / (0.2 + 0.5)`, which puts lines up to 0.35 s
shorter than DeloresDev's.

-}
lineDuration : String -> Float
lineDuration text =
    let
        sayLineBaseTime =
            2.2

        sayLineCharTime =
            0.04
    in
    sayLineBaseTime + sayLineCharTime * toFloat (String.length text)


{-| Starts the actor saying `text`, then each of `queued` in turn, in
`color` (`Engine.Actor.talkColor`), replacing whatever it was saying
before, queued lines included (TWP's `Talking::disable` clears them too).
`textSpeed` (`Game.textSpeed`) multiplies each line's time
(`lineDuration`): 1 at normal, more is slower.
-}
say : Color -> Float -> String -> List String -> { a | motors : Motors } -> { a | motors : Motors }
say color textSpeed text queued actor =
    setTalking (Just (talkingLine color textSpeed text queued)) actor


{-| Stops the actor talking, queued lines included (`Actor.shut_up`).
-}
shutUp : { a | motors : Motors } -> { a | motors : Motors }
shutUp actor =
    setTalking Nothing actor


{-| The player's skip of the line on screen (the `.` key): the actor
moves on to its next queued line, at its full time, or stops talking
after its last, as when the line times out (`updateTalking`). One line
per skip, unlike TWP's skip text, which drops the queued lines too
(`TwpEngine::stopTalking`).
-}
skipLine : { a | motors : Motors } -> { a | motors : Motors }
skipLine actor =
    case talking actor of
        Just data ->
            case data.queued of
                next :: rest ->
                    setTalking (Just (talkingLine data.color data.textSpeed next rest)) actor

                [] ->
                    setTalking Nothing actor

        Nothing ->
            actor


isTalking : { a | motors : Motors } -> Bool
isTalking actor =
    talking actor /= Nothing


{-| What the actor is saying right now, and in which color, or `Nothing`
when it isn't talking (`Engine.Ui.SayLine` puts it on screen).
-}
sayLine : { a | motors : Motors } -> Maybe { text : String, color : Color }
sayLine actor =
    talking actor
        |> Maybe.map (\data -> { text = data.text, color = data.color })


updateTalking : Float -> { a | motors : Motors } -> { a | motors : Motors }
updateTalking dt actor =
    case talking actor of
        Just data ->
            if data.timeout > 0 then
                setTalking (Just { data | timeout = data.timeout - dt }) actor

            else
                case data.queued of
                    next :: rest ->
                        setTalking (Just (talkingLine data.color data.textSpeed next rest)) actor

                    [] ->
                        setTalking Nothing actor

        Nothing ->
            actor


talkingLine : Color -> Float -> String -> List String -> Talking
talkingLine color textSpeed text queued =
    { text = text
    , timeout = lineDuration text * textSpeed
    , queued = queued
    , color = color
    , textSpeed = textSpeed
    }


talking : { a | motors : Motors } -> Maybe Talking
talking actor =
    let
        (Motors motors) =
            actor.motors
    in
    motors.talking


setTalking : Maybe Talking -> { a | motors : Motors } -> { a | motors : Motors }
setTalking data actor =
    let
        (Motors motors) =
            actor.motors
    in
    { actor | motors = Motors { motors | talking = data } }



-- SLIDING


{-| Sets the actor's offset at once (`Actor.set_offset` with no time),
stopping a slide under way, as TWP's `objectOffset` does.
-}
setOffset : Vec2 -> Slider a -> Slider a
setOffset offset actor =
    { actor | offset = offset } |> setSliding Nothing


{-| Slides the actor's offset from where it is now to `offset`, over
`duration` seconds (`Actor.set_offset` with a time), TWP's `OffsetTo`.
`ease` spreads it out: how far along the slide is, from 0 to 1, at each
part of its time, also from 0 to 1 (`Ease.linear`, `Ease.inQuart`, ...). It replaces a slide under way, starting from where that one
had got to. A `duration` of 0 or less is `setOffset`.
-}
slide : Vec2 -> Float -> Easing -> Slider a -> Slider a
slide offset duration ease actor =
    if duration <= 0 then
        setOffset offset actor

    else
        setSliding (Just { from = actor.offset, to = offset, duration = duration, elapsed = 0, ease = ease }) actor


{-| One frame of a slide: the offset goes `ease` of the way from
`from` to `to`, by how much of the time has gone by. On the last frame it
lands exactly on `to` and the slide ends, whatever the frame rate.
-}
updateSliding : Float -> Slider a -> Slider a
updateSliding dt actor =
    case sliding actor of
        Just data ->
            let
                elapsed =
                    data.elapsed + dt
            in
            if elapsed >= data.duration then
                setOffset data.to actor

            else
                let
                    along =
                        data.ease (elapsed / data.duration)
                in
                { actor | offset = Vector2.add data.from (Vector2.scale along (Vector2.sub data.to data.from)) }
                    |> setSliding (Just { data | elapsed = elapsed })

        Nothing ->
            actor


sliding : { a | motors : Motors } -> Maybe Sliding
sliding actor =
    let
        (Motors motors) =
            actor.motors
    in
    motors.sliding


setSliding : Maybe Sliding -> { a | motors : Motors } -> { a | motors : Motors }
setSliding data actor =
    let
        (Motors motors) =
            actor.motors
    in
    { actor | motors = Motors { motors | sliding = data } }
