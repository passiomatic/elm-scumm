module Test.Engine.Game exposing (suite)

{-| The frame (`Game.step`): how long it lasts, and the order its parts
run in where the scripts can tell. And the player's input
(`Game.click`, `Game.walkPlayerTo`, ...): what each one runs, as whose
action, and that it does nothing while input is off.
-}

import AltMath.Vector2 exposing (vec2)
import Engine.Actor as Actor
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Thread as ThreadNatives
import Expect
import List.Zipper as Zipper
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (lines)
import Time
import Zak exposing (Value, World)


{-| Hero, the first character (id 1000), selected and standing at
(100, 100) in the scene on screen, after `source` has run, which can use
`Hero`.
-}
withHero : String -> World Game
withHero source =
    let
        defined =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ ThreadNatives.natives)
                |> run "Actor.define(\"Hero\", {})\nActor.select(Hero)"

        sceneId =
            (Zipper.current (Zak.game defined).scenes).id
    in
    defined
        |> Zak.updateGame (Game.updateActor 1000 (Actor.setScene sceneId >> Actor.setPosition (vec2 100 100)))
        |> run source


run : String -> World Game -> World Game
run source world =
    case Zak.run source world of
        Ok ( _, ran ) ->
            ran

        Err error ->
            Debug.todo (Zak.errorToString source error)


global : String -> World Game -> Value
global name world =
    case Zak.getGlobal name world of
        Just value ->
            value

        Nothing ->
            Debug.todo ("no global " ++ name)


isWalking : World Game -> Bool
isWalking world =
    Game.findActor 1000 (Zak.game world) |> Maybe.map Actor.isWalking |> Maybe.withDefault False


{-| Whether Hero has an action under way: a thread the player's input
started that hasn't ended.
-}
isActing : World Game -> Bool
isActing =
    Zak.hasThreads (Actor.actionThreadsOwner 1000)


suite : Test
suite =
    describe "Engine.Game"
        [ stepSuite
        , inputSuite
        ]



-- THE FRAME


{-| Hero saying "Here." on every arrival (`Game.on_actor_arrived`), sent
walking `distance` pixels to the right.
-}
walking : Float -> World Game
walking distance =
    withHero
        ("""
Game.on_actor_arrived = fn(actor):
    Actor.say_line(actor, "Here.")
end
"""
            ++ "Actor.walk_to(Hero, { x = "
            ++ String.fromFloat (100 + distance)
            ++ ", y = 100 })"
        )


{-| One frame starting `millis` after the game's clock started (its
`lastFrameTime` is 0).
-}
stepAt : Int -> World Game -> World Game
stepAt millis world =
    Game.step (Time.millisToPosix millis) world |> Tuple.second


stepSuite : Test
stepSuite =
    describe "Game.step"
        [ test "a frame lasts at most 1/15 s, however long the game was away" <|
            \_ ->
                walking 0
                    |> stepAt 10000
                    |> Zak.game
                    |> .gameTime
                    |> Expect.within (Expect.Absolute 1.0e-9) (1 / 15)
        , test "a walk that ends runs Game.on_actor_arrived on that same frame" <|
            \_ ->
                walking 3
                    |> stepAt 50
                    |> (\world -> ( isWalking world, lines world ))
                    |> Expect.equal ( False, [ ( 1000, "Here." ) ] )
        , test "a walk still under way hasn't arrived" <|
            \_ ->
                walking 20
                    |> stepAt 50
                    |> (\world -> ( isWalking world, lines world ))
                    |> Expect.equal ( True, [] )
        ]



-- THE PLAYER'S INPUT


{-| Hero, with the game's input handlers: a click says "Clicked." and
then waits, so its action is still under way; a verb says its name; a
drop says "Dropped.", and `Inventory.on_drag` says a drop does something
only on Hero. `Dime` and `Rock` are two items.
-}
playing : World Game
playing =
    withHero """
Input.on_click = fn(object):
    Actor.say_line(Hero, "Clicked.")
    Thread.wait_for(10)
end
Input.on_verb_chosen = fn(object, verb):
    Actor.say_line(Hero, verb)
end
Inventory.on_drag = fn(item, target):
    if target == Hero:
        return "Give it to Hero"
    end
end
Inventory.on_drop = fn(item, target):
    Actor.say_line(Hero, "Dropped.")
end
let Dime = {}
let Rock = {}
"""


{-| `playing`, with Hero in a scene that isn't on screen: input is off
(`Game.input`).
-}
inputOff : World Game
inputOff =
    let
        game =
            Zak.game playing

        elsewhere =
            Zipper.toList game.scenes
                |> List.map .id
                |> List.filter ((/=) (Zipper.current game.scenes).id)
                |> List.head
                |> Maybe.withDefault 0
    in
    Zak.updateGame (Game.updateActor 1000 (Actor.setScene elsewhere)) playing


inputSuite : Test
inputSuite =
    describe "the player's input"
        [ test "a click runs Input.on_click as the selected actor's action" <|
            \_ ->
                playing
                    |> Game.click (global "Rock" playing)
                    |> (\world -> ( lines world, isActing world ))
                    |> Expect.equal ( [ ( 1000, "Clicked." ) ], True )
        , test "a click on the floor stops the action under way, and walks" <|
            \_ ->
                playing
                    |> Game.click (global "Rock" playing)
                    |> Game.walkPlayerTo (vec2 150 100)
                    |> (\world -> ( isActing world, isWalking world ))
                    |> Expect.equal ( False, True )
        , test "a click on the floor where the actor stands stops its action, with no walk" <|
            \_ ->
                playing
                    |> Game.click (global "Rock" playing)
                    |> Game.walkPlayerTo (vec2 100 100)
                    |> (\world -> ( isActing world, isWalking world ))
                    |> Expect.equal ( False, False )
        , test "a verb chosen runs Input.on_verb_chosen with it" <|
            \_ ->
                playing
                    |> Game.chooseVerb (global "Rock" playing) "verb_look_at"
                    |> lines
                    |> Expect.equal [ ( 1000, "verb_look_at" ) ]
        , test "a drop runs Inventory.on_drop when Inventory.on_drag says what it does" <|
            \_ ->
                playing
                    |> Game.drop (global "Dime" playing) (global "Hero" playing)
                    |> lines
                    |> Expect.equal [ ( 1000, "Dropped." ) ]
        , test "a drop that does nothing runs nothing, and the action under way carries on" <|
            \_ ->
                playing
                    |> Game.click (global "Rock" playing)
                    |> Game.drop (global "Dime" playing) (global "Rock" playing)
                    |> (\world -> ( lines world, isActing world ))
                    |> Expect.equal ( [ ( 1000, "Clicked." ) ], True )
        , test "a drop's label is what Inventory.on_drag says" <|
            \_ ->
                ( Game.dropLabel (global "Dime" playing) (global "Hero" playing) playing |> Tuple.first
                , Game.dropLabel (global "Dime" playing) (global "Rock" playing) playing |> Tuple.first
                )
                    |> Expect.equal ( Just "Give it to Hero", Nothing )
        , test "while input is off, none of the player's actions does anything" <|
            \_ ->
                let
                    rock =
                        global "Rock" inputOff

                    after action =
                        action inputOff |> (\world -> ( lines world, isActing world, isWalking world ))
                in
                [ Game.click rock
                , Game.chooseVerb rock "verb_look_at"
                , Game.drop (global "Dime" inputOff) (global "Hero" inputOff)
                , Game.walkPlayerTo (vec2 150 100)
                , Game.walkPlayerTo (vec2 150 100) >> Game.fastWalk
                ]
                    |> List.map after
                    |> Expect.equal (List.repeat 5 ( [], False, False ))
        , test "a double click makes the walk under way fast" <|
            \_ ->
                playing
                    |> Game.walkPlayerTo (vec2 150 100)
                    |> Game.fastWalk
                    |> stepAt 50
                    |> Zak.game
                    |> Game.findActor 1000
                    |> Maybe.map (\hero -> hero.position.x > 100 + 86 * 0.05 + 1)
                    |> Expect.equal (Just True)
        ]
