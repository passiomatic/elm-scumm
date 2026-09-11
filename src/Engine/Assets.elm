module Engine.Assets exposing (LoadStatus(..), allLoaded, fetchJson, fetchText, fetchTexture, map2, request)

{-| A shared way to fetch a remote asset (JSON, plain text, or a WebGL
texture) and track its loading state — replacing the ad hoc pattern
`Main.elm` used to hand-roll on its own (a `Maybe`-per-field
`LoadingModel` plus a bespoke tuple match in `tryStartPlaying`). Not
applied to `Tools/AnimationStudio.elm`/`Tools/SceneStudio.elm`'s own
separately-invented `RemoteAsset` type — those tools don't render via
WebGL and don't need this module; deliberately left alone.
-}

import Codec exposing (Codec)
import Dict exposing (Dict)
import Http
import Task
import WebGL.Texture as Texture exposing (Texture)


{-| One asset's loading state. `Failed` carries a caller-supplied message
(not an auto-formatted `Http.Error`) so call sites keep control over how
an error reads to a player — matching what `Main.elm`'s own error
messages ("Oops! Error while loading ...") already do today.
-}
type LoadStatus a
    = NotAsked
    | Loading
    | Failed String
    | Loaded a


{-| Fetch and decode a JSON asset — wraps `Http.get`/`Http.expectJson`,
the exact call every JSON fetch in this codebase (`SaveGame`, `Scene`,
`SpriteSheet`, `Animation`) already makes by hand.
-}
fetchJson : String -> Codec a -> (Result Http.Error a -> msg) -> Cmd msg
fetchJson url codec toMsg =
    Http.get
        { url = url
        , expect = Http.expectJson toMsg (Codec.decoder codec)
        }


{-| Fetch a plain-text asset (a `.zak` source file) — wraps
`Http.get`/`Http.expectString`.
-}
fetchText : String -> (Result Http.Error String -> msg) -> Cmd msg
fetchText url toMsg =
    Http.get
        { url = url
        , expect = Http.expectString toMsg
        }


{-| Fetch a texture for use as a WebGL `sampler2D` uniform — wraps
`WebGL.Texture.load` (a `Task`, not a `Cmd`-producing `Http` call like
the other two fetchers here) via `Task.attempt`. Uses `nearest`
filtering and `clampToEdge` wrapping rather than the library's own
`defaultOptions`/`nonPowerOfTwoOptions`: every real atlas in this project
(`SpriteSheets/*.png`) is a tightly-packed, non-power-of-two image (WebGL1
can't wrap/mipmap those, hence `clampToEdge`), and this is pixel art
scaled up 4x on screen -- `nearest` (not `nonPowerOfTwoOptions`'s own
`linear` magnify) keeps it crisp instead of blurring it, matching every
other renderer in this codebase (`Advanced.imageSmoothing False` in
`Main.elm`'s `Canvas` groups, `image-rendering: pixelated` in
`Tools/SceneStudio.elm`/`AnimationStudio.elm`).
-}
fetchTexture : String -> (Result Texture.Error Texture -> msg) -> Cmd msg
fetchTexture url toMsg =
    Texture.loadWith
        { magnify = Texture.nearest
        , minify = Texture.nearest
        , horizontalWrap = Texture.clampToEdge
        , verticalWrap = Texture.clampToEdge
        , flipY = True
        }
        url
        |> Task.attempt toMsg


{-| Kicks off a fetch only if `key` doesn't already have a settled or
in-flight status (`Loading`/`Loaded`/`Failed`) in `statuses`, and marks it
`Loading` when it does — the piece that turns "fetch once at boot" into
"fetch lazily, cached." `Failed` deliberately does NOT retry
automatically: a caller like `Main.elm`'s `requestSceneAssets`, called
every `AnimationFrame`, would otherwise hammer a genuinely-failing URL
60 times a second forever. `fetch` is whatever `Assets.fetchJson`/
`fetchText` call actually performs the request for this key (callers
supply it, since the URL/decoder/`Msg` differ per asset).
-}
request : String -> Dict String (LoadStatus a) -> (String -> Cmd msg) -> ( Dict String (LoadStatus a), Cmd msg )
request key statuses fetch =
    case Dict.get key statuses of
        Just NotAsked ->
            ( Dict.insert key Loading statuses, fetch key )

        Just _ ->
            ( statuses, Cmd.none )

        Nothing ->
            ( Dict.insert key Loading statuses, fetch key )


{-| Combines two independent `LoadStatus`es into one, the shape every
"wait for N fetches" join in this codebase actually needs (Main.elm's
`SaveGame`+`SceneAssets` gate, `SceneAssets`'s own `Scene`+`SpriteSheet`
join). A `Failed` on either side wins over a still-`Loading` other side,
since there's no reason to keep waiting on a fetch that can no longer
matter.
-}
map2 : (a -> b -> c) -> LoadStatus a -> LoadStatus b -> LoadStatus c
map2 f statusA statusB =
    case ( statusA, statusB ) of
        ( Loaded a, Loaded b ) ->
            Loaded (f a b)

        ( Failed message, _ ) ->
            Failed message

        ( _, Failed message ) ->
            Failed message

        _ ->
            Loading


{-| `Just` every loaded value, in order, only if every status in the
list is `Loaded` — `Nothing` otherwise (still loading, or one failed).
-}
allLoaded : List (LoadStatus a) -> Maybe (List a)
allLoaded statuses =
    case statuses of
        [] ->
            Just []

        (Loaded a) :: rest ->
            allLoaded rest |> Maybe.map ((::) a)

        _ ->
            Nothing
