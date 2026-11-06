module Engine.SaveGame exposing (SaveGame, apply, capture, decode, encode, load)

{-| A saved game: what scripts change in `Engine.Game.Game` that the boot
doesn't build again, and the data the scripts themselves keep
(`Engine.SaveGame.Zak`), as `design/Save Games.md` describes. `load` lays
it over a freshly booted game and enters the saved scene.

Everything is keyed by name, never by engine id, since ids shift when a
scene is added: a character by its name, an object by its scene's name and
its own, a scene by its name. A save is laid over a freshly booted game
(`apply`), so whatever it doesn't mention keeps what the boot gave it.

Not saved, because the boot or entering the scene builds it again: walks
and slides (`motors`), animation progress, `zOrder`, `zakBehavior`, the
objects scripts made (`Actor.create`), the camera, the triggers, the
effects, the sounds.

-}

import AltMath.Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Color exposing (Color)
import Color.Extra
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId, Place, UsePlace(..))
import Engine.Animation exposing (Costume, Playback(..))
import Engine.Conversation as Conversation exposing (OnceKey)
import Engine.Direction as Direction exposing (Direction)
import Engine.Game as Game exposing (Game)
import Engine.Lighting as Lighting
import Engine.Motor as Motor
import Engine.Rect as Rect exposing (Rect)
import Engine.SaveGame.Zak as SavedZak
import Engine.Scene as Scene exposing (Scene, SceneId)
import Json.Decode as Decode
import List.Zipper as Zipper
import Set exposing (Set)
import Time exposing (Posix)
import Zak exposing (World)


{-| The version of the file this module writes. A save in another one is
refused (`decode`).
-}
format : Int
format =
    1


type SaveGame
    = SaveGame Data


type alias Data =
    { format : Int
    , savedAt : Int
    , gameTime : Float
    , scene : String
    , actor : Maybe String
    , characters : Dict String Character
    , objects : Dict String (Dict String ActorState)
    , scenes : Dict String SceneState
    , onceFlags : Set OnceKey
    , zak : SavedZak.Data
    }


{-| A character also keeps the scene it's in, by name: characters move
between scenes, objects don't.
-}
type alias Character =
    { scene : Maybe String
    , actor : ActorState
    }


{-| An actor's fields that scripts change. `interactive` and `usePlace`
are how a character or an object is clicked (`Actor.Target`), and only
theirs; `usePlace` only when it's `Fixed`: a `Relative` one comes from the
scene's file, so an edit to the file still shows after a load. `hotspot`
is a character's, an object's or a trigger's. `direction`, `facingLock`,
`animationRemap`, `hiddenLayers` and `ignoresWalkboxes` are a
character's own (`Actor.CharacterData`), and only a character's;
`animationRemap` only when it isn't empty.
`costume` is the name of a character's costume file (`Game.costumes`); an
object's costume comes from its scene's file, so it isn't saved.
`visible`, `offset` and `useLighting` are how a drawn actor looks
(`Actor.Appearance`), and only a drawn actor's; `triggerEnabled` is a
trigger's own (`Actor.TriggerData`), and only a trigger's.
-}
type alias ActorState =
    { position : Vec2
    , direction : Maybe Direction
    , facingLock : Maybe Direction
    , animationRemap : Maybe (Dict String String)
    , visible : Maybe Bool
    , interactive : Maybe Bool
    , hotspot : Maybe Rect
    , state : Maybe String
    , costume : Maybe String
    , hiddenLayers : Maybe (Set String)
    , usePlace : Maybe Place
    , offset : Maybe Vec2
    , ignoresWalkboxes : Maybe Bool
    , useLighting : Maybe Bool
    , triggerEnabled : Maybe Bool
    }


{-| A scene's fields that scripts change: the lights by id, on or off.
-}
type alias SceneState =
    { hiddenLayers : Set Int
    , disabledWalkboxes : Set String
    , ambient : Color
    , lights : Dict Int Bool
    }



-- CAPTURE


{-| What `world` holds now, saved at `time`, and a warning for each value
the scripts keep that a save can't (`Engine.SaveGame.Zak`).
-}
capture : Posix -> World Game -> ( SaveGame, List String )
capture time world =
    let
        game =
            Zak.game world

        ( zak, warnings ) =
            SavedZak.capture world

        scenes =
            Zipper.toList game.scenes
                |> List.filter (not << Scene.isVoid)

        sceneNames =
            Dict.fromList (List.map (\scene -> ( scene.id, scene.name )) scenes)

        sceneName actor =
            actor.sceneId |> Maybe.andThen (\id -> Dict.get id sceneNames)

        actors =
            Dict.values game.actors

        addObject actor objects =
            case sceneName actor of
                Just name ->
                    Dict.update name (Maybe.withDefault Dict.empty >> Dict.insert actor.name (actorState game.costumes actor) >> Just) objects

                Nothing ->
                    objects
    in
    ( SaveGame
        { format = format
        , savedAt = Time.posixToMillis time
        , gameTime = game.gameTime
        , scene = (Zipper.current game.scenes).name
        , actor = game.currentActorId |> Maybe.andThen (\id -> Dict.get id game.actors) |> Maybe.map .name
        , characters =
            actors
                |> List.filter Actor.isCharacter
                |> List.map (\actor -> ( actor.name, { scene = sceneName actor, actor = actorState game.costumes actor } ))
                |> Dict.fromList
        , objects =
            actors
                |> List.filter (\actor -> not (Actor.isCharacter actor || Actor.isTemporary actor))
                |> List.foldl addObject Dict.empty
        , scenes = Dict.fromList (List.map (\scene -> ( scene.name, sceneState scene )) scenes)
        , onceFlags = Conversation.onceFlags game.conversations
        , zak = zak
        }
    , warnings
    )


actorState : Dict String Costume -> Actor -> ActorState
actorState costumes actor =
    { position = actor.position
    , direction = Actor.characterData actor |> Maybe.map .direction
    , facingLock = Actor.characterData actor |> Maybe.andThen .facingLock
    , animationRemap =
        Actor.characterData actor
            |> Maybe.map .animationRemap
            |> Maybe.andThen
                (\remap ->
                    if Dict.isEmpty remap then
                        Nothing

                    else
                        Just remap
                )
    , visible = Actor.appearance actor |> Maybe.map .visible
    , interactive = Actor.target actor |> Maybe.map .interactive
    , hotspot =
        if Actor.isTrigger actor then
            -- Nothing shifts a trigger's zone, as it isn't drawn: where it
            -- is in the scene, less the trigger's position, is the zone.
            Actor.absHotspot actor |> Maybe.map (\zone -> { zone | x = zone.x - actor.position.x, y = zone.y - actor.position.y })

        else
            Actor.target actor |> Maybe.map .hotspot
    , state = Actor.state actor
    , costume = costumeName costumes actor
    , hiddenLayers = Actor.characterData actor |> Maybe.map .hiddenLayers
    , usePlace =
        case Actor.target actor |> Maybe.map .usePlace of
            Just (Fixed place) ->
                Just place

            _ ->
                Nothing
    , offset = Actor.appearance actor |> Maybe.map .offset
    , ignoresWalkboxes = Actor.characterData actor |> Maybe.map .ignoresWalkboxes
    , useLighting = Actor.appearance actor |> Maybe.map .useLighting
    , triggerEnabled =
        if Actor.isTrigger actor then
            Just (Actor.isTriggerEnabled actor)

        else
            Nothing
    }


{-| The name of the costume file a character wears, found among the game's
costumes. `Nothing` for an object, and for a character with no costume.
-}
costumeName : Dict String Costume -> Actor -> Maybe String
costumeName costumes actor =
    case ( Actor.isCharacter actor, Actor.appearance actor ) of
        ( True, Just look ) ->
            costumes
                |> Dict.filter (\_ costume -> costume == look.costume)
                |> Dict.keys
                |> List.head

        _ ->
            Nothing


sceneState : Scene -> SceneState
sceneState scene =
    { hiddenLayers = scene.hiddenLayers
    , disabledWalkboxes = scene.disabledWalkboxes
    , ambient = scene.lighting.ambient
    , lights = Dict.fromList (List.map (\light -> ( light.id, light.on )) scene.lighting.lights)
    }



-- APPLY


{-| Lays `saveGame` over `world`, a freshly booted one, and gives back a
warning for each name the game doesn't have (a character, an object, a
scene, a layer, a walkbox or a light), whose entry is skipped, as TWP
skips them, and for each value of the scripts' that can't be put back
(`Engine.SaveGame.Zak`). The current scene becomes the saved one, but
isn't entered.
-}
apply : SaveGame -> World Game -> ( World Game, List String )
apply (SaveGame data) world =
    let
        ( game, gameWarnings ) =
            applyGame data (Zak.game world)

        ( loaded, zakWarnings ) =
            SavedZak.apply data.zak (Zak.updateGame (\_ -> game) world)
    in
    ( loaded, gameWarnings ++ zakWarnings )


{-| `saveGame` loaded into `world`, which `Engine.Boot.run` booted without
starting a new game: its data laid over the boot (`apply`), then the saved
scene entered (`Engine.Game.enterCurrentScene`), so its `enter` runs and
starts its music and threads again, and the camera finds the selected
actor. The warnings are `apply`'s. A save whose scene the game no longer
has leaves the game in `Scene.void`, where a new game is the way out.
-}
load : SaveGame -> World Game -> ( World Game, List String )
load saveGame world =
    let
        ( applied, warnings ) =
            apply saveGame world
    in
    if Scene.isVoid (Zipper.current (Zak.game applied).scenes) then
        ( applied, warnings )

    else
        ( Game.enterCurrentScene applied, warnings )


applyGame : Data -> Game -> ( Game, List String )
applyGame data game =
    let
        sceneIds =
            Zipper.toList game.scenes
                |> List.map (\scene -> ( scene.name, scene.id ))
                |> Dict.fromList

        characterIds =
            Dict.values game.actors
                |> List.filter Actor.isCharacter
                |> List.map (\actor -> ( actor.name, actor.id ))
                |> Dict.fromList

        ( withScenes, sceneWarnings ) =
            applyScenes data.scenes game

        ( withCharacters, characterWarnings ) =
            Dict.foldl (applyCharacter sceneIds characterIds) ( withScenes, [] ) data.characters

        ( withObjects, objectWarnings ) =
            Dict.foldl (applyObjects sceneIds) ( withCharacters, [] ) data.objects

        ( withSelection, selectionWarnings ) =
            applySelection data characterIds withObjects

        ( conversations, onceWarnings ) =
            Conversation.restoreOnceFlags data.onceFlags withSelection.conversations
    in
    ( { withSelection | gameTime = data.gameTime, conversations = conversations }
    , sceneWarnings ++ List.reverse characterWarnings ++ List.reverse objectWarnings ++ selectionWarnings ++ onceWarnings
    )


applyScenes : Dict String SceneState -> Game -> ( Game, List String )
applyScenes saved game =
    let
        known =
            Set.fromList (List.map .name (Zipper.toList game.scenes))

        unknown =
            Dict.keys saved
                |> List.filter (\name -> not (Set.member name known))
                |> List.map (\name -> "the game has no scene " ++ name)

        results =
            Zipper.toList game.scenes
                |> List.filterMap (\scene -> Dict.get scene.name saved |> Maybe.map (\state -> applySceneState state scene))

        applied =
            Dict.fromList (List.map (\( scene, _ ) -> ( scene.name, scene )) results)
    in
    ( { game | scenes = Zipper.map (\scene -> Dict.get scene.name applied |> Maybe.withDefault scene) game.scenes }
    , unknown ++ List.concatMap Tuple.second results
    )


applySceneState : SceneState -> Scene -> ( Scene, List String )
applySceneState saved scene =
    let
        ( layers, layerWarnings ) =
            keepKnown (\layer -> Scene.layerWarning layer scene) (Set.toList saved.hiddenLayers)

        ( walkboxes, walkboxWarnings ) =
            keepKnown (\name -> Scene.walkboxWarning name scene) (Set.toList saved.disabledWalkboxes)

        lightIds =
            Set.fromList (List.map .id scene.lighting.lights)

        ( lights, lightWarnings ) =
            keepKnown
                (\( id, _ ) ->
                    if Set.member id lightIds then
                        Nothing

                    else
                        Just (scene.name ++ " has no light " ++ String.fromInt id)
                )
                (Dict.toList saved.lights)

        lighting =
            List.foldl (\( id, on ) -> Lighting.enableLight id on) scene.lighting lights
    in
    ( { scene
        | hiddenLayers = Set.fromList layers
        , lighting = { lighting | ambient = saved.ambient }
      }
        |> Scene.rebuildWalkRegions (Set.fromList walkboxes)
    , layerWarnings ++ walkboxWarnings ++ lightWarnings
    )


{-| The items `warning` has nothing to say about, and its warnings for the
others.
-}
keepKnown : (a -> Maybe String) -> List a -> ( List a, List String )
keepKnown warning items =
    List.foldr
        (\item ( kept, warnings ) ->
            case warning item of
                Just message ->
                    ( kept, message :: warnings )

                Nothing ->
                    ( item :: kept, warnings )
        )
        ( [], [] )
        items


applyCharacter : Dict String SceneId -> Dict String ActorId -> String -> Character -> ( Game, List String ) -> ( Game, List String )
applyCharacter sceneIds characterIds name saved ( game, warnings ) =
    case Dict.get name characterIds of
        Just id ->
            let
                ( sceneId, sceneWarnings ) =
                    case saved.scene of
                        Just sceneName ->
                            case Dict.get sceneName sceneIds of
                                Just found ->
                                    ( \_ -> Just found, [] )

                                Nothing ->
                                    ( identity, [ name ++ " is in a scene the game has no more: " ++ sceneName ] )

                        Nothing ->
                            ( \_ -> Nothing, [] )

                costumeWarnings =
                    case saved.actor.costume of
                        Just costume ->
                            if Dict.member costume game.costumes then
                                []

                            else
                                [ name ++ " wears a costume the game has no more: " ++ costume ]

                        Nothing ->
                            []

                update actor =
                    applyActorState game.costumes saved.actor { actor | sceneId = sceneId actor.sceneId }
            in
            ( updateActor id update game, sceneWarnings ++ costumeWarnings ++ warnings )

        Nothing ->
            ( game, ("the game has no character " ++ name) :: warnings )


applyObjects : Dict String SceneId -> String -> Dict String ActorState -> ( Game, List String ) -> ( Game, List String )
applyObjects sceneIds sceneName saved ( game, warnings ) =
    case Dict.get sceneName sceneIds of
        Just sceneId ->
            let
                objectIds =
                    Dict.values game.actors
                        |> List.filter (\actor -> not (Actor.isCharacter actor) && actor.sceneId == Just sceneId)
                        |> List.map (\actor -> ( actor.name, actor.id ))
                        |> Dict.fromList

                applyOne name state ( acc, accWarnings ) =
                    case Dict.get name objectIds of
                        Just id ->
                            ( updateActor id (applyActorState acc.costumes state) acc, accWarnings )

                        Nothing ->
                            ( acc, (sceneName ++ " has no object " ++ name) :: accWarnings )
            in
            Dict.foldl applyOne ( game, warnings ) saved

        Nothing ->
            -- `applyScenes` already warned about the scene.
            ( game, warnings )


{-| The state first, as `Actor.set_state` would set it, then the rest, so
a saved `interactive` wins over what a `"gone"` state turns off.
-}
applyActorState : Dict String Costume -> ActorState -> Actor -> Actor
applyActorState costumes saved actor =
    let
        withState =
            case saved.state of
                Just state ->
                    Actor.setState state Settled actor

                Nothing ->
                    actor

        looks look =
            { look
                | visible = Maybe.withDefault look.visible saved.visible
                , costume = saved.costume |> Maybe.andThen (\name -> Dict.get name costumes) |> Maybe.withDefault look.costume
                , useLighting = Maybe.withDefault look.useLighting saved.useLighting
            }
                |> (saved.offset |> Maybe.map Motor.setOffset |> Maybe.withDefault identity)

        clicked target =
            { target
                | interactive = Maybe.withDefault target.interactive saved.interactive
                , usePlace = Maybe.withDefault target.usePlace (Maybe.map Fixed saved.usePlace)
            }

        own character =
            { character
                | direction = Maybe.withDefault character.direction saved.direction
                , facingLock = saved.facingLock
                , animationRemap = Maybe.withDefault Dict.empty saved.animationRemap
                , hiddenLayers = Maybe.withDefault character.hiddenLayers saved.hiddenLayers
                , ignoresWalkboxes = Maybe.withDefault character.ignoresWalkboxes saved.ignoresWalkboxes
            }
    in
    { withState | position = saved.position }
        |> Actor.updateCharacter own
        |> Actor.updateAppearance looks
        |> Actor.updateTarget clicked
        |> (saved.hotspot |> Maybe.map Actor.setHotspot |> Maybe.withDefault identity)
        |> (saved.triggerEnabled |> Maybe.map Actor.setTriggerEnabled |> Maybe.withDefault identity)


applySelection : Data -> Dict String ActorId -> Game -> ( Game, List String )
applySelection data characterIds game =
    let
        ( scenes, sceneWarnings ) =
            case Zipper.findFirst (\scene -> scene.name == data.scene) game.scenes of
                Just found ->
                    ( found, [] )

                Nothing ->
                    ( game.scenes, [ "the game has no scene " ++ data.scene ++ " to be in" ] )

        ( currentActorId, actorWarnings ) =
            case data.actor of
                Just name ->
                    case Dict.get name characterIds of
                        Just id ->
                            ( Just id, [] )

                        Nothing ->
                            ( game.currentActorId, [ "the game has no character " ++ name ++ " to select" ] )

                Nothing ->
                    ( Nothing, [] )
    in
    ( { game | scenes = scenes, currentActorId = currentActorId }, sceneWarnings ++ actorWarnings )


updateActor : ActorId -> (Actor -> Actor) -> Game -> Game
updateActor id f game =
    { game | actors = Dict.update id (Maybe.map f) game.actors }



-- JSON


encode : SaveGame -> String
encode (SaveGame data) =
    Codec.encodeToString 0 codec data


{-| A save, or why it can't be read: it isn't one, or it's in another
format than this engine writes.
-}
decode : String -> Result String SaveGame
decode json =
    case Decode.decodeString (Decode.field "format" Decode.int) json of
        Ok found ->
            if found == format then
                Codec.decodeString codec json
                    |> Result.map SaveGame
                    |> Result.mapError Decode.errorToString

            else
                Err ("the save is in format " ++ String.fromInt found ++ ", this engine reads format " ++ String.fromInt format)

        Err error ->
            Err (Decode.errorToString error)


{-| `onceFlags` is optional: a save written before yacks were saved has
none.
-}
codec : Codec Data
codec =
    Codec.object
        (\version savedAt gameTime currentScene currentActor characters objects scenes onceFlags zak ->
            { format = version
            , savedAt = savedAt
            , gameTime = gameTime
            , scene = currentScene
            , actor = currentActor
            , characters = characters
            , objects = objects
            , scenes = scenes
            , onceFlags = Maybe.withDefault Set.empty onceFlags
            , zak = zak
            }
        )
        |> Codec.field "format" .format Codec.int
        |> Codec.field "savedAt" .savedAt Codec.int
        |> Codec.field "gameTime" .gameTime Codec.float
        |> Codec.field "scene" .scene Codec.string
        |> Codec.optionalField "actor" .actor Codec.string
        |> Codec.field "characters" .characters (Codec.dict characterCodec)
        |> Codec.field "objects" .objects (Codec.dict (Codec.dict actorStateCodec))
        |> Codec.field "scenes" .scenes (Codec.dict sceneStateCodec)
        |> Codec.optionalField "onceFlags" (.onceFlags >> Just) (Codec.set onceKeyCodec)
        |> Codec.field "zak" .zak SavedZak.codec
        |> Codec.buildObject


{-| A yack's once flag (`Engine.Conversation.OnceKey`), as
`{ "yack", "actor", "label", "position" }`.
-}
onceKeyCodec : Codec OnceKey
onceKeyCodec =
    Codec.object (\yack actor label position -> ( yack, actor, ( label, position ) ))
        |> Codec.field "yack" (\( yack, _, _ ) -> yack) Codec.string
        |> Codec.field "actor" (\( _, actor, _ ) -> actor) Codec.string
        |> Codec.field "label" (\( _, _, ( label, _ ) ) -> label) Codec.string
        |> Codec.field "position" (\( _, _, ( _, position ) ) -> position) Codec.int
        |> Codec.buildObject


characterCodec : Codec Character
characterCodec =
    Codec.object Character
        |> Codec.optionalField "scene" .scene Codec.string
        |> Codec.field "actor" .actor actorStateCodec
        |> Codec.buildObject


actorStateCodec : Codec ActorState
actorStateCodec =
    Codec.object ActorState
        |> Codec.field "position" .position Vector2.codec
        |> Codec.optionalField "direction" .direction Direction.codec
        |> Codec.optionalField "facingLock" .facingLock Direction.codec
        |> Codec.optionalField "animationRemap" .animationRemap (Codec.dict Codec.string)
        |> Codec.optionalField "visible" .visible Codec.bool
        |> Codec.optionalField "interactive" .interactive Codec.bool
        |> Codec.optionalField "hotspot" .hotspot Rect.codec
        |> Codec.optionalField "state" .state Codec.string
        |> Codec.optionalField "costume" .costume Codec.string
        |> Codec.optionalField "hiddenLayers" .hiddenLayers (Codec.set Codec.string)
        |> Codec.optionalField "usePlace" .usePlace placeCodec
        |> Codec.optionalField "offset" .offset Vector2.codec
        |> Codec.optionalField "ignoresWalkboxes" .ignoresWalkboxes Codec.bool
        |> Codec.optionalField "useLighting" .useLighting Codec.bool
        |> Codec.optionalField "triggerEnabled" .triggerEnabled Codec.bool
        |> Codec.buildObject


placeCodec : Codec Place
placeCodec =
    Codec.object Place
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "facing" .facing Direction.codec
        |> Codec.buildObject


sceneStateCodec : Codec SceneState
sceneStateCodec =
    Codec.object SceneState
        |> Codec.field "hiddenLayers" .hiddenLayers (Codec.set Codec.int)
        |> Codec.field "disabledWalkboxes" .disabledWalkboxes (Codec.set Codec.string)
        |> Codec.field "ambient" .ambient Color.Extra.codec
        |> Codec.field "lights" .lights (intKeyed Codec.bool)
        |> Codec.buildObject


{-| A JSON object's keys are strings, so integer keys are written with
`String.fromInt`; one that isn't an integer is dropped.
-}
intKeyed : Codec a -> Codec (Dict Int a)
intKeyed valueCodec =
    Codec.map
        (Dict.foldl (\key value acc -> String.toInt key |> Maybe.map (\id -> Dict.insert id value acc) |> Maybe.withDefault acc) Dict.empty)
        (Dict.foldl (\id value acc -> Dict.insert (String.fromInt id) value acc) Dict.empty)
        (Codec.dict valueCodec)
