module Main exposing (main)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Dom
import Browser.Events as E
import Canvas exposing (..)
import Canvas.Settings.Advanced as Advanced
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Room, RoomId, Scale, WorldChange(..), inventoryId)
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Actor as Actor
import Engine.Animation as Animation exposing (Animation)
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Fx exposing (Fx)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
-- import Pathfinding
import Random
import Set exposing (Set)
import Sprite exposing (Atlas(..))
import Task
import Time exposing (Posix)
import Verb
import Viewport exposing (Viewport)
import WebGL
import WebGL.Texture as GLTexture
import World
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env, State)


{-| Fallback logical room height (room-space px), used only for a room
with no real `Scene` at all (matching `Scene.make`'s own private default
height) or whose `SceneAssets` haven't loaded yet -- every other room uses its own
authored `Scene.size.y` instead (`canvasHeightFor`). No real room lacks a
`Scene` today (`TestRoom`/`TestRoom2`, the last ones that did, were
removed once Diner became this project's own dev/test room) -- kept as a
structural fallback, not dead code, since `Scene.make`'s own default is
still a `Scene`-less `Room`.
-}
defaultCanvasHeight : Float
defaultCanvasHeight =
    192


{-| Fallback pixel scaling factor, same reasoning as `defaultCanvasHeight`
-- every other room uses its own authored `Scene.roomScale` instead
(`sceneScalingFor`). Replaces the old hardcoded `sceneScaling = 4`
constant, which was silently wrong for any room whose real `roomScale`
isn't 4 (`MainStreet.json`/`AStreet.json` are both 3).
-}
defaultSceneScaling : Float
defaultSceneScaling =
    4


{-| A reasonable placeholder for `windowWidth` before the real one
arrives (`GotWindowWidth`, fired from `Browser.Dom.getViewport` at
`init`) -- that's a genuine `Task`, not instant, so the very first render
or two could otherwise use `0`. Matches the old fixed total canvas width
(`260 * 4`) so nothing looks more broken than today's static layout did,
for the brief moment before the real width lands.
-}
defaultWindowWidth : Float
defaultWindowWidth =
    1040


{-| The current room's own authored `roomScale` if its `Scene` has
loaded, `defaultSceneScaling` otherwise.
-}
sceneScalingFor : Maybe SceneAssets -> Float
sceneScalingFor maybeAssets =
    maybeAssets
        |> Maybe.map (\assets -> toFloat assets.scene.roomScale)
        |> Maybe.withDefault defaultSceneScaling


{-| The current room's own authored height (`Scene.size.y`) if
loaded, `defaultCanvasHeight` otherwise -- the camera window always
shows a room's *full* height (no vertical letterboxing/panning), so this
is also literally the logical window height passed to `Viewport`.
-}
canvasHeightFor : Maybe SceneAssets -> Float
canvasHeightFor maybeAssets =
    maybeAssets
        |> Maybe.map (\assets -> assets.scene.size.y)
        |> Maybe.withDefault defaultCanvasHeight


{-| The camera window's logical width: however many room-space pixels
actually fit at the current `windowWidth`/`scaling` -- this is what makes
the rendered canvas span the page's full width instead of a fixed size.
If the room itself is narrower than this, `Viewport.maxDelta`'s own
clamping means no panning happens (the whole room just fits); if it's
wider, `Viewport` pans exactly as it already does today.
-}
canvasWidthFor : Float -> Float -> Float
canvasWidthFor windowWidth scaling =
    windowWidth / scaling


type alias PlayingModel =
    { armedUseWith : Maybe ActorId
    , verbLine : String
    , rooms : Zipper Room
    , actors : Dict ActorId Actor

    -- , signals : Set SignalId
    , textures : Dict String Texture
    , pendingChanges : List WorldChange
    , runLock : Int
    , lastFrameTime : Posix
    , viewport : Viewport
    , windowWidth : Float
    , hud : Rect
    , fx : Fx
    , zakEnv : Env
    , zakState : State

    -- Rendering assets for whichever rooms/costumes have been visited
    -- so far. `scenes` is keyed by `RoomId` (a `Scene` is inherently
    -- room-specific) and `costumeAnimations` by costume name (a rig's
    -- animation list is inherently costume-specific, e.g.
    -- `"DeloresAnimation"`) -- but `spriteSheets`/`glTextures` are keyed
    -- by *sheet name* (`Scene.sheet` / a costume's own
    -- `(List.head animations).sheet`) and shared between the two: a
    -- `SpriteSheet`/`Texture` is identified by its own sheet, not by
    -- whichever room or costume happens to reference it, and real sheet
    -- names never collide across the two uses (no room named
    -- `"Delores"`, no costume sheet named `"Diner"`). The starting
    -- room's `Scene`/`SpriteSheet` are seeded `Loaded` from
    -- `LoadingModel` at `initPlaying` time (its `Texture` is not -- see
    -- `initPlaying`'s own comment); every other room's are fetched
    -- lazily, triggered once its room becomes current (see
    -- `AnimationFrame`'s `requestSceneAssets` call), and Delores's
    -- costume is fetched once at `tryStartPlaying` time (see
    -- `costumeUrl`) -- all cached here so nothing already `Loaded` ever
    -- re-fetches. Split into separate dicts (rather than one
    -- `Dict RoomId (LoadStatus SceneAssets)`) because each stage only
    -- learns its own next key/URL once the previous one has decoded --
    -- `sceneAssetsFor`/`costumeAssetsFor` combine them with
    -- `Assets.map2` on lookup instead of storing them pre-joined.
    , scenes : Dict RoomId (LoadStatus Scene)
    , costumeAnimations : Dict String (LoadStatus (List Animation))
    , spriteSheets : Dict String (LoadStatus SpriteSheet)
    , glTextures : Dict String (LoadStatus GLTexture.Texture)
    }


{-| A room's full renderable bundle -- `Engine.Scene`'s `entitiesBehindActors`/
`entitiesInFrontOfActors` need the decoded geometry, its matching sprite
sheet's frame data, and the loaded WebGL texture those frames crop from,
all three together.
-}
type alias SceneAssets =
    { scene : Scene
    , spriteSheet : SpriteSheet
    , texture : GLTexture.Texture
    }


{-| An actor costume's full bundle -- the decoded rig (every named
animation, e.g. `"walk_front"`/`"stand_right"`), its matching sprite
sheet's frame data, and the loaded WebGL texture those frames crop from.
Not drawn anywhere yet (that's separate, later work) -- this step only
gets it loaded and `Loaded`.
-}
type alias CostumeAssets =
    { animations : List Animation
    , spriteSheet : SpriteSheet
    , texture : GLTexture.Texture
    }


{-| Looks up a room's `SceneAssets`: `Loaded` only once the `Scene`
itself is `Loaded` *and* the `SpriteSheet`/`Texture` its own `sheet`
names have landed too, `Failed` if any of the three has, `Loading`
otherwise (including a room nothing has requested yet, via `Dict.get`'s
`Nothing` -> `NotAsked` default). Has to branch on `scenes` explicitly
(rather than just chaining `Assets.map2` three times) because
`spriteSheets`/`glTextures` are keyed by *sheet name*, which isn't even
known until the `Scene` itself has decoded.
-}
sceneAssetsFor : RoomId -> PlayingModel -> LoadStatus SceneAssets
sceneAssetsFor roomId model =
    case Dict.get roomId model.scenes |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded scene ->
            Assets.map2 (SceneAssets scene)
                (Dict.get scene.sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
                (Dict.get scene.sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)

        Assets.NotAsked ->
            Assets.NotAsked

        Assets.Loading ->
            Assets.Loading

        Assets.Failed message ->
            Assets.Failed message


{-| `sceneAssetsFor`, collapsed to a `Maybe` -- `Just` only once `Loaded`
(a room still loading, failed, never requested at all, or with no real
`Scene` at all -- all become `Nothing` alike). What `sceneView`'s WebGL
branch and `resizeViewportAndHud` both actually want: "is there a real
scene to render/size against right now, yes or no."
-}
loadedSceneAssets : RoomId -> PlayingModel -> Maybe SceneAssets
loadedSceneAssets roomId model =
    case sceneAssetsFor roomId model of
        Assets.Loaded assets ->
            Just assets

        _ ->
            Nothing


{-| Same shape as `sceneAssetsFor`, one level out: a costume's own
animation list names its `sheet` (`(List.head animations).sheet`, once
`costumeAnimations` has decoded), and from there it's the exact same
sheet-keyed `spriteSheets`/`glTextures` lookup -- literally the same two
dicts a `Scene` looks its own sheet up in, per this module's own
"share the SpriteSheet/Texture dicts" design.
-}
costumeAssetsFor : String -> PlayingModel -> LoadStatus CostumeAssets
costumeAssetsFor name model =
    case Dict.get name model.costumeAnimations |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded animations ->
            case List.head animations |> Maybe.map .sheet of
                Just sheet ->
                    Assets.map2 (CostumeAssets animations)
                        (Dict.get sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
                        (Dict.get sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)

                Nothing ->
                    Assets.Failed "costume has no animations, can't resolve its sheet"

        Assets.NotAsked ->
            Assets.NotAsked

        Assets.Loading ->
            Assets.Loading

        Assets.Failed message ->
            Assets.Failed message


{-| `costumeAssetsFor`, collapsed to a `Maybe` -- same reasoning as
`loadedSceneAssets`.
-}
loadedCostumeAssets : String -> PlayingModel -> Maybe CostumeAssets
loadedCostumeAssets name model =
    case costumeAssetsFor name model of
        Assets.Loaded assets ->
            Just assets

        _ ->
            Nothing


{-| Fetches a sheet's `SpriteSheet` frame data if `model.spriteSheets`
doesn't already have it `Loading`/`Loaded`/`Failed` -- shared by both the
scene cascade (`requestSceneAssets`) and the costume cascade
(`CostumeAnimationsReceived`'s handler), since a `SpriteSheet` is
identified purely by its own sheet name, not by whichever room/costume
triggered the fetch.
-}
requestSpriteSheet : String -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestSpriteSheet sheet model =
    let
        ( newSpriteSheets, cmd ) =
            Assets.request sheet
                model.spriteSheets
                (\_ -> Assets.fetchJson (spriteSheetUrl sheet) SpriteSheet.codec (SpriteSheetReceived sheet))
    in
    ( { model | spriteSheets = newSpriteSheets }, cmd )


{-| Fetches a sheet's atlas `Texture` (via its already-decoded
`SpriteSheet`'s own `image` field) if `model.glTextures` doesn't already
have it -- same sharing reasoning as `requestSpriteSheet`.
-}
requestTexture : String -> SpriteSheet -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestTexture sheet spriteSheet model =
    let
        ( newTextures, cmd ) =
            Assets.request sheet
                model.glTextures
                (\_ -> Assets.fetchTexture (imageUrlFor spriteSheet) (GLTextureReceived sheet))
    in
    ( { model | glTextures = newTextures }, cmd )


{-| Fetches a room's `Scene` if `model.scenes` doesn't already have it
`Loading`/`Loaded`/`Failed` -- a no-op otherwise, so this is safe to call
every time a room becomes current (see `AnimationFrame`) without ever
re-fetching an already-visited room. Also re-checks the two later
stages as a safety net for the starting room specifically (pre-seeded
`Loaded` by `initPlaying` without ever going through `SceneReceived`'s
own handler, which is what normally triggers them) -- see
`SceneReceived`'s own doc.
-}
requestSceneAssets : RoomId -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestSceneAssets roomId model =
    let
        ( newScenes, sceneCmd ) =
            Assets.request roomId
                model.scenes
                (\id -> Assets.fetchJson (sceneUrl id) Scene.codec (SceneReceived id))

        modelWithScene =
            { model | scenes = newScenes }

        -- Deliberately re-checked here every time, not just triggered
        -- once from `SceneReceived`'s own handler: a room's `Scene` can
        -- already be `Loaded` the very first time this runs (the
        -- starting room, seeded by `initPlaying`) without its
        -- `SpriteSheet` fetch ever having actually fired yet -- relying
        -- on `SceneReceived` alone to cascade into it would silently
        -- never fetch the starting room's own sprite sheet/texture at
        -- all, since that message only ever arrives once, during
        -- `Loading`, before `model.scenes` (this dict) even exists.
        maybeScene =
            case Dict.get roomId newScenes of
                Just (Assets.Loaded scene) ->
                    Just scene

                _ ->
                    Nothing

        ( modelWithSpriteSheet, spriteSheetCmd ) =
            case maybeScene of
                Just scene ->
                    requestSpriteSheet scene.sheet modelWithScene

                Nothing ->
                    ( modelWithScene, Cmd.none )

        -- Same reasoning one stage further out: the starting room's
        -- `SpriteSheet` is also pre-seeded `Loaded`, so its atlas
        -- `Texture` fetch has to be triggered from here too, not solely
        -- from `SpriteSheetReceived`'s handler.
        ( modelWithTexture, textureCmd ) =
            case maybeScene of
                Just scene ->
                    case Dict.get scene.sheet modelWithSpriteSheet.spriteSheets of
                        Just (Assets.Loaded spriteSheet) ->
                            requestTexture scene.sheet spriteSheet modelWithSpriteSheet

                        _ ->
                            ( modelWithSpriteSheet, Cmd.none )

                Nothing ->
                    ( modelWithSpriteSheet, Cmd.none )
    in
    ( modelWithTexture, Cmd.batch [ sceneCmd, spriteSheetCmd, textureCmd ] )


{-| Recomputes the camera window (`Viewport.resize`) and HUD bar geometry
(`Hud.init`) for the *current* room against a new `windowWidth` -- fired
on every real window resize (`WindowResized`) and once more should
`GotWindowWidth`'s `Task` somehow resolve after `Playing` has already
started (a defensive case, not the expected path). Uses `Viewport.resize`
rather than `Viewport.init`: unlike a `ChangeRoom`, a resize must keep the
camera's existing `offset`/`mode` (still following the same actor from
wherever it currently is), only the window bounds themselves change.
-}
resizeViewportAndHud : Float -> PlayingModel -> PlayingModel
resizeViewportAndHud windowWidth model =
    let
        room =
            Zipper.current model.rooms

        scaling =
            sceneScalingFor (loadedSceneAssets room.id model)

        height =
            canvasHeightFor (loadedSceneAssets room.id model)

        width =
            canvasWidthFor windowWidth scaling
    in
    { model
        | windowWidth = windowWidth
        , viewport = Viewport.resize width height room.width room.height model.viewport
        , hud = Hud.init width height
    }


setFx : Fx -> PlayingModel -> PlayingModel
setFx fx model =
    { model | fx = fx }


type Model
    = Loading LoadingModel
    | Playing PlayingModel


{-| Several independent HTTP fetches have to all land before there's
enough to build a `PlayingModel` at all: the starting room's real
geometry (`Engine.Scene`, decoded from `sceneUrl startingRoomId`) and its
real sprite-sheet frame data (`Engine.SpriteSheet`, needed to render that
geometry at all), and every real `.zak` behavior source (`zakSources`,
one per `Engine.Boot.sourceUrls`, in that same order) -- `tryStartPlaying`
only actually starts the game once all of them are `Loaded`. Only
`dinerScene`/`dinerSpriteSheet` concern `startingRoomId` specifically --
every *other* room's `Scene`/`SpriteSheet` is fetched later, lazily, once
it's actually entered (`PlayingModel.scenes`/`.spriteSheets`,
`requestSceneAssets`).

No save data is fetched at boot anymore -- `game/init.json` used to be
(its every entry was already stale: actor ids from the removed `TestRoom`,
`"$Hero"` predating the real `Delores` rename, `SaveGame.restore`'s own
"unmatched id survives untouched" semantics meant it never actually
overrode anything for a *live* actor either) -- `World.actors`/
`Actor.objectActors` alone build every actor `PlayingModel` starts with.
`SaveGame.elm` itself stays, unused for now, real scaffolding for a
future actual save/load feature rather than removed outright.
-}
type alias LoadingModel =
    { message : String
    , dinerScene : LoadStatus Scene
    , dinerSpriteSheet : LoadStatus SpriteSheet
    , zakSources : List (LoadStatus String)
    , windowWidth : Float
    , randomSeedMillis : Int
    }


{-| The room the game boots directly into -- matches `World.startupScript`'s
own `ChangeRoom Actor.heroId "DinerDoor"`.
-}
startingRoomId : RoomId
startingRoomId =
    "Diner"


{-| A room's real geometry -- fetched over HTTP, unlike `Engine.Boot`'s
own compiled-in Zak *behavior* sources (a separate, later "Web loading
strategy" piece per `design/Engine Implementation.md`): this is real,
sizeable data naturally suited to the async-fetch channel that already
exists here. Every room's `Scene` lives at this same `src/Game/<id>.json`
path, matching `Diner.json`/`MainStreet.json`/`AStreet.json` today.
-}
sceneUrl : RoomId -> String
sceneUrl roomId =
    "./src/Game/" ++ roomId ++ ".json"


{-| A sprite sheet's frame data -- fetched the same way `Tools/
SceneStudio.elm` already does (`"./SpriteSheets/" ++ scene.sheet ++
".json"`), needed to render a `Scene`'s geometry at all (frame name ->
pixel rect). Takes the sheet *name* (`Scene.sheet`), not a room id --
they happen to match for every real room so far, but aren't the same
concept.
-}
spriteSheetUrl : String -> String
spriteSheetUrl sheetName =
    "./SpriteSheets/" ++ sheetName ++ ".json"


{-| A costume's full animation rig -- matches Delores's own real
`default_costume = "DeloresAnimation"` (`src/Game/Boot.zak`), which names
`Animation/DeloresAnimation.json` directly, the same convention
`sceneUrl` already uses for a room's own JSON.
-}
costumeUrl : String -> String
costumeUrl name =
    "./Animation/" ++ name ++ ".json"


{-| The only costume fetched today -- matches Delores's own
`default_costume` field. Not yet read dynamically off her `zakBehavior`
(same deliberate simplification `startingRoomId` already is for rooms);
worth generalizing once a second actor needs a costume too.
-}
deloresCostumeName : String
deloresCostumeName =
    "DeloresAnimation"


{-| Maps `Actor.direction` (`Engine.Direction`, `Front/Right/Back/Left`
-- the same vocabulary `Engine.Scene.ObjectEntry.useDirection` already
used, and the only `Direction` type left in this codebase now that
`Actor.direction` itself was migrated onto it) onto DeloresDev's own
real animation-name suffix and whether it needs mirroring. `Front`
(moving toward camera)/`Back` (away) line up directly; `Right` is
`"right"`. **`Left` has no real art at all** -- checked directly against
every one of the 98 real entries in `Animation/DeloresAnimation.json`:
exactly three directional suffixes exist per verb (`_front`/`_back`/
`_right`), never `_left` -- so `Left` reuses the real `_right` frame
with `flip = True` (`Scene.frameEntity`'s own `flip` parameter mirrors
it in place).
-}
poseSuffix : Direction -> ( String, Bool )
poseSuffix direction =
    case direction of
        Front ->
            ( "front", False )

        Back ->
            ( "back", False )

        Right ->
            ( "right", False )

        Left ->
            ( "right", True )


{-| Delores's current animation name -- a real function of her own live
`Actor` state now (`.direction`/`Actor.isWalking`), not a hardcoded
constant -- still not a name any script/native can request
(`playAnimation`-equivalent, separate later work).
-}
deloresAnimationName : Actor -> String
deloresAnimationName actor =
    let
        ( suffix, _ ) =
            poseSuffix actor.direction

        prefix =
            if Actor.isWalking actor then
                "walk"

            else
                "stand"
    in
    prefix ++ "_" ++ suffix


{-| The torso/limbs rig layer, always drawn when it resolves. **Does
not include the head at all** -- discovered live, not assumed: `body`'s
own trimmed content only occupies roughly the lower half of the shared
per-animation canvas (checked directly against real screen coordinates
while debugging `blink`'s own positioning below), leaving the upper
half -- where a head belongs -- genuinely empty unless `deloresHeadLayerName`
is composited alongside it. `head1`-`head6`'s other 5 lip-sync visemes,
`eyes_left`/`eyes_right`, hats are still out of scope (see this
codebase's own plan history).
-}
deloresBodyLayerName : String
deloresBodyLayerName =
    "body"


{-| The base head layer -- every real animation checked
(`stand_front`/`stand_back`/`stand_right`/`walk_front`) has exactly one
`head1` entry, always present, always 1 frame for `stand_*` (multi-frame
matching `body`'s own frame count for `walk_*`). This is the *neutral*
head pose (closed/resting mouth) -- `head2`-`head6` are the other 5
lip-sync viseme mouth-shapes, swapped in during dialogue in the real
engine; still out of scope here (no talk-driven anything yet). Composited
directly on top of `body` (`deloresZOrder + 1`) -- discovered live that
`body` alone leaves this whole region empty (see `deloresBodyLayerName`'s
own doc), so this is a required companion to `body`, not an optional
extra.
-}
deloresHeadLayerName : String
deloresHeadLayerName =
    "head1"


{-| The one additional layer composited on top of `deloresHeadLayerName`
-- DeloresDev's own idle "blink" behavior (`watchBlink` in the real
engine: a scripted layer-visibility toggle, not baked into any
animation's frame data). **Not universal** -- checked directly against
`Animation/DeloresAnimation.json`: present for `stand_front`/`stand_right`,
absent for `stand_back` (no eyes visible from behind) and every `walk_*`
(never authored for walking) -- `deloresLayerFrame` naturally resolves to
`Nothing` wherever it doesn't exist, same as any other missing layer.
-}
deloresBlinkLayerName : String
deloresBlinkLayerName =
    "blink"


{-| How often a blink starts, and how long the closed-eyes frame stays
up -- picked, not measured: no real timing data exists for this (it's a
runtime script behavior in the original engine, not animation data).
Both are plain milliseconds so `isBlinking` can stay a pure function of
the wall clock, matching `deloresLayerFrame`'s own frame-cycling style --
no stored timer, no `Msg`, no subscription.
-}
blinkPeriodMs : Int
blinkPeriodMs =
    4000


blinkDurationMs : Int
blinkDurationMs =
    120


{-| Whether the wall clock currently falls inside a blink's brief
"eyes closed" window -- a pure, stateless read of `model.lastFrameTime`,
not a stored per-actor timer. Deliberately not randomized and not gated
on `Actor.isTalking` -- both real refinements, both separate, later work.
-}
isBlinking : Posix -> Bool
isBlinking time =
    modBy blinkPeriodMs (Time.posixToMillis time) < blinkDurationMs


{-| Playback rate when neither the layer nor the animation itself sets
`fps` -- same fallback, and same value, `Tools/AnimationStudio.elm`'s own
`defaultFps` already uses for the identical gap.
-}
defaultAnimationFps : Float
defaultAnimationFps =
    8


{-| Delores's own numeric WebGL sort key -- a fixed constant sitting
between every real object's `objectZOrder` range (`1000 - zOrder`, always
positive for real data) and the foreground layers' `layerZOrder` range
(`10000 - zOrder`, only reached by `zOrder < 0`) -- see
`Engine.Scene.entitiesWithZOrder`'s own doc for that scheme. This keeps
Delores drawing in front of every background layer/object but behind
`near_foreground`/`mid_foreground`, the same "actors sit between
background and foreground" rule this engine already enforced via two
separate DOM-stacked WebGL canvases, now expressed as one shared sort
key instead. Her `head1`/`blink` layers use `deloresZOrder + 1`/`+ 2`
respectively -- same "actor slot," just guaranteed to paint in that
order on top of `body` (`head1` on `body`, `blink` on `head1`).
-}
deloresZOrder : Int
deloresZOrder =
    5000


{-| A named layer's current frame within a named animation -- picks the
frame the wall clock currently lands on (same
`Time.posixToMillis time // frameDuration` modulo scheme `Sprite.elm`'s
own `render` already uses for every other actor), and resolves it
against the loaded sheet. `Nothing` if the animation/layer don't exist,
the layer has no frames, or the resolved frame name isn't in `sheet` --
any of which just means nothing composites for that layer this frame,
not a crash. Shared by `deloresEntity` for both `deloresBodyLayerName`
(always) and `deloresBlinkLayerName` (conditionally) -- the same
resolution logic, just a different layer name.
-}
deloresLayerFrame : Posix -> SpriteSheet -> String -> String -> List Animation -> Maybe SpriteSheet.FrameGeometry
deloresLayerFrame time sheet animationName layerName animations =
    animations
        |> List.filter (\animation -> animation.name == animationName)
        |> List.head
        |> Maybe.andThen (\animation -> animation.layers |> List.filter (\layer -> layer.name == layerName) |> List.head)
        |> Maybe.andThen
            (\layer ->
                case layer.frames of
                    [] ->
                        Nothing

                    frames ->
                        let
                            fps =
                                layer.fps
                                    |> Maybe.map toFloat
                                    |> Maybe.withDefault defaultAnimationFps

                            frameDuration =
                                round (1000 / fps)

                            index =
                                modBy (List.length frames) (Time.posixToMillis time // frameDuration)
                        in
                        frames |> List.drop index |> List.head
            )
        |> Maybe.andThen (\frameName -> SpriteSheet.frame frameName sheet)


init : () -> ( Model, Cmd Msg )
init () =
    ( Loading
        { message = "Loading game..."
        , dinerScene = Assets.Loading
        , dinerSpriteSheet = Assets.Loading
        , zakSources = List.map (always Assets.Loading) Boot.sourceUrls
        , windowWidth = defaultWindowWidth
        , randomSeedMillis = 0
        }
    , Cmd.batch
        (getWindowWidth
            :: Task.perform GotRandomSeed Time.now
            :: Assets.fetchJson (sceneUrl startingRoomId) Scene.codec (SceneReceived startingRoomId)
            :: Assets.fetchJson (spriteSheetUrl startingRoomId) SpriteSheet.codec (SpriteSheetReceived startingRoomId)
            :: List.indexedMap
                (\index url -> Assets.fetchText url (ZakSourceReceived index))
                Boot.sourceUrls
        )
    )


{-| The real window width, read once at boot (`GotWindowWidth`) --
`defaultWindowWidth` covers the brief gap before this `Task` resolves.
Kept in sync afterward by the `WindowResized` subscription
(`Browser.Events.onResize`) instead, which reports resizes directly
without needing another `Task`.
-}
getWindowWidth : Cmd Msg
getWindowWidth =
    Task.perform (\{ viewport } -> GotWindowWidth viewport.width) Browser.Dom.getViewport


initPlaying : Float -> Scene -> SpriteSheet -> PlayingModel
initPlaying windowWidth dinerScene dinerSpriteSheet =
    let
        ( zakEnv, zakState ) =
            Interpreter.initialWorld (Dict.union Natives.natives Actor.natives)

        -- A placeholder viewport only -- `World.startupScript`'s own
        -- `ChangeRoom` (the very first `pendingChanges` entry, processed
        -- on the first `AnimationFrame`) immediately re-inits this for
        -- real via `applyChangesHelp`'s `ChangeRoom` branch. Still worth
        -- getting right rather than reaching for `default*`: `dinerScene`
        -- is already the real Diner `Scene` right here, so there's no
        -- reason to flash the wrong aspect ratio for even one frame.
        scaling =
            toFloat dinerScene.roomScale

        height =
            dinerScene.size.y

        width =
            canvasWidthFor windowWidth scaling
    in
    { armedUseWith = Nothing
    , verbLine = ""
    , rooms = World.rooms (Scene.toRoom dinerScene)
    , actors = Dict.empty

    -- , signals = Set.empty
    , textures = Dict.empty
    , pendingChanges = World.startupScript
    , runLock = 0
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init width height width height
    , windowWidth = windowWidth
    , hud = Hud.init width height
    , fx = Fx.none
    , zakEnv = zakEnv
    , zakState = zakState
    , scenes = Dict.singleton dinerScene.name (Assets.Loaded dinerScene)
    , spriteSheets = Dict.singleton dinerScene.sheet (Assets.Loaded dinerSpriteSheet)
    , costumeAnimations = Dict.empty

    -- Deliberately NOT seeded `Loaded` here, unlike `scenes`/`spriteSheets`
    -- above: the starting room's atlas `Texture` loads lazily through the
    -- exact same `requestSceneAssets` mechanism every other room's does
    -- (it notices `dinerScene.sheet`'s `SpriteSheet` is already `Loaded`
    -- from the very first `AnimationFrame` and fetches the texture right
    -- then) -- no special-casing needed for "the first room's texture,"
    -- at the cost of one brief loading flash on boot, same as any other
    -- room's first visit. Delores's own costume is fetched separately,
    -- once, right after this model is built -- see `tryStartPlaying`.
    , glTextures = Dict.empty
    }


type Msg
    = AnimationFrame Posix
    | RoomTextureLoaded String (Maybe Texture)
    | ActorTextureLoaded String (Maybe Texture)
    | MouseClicked Event
    | MouseMoved Event
    | SceneReceived RoomId (Result Http.Error Scene)
    | CostumeAnimationsReceived String (Result Http.Error (List Animation))
    | SpriteSheetReceived String (Result Http.Error SpriteSheet)
    | GLTextureReceived String (Result GLTexture.Error GLTexture.Texture)
    | ZakSourceReceived Int (Result Http.Error String)
    | GotWindowWidth Float
    | GotRandomSeed Posix
    | WindowResized Int Int


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading _ ->
            loadingUpdate msg model

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
            in
            ( Playing newModel, newMsg )


loadingUpdate : Msg -> Model -> ( Model, Cmd Msg )
loadingUpdate msg model =
    case ( msg, model ) of
        ( SceneReceived roomId (Ok scene), Loading loading ) ->
            tryStartPlaying { loading | dinerScene = Assets.Loaded scene }

        ( SceneReceived roomId (Err e), Loading loading ) ->
            ( Loading { loading | dinerScene = Assets.Failed ("Oops! Error while loading " ++ sceneUrl roomId) }, Cmd.none )

        ( SpriteSheetReceived roomId (Ok spriteSheet), Loading loading ) ->
            tryStartPlaying { loading | dinerSpriteSheet = Assets.Loaded spriteSheet }

        ( SpriteSheetReceived roomId (Err e), Loading loading ) ->
            ( Loading { loading | dinerSpriteSheet = Assets.Failed ("Oops! Error while loading " ++ spriteSheetUrl roomId) }, Cmd.none )

        ( ZakSourceReceived index (Ok source), Loading loading ) ->
            tryStartPlaying { loading | zakSources = List.setAt index (Assets.Loaded source) loading.zakSources }

        ( ZakSourceReceived index (Err e), Loading loading ) ->
            let
                url =
                    List.getAt index Boot.sourceUrls |> Maybe.withDefault "a .zak source"
            in
            ( Loading { loading | zakSources = List.setAt index (Assets.Failed ("Oops! Error while loading " ++ url)) loading.zakSources }
            , Cmd.none
            )

        ( GotWindowWidth width, Loading loading ) ->
            ( Loading { loading | windowWidth = width }, Cmd.none )

        ( GotRandomSeed time, Loading loading ) ->
            ( Loading { loading | randomSeedMillis = Time.posixToMillis time }, Cmd.none )

        ( WindowResized width _, Loading loading ) ->
            ( Loading { loading | windowWidth = toFloat width }, Cmd.none )

        _ ->
            ( model, Cmd.none )


{-| Only actually starts the game once every independent fetch has landed
(`loading.dinerScene`, `loading.dinerSpriteSheet`, and every entry of
`loading.zakSources`) -- otherwise just keeps waiting, whichever ones
arrived first. `Failed` also just keeps waiting (matches the old
`Maybe`-based behavior: an error only ever updated the displayed message,
never transitioned to `Playing`) -- `Assets.map2`/`allLoaded` naturally
fold a `Failed` through, so this one `case` covers both "still loading"
and "one of them failed" the same way the old wildcard `_` branch did.
-}
tryStartPlaying : LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying loading =
    case
        ( Assets.map2 Tuple.pair loading.dinerScene loading.dinerSpriteSheet
        , Assets.allLoaded loading.zakSources
        )
    of
        ( Assets.Loaded ( dinerScene, dinerSpriteSheet ), Just zakSources ) ->
            let
                modelWithActors =
                    initPlaying loading.windowWidth dinerScene dinerSpriteSheet
                        |> (\model ->
                                { model
                                    | actors = Dict.union World.actors (Actor.objectActors dinerScene.name dinerScene)
                                    , zakState = reseedZakState loading.randomSeedMillis model.zakState
                                }
                           )

                newModel =
                    case Boot.attachBehaviors zakSources modelWithActors.zakEnv modelWithActors.zakState modelWithActors.actors modelWithActors.rooms of
                        Ok ( newActors, newRooms, newZakState ) ->
                            { modelWithActors | actors = newActors, rooms = newRooms, zakState = newZakState }

                        Err _ ->
                            -- As if Engine.Boot's sources had defined nothing -- every
                            -- actor/room just keeps using `Actor.elmDispatch`'s generic
                            -- fallback replies, same as before this module existed.
                            modelWithActors

                -- Delores's real costume, fetched once here (not gating
                -- `Playing` on it finishing, same treatment scene textures
                -- already get) -- there's no per-frame "which costume is
                -- current" re-check the way rooms have, so this is the
                -- only place this fetch ever gets triggered.
                ( modelWithCostumeRequested, costumeCmd ) =
                    ( { newModel | costumeAnimations = Dict.singleton deloresCostumeName Assets.Loading }
                    , Assets.fetchJson (costumeUrl deloresCostumeName) Animation.codec (CostumeAnimationsReceived deloresCostumeName)
                    )
            in
            -- Ready to play
            ( Playing modelWithCostumeRequested, costumeCmd )

        _ ->
            ( Loading loading, Cmd.none )


{-| `Zak.Interpreter.initialWorld` (called once, inside `initPlaying`) is
pure, so `zakState.randomSeed` always starts from the same fixed default
(`Zak.Interpreter.seedState`'s own `Random.initialSeed 0`) -- harmless
for loading itself (nothing in this game's boot-time `enter`/`exit`
hooks calls a `Random.*` native), but real entropy for actual gameplay
has to come from somewhere the interpreter itself can't reach. `millis`
is `loading.randomSeedMillis`, populated by `GotRandomSeed`/`Time.now`
(fired alongside every other `init` `Cmd`) well before either real
`.zak` source or scene asset finishes its own HTTP round trip, so this
almost always overwrites the fixed default with real entropy before the
player can do anything that would call a `Random.*` native itself.
-}
reseedZakState : Int -> State -> State
reseedZakState millis zakState =
    { zakState | randomSeed = Random.initialSeed millis }


playingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
playingUpdate msg model =
    case msg of
        AnimationFrame time ->
            let
                -- Turn into seconds, clamped to a sane maximum -- guards
                -- against two real cases, not just a defensive nicety:
                -- `initPlaying.lastFrameTime` starts at the Unix epoch, so
                -- the very first tick would otherwise compute a dt of
                -- literally billions of seconds (discovered live: it
                -- froze Fx.blindsUp fully "closed" forever, since its own
                -- 0.4s duration is instantly blown through in one huge
                -- step -- see Fx.update -- and sent every dt-driven actor
                -- update just as far out); a backgrounded tab resuming
                -- later would hit the same problem for the same reason.
                dt =
                    min (1 / 15) (toFloat (Time.posixToMillis time - Time.posixToMillis model.lastFrameTime) / 1000)

                room =
                    Zipper.current model.rooms

                actors =
                    Engine.actorsInRoom (Just room.id) model.actors

                newModel =
                    List.foldl
                        (\a accum ->
                            let
                                ( runLock, newActor ) =
                                    Actor.update dt a
                            in
                            { accum | actors = Dict.insert a.id newActor accum.actors }
                                |> Engine.updateRunLock runLock
                        )
                        model
                        actors
                        |> Fx.update dt
                        |> applyChanges dt
                        |> Viewport.update dt
                        |> tickZak dt

                -- Whichever room is current after this tick's `ChangeRoom`
                -- (if any) gets its `Scene`/`SpriteSheet` requested if it
                -- doesn't have them yet -- a no-op (`Cmd.none`, unchanged
                -- dict) for a room already `Loading`/`Loaded`, so calling
                -- this every frame is cheap and never re-fetches. This is
                -- what makes entering a not-yet-visited room lazily fetch
                -- its rendering assets, instead of every room needing to
                -- be fetched upfront like `initPlaying` still does for
                -- the starting room.
                ( modelWithAssetsRequested, assetsCmd ) =
                    requestSceneAssets (Zipper.current newModel.rooms).id newModel
            in
            ( { modelWithAssetsRequested | lastFrameTime = time }
            , assetsCmd
            )

        MouseMoved event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.id model)) model.viewport

                foundActors =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        Engine.inventory model.actors

                    else
                        Engine.actorsInRoom (Just room.id) model.actors
            in
            case Actor.findAt roomPoint foundActors of
                target :: _ ->
                    -- Found an actor under the cursor -- the label previews
                    -- whichever verb a left-click would actually run: the
                    -- armed "use X with" item if one is held, otherwise the
                    -- target's own resolved default verb.
                    let
                        ( verbId, noun2 ) =
                            case model.armedUseWith of
                                Just itemId ->
                                    ( Verb.use_with, Just itemId )

                                Nothing ->
                                    ( Actor.defaultVerb target model.zakState, Nothing )
                    in
                    ( { model
                        | verbLine = Verb.line verbId noun2 model.actors ++ " " ++ target.name
                      }
                    , Cmd.none
                    )

                [] ->
                    -- Nothing under the cursor -- no verb bar means no verb
                    -- to preview, except a still-armed "use X with" item,
                    -- which stays visible as a reminder until it's used.
                    case model.armedUseWith of
                        Just itemId ->
                            ( { model | verbLine = Verb.line Verb.use_with (Just itemId) model.actors }
                            , Cmd.none
                            )

                        Nothing ->
                            ( { model | verbLine = "" }
                            , Cmd.none
                            )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.id model)) model.viewport

                ( inInventory, foundActors ) =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        ( True, Engine.inventory model.actors )

                    else
                        ( False, Engine.actorsInRoom (Just room.id) model.actors )
            in
            -- Don't start another script if we still consuming
            --    changes from previous run
            if List.isEmpty model.pendingChanges then
                case Actor.findAt roomPoint foundActors of
                    target :: _ ->
                        -- Found a clicked actor
                        if event.button == SecondButton then
                            -- Right-click always resolves to a look -- the
                            -- popup verb list this would normally open (the
                            -- real engine's `openVerbsFor`) is deferred.
                            let
                                ( changes, newZakState ) =
                                    Actor.runScript Verb.look_at Nothing target model
                            in
                            ( { model | pendingChanges = changes, zakState = newZakState }
                            , Cmd.none
                            )

                        else
                            case model.armedUseWith of
                                Nothing ->
                                    let
                                        verb =
                                            Actor.defaultVerb target model.zakState
                                    in
                                    if inInventory && verb == Verb.use then
                                        -- Arm "use X with..." -- the next
                                        -- click, on any target, uses this
                                        -- item with it.
                                        ( { model
                                            | armedUseWith = Just target.id
                                            , verbLine = Verb.line Verb.use_with (Just target.id) model.actors
                                          }
                                        , Cmd.none
                                        )

                                    else
                                        let
                                            ( changes, newZakState ) =
                                                Actor.runScript verb Nothing target model
                                        in
                                        ( { model | pendingChanges = changes, zakState = newZakState }
                                        , Cmd.none
                                        )

                                Just itemId ->
                                    -- Consume the armed item against this
                                    -- target, then un-arm -- otherwise, with
                                    -- no verb bar left to reset it, every
                                    -- click afterward would stay stuck in
                                    -- "use X with" mode forever.
                                    let
                                        ( changes, newZakState ) =
                                            Actor.runScript Verb.use_with (Just itemId) target model
                                    in
                                    ( { model | pendingChanges = changes, zakState = newZakState, armedUseWith = Nothing }
                                    , Cmd.none
                                    )

                    [] ->
                        -- Clicked on room instead
                        let
                            changes =
                                case Actor.get Actor.heroId model.actors of
                                    Just hero ->
                                        if Actor.isCloseTo roomPoint hero then
                                            []

                                        else
                                            [ ActorWalkTo Actor.heroId roomPoint False
                                            ]

                                    Nothing ->
                                        []
                        in
                        --
                        ( { model
                            | pendingChanges = changes
                          }
                        , Cmd.none
                        )

            else
                ( model, Cmd.none )

        ActorTextureLoaded url maybeTexture ->
            let
                newActors =
                    Dict.map
                        (\_ actor ->
                            case actor.atlas of
                                FromUrl value ->
                                    if value == url then
                                        case maybeTexture of
                                            Just texture ->
                                                { actor | atlas = Loaded texture }

                                            _ ->
                                                -- @@TODO Turn into atlas = Atlas.Error "Cannot load..."
                                                actor

                                    else
                                        actor

                                _ ->
                                    actor
                        )
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        RoomTextureLoaded name maybeTexture ->
            let
                newTextures =
                    case maybeTexture of
                        Just texture ->
                            Dict.insert name texture model.textures

                        Nothing ->
                            -- Debug.log ("Cannot find texture " ++ name) model.textures
                            model.textures
            in
            ( { model | textures = newTextures }, Cmd.none )

        SceneReceived roomId (Ok scene) ->
            -- Records the result, then immediately triggers the next
            -- stage itself (`requestSpriteSheet`) -- `requestSceneAssets`
            -- (called every `AnimationFrame`) *also* re-checks this as a
            -- safety net for the one case that never goes through this
            -- handler at all (the starting room, pre-seeded `Loaded` by
            -- `initPlaying`) -- `Assets.request` is idempotent, so
            -- triggering from both places is safe, never a double-fetch.
            requestSpriteSheet scene.sheet { model | scenes = Dict.insert roomId (Assets.Loaded scene) model.scenes }

        SceneReceived roomId (Err _) ->
            ( { model | scenes = Dict.insert roomId (Assets.Failed ("Oops! Error while loading " ++ sceneUrl roomId)) model.scenes }
            , Cmd.none
            )

        CostumeAnimationsReceived name (Ok animations) ->
            -- Same shape as `SceneReceived`'s `Ok` case -- record, then
            -- trigger the next stage. Unlike scenes, there's no per-frame
            -- re-check for costumes (no "which costume is current"
            -- concept exists yet), so this handler triggering the next
            -- stage itself is the *only* thing that advances a costume
            -- past its first stage -- not just a safety net.
            let
                modelWithAnimations =
                    { model | costumeAnimations = Dict.insert name (Assets.Loaded animations) model.costumeAnimations }
            in
            case List.head animations |> Maybe.map .sheet of
                Just sheet ->
                    requestSpriteSheet sheet modelWithAnimations

                Nothing ->
                    ( modelWithAnimations, Cmd.none )

        CostumeAnimationsReceived name (Err _) ->
            ( { model | costumeAnimations = Dict.insert name (Assets.Failed ("Oops! Error while loading costume " ++ name)) model.costumeAnimations }
            , Cmd.none
            )

        SpriteSheetReceived sheet (Ok spriteSheet) ->
            -- Same reasoning as `SceneReceived`'s `Ok` case above.
            requestTexture sheet spriteSheet { model | spriteSheets = Dict.insert sheet (Assets.Loaded spriteSheet) model.spriteSheets }

        SpriteSheetReceived sheet (Err _) ->
            ( { model | spriteSheets = Dict.insert sheet (Assets.Failed ("Oops! Error while loading sprite sheet " ++ sheet)) model.spriteSheets }
            , Cmd.none
            )

        GLTextureReceived sheet (Ok texture) ->
            ( { model | glTextures = Dict.insert sheet (Assets.Loaded texture) model.glTextures }
            , Cmd.none
            )

        GLTextureReceived sheet (Err _) ->
            ( { model | glTextures = Dict.insert sheet (Assets.Failed ("Oops! Error while loading atlas texture for " ++ sheet)) model.glTextures }
            , Cmd.none
            )

        WindowResized width _ ->
            ( resizeViewportAndHud (toFloat width) model, Cmd.none )

        GotWindowWidth width ->
            ( resizeViewportAndHud width model, Cmd.none )

        _ ->
            ( model, Cmd.none )


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model


{-| Advances every currently-suspended Zak thread by one scheduler step
(same as `Tools/ZakRunner.elm`'s own `Tick` handler), then drains and
applies whatever `Engine.Actor`'s natives (`say_line`/`shut_up`/`walk_to`)
queued this tick — the "point 3" effect bridge: `Interpreter.drainEffects`
hands back plain `Effect`s, `Engine.Load.toWorldChange` decodes each into
a real `WorldChange` (silently dropping anything unrecognized — there's
no script left running by this point to raise an error against), and the
result joins `pendingChanges` the same way a click-driven verb script's
own changes already do.

No script actually *calls* into this world yet — nothing calls
`Interpreter.run`/`runIncremental` from this module, so `model.zakState`
starts and stays threadless until dispatch (a separate, not-yet-built
piece) exists — but ticking/draining unconditionally, every frame, from
day one means this whole path is already live and exercised by the time
dispatch lands, rather than a second integration step done later.

Per-thread runtime errors from a bad resume are silently dropped, same
as `ZakRunner`'s own choice and for the same reason — nothing here has
a second, parallel error channel to surface them through yet.
-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        ( state1, _ ) =
            Interpreter.tick dt model.zakState

        ( effects, state2 ) =
            Interpreter.drainEffects state1

        changes =
            List.filterMap Load.toWorldChange effects
    in
    { model | zakState = state2, pendingChanges = model.pendingChanges ++ changes }


applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    if model.runLock > 0 then
        -- Save changes for next frame
        { model | pendingChanges = changes }

    else
        case changes of
            change :: rest ->
                case change of
                    ActorSay actorId text wait ->
                        let
                            newActors =
                                Engine.updateActor actorId (Actor.setBalloon text wait) model.actors

                            newModel =
                                { model
                                    | actors = newActors
                                }
                                    |> Engine.updateRunLock
                                        (if wait then
                                            1

                                         else
                                            0
                                        )
                        in
                        applyChangesHelp dt rest newModel

                    ActorPickUp itemId ->
                        let
                            newActors =
                                Engine.updateActor itemId
                                    (\a ->
                                        let
                                            itemsCount =
                                                Engine.inventory model.actors
                                                    |> List.length

                                            newPosition =
                                                Hud.nextItemPosition model.hud itemsCount
                                        in
                                        -- Set new item position so we mantain insert order
                                        --   and we can keep clicking within inventory too
                                        a
                                            |> Actor.setRoom inventoryId
                                            |> Actor.setPosition newPosition
                                    )
                                    model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    ActorWalkTo actorId target wait ->
                        let
                            newActors =
                                Engine.updateActor actorId
                                    (Actor.walkTo target)
                                    model.actors

                            newModel =
                                { model
                                    | actors = newActors
                                }
                                    |> Engine.updateRunLock
                                        (if wait then
                                            1

                                         else
                                            0
                                        )
                        in
                        applyChangesHelp dt rest newModel

                    ChangeRoom actorId doorId ->
                        let
                            door =
                                Actor.getSafe doorId model.actors
                        in
                        case door.roomId of
                            Just roomId ->
                                case Scene.find roomId model.rooms of
                                    Just newRooms ->
                                        let
                                            room =
                                                Zipper.current newRooms

                                            scaling =
                                                sceneScalingFor (loadedSceneAssets roomId model)

                                            height =
                                                canvasHeightFor (loadedSceneAssets roomId model)

                                            width =
                                                canvasWidthFor model.windowWidth scaling

                                            newViewport =
                                                Viewport.init width height room.width room.height
                                                    |> Viewport.setFollowMode actorId

                                            newActors =
                                                Engine.updateActor actorId (Actor.placeIntoRoom (Actor.absUsePosition door) (Direction.opposite door.useDirection) roomId) model.actors

                                            -- Queue changes found in room "exit" and "enter" scripts
                                            -- (Zak-first, same fallback shape Actor.runScript uses)
                                            ( exitChanges, zakState1 ) =
                                                Scene.runExit room actorId model.zakState

                                            ( enterChanges, zakState2 ) =
                                                Scene.runEnter room actorId zakState1

                                            nextChanges =
                                                List.concat [ rest, exitChanges, [ StartFx Fx.blindsUp ], enterChanges ]
                                        in
                                        applyChangesHelp dt
                                            nextChanges
                                            { model
                                                | viewport = newViewport
                                                , rooms = newRooms
                                                , actors = newActors
                                                , zakState = zakState2
                                            }

                                    Nothing ->
                                        -- Stop consuming changes and just show an error
                                        { model | pendingChanges = [ ScriptError ("Cannot find room " ++ roomId ++ " to change to") ] }

                            Nothing ->
                                -- Stop consuming changes and just show an error
                                { model | pendingChanges = [ ScriptError ("Door " ++ door.id ++ " is not in room") ] }

                    ActorSetSprite actorId spriteIndex ->
                        let
                            newActors =
                                Engine.updateActor actorId
                                    (\actor ->
                                        let
                                            newSprites =
                                                case Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites of
                                                    Just zipper ->
                                                        zipper

                                                    Nothing ->
                                                        Zipper.first actor.sprites
                                        in
                                        { actor | sprites = newSprites }
                                    )
                                    model.actors
                        in
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest { model | actors = newActors }

                    ActorTagUpdate actorId fn ->
                        let
                            newActors =
                                Engine.updateActor actorId fn model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    Wait timeout ->
                        -- Timeout expired?
                        if timeout > 0 then
                            let
                                newChanges =
                                    Wait (timeout - dt) :: rest
                            in
                            { model | pendingChanges = newChanges }

                        else
                            applyChangesHelp dt rest model

                    -- WaitFor signalId ->
                    --     -- Signal broadcasted?
                    --     if Set.member signalId model.signals then
                    --         let
                    --             newSignals =
                    --                 Set.remove signalId model.signals
                    --         in
                    --         -- Consume mext change
                    --         applyChangesHelp dt rest { model | signals = newSignals }
                    --     else
                    --         model
                    ActorSetDirection actorId direction ->
                        let
                            newActors =
                                Engine.updateActor actorId
                                    (\actor ->
                                        let
                                            spriteIndex =
                                                Direction.toInt direction

                                            newSprites =
                                                case Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites of
                                                    Just zipper ->
                                                        zipper

                                                    Nothing ->
                                                        Zipper.first actor.sprites
                                        in
                                        actor
                                            |> Actor.setDirection direction
                                            |> Actor.setSprites newSprites
                                    )
                                    model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    ScriptError _ ->
                        applyChangesHelp dt rest model

                    SilenceAllActors ->
                        applyChangesHelp dt rest
                            { model | actors = Dict.map (\_ -> Actor.silence) model.actors }

                    StartFx fx ->
                        let
                            newModel =
                                model
                                    |> setFx fx
                                    |> Engine.lock
                        in
                        applyChangesHelp dt rest newModel

            [] ->
                -- No more changes to apply
                { model | pendingChanges = [] }


toRoomPoint point scaling viewport =
    point
        |> Geometry.toVec2
        |> Vector2.scale (1 / scaling)
        |> Vector2.add (Viewport.translation viewport)


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading loading ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text loading.message ]
                ]


playingView : PlayingModel -> Html Msg
playingView model =
    H.main_ []
        [ H.div [ A.class "room" ]
            [ sceneView model
            ]
        ]


canvasOptions : Int -> Int -> Zipper Room -> { width : Int, height : Int, textures : List (Texture.Source Msg) }
canvasOptions physicalWidth physicalHeight rooms =
    let
        textures =
            List.concat
                [ World.roomTextures rooms RoomTextureLoaded
                , World.actorTextures ActorTextureLoaded
                ]
    in
    { width = physicalWidth
    , height = physicalHeight
    , textures = textures
    }


mouseOptions : EventOptions
mouseOptions =
    { stopPropagation = True
    , preventDefault = True
    }


{-| Delores's own entities for this frame (`body` + `head1`, plus
conditionally `blink` -- 0, 2, or 3 total), if everything needed to draw
her has actually loaded: her `CostumeAssets` (Step 1's own loading
cascade) and her live
`Actor` (for `position`/`direction`/`isWalking`). `[]` when either hasn't
resolved -- e.g. her costume hasn't finished loading yet, or
(structurally impossible today, but not assumed away) she has no live
`Actor` at all -- just means she isn't added to this frame's entity list,
not a crash. Not gated on which room she's actually in: the caller
(`sceneView`) only calls this for a room that already has
`Just SceneAssets`, and Delores is the only actor ever placed in such a
room today (see this codebase's own plan history).
-}
deloresEntity : Mat4 -> Vec2 -> PlayingModel -> List ( Int, WebGL.Entity )
deloresEntity projectionMatrix camera model =
    case ( loadedCostumeAssets deloresCostumeName model, Actor.get Actor.heroId model.actors ) of
        ( Just costumeAssets, Just actor ) ->
            let
                ( _, flip ) =
                    poseSuffix actor.direction

                animationName =
                    deloresAnimationName actor

                buildEntity zOrder geometry =
                    ( zOrder, Scene.frameEntity projectionMatrix camera costumeAssets.texture actor.position flip geometry )

                body =
                    deloresLayerFrame model.lastFrameTime costumeAssets.spriteSheet animationName deloresBodyLayerName costumeAssets.animations
                        |> Maybe.map (buildEntity deloresZOrder)

                head =
                    deloresLayerFrame model.lastFrameTime costumeAssets.spriteSheet animationName deloresHeadLayerName costumeAssets.animations
                        |> Maybe.map (buildEntity (deloresZOrder + 1))

                blink =
                    if isBlinking model.lastFrameTime && not (Actor.isWalking actor) then
                        deloresLayerFrame model.lastFrameTime costumeAssets.spriteSheet animationName deloresBlinkLayerName costumeAssets.animations
                            |> Maybe.map (buildEntity (deloresZOrder + 2))

                    else
                        Nothing
            in
            List.filterMap identity [ body, head, blink ]

        _ ->
            []


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        room =
            Zipper.current model.rooms

        actors =
            Engine.actorsInRoom (Just room.id) model.actors

        -- A room whose real `Scene`/`SpriteSheet`/`Texture` have all
        -- loaded renders via one fully z-sorted WebGL canvas (`Engine
        -- .Scene.entitiesWithZOrder`, combined with Delores's own entity
        -- below). Every other room (no matching `Scene` at all, or
        -- still loading/failed -- see `requestSceneAssets`) draws
        -- nothing here -- `Room.render`'s old flat-PNG/placeholder
        -- `Canvas` fallback was dropped, not kept, once `Room.elm`
        -- itself was merged away.
        maybeSceneAssets =
            loadedSceneAssets room.id model

        -- Delores renders as a real WebGL entity, not a `Canvas` sprite,
        -- once her room has `Just SceneAssets` -- excluded here so she
        -- doesn't draw twice (see `deloresEntity`'s own doc for why this
        -- is safe: she's the only actor ever placed in a WebGL room
        -- today). A room with no `Scene` at all never takes this branch,
        -- and keeps drawing every one of its own actors via `Canvas`
        -- exactly as before (no such room exists in `World.actors`/
        -- `World.rooms` today, now that `TestRoom`/`TestRoom2` -- the
        -- last ones that did -- have been removed).
        canvasActors =
            case maybeSceneAssets of
                Just _ ->
                    actors |> List.filter (\actor -> actor.id /= Actor.heroId)

                Nothing ->
                    actors

        -- The camera window itself: `scaling` is the current room's own
        -- authored pixels-per-unit (`sceneScalingFor`), `height` its own
        -- authored room height (`canvasHeightFor` -- always shown in
        -- full, no vertical letterboxing/panning), and `width` however
        -- much of the room's own horizontal extent fits the page's
        -- actual width at that scaling (`canvasWidthFor`) -- spanning
        -- the full page width is the point (`model.windowWidth`), not a
        -- fixed size. `physicalWidth`/`physicalHeight` are that same
        -- window in real screen pixels -- both canvases' own backing
        -- buffers, so their pixels line up 1:1.
        scaling =
            sceneScalingFor maybeSceneAssets

        height =
            canvasHeightFor maybeSceneAssets

        width =
            canvasWidthFor model.windowWidth scaling

        physicalWidth =
            round (width * scaling)

        physicalHeight =
            round (height * scaling)

        attrs =
            [ A.class "room__canvas"
            , A.tabindex 0
            , Mouse.onClick MouseClicked
            , Mouse.onWithOptions "contextmenu" mouseOptions MouseClicked
            , Mouse.onMove MouseMoved
            ]
    in
    H.div
        [ A.style "position" "relative"

        -- Establishes a real stacking context (position:relative alone
        -- doesn't) so the negative/positive z-index scene layers below
        -- stay scoped to *this* wrapper -- without it, a negative
        -- z-index child can escape to the page's own root stacking
        -- context instead of just sitting behind this wrapper's canvas.
        , A.style "z-index" "0"
        ]
        (List.concat
            [ case maybeSceneAssets of
                Just assets ->
                    let
                        cameraOffset =
                            Viewport.translation model.viewport

                        projectionMatrix =
                            projection width height

                        -- One combined, fully z-sorted list -- the
                        -- scene's own entities plus Delores's own
                        -- entities (`body` + `head1`, plus,
                        -- conditionally, `blink` -- see `deloresEntity`'s
                        -- own doc), sorted together by the shared numeric sort
                        -- key both carry. Replaces the old
                        -- `entitiesBehindActors`/`entitiesInFrontOfActors`
                        -- pair (and their two separate, DOM-stacked
                        -- WebGL canvases sandwiching the `Canvas`
                        -- actor layer) -- actors now render as real
                        -- entities in this same list instead.
                        entities =
                            (Scene.entitiesWithZOrder projectionMatrix cameraOffset assets.texture assets.spriteSheet assets.scene
                                ++ deloresEntity projectionMatrix cameraOffset model
                                ++ Fx.entitiesWithZOrder projectionMatrix width height model.fx
                            )
                                |> List.sortBy Tuple.first
                                |> List.map Tuple.second
                    in
                    -- Negative: sits behind the `Canvas` element below,
                    -- which (for a WebGL room) now only ever draws
                    -- `Fx`/`Hud` -- both meant to sit on top of the
                    -- whole scene, Delores included.
                    [ webglLayer -1 physicalWidth physicalHeight entities ]

                Nothing ->
                    []
            , [ Canvas.toHtmlWith
                    (canvasOptions physicalWidth physicalHeight model.rooms)
                    attrs
                    [ Canvas.group
                        [ Advanced.transform
                            -- It is important to first scale *then* translate
                            --   so we can keep logical (game) px values while
                            --   doing viewport movement.
                            [ Advanced.scale scaling scaling
                            , Viewport.toTransform model.viewport
                            ]
                        , Advanced.imageSmoothing False
                        ]
                        [ case maybeSceneAssets of
                            Just _ ->
                                -- Big enough to cover the whole visible
                                -- (and panned-past) room regardless of
                                -- how wide the page/window is.
                                Canvas.clear ( -width * 2, -height * 2 ) (width * 5) (height * 5)

                            Nothing ->
                                -- No Canvas-rendered fallback any more (`Room.render`
                                -- was dropped along with the rest of `Room.elm`'s own
                                -- Canvas-drawing code, per this codebase's direction
                                -- of dropping Canvas rendering entirely) -- a
                                -- Scene-less room just draws nothing here.
                                Canvas.group [] []
                        , renderActors model.lastFrameTime room.scaling canvasActors
                        ]
                    , Canvas.group
                        -- Do not move HUD with viewport
                        [ Advanced.transform [ Advanced.scale scaling scaling ]
                        , Advanced.imageSmoothing False
                        ]
                        [ Hud.render model ]
                    ]
              ]
            , renderBalloons model
            , renderHotspots model
            ]
        )


{-| An orthographic projection mapping room-space pixels (top-left
origin, X right, Y down -- the same logical `width`x`height` camera
window `Viewport`/the `Canvas` group already render into) to WebGL clip
space. `bottom`/`top` are swapped from what "top-left origin, Y-down"
would naively suggest (`0` then `height`) specifically to flip Y --
WebGL's own clip space has Y pointing *up*, so without this swap
everything would render upside down relative to the `Canvas`-drawn
actors sharing the same camera-subtracted coordinates. Takes `width`/
`height` as arguments (recomputed each `sceneView` call) rather than
being a fixed top-level constant, now that the camera window itself
resizes with the page.
-}
projection : Float -> Float -> Mat4
projection width height =
    Mat4.makeOrtho2D 0 width height 0


{-| One WebGL canvas layer, stacked at the exact same position as the
`elm-canvas` canvas it shares the DOM with (`position: absolute; top:0;
left:0`) -- `zIndex < 0` paints behind the `Canvas`-drawn actors,
`zIndex > 0` in front, per ordinary CSS stacking rules (`.room__canvas`'s
own CSS sets no `position`/`z-index` of its own, and `.balloon`'s
`z-index: 10` sits safely above either). `physicalWidth`/`physicalHeight`
must exactly match `canvasOptions`' own `Canvas.toHtmlWith` buffer size
so the two canvases' pixels line up 1:1 -- `projection` alone (mapping
the logical camera window to the whole clip-space window) is what makes
the GPU upscale to fill it, no CSS `transform: scale(...)` needed.
`display: block` avoids the couple of stray pixels of whitespace a
`<canvas>`'s default `display: inline` leaves below it (`.room__canvas
canvas`'s own CSS rule sets this for the `elm-canvas` canvas already;
this one isn't inside that selector, so it needs its own).
-}
webglLayer : Int -> Int -> Int -> List WebGL.Entity -> Html Msg
webglLayer zIndex physicalWidth physicalHeight entities =
    WebGL.toHtmlWith
        [ WebGL.alpha True, WebGL.clearColor 0 0 0 0 ]
        [ A.width physicalWidth
        , A.height physicalHeight
        , A.style "position" "absolute"
        , A.style "top" "0"
        , A.style "left" "0"
        , A.style "z-index" (String.fromInt zIndex)
        , A.style "pointer-events" "none"
        , A.style "display" "block"
        ]
        entities


{-| A sprite sheet's atlas image (`SpriteSheets/<image>`, per its own
`meta.image`) -- a plain CSS `background-image` URL the browser fetches
itself, no separate `Http.get`/`Canvas.Texture` needed for the pixels
themselves, only for the sheet's own frame-rect JSON (`spriteSheetUrl`).
-}
imageUrlFor : SpriteSheet -> String
imageUrlFor spriteSheet =
    "./SpriteSheets/" ++ spriteSheet.image


{-| Sort actors using pivot Y position leveraging the painter algo.
-}
renderActors : Posix -> Scale -> List Actor -> Renderable
renderActors time scaling actors =
    actors
        |> List.filterMap
            (\actor ->
                if actor.visible then
                    let
                        -- Take absolute pivot position as reference
                        pivotPosition =
                            Actor.absPivot actor

                        scaleFactor =
                            if actor.allowsScaling then
                                let
                                    fraction =
                                        (pivotPosition.y - scaling.minY) / (scaling.maxY - scaling.minY)
                                in
                                Geometry.lerp scaling.minScale scaling.maxScale fraction
                                    |> clamp scaling.minScale scaling.maxScale

                            else
                                1.0
                    in
                    -- Use zOrder as multipler to move forward actor regardless of Y positiion
                    Just ( pivotPosition.y * actor.zOrder, Actor.render time scaleFactor actor )

                else
                    Nothing
            )
        |> List.sortBy (\( y, _ ) -> y)
        |> List.map Tuple.second
        |> Canvas.group []



renderBalloons : PlayingModel -> List (Html Msg)
renderBalloons model =
    let
        room =
            Zipper.current model.rooms

        scaling =
            sceneScalingFor (loadedSceneAssets room.id model)

        translation =
            Viewport.translation model.viewport
    in
    Dict.map (\_ actor -> Actor.renderBalloon scaling actor translation)
        model.actors
        |> Dict.values


{-| DEBUG: flip off to remove the hotspot-outline overlay below.
-}
debugShowHotspots : Bool
debugShowHotspots =
    True


{-| DEBUG: a thin 1px red border around every current-room actor's real,
absolute hotspot rect (`Actor.absHotspot`) -- lets a click's own target
area be checked visually against where it's actually authored to be,
using the exact same screen-space math `Actor.renderBalloon` already
proves out (`(position - translation) * scaling`). Skips actors with no
real hotspot at all (`Geometry.rectZero`, `Actor.make`'s own default) so
this doesn't draw a stray 0x0 box for every non-interactive actor.
-}
renderHotspots : PlayingModel -> List (Html Msg)
renderHotspots model =
    if not debugShowHotspots then
        []

    else
        let
            room =
                Zipper.current model.rooms

            scaling =
                sceneScalingFor (loadedSceneAssets room.id model)

            translation =
                Viewport.translation model.viewport
        in
        Engine.actorsInRoom (Just room.id) model.actors
            |> List.filter (\actor -> actor.hotspot /= Geometry.rectZero)
            |> List.map (renderHotspot scaling translation)


renderHotspot : Float -> Vec2 -> Actor -> Html Msg
renderHotspot scaling translation actor =
    let
        rect =
            Actor.absHotspot actor

        p =
            Vector2.sub rect.position translation
                |> Vector2.scale scaling
    in
    H.div
        [ A.style "position" "absolute"
        , A.style "left" (String.fromFloat p.x ++ "px")
        , A.style "top" (String.fromFloat p.y ++ "px")
        , A.style "width" (String.fromFloat (rect.width * scaling) ++ "px")
        , A.style "height" (String.fromFloat (rect.height * scaling) ++ "px")
        , A.style "border" "1px solid red"
        , A.style "box-sizing" "border-box"
        , A.style "pointer-events" "none"
        , A.style "z-index" "5"
        ]
        [ H.div
            [ A.style "position" "absolute"
            , A.style "left" "0"
            , A.style "top" "-14px"
            , A.style "color" "red"
            , A.style "background" "rgba(0,0,0,0.6)"
            , A.style "font-size" "11px"
            , A.style "line-height" "13px"
            , A.style "white-space" "nowrap"
            , A.style "padding" "0 2px"
            ]
            [ H.text actor.id ]
        ]


-- renderCamera : Camera -> Renderable
-- renderCamera c =
--     let
--         r =
--             6
--     in
--     Canvas.shapes [ Setting.stroke Color.darkOrange ]
--         [ Canvas.path ( c.x, c.y - r / 2 )
--             [ Canvas.lineTo ( c.x, c.y + r / 2 )
--             , Canvas.moveTo ( c.x - r / 2, c.y )
--             , Canvas.lineTo ( c.x + r / 2, c.y )
--             ]
--         , Canvas.circle ( c.x, c.y ) r
--         ]


subscriptions : Model -> Sub Msg
subscriptions model =
    case model of
        Playing _ ->
            Sub.batch [ E.onAnimationFrame AnimationFrame, E.onResize WindowResized ]

        Loading _ ->
            E.onResize WindowResized


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
