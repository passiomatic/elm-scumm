module Test.Engine.Motor exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Color
import Ease
import Engine.Actor as Actor exposing (Actor)
import Engine.Direction exposing (Direction(..))
import Engine.Motor as Motor
import Engine.Pathfinding as Pathfinding
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    Test.concat [ motorsSuite, slideSuite ]


{-| Walking and talking are separate motors: `walkTo` (`Engine.Actor`,
then `Motor.walk`) and `say` each start their own, and an actor can
walk and talk at once, each ending on its own schedule. `Actor.updateMotors`'s
`Bool` reports only a walk ending (`True` on arrival): `Main`'s
`_on_actor_arrived` dispatch is the one thing that needs to know, and
nothing needs the same signal for a line ending.
-}
motorsSuite : Test
motorsSuite =
    describe "Engine.Motor (walking/talking)"
        [ test "walkTo starts a Walking motor; arriving clears it and reports arrived = True" <|
            \_ ->
                let
                    -- 10 px at 86 px/s: 8.6 px the first frame, the rest the second.
                    actor0 =
                        Actor.make Actor.characterKind 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 10 0) Nothing

                    ( arrived1, actor1 ) =
                        Actor.updateMotors 0.1 actor0

                    ( arrived2, actor2 ) =
                        Actor.updateMotors 0.1 actor1
                in
                Expect.all
                    [ \_ -> Actor.isWalking actor0 |> Expect.equal True
                    , \_ -> arrived1 |> Expect.equal False
                    , \_ -> Actor.isWalking actor1 |> Expect.equal True
                    , \_ -> arrived2 |> Expect.equal True
                    , \_ -> Actor.isWalking actor2 |> Expect.equal False
                    ]
                    ()
        , test "Motor works on a character's own fields, the walker's position given and handed back" <|
            \_ ->
                let
                    ( moves, walker ) =
                        Motor.walk Motor.defaultWalkSpeed (vec2 0 0) [ vec2 10 0 ] (Just Back) { motors = Motor.none, direction = Front, isFastWalking = True }

                    first =
                        Motor.update 0.02 (vec2 0 0) walker

                    second =
                        Motor.update 1 first.position first.walker
                in
                ( ( moves, walker.direction )
                , ( first.arrived, first.position.x > 0 && first.position.x < 10 )
                , ( second.arrived, second.position, ( second.walker.direction, second.walker.isFastWalking ) )
                )
                    |> Expect.equal ( ( True, Right ), ( False, True ), ( True, vec2 10 0, ( Back, False ) ) )
        , test "Actor.walkTo plays \"walk\"; the walk's end (Actor.updateMotors) and Actor.stopWalking play \"stand\"" <|
            \_ ->
                let
                    shown =
                        Actor.appearance >> Maybe.andThen .animation >> Maybe.map .name

                    walking =
                        Actor.make Actor.characterKind 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 10 0) Nothing

                    arrived =
                        walking |> Actor.updateMotors 0.1 |> Tuple.second |> Actor.updateMotors 0.1 |> Tuple.second
                in
                ( shown walking, shown arrived, shown (Actor.stopWalking walking) )
                    |> Expect.equal ( Just "walk", Just "stand", Just "stand" )
        , test "a walk ends exactly on its target, never past it -- even with a frame long enough to overshoot (TWP's WalkTo)" <|
            \_ ->
                let
                    ( arrived, actor ) =
                        Actor.make Actor.characterKind 1000 "Hero"
                            |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 10 3) Nothing
                            |> Actor.updateMotors 1.0
                in
                Expect.all
                    [ \_ -> arrived |> Expect.equal True
                    , \_ -> actor.position |> Expect.equal (vec2 10 3)
                    ]
                    ()
        , test "sayLine is the line being said and its color, not the queued ones" <|
            \_ ->
                Actor.make Actor.characterKind 1000 "Hero"
                    |> say Color.red 1 "One" [ "Two" ]
                    |> sayLine
                    |> Expect.equal (Just { text = "One", color = Color.red })
        , test "sayLine is Nothing for an actor that isn't talking" <|
            \_ ->
                Actor.make Actor.characterKind 1000 "Hero"
                    |> sayLine
                    |> Expect.equal Nothing
        , test "a frame that doesn't reach the target moves speed * dt toward it" <|
            \_ ->
                Actor.make Actor.characterKind 1000 "Hero"
                    |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                    |> Actor.updateMotors 0.1
                    |> Tuple.second
                    |> .position
                    |> .x
                    |> Expect.within (Expect.Absolute 1.0e-6) 8.6
        , test "an actor walks at its own speed (its walk_speed), in every direction" <|
            \_ ->
                Actor.make Actor.characterKind 1000 "Hero"
                    |> Actor.walkTo 50 (vec2 0 0) [] (vec2 30 40) Nothing
                    |> Actor.updateMotors 0.1
                    |> Tuple.second
                    |> .position
                    |> (\p -> sqrt (p.x * p.x + p.y * p.y))
                    |> Expect.within (Expect.Absolute 1.0e-6) 5
        , test "fast walking multiplies the actor's own speed" <|
            \_ ->
                Actor.make Actor.characterKind 1000 "Hero"
                    |> Actor.walkTo 30 (vec2 0 0) [] (vec2 100 0) Nothing
                    |> Actor.setFastWalking True
                    |> Actor.updateMotors 0.1
                    |> Tuple.second
                    |> .position
                    |> .x
                    |> Expect.within (Expect.Absolute 1.0e-6) 7
        , describe "fast walking (DeloresDev's actorFastWalk)"
            [ test "moves 70/30 times faster sideways" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                        |> Actor.setFastWalking True
                        |> Actor.updateMotors 0.1
                        |> Tuple.second
                        |> .position
                        |> .x
                        |> Expect.within (Expect.Absolute 1.0e-6) (8.6 * 70 / 30)
            , test "and as much faster toward the camera" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 0 100) Nothing
                        |> Actor.setFastWalking True
                        |> Actor.updateMotors 0.1
                        |> Tuple.second
                        |> .position
                        |> .y
                        |> Expect.within (Expect.Absolute 1.0e-6) (8.6 * 70 / 30)
            , test "turned on while standing, it applies to the next walk" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.setFastWalking True
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                        |> Actor.updateMotors 0.1
                        |> Tuple.second
                        |> .position
                        |> .x
                        |> Expect.within (Expect.Absolute 1.0e-6) (8.6 * 70 / 30)
            , test "ends when the actor arrives" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 5 0) Nothing
                        |> Actor.setFastWalking True
                        |> Actor.updateMotors 1
                        |> Expect.all
                            [ Tuple.first >> Expect.equal True
                            , Tuple.second >> isFastWalking >> Expect.equal False
                            ]
            , test "ends when the walk is stopped" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                        |> Actor.setFastWalking True
                        |> Actor.stopWalking
                        |> isFastWalking
                        |> Expect.equal False
            , test "a new destination mid-walk doesn't end it" <|
                \_ ->
                    Actor.make Actor.characterKind 1000 "Hero"
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                        |> Actor.setFastWalking True
                        |> Actor.updateMotors 0.1
                        |> Tuple.second
                        |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 0 100) Nothing
                        |> isFastWalking
                        |> Expect.equal True
            , test "the walk animation keeps its pace" <|
                \_ ->
                    let
                        walking =
                            Actor.make Actor.characterKind 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing

                        animation =
                            Actor.appearance >> Maybe.andThen .animation
                    in
                    animation (Actor.setFastWalking True walking)
                        |> Expect.equal (animation walking)
            ]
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
                        Actor.make Actor.characterKind 1000 "Hero" |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) (Pathfinding.regions walkboxes) (vec2 15 35) Nothing

                    run n ( done, current ) =
                        if done || n == 0 then
                            ( done, current )

                        else
                            run (n - 1) (Actor.updateMotors 0.02 current)

                    waypoints =
                        Actor.character walking |> Maybe.map Motor.walkRoute |> Maybe.withDefault []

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
                        Actor.make Actor.characterKind 1000 "Hero" |> say Color.white 1 "Hi" []

                    ( arrived1, actor1 ) =
                        Actor.updateMotors 2.5 actor0

                    ( arrived2, actor2 ) =
                        Actor.updateMotors 2.5 actor1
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
                        Actor.make Actor.characterKind 1000 "Hero" |> say Color.white 1 "One" [ "Two" ]

                    actors =
                        List.foldl
                            (\_ acc ->
                                case acc of
                                    latest :: _ ->
                                        Tuple.second (Actor.updateMotors 2.5 latest) :: acc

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
                        Actor.make Actor.characterKind 1000 "Hero" |> say red 1 "One" [ "Two" ] |> Actor.updateMotors 2.5

                    ( _, actor2 ) =
                        Actor.updateMotors 2.5 actor1
                in
                sayLine actor2
                    |> Expect.equal (Just { text = "Two", color = red })
        , test "the text speed multiplies a line's time" <|
            \_ ->
                let
                    -- "Hi" takes 2.28 s at normal speed (1).
                    talkingAfter seconds textSpeed =
                        Actor.make Actor.characterKind 1000 "Hero"
                            |> say Color.white textSpeed "Hi" []
                            |> Actor.updateMotors seconds
                            |> Tuple.second
                            |> Actor.updateMotors 0
                            |> Tuple.second
                            |> Actor.isTalking
                in
                ( ( talkingAfter 1 0.25, talkingAfter 1 1 ), ( talkingAfter 4 1, talkingAfter 4 2 ) )
                    |> Expect.equal ( ( False, True ), ( False, True ) )
        , test "a queued line keeps the text speed its first line started with" <|
            \_ ->
                let
                    -- "One" and "Two" take 2.32 s each at normal speed, 0.58 s at 0.25.
                    ( _, actor1 ) =
                        Actor.make Actor.characterKind 1000 "Hero" |> say Color.white 0.25 "One" [ "Two" ] |> Actor.updateMotors 1

                    ( _, actor2 ) =
                        Actor.updateMotors 0 actor1

                    ( _, actor3 ) =
                        Actor.updateMotors 1 actor2

                    ( _, actor4 ) =
                        Actor.updateMotors 0 actor3
                in
                List.map talkingText [ actor2, actor4 ]
                    |> Expect.equal [ Just "Two", Nothing ]
        , test "a new say replaces the line showing and drops the queued ones" <|
            \_ ->
                let
                    actor0 =
                        Actor.make Actor.characterKind 1000 "Hero"
                            |> say Color.white 1 "One" [ "Two" ]
                            |> say Color.white 1 "New" []

                    ( _, actor1 ) =
                        Actor.updateMotors 2.5 actor0

                    ( _, actor2 ) =
                        Actor.updateMotors 2.5 actor1
                in
                List.map talkingText [ actor0, actor1, actor2 ]
                    |> Expect.equal [ Just "New", Just "New", Nothing ]
        , test "skipLine moves on to the next queued line, at its full time, then ends the talking" <|
            \_ ->
                let
                    actor0 =
                        -- Most of "One"'s time has run out: "Two" still gets all of its own.
                        Actor.make Actor.characterKind 1000 "Hero" |> say Color.white 1 "One" [ "Two" ] |> Actor.updateMotors 2 |> Tuple.second

                    actor1 =
                        skipLine actor0

                    ( _, actor2 ) =
                        Actor.updateMotors 2 actor1
                in
                List.map talkingText [ actor0, actor1, actor2, skipLine actor2 ]
                    |> Expect.equal [ Just "One", Just "Two", Just "Two", Nothing ]
        , test "skipLine on an actor that isn't talking leaves it as it is" <|
            \_ ->
                let
                    hero =
                        Actor.make Actor.characterKind 1000 "Hero"
                in
                skipLine hero
                    |> Expect.equal hero
        , test "walking and talking are tracked independently, and can be active at the same time" <|
            \_ ->
                let
                    actor0 =
                        -- 50 px at 86 px/s: 43 px the first frame, the rest the second.
                        Actor.make Actor.characterKind 1000 "Hero"
                            |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 50 0) Nothing
                            |> say Color.white 1 "Hi" []

                    ( arrived1, actor1 ) =
                        Actor.updateMotors 0.5 actor0

                    ( arrived2, actor2 ) =
                        Actor.updateMotors 0.5 actor1

                    ( arrived3, actor3 ) =
                        -- "Hi" lasts about 2.2 s: this runs its timeout out,
                        -- and the next update ends it.
                        Actor.updateMotors 2.5 actor2

                    ( arrived4, actor4 ) =
                        Actor.updateMotors 0.3 actor3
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
        , test "a line lasts 2.2 s plus 40 ms per character, as measured in DeloresDev" <|
            \_ ->
                [ "", "Hi", String.repeat 40 "x" ]
                    |> List.map Motor.lineDuration
                    |> List.map (\d -> round (d * 1000))
                    |> Expect.equal [ 2200, 2280, 3800 ]
        ]


{-| The line an actor is saying, if any.
-}
talkingText : Actor -> Maybe String
talkingText actor =
    sayLine actor |> Maybe.map .text


{-| The character starts saying `text`, then `queued` (`Motor.say`).
-}
say : Color.Color -> Float -> String -> List String -> Actor -> Actor
say color textSpeed text queued =
    Actor.updateCharacter (Motor.say color textSpeed text queued)


{-| The line the character is saying (`Motor.sayLine`).
-}
sayLine : Actor -> Maybe { text : String, color : Color.Color }
sayLine =
    Actor.character >> Maybe.andThen Motor.sayLine


{-| The character skips to its next line (`Motor.skipLine`).
-}
skipLine : Actor -> Actor
skipLine =
    Actor.updateCharacter Motor.skipLine


{-| Whether the character walks fast (`CharacterData`'s `isFastWalking`).
-}
isFastWalking : Actor -> Bool
isFastWalking =
    Actor.character >> Maybe.map .isFastWalking >> Maybe.withDefault False


{-| `Motor.slide` and `Motor.setOffset`: the offset slides along its curve
over its time, lands exactly on its target, and an instant offset or a
new slide replaces it. They work on the offset and the slide of an
appearance (`Engine.Actor.Appearance`), here on just those two fields.
-}
slideSuite : Test
slideSuite =
    let
        door =
            { offset = vec2 0 0, sliding = Nothing }

        run steps dt slider =
            List.foldl (\_ s -> Motor.updateSliding dt s) slider (List.range 1 steps)
    in
    describe "Engine.Motor (sliding)"
        [ test "halfway through its time, an ease-in slide has gone t⁴ of the way" <|
            \_ ->
                door
                    |> Motor.slide (vec2 -58 0) 1.2 Ease.inQuart
                    |> run 1 0.6
                    |> .offset
                    |> .x
                    |> Expect.within (Expect.Absolute 0.0001) (-58 * 0.5 ^ 4)
        , test "a linear slide goes at an even pace" <|
            \_ ->
                door
                    |> Motor.slide (vec2 40 -20) 2 Ease.linear
                    |> run 1 0.5
                    |> .offset
                    |> Expect.equal (vec2 10 -5)
        , test "it lands exactly on its target, in one long frame or many short ones" <|
            \_ ->
                ( door |> Motor.slide (vec2 -58 0) 1.2 Ease.inQuart |> run 1 5 |> .offset
                , door |> Motor.slide (vec2 -58 0) 1.2 Ease.inQuart |> run 77 (1 / 60) |> .offset
                )
                    |> Expect.equal ( vec2 -58 0, vec2 -58 0 )
        , test "once it has landed, later frames leave the offset alone" <|
            \_ ->
                door
                    |> Motor.slide (vec2 -58 0) 1.2 Ease.inQuart
                    |> run 1 2
                    |> Motor.setOffset (vec2 3 3)
                    |> run 10 0.1
                    |> .offset
                    |> Expect.equal (vec2 3 3)
        , test "it starts from the offset the actor already has" <|
            \_ ->
                door
                    |> Motor.setOffset (vec2 -58 0)
                    |> Motor.slide (vec2 0 0) 1 Ease.linear
                    |> run 1 0.25
                    |> .offset
                    |> Expect.equal (vec2 -43.5 0)
        , test "an instant offset stops a slide under way" <|
            \_ ->
                door
                    |> Motor.slide (vec2 -58 0) 1.2 Ease.linear
                    |> run 1 0.3
                    |> Motor.setOffset (vec2 0 0)
                    |> run 10 0.1
                    |> .offset
                    |> Expect.equal (vec2 0 0)
        , test "a new slide starts from where the one under way had got to" <|
            \_ ->
                door
                    |> Motor.slide (vec2 -40 0) 1 Ease.linear
                    |> run 1 0.5
                    |> Motor.slide (vec2 0 0) 1 Ease.linear
                    |> run 1 0.5
                    |> .offset
                    |> Expect.equal (vec2 -10 0)
        , test "a slide of no time is an instant offset" <|
            \_ ->
                door
                    |> Motor.slide (vec2 -58 0) 0 Ease.inQuart
                    |> .offset
                    |> Expect.equal (vec2 -58 0)
        , test "a slide doesn't stop a walk, nor a walk a slide" <|
            \_ ->
                let
                    actor =
                        Actor.make Actor.characterKind 1000 "Sandy"
                            |> Actor.walkTo Motor.defaultWalkSpeed (vec2 0 0) [] (vec2 100 0) Nothing
                            |> Actor.updateAppearance (Motor.slide (vec2 0 -10) 0.25 Ease.linear)
                            |> Actor.updateMotors 0.25
                            |> Tuple.second
                in
                ( Actor.isWalking actor, Actor.appearance actor |> Maybe.map .offset )
                    |> Expect.equal ( True, Just (vec2 0 -10) )
        ]
