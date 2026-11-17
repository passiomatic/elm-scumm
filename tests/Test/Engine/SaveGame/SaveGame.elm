module Test.Engine.SaveGame.SaveGame exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Array
import Color
import Dict
import Engine.Actor as Actor exposing (UsePlace(..))
import Engine.Animation exposing (Costume, Playback(..))
import Engine.Camera as Camera
import Engine.Conversation as Conversation exposing (OnceKey)
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Pathfinding as Pathfinding
import Engine.Rect as Rect
import Engine.SaveGame.SaveGame as SaveGame
import Engine.Scene as Scene exposing (Scene)
import Engine.Yack.Script exposing (Yack)
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Time
import Zak


{-| Delores's costume, and the one she changes into while playing.
-}
deloresCostume : Costume
deloresCostume =
    { sheet = "Delores", animations = [], size = Vector2.zero }


wetCostume : Costume
wetCostume =
    { sheet = "DeloresWet", animations = [], size = Vector2.zero }


{-| A game as the boot leaves it: the Diner (a door, a `star1`, a light
that's off, a named walkbox) and the Street (its own `star1`), Delores
in her costume and Dave in the Diner, Delores selected, and two yacks,
Natalie's and Sandy's, with no once flag set.
-}
booted : Game
booted =
    let
        diner =
            scene 1 "Diner"
                |> (\made ->
                        { made
                            | lighting =
                                { ambient = Color.white
                                , lights =
                                    [ { id = 1
                                      , position = vec2 10 10
                                      , color = Color.white
                                      , innerRadius = 5
                                      , outerRadius = 10
                                      , flicker = Nothing
                                      , clipping = Nothing
                                      , on = False
                                      }
                                    ]
                                }
                            , walkboxes =
                                [ { name = Just "counter", polygon = square 0 0 }
                                , { name = Nothing, polygon = square 100 0 }
                                ]
                        }
                   )
                |> (\made -> { made | walkRegions = Pathfinding.regions made.walkboxes })

        game =
            Game.init (Zipper.fromCons Scene.void [ diner, scene 2 "Street" ])
                (Camera.init { pixelScale = 4, size = vec2 320 180 })
                (Dict.fromList [ ( "Delores", deloresCostume ), ( "DeloresWet", wetCostume ) ])
    in
    { game
        | actors =
            Dict.fromList
                [ ( 1000, Actor.character 1000 "Delores" |> Actor.setCostume deloresCostume |> Actor.setScene 1 )
                , ( 1001, Actor.character 1001 "Dave" |> Actor.setScene 1 )
                , ( 3000, Actor.object 3000 "door" |> Actor.setScene 1 )
                , ( 3001, Actor.object 3001 "star1" |> Actor.setScene 1 )
                , ( 3002, Actor.object 3002 "star1" |> Actor.setScene 2 )
                , ( 3003, Actor.trigger 3003 "alarm" Rect.zero |> Actor.setScene 1 )
                ]
        , currentActorId = Just 1000
        , scenes = Zipper.findFirst (\s -> s.name == "Diner") game.scenes |> Maybe.withDefault game.scenes
        , conversations = Conversation.init (Dict.fromList [ yackNamed "Natalie" [ "main" ], yackNamed "Sandy" [ "water" ] ])
    }


{-| A yack with these labels and no statements: all a once flag's check
looks at.
-}
yackNamed : String -> List String -> ( String, Yack Zak.Value )
yackNamed name labels =
    ( name, { name = name, statements = Array.empty, labels = Dict.fromList (List.map (\label -> ( label, 0 )) labels) } )


{-| The once flags `played` has spent: one before Natalie's first label,
one under it, and one in Sandy's.
-}
spentFlags : List OnceKey
spentFlags =
    [ ( "Natalie", "Delores", ( "", 1 ) )
    , ( "Natalie", "Delores", ( "main", 5 ) )
    , ( "Sandy", "Delores", ( "water", 2 ) )
    ]


scene : Int -> String -> Scene
scene id name =
    let
        made =
            Scene.make name
    in
    { made | id = id }


square : Float -> Float -> List Vec2
square x y =
    [ vec2 x y, vec2 (x + 50) y, vec2 (x + 50) (y + 50), vec2 x (y + 50) ]


{-| `booted`, played for a while: every saved field changed somewhere.
-}
played : Game
played =
    let
        game =
            booted

        actors =
            game.actors
                |> Dict.update 1000
                    (Maybe.map
                        (Actor.setScene 2
                            >> Actor.setPosition (vec2 140 52)
                            >> Actor.setDirection Left
                            >> Actor.setFacingLock (Just Back)
                            >> Actor.setAnimationRemap (Dict.fromList [ ( "walk", "climb_walk" ) ])
                            >> Actor.setCostume wetCostume
                            >> Actor.setLayerVisible "blink" False
                            >> Actor.setOffset (vec2 3 -2)
                            >> Actor.ignoreWalkboxes
                        )
                    )
                |> Dict.update 1001 (Maybe.map (Actor.setUsePlace (Fixed { position = vec2 60 40, facing = Front })))
                |> Dict.update 3000
                    (Maybe.map
                        (Actor.setState "open" Settled
                            >> Actor.setInteractive False
                            >> Actor.setVisible False
                            >> Actor.setHotspot { x = 1, y = 2, width = 30, height = 40 }
                        )
                    )
                |> Dict.update 3002 (Maybe.map (Actor.setState "lit" Settled))
                |> Dict.update 3003 (Maybe.map (Actor.setTriggerEnabled False))

        scenes =
            game.scenes
                |> Scene.setLayerVisible 1 0 False
                |> Scene.enableWalkbox 1 "counter" False
                |> Scene.setAmbientLight 1 (Color.rgb255 161 137 147)
                |> Scene.enableLight 1 1 True
    in
    { game
        | actors = actors
        , scenes = Zipper.findFirst (\s -> s.name == "Street") scenes |> Maybe.withDefault scenes
        , currentActorId = Just 1001
        , gameTime = 42.5
        , conversations = Conversation.restoreOnceFlags (Set.fromList spentFlags) game.conversations |> Tuple.first
    }


{-| The Diner's disabled triggers in `game`, by name.
-}
dinerTriggers : Game -> List String
dinerTriggers game =
    Dict.values game.actors
        |> List.filter
            (\actor ->
                actor.sceneId == Just 1 && Actor.isTrigger actor && not (Actor.isTriggerEnabled actor)
            )
        |> List.map .name


{-| `game` saved, written, read back and laid over `booted`, each in a
world with no scripts.
-}
reload : Game -> Result String ( Game, List String )
reload game =
    SaveGame.capture (Time.millisToPosix 1000) (Zak.init game [])
        |> Tuple.first
        |> SaveGame.encode
        |> SaveGame.decode
        |> Result.map (\saveGame -> applyTo booted saveGame)


applyTo : Game -> SaveGame.SaveGame -> ( Game, List String )
applyTo game saveGame =
    SaveGame.apply saveGame (Zak.init game [])
        |> Tuple.mapFirst Zak.game


{-| The Zak part of a save with nothing in it, for the saves written by
hand below.
-}
noZak : String
noZak =
    """"zak": { "characters": {}, "objects": {}, "scenes": {}, "globals": {} }"""


{-| `SaveGame.captureRequested` on `game`, in a world with no scripts:
whether it captured a save, and whether a save is still asked for.
-}
captureRequestedIn : Game -> ( Bool, Bool )
captureRequestedIn game =
    SaveGame.captureRequested (Zak.init game [])
        |> Tuple.mapBoth ((/=) Nothing) (Zak.game >> .saveRequested)


suite : Test
suite =
    describe "Engine.SaveGame.SaveGame"
        [ describe "captureRequested"
            [ test "with no save asked for, nothing is captured" <|
                \_ ->
                    captureRequestedIn played
                        |> Expect.equal ( False, False )
            , test "a save asked for is captured, and the request cleared" <|
                \_ ->
                    captureRequestedIn { played | saveRequested = True }
                        |> Expect.equal ( True, False )
            , test "before the game is in a scene, the request waits" <|
                \_ ->
                    captureRequestedIn { booted | saveRequested = True, scenes = Zipper.first booted.scenes }
                        |> Expect.equal ( False, True )
            , test "what it captures is the game as it is" <|
                \_ ->
                    SaveGame.captureRequested (Zak.init { played | saveRequested = True } [])
                        |> Tuple.first
                        |> Maybe.map (Tuple.first >> SaveGame.encode >> SaveGame.decode >> Result.map (applyTo booted >> Tuple.first >> .gameTime))
                        |> Expect.equal (Just (Ok played.gameTime))
            ]
        , test "a played game comes back exactly, with no warnings" <|
            \_ ->
                reload played |> Expect.equal (Ok ( played, [] ))
        , test "an object named the same in two scenes comes back in the right one" <|
            \_ ->
                reload played
                    |> Result.map (\( game, _ ) -> ( Dict.get 3001 game.actors |> Maybe.andThen Actor.state, Dict.get 3002 game.actors |> Maybe.andThen Actor.state ))
                    |> Expect.equal (Ok ( Nothing, Just "lit" ))
        , test "a gone object made interactive again comes back interactive" <|
            \_ ->
                let
                    game =
                        { booted | actors = Dict.update 3000 (Maybe.map (Actor.setState "gone" Settled >> Actor.setInteractive True)) booted.actors }
                in
                reload game
                    |> Result.map (\( loaded, _ ) -> Dict.get 3000 loaded.actors |> Maybe.map (\door -> ( Actor.state door, Actor.isInteractive door )))
                    |> Expect.equal (Ok (Just ( Just "gone", True )))
        , test "disabled walkboxes rebuild the walk regions" <|
            \_ ->
                let
                    regions game =
                        game.scenes |> Zipper.toList |> List.filter (\s -> s.name == "Diner") |> List.map .walkRegions
                in
                reload played
                    |> Result.map (\( game, _ ) -> ( regions game == regions played, regions game == regions booted ))
                    |> Expect.equal (Ok ( True, False ))
        , test "what the game no longer has is warned about and skipped, the rest still comes back" <|
            \_ ->
                let
                    withExtras =
                        { played
                            | actors =
                                played.actors
                                    |> Dict.insert 1002 (Actor.character 1002 "Ghost" |> Actor.setScene 3)
                                    |> Dict.insert 3004 (Actor.object 3004 "ghostObject" |> Actor.setScene 1)
                            , scenes =
                                played.scenes
                                    |> Zipper.map
                                        (\s ->
                                            if s.name == "Diner" then
                                                { s
                                                    | hiddenLayers = Set.insert 7 s.hiddenLayers
                                                    , lighting = { ambient = s.lighting.ambient, lights = s.lighting.lights ++ List.map (\light -> { light | id = 9 }) s.lighting.lights }
                                                }

                                            else
                                                s
                                        )
                                    |> Zipper.mapAfter (\after -> after ++ [ scene 3 "Attic" ])
                        }
                in
                reload withExtras
                    |> Result.map
                        (\( game, warnings ) ->
                            ( warnings
                            , Dict.get 1000 game.actors |> Maybe.map .position
                            )
                        )
                    |> Expect.equal
                        (Ok
                            ( [ "the game has no scene Attic"
                              , "Diner has no layer 7 (its layers: 0)"
                              , "Diner has no light 9"
                              , "the game has no character Ghost"
                              , "Diner has no object ghostObject"
                              ]
                            , Just (vec2 140 52)
                            )
                        )
        , test "a once flag of a yack or a label the game no longer has is dropped, with a warning, and the others come back" <|
            \_ ->
                let
                    withMoreYacks =
                        { played
                            | conversations =
                                Conversation.init (Dict.fromList [ yackNamed "Natalie" [ "main" ], yackNamed "Sandy" [ "water", "gone" ], yackNamed "Willie" [ "main" ] ])
                                    |> Conversation.restoreOnceFlags (Set.fromList (spentFlags ++ [ ( "Sandy", "Delores", ( "gone", 2 ) ), ( "Willie", "Delores", ( "main", 1 ) ) ]))
                                    |> Tuple.first
                        }
                in
                reload withMoreYacks
                    |> Result.map (\( game, warnings ) -> ( Conversation.onceFlags game.conversations, warnings ))
                    |> Expect.equal (Ok ( Set.fromList spentFlags, [ "Sandy has no label gone", "the game has no yack Willie" ] ))
        , test "an object a script made isn't saved, so loading doesn't look for it" <|
            \_ ->
                let
                    withSpeck =
                        { booted | actors = Dict.insert 3003 (Actor.temporaryObject 3003 "speck" 1 "Inventory" "speck_of_dust_room") booted.actors }
                in
                reload withSpeck
                    |> Result.map Tuple.second
                    |> Expect.equal (Ok [])
        , test "a costume the game no longer has is warned about, and the character keeps the booted one" <|
            \_ ->
                SaveGame.decode
                    ("""{
                        "format": 1, "savedAt": 0, "gameTime": 1, "scene": "Diner",
                        "characters": {
                            "Delores": { "scene": "Diner", "actor": {
                                "position": {"x": 5, "y": 6}, "direction": "Front", "visible": true, "interactive": true,
                                "hotspot": {"x": 0, "y": 0, "width": 0, "height": 0}, "hiddenLayers": [], "costume": "DeloresMuddy",
                                "offset": {"x": 0, "y": 0}, "ignoresWalkboxes": false, "useLighting": true
                            } }
                        },
                        "objects": {}, "scenes": {},
                    """
                        ++ noZak
                        ++ "}"
                    )
                    |> Result.map (applyTo booted)
                    |> Result.map (\( game, warnings ) -> ( Dict.get 1000 game.actors |> Maybe.andThen Actor.sheet, warnings ))
                    |> Expect.equal (Ok ( Just deloresCostume.sheet, [ "Delores wears a costume the game has no more: DeloresMuddy" ] ))
        , test "a save in another format is refused" <|
            \_ ->
                SaveGame.decode """{"format": 2}"""
                    |> Result.map (\_ -> ())
                    |> Expect.equal (Err "the save is in format 2, this engine reads format 1")
        , test "something that isn't a save is refused" <|
            \_ ->
                SaveGame.decode "not json"
                    |> Result.map (\_ -> ())
                    |> Expect.err
        , test "a disabled trigger comes back disabled" <|
            \_ ->
                reload played
                    |> Result.map (\( game, _ ) -> dinerTriggers game)
                    |> Expect.equal (Ok [ "alarm" ])
        , test "a save that disabled triggers on its scenes, as they were saved once, reads, and its triggers are enabled" <|
            \_ ->
                SaveGame.capture (Time.millisToPosix 1000) (Zak.init played [])
                    |> Tuple.first
                    |> SaveGame.encode
                    |> String.replace ",\"triggerEnabled\":false" ""
                    |> String.replace "\"disabledWalkboxes\":[\"counter\"]" "\"disabledWalkboxes\":[\"counter\"],\"disabledTriggers\":[\"alarm\"]"
                    |> SaveGame.decode
                    |> Result.map (applyTo booted)
                    |> Result.map (\( game, warnings ) -> ( dinerTriggers game, warnings ))
                    |> Expect.equal (Ok ( [], [] ))
        , test "a save without the optional fields reads, and what it doesn't mention keeps the booted state" <|
            \_ ->
                SaveGame.decode
                    ("""{
                        "format": 1, "savedAt": 0, "gameTime": 1, "scene": "Diner",
                        "characters": {
                            "Delores": { "actor": {
                                "position": {"x": 5, "y": 6}, "direction": "Front", "visible": true, "interactive": true,
                                "hotspot": {"x": 0, "y": 0, "width": 0, "height": 0}, "hiddenLayers": [],
                                "offset": {"x": 0, "y": 0}, "ignoresWalkboxes": false, "useLighting": true
                            } }
                        },
                        "objects": {}, "scenes": {},
                    """
                        ++ noZak
                        ++ "}"
                    )
                    |> Result.map (applyTo played)
                    |> Result.map
                        (\( game, warnings ) ->
                            ( Dict.get 1000 game.actors |> Maybe.map (\delores -> ( delores.position, delores.sceneId, Actor.sheet delores ))
                            , ( Dict.get 3000 game.actors |> Maybe.andThen Actor.state, game.currentActorId )
                            , warnings
                            )
                        )
                    |> Expect.equal (Ok ( Just ( vec2 5 6, Nothing, Just wetCostume.sheet ), ( Just "open", Nothing ), [] ))
        ]
