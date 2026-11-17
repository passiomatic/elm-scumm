module Engine.SaveGame.Zak exposing (Data, apply, capture, codec)

{-| A saved game's Zak side: the data the scripts can reach, written as
values, not as a heap, so a save outlives an edit to the scripts
(`design/Save Games.md`).

The walk starts from the roots, in this order: the script tables of the
characters, the objects and the scenes, by name, which the engine holds
(`zakBehavior`); then the scripts' globals. From there it goes
breadth-first, in sorted key order. A table or an array is written whole at the first place the
walk reaches it, and everywhere else as a reference to that place
(`{"$ref": path}`, the path in this part of the save). So a table kept in
two places comes back as one table, and a table that holds itself comes
back holding itself. The engine's tables come first, so each is written at
its own root, and a load always fills the very tables the engine holds.

A function always comes from the scripts, so it's never written. Where the
walk first reaches it in a field or a global, the boot puts it again;
everywhere else it's a reference to that place (`{"$function": path}`).
So a copy of a booted table made during play (`Table.clone(Items.photo)`)
comes back with the boot's functions. A reference only fills a place with
no function in it, and only with a function: a field keeps the function
the boot gave it, even one a script changed during play.

Not saved:

  - top-level `_` names: in an included file they're private to it, its
    own working state, so a file can rename or rework them without
    breaking saves. What a game must keep goes in a public name;
  - a function where the walk first reaches it, which the boot puts
    there again, so one that only tables made during play hold is lost.
    One that only arrays hold is saved as `nil`, with a warning, since
    dropping it would shift the items after it;
  - a table's `_` fields, but `_key` (`savedField`): a table's own
    working state, such as a thread or a sound handle, which means nothing
    after a load, and the engine's ids (`_id`, `_scene_id`), which the
    boot stamps again on its own tables;
  - anything only a closure or a running thread can see.

A table with a field named `$ref` or `$function` can't be told from a
reference, so it doesn't come back right.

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


{-| Whether a table's field `key` is saved: not a `_` one, but `_key`.
A `_` field is the table's own working state (`_blink_thread`,
`_radio_sid`, `_next_action`), as a top-level `_` name is a file's, or an
engine id (`_id`, `_scene_id`), which the boot stamps again and which
shifts when a scene is added. A table that comes from the boot keeps its
booted ones. `_key` is a name, which scripts set on tables of their own
too (`Inventory.define`) and `Table.clone` copies: a photo taken during
play needs it.
-}
savedField : String -> Bool
savedField key =
    not (String.startsWith "_" key) || key == "_key"


{-| What a walk starts from, by name: the engine's tables (characters,
objects by scene, scenes) and the globals. A world has values there
(`roots`); a save has what was saved from them.
-}
type alias Roots a =
    { characters : Dict String a
    , objects : Dict String (Dict String a)
    , scenes : Dict String a
    , globals : Dict String a
    }


type alias Data =
    Roots Saved


{-| A saved value: a plain one (nil, a boolean, a number or a string), a
table's fields, an array's items, a reference to where a table or an array
is written whole, or a reference to where the walk first reached a
function. A load puts the two references back differently, so they're
told apart.
-}
type Saved
    = Plain Value
    | Fields (Dict String Saved)
    | Items (List Saved)
    | Ref Path
    | FunctionRef Path


{-| Where something is in the save, from its root: `["globals", "Items",
"glass"]`, `["globals", "inventory", "Delores", 0]`.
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
            |> List.filter Actor.isCharacter
            |> List.filterMap scriptTable
            |> Dict.fromList
    , objects =
        actors
            |> List.filter (\actor -> not (Actor.isCharacter actor || Actor.isTemporary actor))
            |> List.foldl addObject Dict.empty
    , scenes = Dict.fromList (List.filterMap scriptTable scenes)
    , globals = Dict.filter (\name _ -> not (String.startsWith "_" name)) (Zak.globals world)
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
    in
    ( { characters = characters, objects = objects, scenes = scenes, globals = globals }
    , characterWarnings ++ objectWarnings ++ sceneWarnings ++ globalWarnings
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
    one "characters" r.characters ++ two "objects" r.objects ++ one "scenes" r.scenes ++ one "globals" r.globals


{-| Where each table, array and function is first reached, breadth-first
from `level`, by its `Zak.refId`. A function has nothing to walk into, and
an array item isn't a place for one: it's saved as nil there.
-}
walk : World game -> List ( Path, Value ) -> Dict Int Path -> Dict Int Path
walk world level homes =
    if List.isEmpty level then
        homes

    else
        let
            visit ( path, value ) ( found, next ) =
                case Zak.refId value of
                    Just id ->
                        if Dict.member id found || (isFunction value && isItem path) then
                            ( found, next )

                        else
                            ( Dict.insert id path found, List.reverse (children world path value) ++ next )

                    Nothing ->
                        ( found, next )

            ( reached, nextLevel ) =
                List.foldl visit ( homes, [] ) level
        in
        walk world (List.reverse nextLevel) reached


isItem : Path -> Bool
isItem path =
    case List.reverse path of
        (Index _) :: _ ->
            True

        _ ->
            False


children : World game -> Path -> Value -> List ( Path, Value )
children world path value =
    case value of
        Zak.Table _ ->
            Zak.fields value world
                |> Maybe.withDefault Dict.empty
                |> Dict.toList
                |> List.filter (\( key, _ ) -> savedField key)
                |> List.map (\( key, field ) -> ( path ++ [ Key key ], field ))

        Zak.Array _ ->
            Zak.items value world
                |> Maybe.withDefault []
                |> List.indexedMap (\index item -> ( path ++ [ Index index ], item ))

        _ ->
            []


{-| `value`, saved at `path`: whole if `path` is where the walk first
reached it, a reference otherwise. A function where the walk first reached
it is `Nothing`: the boot puts it there again.
-}
save : World game -> Dict Int Path -> Path -> Value -> ( Maybe Saved, List String )
save world homes path value =
    case value of
        Zak.Function _ ->
            ( Maybe.map FunctionRef (elsewhere homes path value), [] )

        Zak.Table _ ->
            whole homes path value <|
                \() ->
                    Zak.fields value world
                        |> Maybe.withDefault Dict.empty
                        |> Dict.filter (\key _ -> savedField key)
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
    case elsewhere homes path value of
        Just home ->
            ( Just (Ref home), [] )

        Nothing ->
            Tuple.mapFirst Just (written ())


{-| Where the walk first reached `value`, unless that's `path`.
-}
elsewhere : Dict Int Path -> Path -> Value -> Maybe Path
elsewhere homes path value =
    Zak.refId value
        |> Maybe.andThen (\id -> Dict.get id homes)
        |> Maybe.andThen
            (\home ->
                if home == path then
                    Nothing

                else
                    Just home
            )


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
(by `Zak.refId`), the references to tables and arrays and those to
functions left for the second pass (where each one goes, and what it
points at), and the warnings so far, newest first.
-}
type alias Load =
    { world : World Game
    , filled : Set Int
    , references : List ( Path, Slot, Path )
    , functions : List ( Path, Slot, Path )
    , warnings : List String
    }


{-| Where a saved value goes: a field of a table, an item of an array, a
global, or an engine table, which a load fills but can't replace.
-}
type Slot
    = Field Value String
    | Item Value Int
    | Global String
    | EngineTable


{-| Lays `data` over `world`, a freshly booted one, and gives back a
warning for each saved value it can't place. An engine table whose
character, object or scene the game no longer has is skipped quietly:
`Engine.SaveGame.SaveGame` already warns about the name. So is a global that's a
top-level `_` name now: the scripts made it private since the save.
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
                    if String.startsWith "_" name then
                        acc

                    else if not (Dict.member name booted.globals) && Zak.getGlobal name acc.world /= Nothing then
                        warn ("the save's global " ++ name ++ " is a native now, so it's skipped") acc

                    else
                        place (Global name) [ Key "globals", Key name ] (Dict.get name booted.globals) one acc
                )
                load
                data.globals

        filledIn =
            { world = world, filled = Set.empty, references = [], functions = [], warnings = [] }
                |> engine [ Key "characters" ] data.characters booted.characters
                |> objects
                |> engine [ Key "scenes" ] data.scenes booted.scenes
                |> globals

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

        FunctionRef target ->
            { load | functions = ( path, slot, target ) :: load.functions }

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

                                FunctionRef _ ->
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
            { acc | filled = Zak.refId value |> Maybe.map (\id -> Set.insert id acc.filled) |> Maybe.withDefault acc.filled }

        isFilled value =
            Zak.refId value |> Maybe.map (\id -> Set.member id load.filled) |> Maybe.withDefault False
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


isFunction : Value -> Bool
isFunction value =
    case value of
        Zak.Function _ ->
            True

        _ ->
            False


{-| What `slot` holds now.
-}
holds : Slot -> World Game -> Maybe Value
holds slot world =
    case slot of
        Field table key ->
            Zak.getField key table world

        Item array index ->
            Zak.items array world |> Maybe.andThen (List.drop index >> List.head)

        Global name ->
            Zak.getGlobal name world

        EngineTable ->
            Nothing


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

        EngineTable ->
            warn (pathToString path ++ " is a table the engine holds, and the save has something else there, so it's skipped") load


warn : String -> Load -> Load
warn message load =
    { load | warnings = message :: load.warnings }


{-| The second pass: each reference gets whatever its path holds now. A
path only ever goes through what the first pass filled, so the order
doesn't matter.

A reference to a function only fills a slot with no function in it, such
as a field of a table made during play, and only with a function. A slot
with one keeps what the boot put there. The place a function is saved at
is only where the walk first reached it, not where the scripts made it:
after `Diner.hot_dog.verb_look_at = Diner.burnt_look`, the walk reaches
`burnt_look` first in the hot dog, whose own verb the boot puts back, and
`Diner.burnt_look` must keep its own.

-}
resolveReferences : Load -> Load
resolveReferences load =
    let
        live =
            roots load.world

        notThere path what target acc =
            warn (pathToString path ++ " refers to " ++ what ++ pathToString target ++ ", which the game doesn't have, so it's skipped") acc

        toValue ( path, slot, target ) acc =
            case resolve live acc.world target of
                Just value ->
                    set slot path value acc

                Nothing ->
                    notThere path "" target acc

        toFunction ( path, slot, target ) acc =
            if Maybe.map isFunction (holds slot acc.world) == Just True then
                acc

            else
                case resolve live acc.world target of
                    Just ((Zak.Function _) as function) ->
                        set slot path function acc

                    _ ->
                        notThere path "the function at " target acc

        withValues =
            List.foldr toValue { load | references = [] } load.references
    in
    List.foldr toFunction { withValues | functions = [] } load.functions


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
        |> Codec.buildObject


{-| A plain value as JSON (`nil` as `null`), a table as an object, an
array as an array, a reference as `{"$ref": path}`, or `{"$function":
path}` to a function.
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

        FunctionRef path ->
            Encode.object [ ( "$function", Encode.list encodeStep path ) ]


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
        , Decode.map FunctionRef (Decode.field "$function" (Decode.list stepDecoder))
        , Decode.map Fields (Decode.dict (Decode.lazy (\_ -> decodeSaved)))
        ]


stepDecoder : Decoder Step
stepDecoder =
    Decode.oneOf
        [ Decode.map Key Decode.string
        , Decode.map Index Decode.int
        ]
