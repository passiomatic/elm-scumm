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
order), its main script, and the files that script includes. Its scenes
are the Diner, whose `door` is its one object, and the Notebook, a
close-up; entering or leaving either is noted in `_events`, which a save
doesn't keep.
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
        [ "let Delores = { mood = \"calm\", hat = \"red\", pocket = nil, greet = function(): return \"booted\" end }"
        , "let Dave = {}"
        , "let _events = []"
        , "let Diner = {"
        , "    door = { opened = false, look = function(): return \"a door\" end },"
        , "    burnt_look = function(): return \"burnt\" end,"
        , "    enter = function(self, door):"
        , "        Array.push(_events, \"Diner.enter\")"
        , "        return nil"
        , "    end,"
        , "    exit = function(self):"
        , "        Array.push(_events, \"Diner.exit\")"
        , "        return nil"
        , "    end"
        , "}"
        , "let Notebook = {"
        , "    enter = function(self, door):"
        , "        Array.push(_events, \"Notebook.enter\")"
        , "        return nil"
        , "    end"
        , "}"
        , "let Items = {"
        , "    glass = { name = \"glass\", _key = \"glass\" },"
        , "    photo = { photo_of = \"nothing\", look = function(): return \"booted look\" end }"
        , "}"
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
            Game.init (Zipper.fromCons Scene.void [ dinerScene, notebookScene ]) (Camera.init { pixelScale = 4, size = vec2 320 180 }) Dict.empty Dict.empty

        actors =
            List.indexedMap (\index name -> Actor.make Actor.Character (1000 + index) name) characters
                ++ [ Actor.make (Actor.Object { temporary = False }) 3000 "door" |> Actor.setScene 1 ]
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


notebookScene : Scene
notebookScene =
    let
        made =
            Scene.make "Notebook"
    in
    { made | id = 2, isCloseUp = True }


bindTables : World Game -> World Game
bindTables world =
    let
        game =
            Zak.game world

        tableOf actor =
            if Actor.isCharacter actor then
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
            Zipper.map
                (\scene ->
                    case Zak.getGlobal scene.name world of
                        Just ((Table _) as table) ->
                            Scene.setZakBehavior table scene

                        _ ->
                            scene
                )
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


{-| Delores, selected, standing in the Diner at (100, 50), with the scene
`onScreen` on screen: where `boot` leaves things is the void, as the real
boot does before `new_game()`.
-}
deloresInTheDiner : String -> Game -> Game
deloresInTheDiner onScreen game =
    { game
        | actors = Dict.update 1000 (Maybe.map (Actor.setScene 1 >> Actor.setPosition (vec2 100 50))) game.actors
        , currentActorId = Just 1000
        , scenes = Zipper.findFirst (\scene -> scene.name == onScreen) game.scenes |> Maybe.withDefault game.scenes
    }


{-| The game `move` leaves, saved, written, read back after `edit`, and
loaded into a fresh boot (`SaveGame.load`).
-}
loadAfter : (Game -> Game) -> (String -> String) -> Result String ( World Game, List String )
loadAfter move edit =
    boot scripts
        |> Result.andThen
            (\booted ->
                SaveGame.capture (Time.millisToPosix 0) (Zak.updateGame move booted)
                    |> Tuple.first
                    |> SaveGame.encode
                    |> edit
                    |> SaveGame.decode
                    |> Result.andThen (\decoded -> boot scripts |> Result.map (SaveGame.load decoded))
            )


{-| What the scenes' `enter` and `exit` noted, in order.
-}
events : World Game -> List Value
events world =
    Zak.getGlobal "_events" world
        |> Maybe.andThen (\array -> Zak.items array world)
        |> Maybe.withDefault []


suite : Test
suite =
    describe "Engine.SaveGame"
        [ describe "the scripts' data" scriptsData
        , describe "load" loading
        ]


loading : List Test
loading =
    [ test "the saved scene is entered: its enter runs, and no exit does" <|
        \_ ->
            loadAfter (deloresInTheDiner "Diner") identity
                |> Result.map (\( loaded, warnings ) -> ( (Zipper.current (Zak.game loaded).scenes).name, events loaded, warnings ))
                |> Expect.equal (Ok ( "Diner", [ String "Diner.enter" ], [] ))
    , test "the camera follows the selected actor when she's in the saved scene" <|
        \_ ->
            loadAfter (deloresInTheDiner "Diner") identity
                |> Result.map (\( loaded, _ ) -> (Zak.game loaded).camera)
                |> Expect.equal (Ok (Camera.init dinerScene |> Camera.at (vec2 100 50) |> Camera.follow 1000))
    , test "a close-up she isn't in is entered with the camera at its center, and the player can leave it for her scene" <|
        \_ ->
            loadAfter (deloresInTheDiner "Notebook") identity
                |> Result.map (\( loaded, _ ) -> ( events loaded, (Zak.game loaded).camera == Camera.init notebookScene, Game.canLeaveCloseUp loaded ))
                |> Expect.equal (Ok ( [ String "Notebook.enter" ], True, True ))
    , test "a save whose scene the game no longer has leaves the game in the void, with a warning, and enters nothing" <|
        \_ ->
            loadAfter (deloresInTheDiner "Diner") (String.replace "\"scene\":\"Diner\"" "\"scene\":\"Attic\"")
                |> Result.map (\( loaded, warnings ) -> ( Scene.isVoid (Zipper.current (Zak.game loaded).scenes), events loaded, warnings ))
                |> Expect.equal (Ok ( True, [], [ "Delores is in a scene the game has no more: Attic", "the game has no scene Attic to be in" ] ))
    ]


scriptsData : List Test
scriptsData =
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
    , test "a table's _ fields aren't saved, but _key is: a table made during play keeps it, an engine id and a thread handle don't come back" <|
        \_ ->
            answers "Delores.held = Table.clone(Items.glass)\nDelores.held._id = 3005\nDelores.held._timer = 3\nDelores._blink_thread = 7"
                [ "Delores.held._key", "\"_id\" in Delores.held", "\"_timer\" in Delores.held", "\"_blink_thread\" in Delores" ]
                |> Expect.equal (Ok ( [ String "glass", Bool False, Bool False, Bool False ], [] ))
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
    , test "a function in an array that a field holds too comes back as the boot's" <|
        \_ ->
            answers "handlers = [Items.photo.look, 2]" [ "handlers[0] == Items.photo.look", "handlers[1]" ]
                |> Expect.equal (Ok ( [ Bool True, Number 2 ], [] ))
    , test "a copy of a booted table made during play comes back with the boot's functions, so an edited one reaches it" <|
        \_ ->
            answersIn { scripts | main = String.replace "\"booted look\"" "\"edited look\"" mainScript }
                "pick_up(Table.clone(Items.photo))"
                [ "inventory.Delores[0].look()", "inventory.Delores[0].look == Items.photo.look", "inventory.Delores[0] == Items.photo" ]
                |> Expect.equal (Ok ( [ String "edited look", Bool True, Bool False ], [] ))
    , test "a function is referred to by where the walk first reached it, and not written there" <|
        \_ ->
            boot scripts
                |> Result.andThen (run "pick_up(Table.clone(Items.photo))")
                |> Result.map (SaveGame.capture (Time.millisToPosix 0) >> Tuple.first >> SaveGame.encode)
                |> Result.map
                    (\json ->
                        ( String.contains "\"photo\":{\"photo_of\":\"nothing\"}" json
                        , String.contains "\"inventory\":{\"Delores\":[{\"look\":{\"$function\":[\"globals\",\"Items\",\"photo\",\"look\"]},\"photo_of\":\"nothing\"}]}" json
                        )
                    )
                |> Expect.equal (Ok ( True, True ))
    , test "a field the boot gave a function keeps it, though the walk first reached that function in another field" <|
        \_ ->
            answers "Diner.door.look = Diner.burnt_look" [ "Diner.burnt_look()", "Diner.door.look()" ]
                |> Expect.equal (Ok ( [ String "burnt", String "a door" ], [] ))
    , test "a function first reached where the boot puts something else leaves the boot's functions alone: a copy loses it, with a warning" <|
        \_ ->
            answers "Delores.pocket = Items.photo.look\npick_up(Table.clone(Items.photo))"
                [ "Items.photo.look()", "Delores.pocket", "\"look\" in inventory.Delores[0]" ]
                |> Expect.equal
                    (Ok
                        ( [ String "booted look", Nil, Bool False ]
                        , [ "globals.inventory.Delores[0].look refers to the function at characters.Delores.pocket, which the game doesn't have, so it's skipped" ]
                        )
                    )
    ]
