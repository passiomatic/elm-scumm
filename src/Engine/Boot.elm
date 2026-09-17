module Engine.Boot exposing
    ( BootError(..)
    , attachBehaviors
    , bootFile
    , natives
    , sourceFiles
    , sourceUrl
    )

{-| Runs the real `.zak` boot chain, fetched over HTTP and handed in by the
caller (see `Main.elm`'s `LoadingModel.zakSources`/`Engine.Assets.fetchText`)
once, at boot, into one shared world, then attaches whatever it defined to
the matching Elm `Actor`/`Scene` values -- the last missing piece of "the
Zak path": `Actor.zakDispatch`/`Engine.Actor`'s natives, and `Scene.runEnter`/
`runExit`, have all been live and tested, but nothing ever actually
populated a real actor's or scene's `zakBehavior` in the running game
until this module.

**Load order moved from an Elm list into the scripts themselves.** This
used to run every file in `sourceUrls`, a hand-maintained, order-sensitive
Elm `List String` -- get the order wrong (a file referencing another
file's own global before that file had run) and the reference silently
broke. Real DeloresDev doesn't have this problem: `Boot.dinky` declares
its own load order via a chain of `import("File.dinky")` calls at its own
top (confirmed directly: `design/Dinky Grammar.md:329-333` -- syntactically
an ordinary call, but really means "fetch, parse, and splice this file's
top-level statements into the current load"). This module now mirrors
that: `sourceFiles` is a flat, order-*independent* set of every real
`.zak` file's short name, fetched by `Main.elm` into a `Dict String
String` this module never has to reason about ordering for -- `bootFile`
("Boot.zak") is the *one* file actually run here (via `runIncremental`);
everything else is pulled in by its own `import(...)` calls, a new native
this module contributes (`natives`, unioned into the same `initialWorld`
call `Main.elm` already seeds `Engine.Natives`/`Engine.Actor`'s own
natives through -- see that function's own doc). Forgetting to add a new
file to `sourceFiles` is no longer silent either: an `import` that
resolves against a map missing that name is a real `ImportNotFound`
`RuntimeError`, not a quiet gap.

**A required `main()`, matching real `Boot.dinky`'s own convention.**
Once `bootFile`'s own source (and everything it transitively imports)
has run, this module runs `main()` (`callMain`, below) -- if it's
missing, that's an ordinary `UndefinedName "main"` failure, not a special
case (see `callMain`'s own doc for why, confirmed against the real
reference architecture directly). `main`'s own body stays minimal for
this project today (there's nothing that *needs* to run after every
file's own top-level `define_actor`/`define_scene`/`define_object`
calls finish -- those
already run automatically the instant `import` splices each file in) --
it exists to establish the convention/contract, not because it's doing
real work yet.

Deliberately a separate module from `Engine.Load` rather than an addition
to it: `Engine.Load`'s own doc is explicit that it "needs nothing from
`Zak.Interpreter` itself" -- it only ever reads state something else
already produced. This module *runs* scripts
(`Zak.Interpreter.runIncremental`), a different, one-time boot-time
responsibility; keeping it separate preserves `Engine.Load`'s existing
purity boundary instead of blurring it.
-}

import Engine.Actor as Actor
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, SceneId, WorldChange(..))
import Engine.Load as Load
import Engine.Scene as Scene exposing (Scene)
import List.Zipper as Zipper exposing (Zipper)
import Set exposing (Set)
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env(..), NativeValue(..), RuntimeError(..), State, Value(..))


{-| The one file `attachBehaviors` actually runs via `runIncremental` --
everything else loads because *this* file's own `import(...)` calls (see
`src/Game/Boot.zak`) pull it in, in whatever order it declares.
-}
bootFile : String
bootFile =
    "Boot.zak"


{-| Every real `.zak` file that exists, by its short name -- order does
*not* matter here any more (unlike the old `sourceUrls`): this list only
tells `Main.elm` what to fetch, matching exactly the names `import(...)`
calls use as their own argument (`Dict.get` against the map built from
this list). Actual load order lives in `Boot.zak`'s own `import` chain.
-}
sourceFiles : List String
sourceFiles =
    [ "Helpers.zak"
    , "Boot.zak"
    , "Diner.zak"
    , "AStreet.zak"
    , "MainStreet.zak"
    ]


{-| The real fetch URL for one of `sourceFiles`' own short names --
`Main.elm`'s only place that needs to know these live under `src/Game/`.
-}
sourceUrl : String -> String
sourceUrl name =
    "./src/Game/" ++ name


{-| Everything that can go wrong running the boot chain, beyond an
ordinary `Zak.Interpreter.Error` (a `.zak` file, including a missing
`main()`, failing to parse/run -- see `callMain`'s own doc for why a
missing `main` deliberately isn't its own case here). `BootFileNotFound`
(`bootFile` itself wasn't in the fetched map, a `Main.elm`-side wiring
bug) is the one real failure mode that's genuinely this module's own,
not the interpreter's.
-}
type BootError
    = ScriptError Interpreter.Error
    | BootFileNotFound


{-| The one native this module contributes to the world `Interpreter.
initialWorld` builds -- `import`, wrapping `importNative` with whatever
`sourceTexts` map this game's own boot sequence already fetched. A plain
`Dict String NativeValue`, unioned into the same natives argument
`Main.elm` already passes `Natives.natives`/`Actor.natives` through
(`initPlaying`) -- no different, mechanically, from how those two already
get seeded; `import` just also needs a project-specific "resolve a path to
its source text" map to close over, the exact same reason `Engine.Actor`'s
own natives -- not `Zak.Interpreter`'s -- are where `walk_to`/`say_line`
live: anything needing something only the embedding game can supply
belongs outside the interpreter, and "here's this game's own fetched
`.zak` files" is exactly that kind of thing. `Zak.Interpreter.importSource`
is where the actual splice/idempotency/cycle-safety logic lives -- the
part that *is* generic enough to belong in the interpreter itself, and
already does.

Callable safely as soon as `initialWorld` runs, not later: `Main.elm`
only ever calls `initialWorld` (via `initPlaying`) once every `.zak` file
has *already* finished fetching (`tryStartPlaying`'s own guard), so
`sourceTexts` is always real, complete data by the time this closes over
it -- no chicken-and-egg gap to work around.
-}
natives : Dict String String -> Dict String NativeValue
natives sourceTexts =
    Dict.singleton "import" (NativeFunction (importNative sourceTexts))


{-| `import(path)` -- looks `path` up in the pre-fetched `sourceTexts` map
and, if found, splices it into the shared world via `Interpreter.
importSource` (idempotent, and that's also the whole cycle guard -- see
its own doc). A `path` this map doesn't have is a real, loud
`ImportNotFound`, not a silent no-op -- exactly the "forgot to add a file"
mistake `sourceUrls`' own fixed list let happen invisibly before.
-}
importNative : Dict String String -> State -> List Value -> Result RuntimeError ( Value, State )
importNative sourceTexts state args =
    case args of
        [ VString path ] ->
            case Dict.get path sourceTexts of
                Just source ->
                    Interpreter.importSource path source state

                Nothing ->
                    Err (ImportNotFound path)

        [ other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| Calls `main()` -- deliberately *not* a `Dict.get "main"` pre-check
followed by `Interpreter.call`: checked the real reference architecture
first (`Helpers/SystemHelpers.dinky:30-32`), and there's no bespoke
"main is missing" diagnostic there either. The engine-invoked hook is
`_main()` (same underscore convention as `_initRoom`/`_initObject`), and
its *entire* body is just `main()` -- a real game with no `main` of its
own just gets an ordinary "undefined function" failure the moment `_main`
tries to call it, the same as any other typo. Mirrored here exactly: run
`"main()"` as one more program via `runIncremental`, so a missing `main`
surfaces as the completely ordinary `UndefinedName "main"`
`Interpreter.Error` the interpreter already produces for any undefined
reference, not a special case invented for this one name.
-}
callMain : Env -> State -> Result BootError State
callMain env state =
    Interpreter.runIncremental env state "main()"
        |> Result.map Tuple.second
        |> Result.mapError ScriptError


{-| Runs `bootFile`'s own source (`import` is already seeded into `state`
by this point -- see `natives`' own doc for why this module's one native
goes through the ordinary `initialWorld` path instead of anything special
here), so its own top-level `import(...)` calls can actually pull in
everything else, calls the required `main()`, then attaches whatever
got defined to the matching Elm `Actor` (by id) or `Scene` (by id) via
`Actor.setZakBehavior`/`Scene.setZakBehavior`. `sourceTexts` is expected
to be every file named by `sourceFiles`, already fetched, keyed by that
same short name -- this function itself does no fetching and knows
nothing about HTTP.

No `return`-ed manifest needed: every top-level `let` any imported file
writes lands in the one heap-backed frame `env` points to (`Env frameId
_`) -- reading `state.heap` at that id back out, after running everything,
gives every top-level name defined so far. Each top-level value is then
searched recursively (`collectNested`, below) for further `_id`-stamped
tables sitting as *its own* fields -- e.g. a `define_object(...)` nested
inside a `define_scene`'s own table, matching real Dinky's own nesting
convention (`Diner.dinky`'s `hotDog1 = DEFINE_OBJECT({...})` sitting
inside `DEFINE_ROOM("Diner", {...})`) -- not just top-level `let`s
themselves. Every candidate found, at any depth, is filtered down to real
actor/scene tables via the already-existing `Engine.Load.actorId` and
checked against the actors `Dict` first, then against the rooms
`Zipper` -- the same `_id` stamp is used by `define_actor`/`define_scene`/
`define_object` alike, so nothing here needs to know in advance which
kind of thing a given name turns out to be, or how deeply nested it was
written.

An id anything defines with no matching Elm actor or room, or an
actor/room with no matching Zak definition, is left exactly as it was --
same "structural presence, no hard error" precedent
`Engine.Load.toWorldChange` already follows for effects.
-}
attachBehaviors : Dict String String -> Env -> State -> Dict ActorId Actor -> Zipper Scene -> Result BootError ( Dict ActorId Actor, Zipper Scene, State )
attachBehaviors sourceTexts env state actors rooms =
    case Dict.get bootFile sourceTexts of
        Nothing ->
            Err BootFileNotFound

        Just bootSource ->
            Interpreter.runIncremental env state bootSource
                |> Result.mapError ScriptError
                |> Result.andThen (\( _, state1 ) -> callMain env state1)
                |> Result.map
                    (\finalState ->
                        let
                            ( effects, drainedState ) =
                                Interpreter.drainEffects finalState

                            newActors =
                                List.foldl applyBootChange actors (List.filterMap Load.toWorldChange effects)
                        in
                        attachAll env drainedState newActors rooms
                    )


{-| Drains whatever effects running every `sources` file queued (real
actors are now *created* by running Zak, not seeded by `World.elm` --
see `Engine.Natives.defineActor`'s own doc) and applies the ones that make
sense at boot, directly against the `Dict ActorId Actor` this module
already threads through -- there's no `PlayingModel` yet to route these
through `Main.elm`'s `applyChangesHelp` the way a live, in-game effect
would be. Reuses `Zak.Interpreter.drainEffects`/`Engine.Load.toWorldChange`
verbatim, the exact same functions `Actor.callVerb`/`Main.elm`'s `tickZak`
already use for that live-play path.

**A real bug already happened here once, worth flagging so it doesn't
happen again**: `define_actor`'s own Zak source unconditionally pushes a
`set_hotspot` effect for every actor it defines (see `Engine.Natives`'s
own doc), which drains to `ActorSetHotspot` here at boot the same way it
does in `Main.elm`'s live path -- but this function's own `case` didn't
originally have a branch for it, silently falling through to the `_ ->
actors` wildcard, so every boot-defined actor (Delores, Coroner) kept a
zero-size hotspot despite `define_actor` visibly "setting" one. Caught by
live-clicking the running game, not by any test (every existing test
here asserts on the `WorldChange` list itself, never on whether every
`WorldChange` variant this module *could* receive has a real branch).
**Any future `WorldChange` a Zak-side native can push before a
`PlayingModel` exists needs a branch here too, not just in `Main.elm`'s
`applyChangesHelp`** -- these are two separate consumers of the same
`WorldChange` type, one for boot-time (this function), one for live play,
and adding a case to one is not adding it to the other.

Anything else a `.zak` file's own top-level code happened to push (it
shouldn't, but nothing stops it) is silently ignored here -- the same
"structural presence, no hard error" precedent this module already
follows for everything else. `ActorPlaceAt` here is deliberately
anchor-naive (a raw position set, no `anchorOffset` adjustment) --
costume assets haven't been fetched yet at this point in boot (that
happens later, in `Main.elm`'s `tryStartPlaying`), so there's no real
`sourceSize` to resolve anyway. The same `WorldChange` gets a full,
anchor-aware application later, in `Main.elm`'s `applyChangesHelp`, for
any live, in-game `Actor.actor_at` call -- Elm's own exhaustiveness check
requires that branch to exist regardless of whether boot-time placement
ever uses it.
-}
applyBootChange : WorldChange -> Dict ActorId Actor -> Dict ActorId Actor
applyBootChange change actors =
    case change of
        CreateActor id value ->
            Dict.insert id (Actor.make id id |> Actor.setZakBehavior value) actors

        ActorPlaceAt actorId roomId pos ->
            Dict.update actorId (Maybe.map (\a -> { a | roomId = Just roomId, position = pos })) actors

        ActorSetHotspot actorId rect ->
            Dict.update actorId (Maybe.map (Actor.setHotspot rect)) actors

        ActorSetLayerVisible actorId layer visible ->
            Dict.update actorId (Maybe.map (Actor.setLayerVisible layer visible)) actors

        ActorSetIgnoresWalkboxes actorId ignoresWalkboxes ->
            Dict.update actorId (Maybe.map (Actor.setIgnoresWalkboxes ignoresWalkboxes)) actors

        _ ->
            actors


attachAll : Env -> State -> Dict ActorId Actor -> Zipper Scene -> ( Dict ActorId Actor, Zipper Scene, State )
attachAll env state actors rooms =
    case env of
        Env frameId _ ->
            let
                worldFrame =
                    Dict.get frameId state.heap |> Maybe.withDefault Dict.empty

                candidates =
                    Dict.values worldFrame
                        |> List.concatMap (collectNested state Set.empty)

                ( newActors, newRooms ) =
                    List.foldl
                        (\value ( accActors, accRooms ) ->
                            case Load.actorId state value of
                                Just id ->
                                    if Dict.member id accActors then
                                        ( Dict.update id (Maybe.map (Actor.setZakBehavior value)) accActors, accRooms )

                                    else
                                        ( accActors, updateRoomById id (Scene.setZakBehavior value) accRooms )

                                Nothing ->
                                    ( accActors, accRooms )
                        )
                        ( actors, rooms )
                        candidates
            in
            ( newActors, newRooms, state )


{-| `value` itself, plus every `VTable` reachable by recursively walking
its own fields (`Engine.Load.fields`) -- so `attachAll` can discover a
`define_object(...)` sitting as a field *inside* a `define_scene`'s own
table (a real, top-level-bound value already), not just top-level `let`
bindings themselves. `visited` guards against an accidental table cycle
(a script assigning `t.self = t`) turning this into an infinite loop --
structurally impossible for any real `DEFINE_ROOM`-shaped content, but
cheap to guard regardless, matching this module's own "structural
presence, no hard error" precedent elsewhere. Harmless for every actor
with no such nested fields (Delores, Sheriff, ...): `Load.fields` just
returns their ordinary verb/data fields, none of which are themselves
`_id`-stamped tables, so nothing extra gets attached for them.
-}
collectNested : State -> Set Int -> Value -> List Value
collectNested state visited value =
    case value of
        VTable id ->
            if Set.member id visited then
                []

            else
                value
                    :: (Load.fields state value
                            |> Dict.values
                            |> List.concatMap (collectNested state (Set.insert id visited))
                       )

        _ ->
            []


updateRoomById : SceneId -> (Scene -> Scene) -> Zipper Scene -> Zipper Scene
updateRoomById id fn rooms =
    Zipper.map
        (\room ->
            if room.name == id then
                fn room

            else
                room
        )
        rooms
