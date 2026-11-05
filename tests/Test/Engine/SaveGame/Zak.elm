module Test.Engine.SaveGame.Zak exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.Actor as Actor exposing (Actor)
import Engine.Camera as Camera
import Engine.Game as Game exposing (Game)
import Engine.SaveGame as SaveGame
import Engine.Scene as Scene exposing (Scene)
import Expect
import List.Zipper as Zipper
import Test exposing (Test, describe, test)
import Time
import Zak exposing (Value(..), World)


{-| What a test game boots from: its characters (ids from 1000, in this
order), its main script, and the files that script includes. The Diner's
`door` is its one object.
-}
type alias Scripts =
    { characters : List String
    , main : String
    , files : List ( String, String )
    }


scripts : Scripts
scripts =
    { characters = [ "Delores", "Dave" ]
    , main = mainScript
    , files = [ ( "Inventory.zak", inventoryScript ) ]
    }


mainScript : String
mainScript =
    String.join "\n"
        [ "let Delores = { mood = \"calm\", hat = \"red\", greet = function(): return \"booted\" end }"
        , "let Dave = {}"
        , "let Diner = { door = { opened = false } }"
        , "let Items = { glass = { name = \"glass\", _key = \"glass\" } }"
        , "let score = 0"
        , "let _secret = 1"
        , "let Alias = nil"
        , "let ring = nil"
        , "let a = {}"
        , "let b = a"
        , "let numbers = [1, 2]"
        , "let keep_numbers = function():"
        , "    let held = numbers"
        , "    return function(): return held end"
        , "end"
        , "let held_numbers = keep_numbers()"
        , "let handlers = []"
        , "include(\"Inventory.zak\")"
        ]


{-| A file that keeps its inventory public, and a count of its own
private.
-}
inventoryScript : String
inventoryScript =
    String.join "\n"
        [ "let inventory = { Delores = [] }"
        , "let _picked = 0"
        , "let pick_up = function(item):"
        , "    Array.push(inventory.Delores, item)"
        , "    _picked = _picked + 1"
        , "end"
        , "let holds = function(item): return Array.contains(inventory.Delores, item) end"
        , "let picked = function(): return _picked end"
        ]


{-| `scripts` run into a fresh game. Then, as the engine does, each
character, the door and the Diner get the script table of their name,
and the actors' tables get their `_id` and `_key`.
-}
boot : Scripts -> Result String (World Game)
boot { characters, main, files } =
    let
        game =
            Game.init (Zipper.fromCons Scene.void [ dinerScene ]) (Camera.init { pixelScale = 4, size = vec2 320 180 }) Dict.empty Dict.empty

        actors =
            List.indexedMap (\index name -> Actor.make (1000 + index) name) characters
                ++ [ Actor.make 3000 "door" |> Actor.setScene 1 ]
    in
    Zak.init { game | actors = Dict.fromList (List.map (\actor -> ( actor.id, actor )) actors) }
        [ ( "include", Zak.nativeInclude (\path -> Dict.get path (Dict.fromList files)) ) ]
        |> run main
        |> Result.map bindTables


dinerScene : Scene
dinerScene =
    let
        made =
            Scene.make "Diner"
    in
    { made | id = 1 }


bindTables : World Game -> World Game
bindTables world =
    let
        game =
            Zak.game world

        tableOf actor =
            if Actor.isCharacter actor.id then
                Zak.getGlobal actor.name world

            else
                Zak.getGlobal "Diner" world |> Maybe.andThen (\table -> Zak.getField actor.name table world)

        bind : Actor -> ( Dict.Dict Int Actor, World Game ) -> ( Dict.Dict Int Actor, World Game )
        bind actor ( actors, stamped ) =
            case tableOf actor of
                Just ((Table _) as table) ->
                    ( Dict.insert actor.id (Actor.setZakBehavior table actor) actors
                    , stamped
                        |> Zak.setField "_id" (Number (toFloat actor.id)) table
                        |> Zak.setField "_key" (String actor.name) table
                    )

                _ ->
                    ( actors, stamped )

        ( bound, withIds ) =
            List.foldl bind ( game.actors, world ) (Dict.values game.actors)

        scenes =
            case Zak.getGlobal "Diner" world of
                Just table ->
                    Zipper.map
                        (\scene ->
                            if scene.name == "Diner" then
                                Scene.setZakBehavior table scene

                            else
                                scene
                        )
                        game.scenes

                Nothing ->
                    game.scenes
    in
    Zak.updateGame (\_ -> { game | actors = bound, scenes = scenes }) withIds


run : String -> World Game -> Result String (World Game)
run source world =
    Zak.run source world
        |> Result.map Tuple.second
        |> Result.mapError (Zak.errorToString source)


ask : World Game -> String -> Result String Value
ask world expression =
    let
        source =
            "return " ++ expression
    in
    Zak.run source world
        |> Result.map Tuple.first
        |> Result.mapError (Zak.errorToString source)


{-| `from` booted and `play` run, then saved, written, read back and laid
over `target` booted afresh: the loaded world, and the warnings from
saving and loading.
-}
reload : Scripts -> String -> Scripts -> Result String ( World Game, List String )
reload from play target =
    boot from
        |> Result.andThen (run play)
        |> Result.andThen
            (\played ->
                let
                    ( saveGame, saveWarnings ) =
                        SaveGame.capture (Time.millisToPosix 0) played
                in
                SaveGame.encode saveGame
                    |> SaveGame.decode
                    |> Result.andThen (\decoded -> boot target |> Result.map (SaveGame.apply decoded))
                    |> Result.map (Tuple.mapSecond ((++) saveWarnings))
            )


{-| What each of `questions` gives once `play` is saved and loaded into
`target`, and the warnings.
-}
answersIn : Scripts -> String -> List String -> Result String ( List Value, List String )
answersIn target play questions =
    reload scripts play target
        |> Result.andThen
            (\( loaded, warnings ) ->
                List.foldr (\question -> Result.map2 (::) (ask loaded question)) (Ok []) questions
                    |> Result.map (\values -> ( values, warnings ))
            )


{-| `answersIn`, loading into the same game.
-}
answers : String -> List String -> Result String ( List Value, List String )
answers =
    answersIn scripts


suite : Test
suite =
    describe "Engine.SaveGame, the scripts' data"
        [ test "what the scripts changed comes back: globals, and the engine's tables" <|
            \_ ->
                answers "Delores.mood = \"happy\"\nDiner.door.opened = true\nscore = 7\npick_up(Items.glass)"
                    [ "Delores.mood", "Diner.door.opened", "score", "holds(Items.glass)" ]
                    |> Expect.equal (Ok ( [ String "happy", Bool True, Number 7, Bool True ], [] ))
        , test "top-level _ names aren't saved: a file's private ones and the main script's keep what the boot gave them" <|
            \_ ->
                answers "pick_up(Items.glass)\n_secret = 2" [ "picked()", "_secret" ]
                    |> Expect.equal (Ok ( [ Number 0, Number 1 ], [] ))
        , test "a table kept in two places comes back as one: the inventory still holds Items.glass" <|
            \_ ->
                answers "pick_up(Items.glass)" [ "holds(Items.glass)" ]
                    |> Expect.equal (Ok ( [ Bool True ], [] ))
        , test "a table kept in two places is written once, and referred to by its path" <|
            \_ ->
                boot scripts
                    |> Result.andThen (run "pick_up(Items.glass)")
                    |> Result.map (SaveGame.capture (Time.millisToPosix 0) >> Tuple.first >> SaveGame.encode)
                    |> Result.map (String.contains "\"inventory\":{\"Delores\":[{\"$ref\":[\"globals\",\"Items\",\"glass\"]}]}")
                    |> Expect.equal (Ok True)
        , test "a table that holds itself comes back holding itself" <|
            \_ ->
                answers "ring = {}\nring.self = ring" [ "ring.self == ring" ]
                    |> Expect.equal (Ok ( [ Bool True ], [] ))
        , test "a function a script set comes back as the one the boot gave" <|
            \_ ->
                answers "Delores.greet = function(): return \"played\" end" [ "Delores.greet()" ]
                    |> Expect.equal (Ok ( [ String "booted" ], [] ))
        , test "the engine's tables are filled in place, even when a global that sorts first holds one" <|
            \_ ->
                reload scripts "Alias = Delores\nDelores.mood = \"happy\"" scripts
                    |> Result.map
                        (\( loaded, warnings ) ->
                            ( (Dict.get 1000 (Zak.game loaded).actors |> Maybe.andThen .zakBehavior) == Zak.getGlobal "Alias" loaded
                            , List.map (ask loaded) [ "Alias == Delores", "Delores.mood" ]
                            , warnings
                            )
                        )
                    |> Expect.equal (Ok ( True, [ Ok (Bool True), Ok (String "happy") ], [] ))
        , test "the fields the engine stamps come from the boot, even when the ids shift" <|
            \_ ->
                answersIn { scripts | characters = [ "Ghost", "Delores", "Dave" ] } "" [ "Delores._id" ]
                    |> Expect.equal (Ok ( [ Number 1001 ], [] ))
        , test "a _key a script set comes back, but not an engine id, on a table made during play" <|
            \_ ->
                answers "Delores.held = Table.clone(Items.glass)\nDelores.held._id = 3005" [ "Delores.held._key", "\"_id\" in Delores.held" ]
                    |> Expect.equal (Ok ( [ String "glass", Bool False ], [] ))
        , test "a field the save doesn't have keeps the booted one, and a table the scripts made comes back" <|
            \_ ->
                answersIn { scripts | main = mainScript ++ "\nDelores.badge = \"new\"" }
                    "Delores.notebook = { page = 3 }"
                    [ "Delores.badge", "Delores.notebook.page" ]
                    |> Expect.equal (Ok ( [ String "new", Number 3 ], [] ))
        , test "two names that share a table at boot, and not when saved, come back as two tables" <|
            \_ ->
                answers "b = { n = 2 }\na.m = 1" [ "a == b", "b.n", "\"n\" in a", "a.m" ]
                    |> Expect.equal (Ok ( [ Bool False, Number 2, Bool False, Number 1 ], [] ))
        , test "an array is refilled in place, so a closure holding it sees the saved items" <|
            \_ ->
                answers "Array.push(numbers, 3)" [ "held_numbers() == numbers", "Array.length(held_numbers())" ]
                    |> Expect.equal (Ok ( [ Bool True, Number 3 ], [] ))
        , test "a field set to nil comes back nil, not as the booted value" <|
            \_ ->
                answers "Delores.hat = nil" [ "Delores.hat", "\"hat\" in Delores" ]
                    |> Expect.equal (Ok ( [ Nil, Bool True ], [] ))
        , test "a function in an array comes back as nil, with a warning" <|
            \_ ->
                answers "handlers = [function(): return 1 end, 2]" [ "handlers[0]", "handlers[1]" ]
                    |> Expect.equal (Ok ( [ Nil, Number 2 ], [ "globals.handlers[0] is a function, which a save can't keep: it comes back as nil" ] ))
        ]
