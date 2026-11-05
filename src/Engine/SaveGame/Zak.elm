module Engine.SaveGame.Zak exposing (Data, apply, capture, codec)

{-| A saved game's Zak side: the data the scripts can reach, written as
values, not as a heap, so a save outlives an edit to the scripts
(`design/Save Games.md`).

The walk starts from the roots, in this order: the script tables of the
characters, the objects and the scenes, by name, which the engine holds
(`zakBehavior`); the scripts' globals; and the `_` names each included
file keeps private, by file. From there it goes breadth-first, in sorted
key order. A table or an array is written whole at the first place the
walk reaches it, and everywhere else as a reference to that place
(`{"$ref": path}`, the path in this part of the save). So a table kept in
two places comes back as one table, and a table that holds itself comes
back holding itself. The engine's tables come first, so each is written at
its own root, and a load always fills the very tables the engine holds.

Not saved:

  - functions, which always come from the scripts: a field keeps the
    function the boot gave it. A function in an array is saved as `nil`,
    with a warning, since dropping it would shift the items after it;
  - the fields the engine stamps on its tables (`_id`, `_key`,
    `_scene_id`): the boot stamps them again, and ids shift when a scene
    is added;
  - anything only a closure or a running thread can see.

A table with a field named `$ref` can't be told from a reference, so it
doesn't come back right.

-}

import Array
import Codec exposing (Codec)
import Dict exposing (Dict)
import Engine.Actor as Actor
import Engine.Game exposing (Game)
import Engine.Scene as Scene
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode
import List.Zipper as Zipper
import Set exposing (Set)
import Zak exposing (Value, World)


{-| The fields the engine stamps on its own tables, which the boot stamps
again.
-}
engineFields : Set String
engineFields =
    Set.fromList [ "_id", "_key", "_scene_id" ]


{-| What a walk starts from, by name: the engine's tables (characters,
objects by scene, scenes), the globals, and each file's private names. A
world has values there (`roots`); a save has what was saved from them.
-}
type alias Roots a =
    { characters : Dict String a
    , objects : Dict String (Dict String a)
    , scenes : Dict String a
    , globals : Dict String a
    , files : Dict String (Dict String a)
    }


type alias Data =
    Roots Saved


{-| A saved value: a plain one (nil, a boolean, a number or a string), a
table's fields, an array's items, or a reference to where a table or an
array is written whole.
-}
type Saved
    = Plain Value
    | Fields (Dict String Saved)
    | Items (List Saved)
    | Ref Path


{-| Where something is in the save, from its root: `["globals", "Items",
"glass"]`, `["files", "Inventory.zak", "_inventory", "Delores", 0]`.
-}
type alias Path =
    List Step


type Step
    = Key String
    | Index Int


roots : World Game -> Roots Value
roots world =
    let
        game =
            Zak.game world

        scenes =
            Zipper.toList game.scenes
                |> List.filter (not << Scene.isVoid)

        sceneNames =
            Dict.fromList (List.map (\scene -> ( scene.id, scene.name )) scenes)

        actors =
            Dict.values game.actors

        addObject actor objects =
            case ( actor.sceneId |> Maybe.andThen (\id -> Dict.get id sceneNames), actor.zakBehavior ) of
                ( Just sceneName, Just table ) ->
                    Dict.update sceneName (Maybe.withDefault Dict.empty >> Dict.insert actor.name table >> Just) objects

                _ ->
                    objects
    in
    { characters =
        actors
            |> List.filter (.id >> Actor.isCharacter)
            |> List.filterMap scriptTable
            |> Dict.fromList
    , objects =
        actors
            |> List.filter (\actor -> Actor.isObject actor.id && not actor.temporary)
            |> List.foldl addObject Dict.empty
    , scenes = Dict.fromList (List.filterMap scriptTable scenes)
    , globals = Zak.globals world
    , files = Zak.fileGlobals world
    }


scriptTable : { a | name : String, zakBehavior : Maybe Value } -> Maybe ( String, Value )
scriptTable owner =
    Maybe.map (\table -> ( owner.name, table )) owner.zakBehavior



-- CAPTURE


{-| Everything the scripts can reach in `world`, and a warning for each
function in an array.
-}
capture : World Game -> ( Data, List String )
capture world =
    let
        live =
            roots world

        homes =
            walk world (rootList live) Dict.empty

        saveAll pathOf values =
            Dict.foldr
                (\name value ( saved, warnings ) ->
                    let
                        ( one, oneWarnings ) =
                            save world homes (pathOf name) value
                    in
                    ( Maybe.map (\s -> Dict.insert name s saved) one |> Maybe.withDefault saved
                    , oneWarnings ++ warnings
                    )
                )
                ( Dict.empty, [] )
                values

        saveNested section values =
            Dict.foldr
                (\outer inner ( saved, warnings ) ->
                    let
                        ( one, oneWarnings ) =
                            saveAll (\name -> [ Key section, Key outer, Key name ]) inner
                    in
                    ( Dict.insert outer one saved, oneWarnings ++ warnings )
                )
                ( Dict.empty, [] )
                values

        ( characters, characterWarnings ) =
            saveAll (\name -> [ Key "characters", Key name ]) live.characters

        ( objects, objectWarnings ) =
            saveNested "objects" live.objects

        ( scenes, sceneWarnings ) =
            saveAll (\name -> [ Key "scenes", Key name ]) live.scenes

        ( globals, globalWarnings ) =
            saveAll (\name -> [ Key "globals", Key name ]) live.globals

        ( files, fileWarnings ) =
            saveNested "files" live.files
    in
    ( { characters = characters, objects = objects, scenes = scenes, globals = globals, files = files }
    , characterWarnings ++ objectWarnings ++ sceneWarnings ++ globalWarnings ++ fileWarnings
    )


{-| The roots, in the order the walk starts from them.
-}
rootList : Roots a -> List ( Path, a )
rootList r =
    let
        one section values =
            Dict.toList values
                |> List.map (\( name, value ) -> ( [ Key section, Key name ], value ))

        two section values =
            Dict.toList values
                |> List.concatMap (\( outer, inner ) -> Dict.toList inner |> List.map (\( name, value ) -> ( [ Key section, Key outer, Key name ], value )))
    in
    one "characters" r.characters ++ two "objects" r.objects ++ one "scenes" r.scenes ++ one "globals" r.globals ++ two "files" r.files


{-| Where each table and array is first reached, breadth-first from
`level`, by its `Zak.refId`.
-}
walk : World game -> List ( Path, Value ) -> Dict Int Path -> Dict Int Path
walk world level homes =
    if List.isEmpty level then
        homes

    else
        let
            visit ( path, value ) ( found, next ) =
                case containerId value of
                    Just id ->
                        if Dict.member id found then
                            ( found, next )

                        else
                            ( Dict.insert id path found, List.reverse (children world path value) ++ next )

                    Nothing ->
                        ( found, next )

            ( reached, nextLevel ) =
                List.foldl visit ( homes, [] ) level
        in
        walk world (List.reverse nextLevel) reached


{-| The `Zak.refId` of a table or an array. Functions aren't walked.
-}
containerId : Value -> Maybe Int
containerId value =
    case value of
        Zak.Table _ ->
            Zak.refId value

        Zak.Array _ ->
            Zak.refId value

        _ ->
            Nothing


children : World game -> Path -> Value -> List ( Path, Value )
children world path value =
    case value of
        Zak.Table _ ->
            Zak.fields value world
                |> Maybe.withDefault Dict.empty
                |> Dict.toList
                |> List.filter (\( key, _ ) -> not (Set.member key engineFields))
                |> List.map (\( key, field ) -> ( path ++ [ Key key ], field ))

        Zak.Array _ ->
            Zak.items value world
                |> Maybe.withDefault []
                |> List.indexedMap (\index item -> ( path ++ [ Index index ], item ))

        _ ->
            []


{-| `value`, saved at `path`: whole if `path` is where the walk first
reached it, a reference otherwise. `Nothing` for a function.
-}
save : World game -> Dict Int Path -> Path -> Value -> ( Maybe Saved, List String )
save world homes path value =
    case value of
        Zak.Function _ ->
            ( Nothing, [] )

        Zak.Table _ ->
            whole homes path value <|
                \() ->
                    Zak.fields value world
                        |> Maybe.withDefault Dict.empty
                        |> Dict.filter (\key _ -> not (Set.member key engineFields))
                        |> Dict.foldr
                            (\key field ( saved, warnings ) ->
                                let
                                    ( one, oneWarnings ) =
                                        save world homes (path ++ [ Key key ]) field
                                in
                                ( Maybe.map (\s -> Dict.insert key s saved) one |> Maybe.withDefault saved
                                , oneWarnings ++ warnings
                                )
                            )
                            ( Dict.empty, [] )
                        |> Tuple.mapFirst Fields

        Zak.Array _ ->
            whole homes path value <|
                \() ->
                    Zak.items value world
                        |> Maybe.withDefault []
                        |> List.indexedMap
                            (\index item ->
                                let
                                    itemPath =
                                        path ++ [ Index index ]
                                in
                                case save world homes itemPath item of
                                    ( Just saved, warnings ) ->
                                        ( saved, warnings )

                                    ( Nothing, warnings ) ->
                                        ( Plain Zak.Nil, (pathToString itemPath ++ " is a function, which a save can't keep: it comes back as nil") :: warnings )
                            )
                        |> List.unzip
                        |> Tuple.mapBoth Items List.concat

        _ ->
            ( Just (Plain value), [] )


{-| A table or an array whole, if `path` is where the walk first reached
it, else a reference to where it did.
-}
whole : Dict Int Path -> Path -> Value -> (() -> ( Saved, List String )) -> ( Maybe Saved, List String )
whole homes path value written =
    case containerId value |> Maybe.andThen (\id -> Dict.get id homes) of
        Just home ->
            if home == path then
                Tuple.mapFirst Just (written ())

            else
                ( Just (Ref home), [] )

        Nothing ->
            Tuple.mapFirst Just (written ())


pathToString : Path -> String
pathToString path =
    List.foldl
        (\step written ->
            case step of
                Key key ->
                    if written == "" then
                        key

                    else
                        written ++ "." ++ key

                Index index ->
                    written ++ "[" ++ String.fromInt index ++ "]"
        )
        ""
        path



-- APPLY


{-| A load in progress: the world, the tables and arrays already filled
(by `Zak.refId`), the references left for the second pass (where each one
goes, and what it points at), and the warnings so far, newest first.
-}
type alias Load =
    { world : World Game
    , filled : Set Int
    , references : List ( Path, Slot, Path )
    , warnings : List String
    }


{-| Where a saved value goes: a field of a table, an item of an array, a
global, a file's private name, or an engine table, which a load fills but
can't replace.
-}
type Slot
    = Field Value String
    | Item Value Int
    | Global String
    | FileGlobal String String
    | EngineTable


{-| Lays `data` over `world`, a freshly booted one, and gives back a
warning for each saved value it can't place. An engine table whose
character, object or scene the game no longer has is skipped quietly:
`Engine.SaveGame` already warns about the name.
-}
apply : Data -> World Game -> ( World Game, List String )
apply data world =
    let
        booted =
            roots world

        engine section saved live load =
            Dict.foldl
                (\name one acc ->
                    case Dict.get name live of
                        Just table ->
                            place EngineTable (section ++ [ Key name ]) (Just table) one acc

                        Nothing ->
                            acc
                )
                load
                saved

        objects load =
            Dict.foldl
                (\sceneName saved acc -> engine [ Key "objects", Key sceneName ] saved (Dict.get sceneName booted.objects |> Maybe.withDefault Dict.empty) acc)
                load
                data.objects

        globals load =
            Dict.foldl
                (\name one acc ->
                    if not (Dict.member name booted.globals) && Zak.getGlobal name acc.world /= Nothing then
                        warn ("the save's global " ++ name ++ " is a native now, so it's skipped") acc

                    else
                        place (Global name) [ Key "globals", Key name ] (Dict.get name booted.globals) one acc
                )
                load
                data.globals

        files load =
            Dict.foldl
                (\path names acc ->
                    case Dict.get path booted.files of
                        Just live ->
                            Dict.foldl (\name one acc1 -> place (FileGlobal path name) [ Key "files", Key path, Key name ] (Dict.get name live) one acc1) acc names

                        Nothing ->
                            warn ("the game no longer includes " ++ path ++ ", so its saved names are skipped") acc
                )
                load
                data.files

        filledIn =
            { world = world, filled = Set.empty, references = [], warnings = [] }
                |> engine [ Key "characters" ] data.characters booted.characters
                |> objects
                |> engine [ Key "scenes" ] data.scenes booted.scenes
                |> globals
                |> files

        done =
            resolveReferences filledIn
    in
    ( done.world, List.reverse done.warnings )


{-| The first pass: puts `saved` in `slot`, at `path`, where `current` is
there now. A table is merged into the one there, and an array refilled in
place, unless there's none, or it was already filled from another place:
then a new one takes the slot. A reference waits for the second pass.
-}
place : Slot -> Path -> Maybe Value -> Saved -> Load -> Load
place slot path current saved load =
    case saved of
        Plain value ->
            set slot path value load

        Ref target ->
            { load | references = ( path, slot, target ) :: load.references }

        Fields fields ->
            let
                ( table, withTable ) =
                    reuse isTable (Zak.newTable []) slot path current load
            in
            Dict.foldl
                (\key one acc -> place (Field table key) (path ++ [ Key key ]) (Zak.getField key table acc.world) one acc)
                withTable
                fields

        Items items ->
            let
                ( array, withArray ) =
                    reuse isArray (Zak.newArray []) slot path current load

                old =
                    Zak.items array withArray.world
                        |> Maybe.withDefault []
                        |> Array.fromList

                oldItem index =
                    Array.get index old

                -- Plain values go straight in. A table or an array keeps the
                -- old item for now, to be merged into, and a reference waits.
                firstItems =
                    List.indexedMap
                        (\index one ->
                            case one of
                                Plain value ->
                                    value

                                Ref _ ->
                                    Zak.Nil

                                _ ->
                                    oldItem index |> Maybe.withDefault Zak.Nil
                        )
                        items

                refilled =
                    { withArray | world = Zak.setItems firstItems array withArray.world }
            in
            List.foldl
                (\( index, one ) acc ->
                    case one of
                        Plain _ ->
                            acc

                        _ ->
                            place (Item array index) (path ++ [ Index index ]) (oldItem index) one acc
                )
                refilled
                (List.indexedMap Tuple.pair items)


{-| The table or array `current` holds, if it's the right kind and not
filled already, else a new one, put in `slot`. Either way it's marked as
filled.
-}
reuse : (Value -> Bool) -> (World Game -> ( Value, World Game )) -> Slot -> Path -> Maybe Value -> Load -> ( Value, Load )
reuse isKind make slot path current load =
    let
        mark value acc =
            { acc | filled = containerId value |> Maybe.map (\id -> Set.insert id acc.filled) |> Maybe.withDefault acc.filled }

        isFilled value =
            containerId value |> Maybe.map (\id -> Set.member id load.filled) |> Maybe.withDefault False
    in
    case current of
        Just found ->
            if isKind found && not (isFilled found) then
                ( found, mark found load )

            else
                fresh make slot path mark load

        Nothing ->
            fresh make slot path mark load


fresh : (World Game -> ( Value, World Game )) -> Slot -> Path -> (Value -> Load -> Load) -> Load -> ( Value, Load )
fresh make slot path mark load =
    let
        ( made, world ) =
            make load.world
    in
    ( made, { load | world = world } |> set slot path made |> mark made )


isTable : Value -> Bool
isTable value =
    case value of
        Zak.Table _ ->
            True

        _ ->
            False


isArray : Value -> Bool
isArray value =
    case value of
        Zak.Array _ ->
            True

        _ ->
            False


set : Slot -> Path -> Value -> Load -> Load
set slot path value load =
    case slot of
        Field table key ->
            { load | world = Zak.setField key value table load.world }

        Item array index ->
            let
                items =
                    Zak.items array load.world
                        |> Maybe.withDefault []
                        |> List.indexedMap
                            (\at item ->
                                if at == index then
                                    value

                                else
                                    item
                            )
            in
            { load | world = Zak.setItems items array load.world }

        Global name ->
            { load | world = Zak.setGlobal name value load.world }

        FileGlobal file name ->
            { load | world = Zak.setFileGlobal file name value load.world }

        EngineTable ->
            warn (pathToString path ++ " is a table the engine holds, and the save has something else there, so it's skipped") load


warn : String -> Load -> Load
warn message load =
    { load | warnings = message :: load.warnings }


{-| The second pass: each reference gets whatever its path holds now. A
path only ever goes through what the first pass filled, so the order
doesn't matter.
-}
resolveReferences : Load -> Load
resolveReferences load =
    let
        live =
            roots load.world
    in
    List.foldr
        (\( path, slot, target ) acc ->
            case resolve live acc.world target of
                Just value ->
                    set slot path value acc

                Nothing ->
                    warn (pathToString path ++ " refers to " ++ pathToString target ++ ", which the game doesn't have, so it's skipped") acc
        )
        { load | references = [] }
        load.references


resolve : Roots Value -> World game -> Path -> Maybe Value
resolve live world path =
    let
        follow value steps =
            case steps of
                [] ->
                    Just value

                (Key key) :: rest ->
                    Zak.getField key value world |> Maybe.andThen (\next -> follow next rest)

                (Index index) :: rest ->
                    Zak.items value world
                        |> Maybe.andThen (List.drop index >> List.head)
                        |> Maybe.andThen (\next -> follow next rest)

        from values name rest =
            Dict.get name values |> Maybe.andThen (\value -> follow value rest)

        fromNested values outer name rest =
            Dict.get outer values |> Maybe.andThen (\inner -> from inner name rest)
    in
    case path of
        (Key "characters") :: (Key name) :: rest ->
            from live.characters name rest

        (Key "objects") :: (Key sceneName) :: (Key name) :: rest ->
            fromNested live.objects sceneName name rest

        (Key "scenes") :: (Key name) :: rest ->
            from live.scenes name rest

        (Key "globals") :: (Key name) :: rest ->
            from live.globals name rest

        (Key "files") :: (Key file) :: (Key name) :: rest ->
            fromNested live.files file name rest

        _ ->
            Nothing



-- JSON


codec : Codec Data
codec =
    Codec.object Roots
        |> Codec.field "characters" .characters (Codec.dict savedCodec)
        |> Codec.field "objects" .objects (Codec.dict (Codec.dict savedCodec))
        |> Codec.field "scenes" .scenes (Codec.dict savedCodec)
        |> Codec.field "globals" .globals (Codec.dict savedCodec)
        |> Codec.field "files" .files (Codec.dict (Codec.dict savedCodec))
        |> Codec.buildObject


{-| A plain value as JSON (`nil` as `null`), a table as an object, an
array as an array, a reference as `{"$ref": path}`.
-}
savedCodec : Codec Saved
savedCodec =
    Codec.build encodeSaved decodeSaved


encodeSaved : Saved -> Encode.Value
encodeSaved saved =
    case saved of
        Plain (Zak.Bool bool) ->
            Encode.bool bool

        Plain (Zak.Number number) ->
            Encode.float number

        Plain (Zak.String string) ->
            Encode.string string

        Plain _ ->
            Encode.null

        Fields fields ->
            Encode.dict identity encodeSaved fields

        Items items ->
            Encode.list encodeSaved items

        Ref path ->
            Encode.object [ ( "$ref", Encode.list encodeStep path ) ]


encodeStep : Step -> Encode.Value
encodeStep step =
    case step of
        Key key ->
            Encode.string key

        Index index ->
            Encode.int index


decodeSaved : Decoder Saved
decodeSaved =
    Decode.oneOf
        [ Decode.null (Plain Zak.Nil)
        , Decode.map (Plain << Zak.Bool) Decode.bool
        , Decode.map (Plain << Zak.Number) Decode.float
        , Decode.map (Plain << Zak.String) Decode.string
        , Decode.map Items (Decode.list (Decode.lazy (\_ -> decodeSaved)))
        , Decode.map Ref (Decode.field "$ref" (Decode.list stepDecoder))
        , Decode.map Fields (Decode.dict (Decode.lazy (\_ -> decodeSaved)))
        ]


stepDecoder : Decoder Step
stepDecoder =
    Decode.oneOf
        [ Decode.map Key Decode.string
        , Decode.map Index Decode.int
        ]
