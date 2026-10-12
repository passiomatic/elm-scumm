module Engine.Animation exposing
    ( Animation
    , Content(..)
    , Current
    , Layer
    , Playback(..)
    , animationCodec
    , codec
    , find
    , frameAt
    , isFinished
    , layers
    , looping
    , offsetAt
    , resolve
    , resting
    , suffix
    )

{-| Animations, and playing them.

The data is DeloresDev's real "Actor animation rig" format — `Animation/<Name>.json`
(confirmed against the real, complete `Animation/DeloresAnimation.json`,
101 named animations; matches `design/DeloresDev Engine Overview.md`'s own
documented shape, lines 187-215). Despite the `.json` extension this file
isn't valid JSON as authored — unquoted keys, no commas between entries,
a bare (unwrapped) pair of top-level fields instead of one root object,
and `NULL` instead of `null` — so each costume in `Game/Animation/` is
converted to real JSON by `scripts/convert_animation.py`; this module
only ever decodes real JSON.

**Playing an animation is TWP's `Anim` (`engines/twp/scenegraph.cpp`).**
`Current` is what an actor shows, by name, and `Playback` how it plays.
Nothing advances per tick: `frameAt` works the frame out from the time,
`isFinished` says when a non-looping one has played through, and
`offsetAt` gives a layer frame's offset. A `Frames` animation plays as
one layer (`layers`), as TWP's `Anim` plays an animation's own frames and
its child layers alike.

**Flattened to one `Animation` type — no separate file-level wrapper.**
The JSON root is `{"sheet": "...", "animations": [...]}`; rather than a
second type whose only real content beyond `List Animation` is that one
`sheet` string, `sheet` is denormalized onto every decoded `Animation`
(`codec`'s own type is `Codec (List Animation)`, not a record — it reads
`sheet` once and copies it onto each entry). Confirmed a good fit by
checking the real, related ScummVM `engines/twp` engine source
(`engines/twp/objectanimation.h`): its actual `ObjectAnimation` struct
carries `sheet` on every node, not just a root wrapper.

**Not fully recursive, unlike `engines/twp`'s real struct.** That struct
is genuinely recursive — `layers : Array<ObjectAnimation>`, i.e. a
"layer" is the very same type as a top-level animation, arbitrarily
nestable. Elm can't express that directly as a record `type alias`
(`layers : List Animation` inside `Animation`'s own alias is a compiler
error — "infinite type"); true recursion needs a wrapped custom type
(`type Animation = Animation {...}`), losing plain `.field` dot-access
everywhere in favor of pattern-matching/accessor functions. The real,
complete `DeloresAnimation.json` never nests a `"layers"` key inside a
layer (checked: 0 of several hundred), so `Layer` stays its own,
separate, non-recursive type — real-engine precedent for deeper nesting
noted here, not built against, since nothing evidences a need for it yet.

**`frames`/`layers`/`offsets`/`triggers` are plain lists (default `[]`),
not `Maybe (List a)`** — checked against the same `engines/twp` struct:
all are ordinary default-constructed arrays in the real C++ (`Common
::StringArray frames; Common::Array<ObjectAnimation> layers;`, no
`Optional`/nullable wrapper there either), so "absent" and "empty" aren't
meant to be distinguished. `fps`/`flags` stay `Maybe Int` though — those really are
sentinel-default primitives in the C++ (`float fps = 0.f; int flags =
0;`), and inventing a specific default number in Elm without evidence of
what it should mean would be guessing.

**An animation is either frames or layers (`Content`), never both.** The
real struct has `frames` and `layers` side by side on the same node, but
the data never uses both: across DeloresDev's 18 costume files, 328
animations are layers-only, 14 frames-only (`DeloresDancingAnimation`,
`DeloresGetHitAnimation`, `DeloresVomitAnimation`: flat animations inside
character costumes) and none both; scene objects are always frames-only.
So the shape is per animation, not per costume or per kind of actor, and
decoding an entry with both fails rather than picking one.

**Reused by `Engine.Scene` for `Bank.json`'s own `objects[].animations`**
— those are always flat (`{"name": "closed", "frames": [...]}`, no
`"layers"` key at all in any of the 28 real entries checked), fitting
`Animation`'s `frames`-without-`layers` shape exactly, with `Engine
.Scene.Scene.sheet` denormalized onto each one the same way `codec`
already denormalizes this module's own root `sheet`. `Bank.json`'s own
per-object animation entries also have `loop`/`layer` keys (`loop: 1`
once, on `trashcanFire`'s `"fire"` animation; `layer: 2` three times, all
on debug `astar_*` pathfinding markers). **`loop` is now decoded** (see
`Animation.loop`, below) — resolved once real, non-hypothetical evidence
showed up in `Game/Diner.json` (the scene the game actually loads,
not this design-only reference asset): `loop: 1` appears 11 times there,
across `hotDog1`-`4` and `fireball`/`fireball1`-`6`, and drives real
ambient/default-animation looping now that objects render through the
same live pipeline actors do (see `Engine.Actor.toEntity`).
`layer` stays undecoded — still genuinely inexpressible without a field
`Animation` doesn't otherwise need, and still only ever seen on debug
pathfinding markers, not real rendered content.

**Also found while checking the real data, independent of the flattening
question**: a top-level animation entry can carry `flags` too (e.g.
`{"flags": 1, "name": "stand_front", "layers": [...]}`, no `frames` key
at that level at all) — missed in an earlier pass of this module, fixed
here.

**Still not decoded, no evidence of need**: `frameIndex` — a real field
on `engines/twp`'s `ObjectAnimation`, but absent from every entry in the
real, complete `DeloresAnimation.json` (checked), and from every real
`Diner.json` entry checked while adding `loop` too.

**Resolved: `offsets` decode as real `Vec2`s, not raw strings.**
DeloresDev's own `"{x,y}"` vector-string encoding (594 real occurrences,
all plain integer pairs, checked) doesn't match `AltMath.Vector2.Extra
.codec`'s `{"x": ..., "y": ...}` object shape directly — so, the same
reshaping this session has applied to `Bank.json` repeatedly
(`size`/`roomBounds`/`objects[].position`/`kind`), the converter
writes the object shape instead, letting `offsets` reuse the one shared
`Vec2` codec rather than a bespoke string parser. It also flips their y
into scene space (top-down), as the scene converter does for object
offsets: DeloresDev's point y up (`reach_low_front` moves its head by
y = -13, down), so a converted offset is used as is at draw time
(`offsetAt`).

**What `triggers`/`flags` actually mean, for later study — traced
through the real `engines/twp` source, not yet acted on here:**

  - `Layer.triggers` is a per-frame array, aligned with `frames[i]`: as
    playback advances to frame `i`, the real engine's `Anim::trigSound`
    (`scenegraph.cpp:358-364`) checks `triggers[frameIndex]`, and if it's
    a real string (not `null`), calls `Object::trig(name)`
    (`object.cpp:250-266`), firing a sound/event tied to that exact
    frame. Our own real values (`"step"`, `"kick_can"`) fit exactly —
    footstep/foley sounds timed to a specific animation frame. Caveat:
    `Object::trig`'s exact string-parsing convention (a `"@3"`-style
    numeric-index form vs. a script-global-name lookup) is `engines/twp`'s
    own implementation detail — not confirmed to be how DeloresDev's
    original Dinky-based engine resolves the same strings, just that the
    *mechanism* (a per-frame indexed trigger) is real and shared.
  - `flags` is two different things under one name, and only one is
    understood:
      - On a top-level `Animation`, `flags` gets copied onto the actor as
        `_animFlags` when that animation starts playing (`object.cpp:182`),
        exposed to Squirrel scripts via a native `actorAnimationFlags`
        (`actorlib.cpp:44-50`) — an opaque int a *game script* queries.
        The engine itself never interprets a specific bit's meaning;
        that's defined by game-specific scripts not present in this repo.
      - On a `Layer` (our `head1`-`head6`, always `1`) — **no evidence
        the engine ever reads it.** The real layer-visibility mechanism is
        `Object::setHeadIndex` (`object.cpp:523-529`), driven purely by
        *name* (`"head" + index`), shown/hidden via `showLayer`; it's
        called from `Talking::onUpdate` (`motor.cpp`) during speech — a
        viseme/lip-sync system (elapsed dialogue audio → a mouth-shape
        letter A-H/X → `letterToIndex` maps it to 1-6 → `setHeadIndex`
        swaps the visible head layer, synced to voice audio). Matches our
        data exactly (always exactly `head1`..`head6`, the same 1-6 range
        `letterToIndex` produces) — so `head1`-`head6` really are lip-sync
        mouth shapes, but their `flags: 1` looks like inert authoring
        metadata as far as the engine's own logic goes.
-}

import AltMath.Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Engine.Direction exposing (Direction(..))
import Engine.Helpers
import Json.Decode as Decode
import Json.Encode as Encode
import Time exposing (Posix)



-- CONSTANTS


{-| Playback rate when neither the layer nor the animation sets `fps`:
TWP's `DEFAULT_FPS` (`engines/twp/scenegraph.cpp`). DeloresDev's own value
is inside its engine.
-}
defaultFps : Float
defaultFps =
    10


type alias Animation =
    { sheet : String
    , name : String
    , fps : Maybe Int
    , flags : Maybe Int
    , loop : Bool
    , content : Content
    }


{-| What an animation draws: a plain frame sequence (every scene object,
and a costume's few flat animations), or a rig of named layers drawn on
top of each other (`body`, `head1`, `blink`, ...). `Frames []` draws
nothing (an object state like `off`).
-}
type Content
    = Frames (List String)
    | Layers (List Layer)


type alias Layer =
    { name : String
    , flags : Maybe Int
    , fps : Maybe Int
    , frames : List String
    , offsets : List Vec2
    , triggers : List (Maybe String)
    }


{-| Reads the root `sheet` field once and copies it onto every decoded
`Animation` (see this module's own doc for why). `animationCodec` (below)
is parameterized by `sheet` rather than needing a second, `sheet`-less
type to compose ordinarily: `Codec.object` accepts any function as its
constructor, and `animationCodec` threads `sheet` into the `Animation`
it builds from each entry.
-}
codec : Codec (List Animation)
codec =
    Codec.build encodeAnimations decodeAnimations


decodeAnimations : Decode.Decoder (List Animation)
decodeAnimations =
    Decode.field "sheet" Decode.string
        |> Decode.andThen
            (\sheet -> Decode.field "animations" (Decode.list (Codec.decoder (animationCodec sheet))))


encodeAnimations : List Animation -> Encode.Value
encodeAnimations animations =
    Encode.object
        [ ( "sheet", Encode.string (animations |> List.head |> Maybe.map .sheet |> Maybe.withDefault "") )
        , ( "animations", Encode.list (\a -> Codec.encoder (animationCodec a.sheet) a) animations )
        ]


{-| One `animations[]` entry, with `sheet` copied onto it. The entry is
read as it's authored (`RawAnimation`, both lists optional), then turned
into its `Content`: non-empty `layers` is `Layers`, anything else is
`Frames` (possibly `[]`), and both non-empty fails.
-}
animationCodec : String -> Codec Animation
animationCodec sheet =
    rawAnimationCodec
        |> Codec.andThen (fromRaw sheet) toRaw


type alias RawAnimation =
    { name : String
    , fps : Maybe Int
    , flags : Maybe Int
    , frames : List String
    , layers : List Layer
    , loop : Bool
    }


rawAnimationCodec : Codec RawAnimation
rawAnimationCodec =
    Codec.object
        (\name fps flags frames layerList loop -> RawAnimation name fps flags (Maybe.withDefault [] frames) (Maybe.withDefault [] layerList) (Maybe.withDefault False loop))
        |> Codec.field "name" .name Codec.string
        |> Codec.optionalField "fps" .fps Codec.int
        |> Codec.optionalField "flags" .flags Codec.int
        |> Codec.optionalField "frames" (Engine.Helpers.nonEmpty .frames) (Codec.list Codec.string)
        |> Codec.optionalField "layers" (Engine.Helpers.nonEmpty .layers) (Codec.list layerCodec)
        |> Codec.optionalField "loop" (\a -> if a.loop then Just True else Nothing) loopCodec
        |> Codec.buildObject


fromRaw : String -> RawAnimation -> Codec Animation
fromRaw sheet raw =
    let
        animation content =
            Codec.succeed (Animation sheet raw.name raw.fps raw.flags raw.loop content)
    in
    case ( raw.frames, raw.layers ) of
        ( _ :: _, _ :: _ ) ->
            Codec.fail ("animation \"" ++ raw.name ++ "\" has both frames and layers")

        ( _, _ :: _ ) ->
            animation (Layers raw.layers)

        ( frames, [] ) ->
            animation (Frames frames)


toRaw : Animation -> RawAnimation
toRaw animation =
    let
        ( frames, layerList ) =
            case animation.content of
                Frames list ->
                    ( list, [] )

                Layers list ->
                    ( [], list )
    in
    RawAnimation animation.name animation.fps animation.flags frames layerList animation.loop


{-| Real per-object animation JSON entries carry `loop` as the integer
`1`, present only when true -- never `0` (checked: every real occurrence
found, `Game/Diner.json`'s `hotDog1`-`4`/`fireball`/`fireball1`-`6`,
is `"loop": 1`, never present-and-false). This maps that convention onto
a plain `Bool`, symmetric for encoding too. Real rig animations
(`DeloresAnimation.json`) never carry this key at all -- `Maybe.withDefault
False` in `animationCodec` above is what an absent field decodes to.
-}
loopCodec : Codec Bool
loopCodec =
    Codec.map ((==) 1) (\loop -> if loop then 1 else 0) Codec.int


layerCodec : Codec Layer
layerCodec =
    Codec.object
        (\name flags fps frames offsets triggers ->
            Layer name flags fps (Maybe.withDefault [] frames) (Maybe.withDefault [] offsets) (Maybe.withDefault [] triggers)
        )
        |> Codec.field "name" .name Codec.string
        |> Codec.optionalField "flags" .flags Codec.int
        |> Codec.optionalField "fps" .fps Codec.int
        |> Codec.optionalField "frames" (Engine.Helpers.nonEmpty .frames) (Codec.list Codec.string)
        |> Codec.optionalField "offsets" (Engine.Helpers.nonEmpty .offsets) (Codec.list Vector2.codec)
        |> Codec.optionalField "triggers" (Engine.Helpers.nonEmpty .triggers) (Codec.list (Codec.nullable Codec.string))
        |> Codec.buildObject



-- PLAYING


{-| The animation an actor shows: its name, and how it plays.

The name is the one asked for: a bare `"stand"`/`"walk"` gets the facing
suffix every time it's looked up (`resolve`), so it follows the actor as
it turns. Set by the engine when a walk starts and ends, by
`Actor.play_animation` and by `Actor.set_state`.

-}
type alias Current =
    { name : String
    , playback : Playback
    }


{-| How an animation plays.

  - `Playing` runs from `startTime`. With `loop = False` it holds the
    last frame once played through, until it's settled (`isFinished`,
    `Engine.Actor.settleIfFinished`).
  - `Settled` shows the last frame, and is done: TWP's `Anim::disable()`,
    where a non-looping animation ends up, and where DeloresDev's
    `INSTANT` starts one (an object's resting state, `initial_state`,
    `Actor.set_state(obj, s, true)`).

-}
type Playback
    = Playing { startTime : Posix, loop : Bool }
    | Settled


{-| A looping animation on the shared wall clock (the epoch): every actor's
idle and walk cycles stay in step with the frame time alone, whenever
they started.
-}
looping : Playback
looping =
    Playing { startTime = Time.millisToPosix 0, loop = True }


{-| What an object shows before anything plays on it: DeloresDev's
"`default` animation, else the first one", `Settled` on its last frame
(as `objectState(obj, state, INSTANT)` does on scene entry), or `looping`
when it's authored to loop (hot dogs, fireballs). `Nothing` for an object
with no animations.
-}
resting : List Animation -> Maybe Current
resting animations =
    (case find "default" animations of
        Just animation ->
            Just animation

        Nothing ->
            List.head animations
    )
        |> Maybe.map
            (\animation ->
                { name = animation.name
                , playback =
                    if animation.loop then
                        looping

                    else
                        Settled
                }
            )


{-| The animation called `name`, exactly.
-}
find : String -> List Animation -> Maybe Animation
find name animations =
    animations
        |> List.filter (\animation -> animation.name == name)
        |> List.head


{-| The animation `name` stands for when facing `direction`, TWP's
`Object::play`/`suffix()` (`engines/twp/object.cpp`): `name` exactly if
there is one (`"kick_back"`), else `name` with the facing's `suffix`
(`"kick"` facing back is `"kick_back"`). `Nothing` when neither exists.
-}
resolve : Direction -> String -> List Animation -> Maybe Animation
resolve direction name animations =
    case find name animations of
        Just animation ->
            Just animation

        Nothing ->
            find (name ++ "_" ++ suffix direction) animations


{-| The animation name suffix for a facing. There's no `_left` art in any
DeloresDev costume (only `_front`/`_back`/`_right`), so facing left uses
the `_right` animation, drawn mirrored (`Engine.Actor.toEntity`).
-}
suffix : Direction -> String
suffix direction =
    case direction of
        Front ->
            "front"

        Back ->
            "back"

        Right ->
            "right"

        Left ->
            "right"


{-| What `animation` draws, as layers: its own, or its frames as a single
layer, named after the animation, at the animation's `fps`. So a `Frames`
and a `Layers` animation play, draw and finish the same way.
-}
layers : Animation -> List Layer
layers animation =
    case animation.content of
        Frames frames ->
            [ { name = animation.name
              , flags = animation.flags
              , fps = animation.fps
              , frames = frames
              , offsets = []
              , triggers = []
              }
            ]

        Layers list ->
            list


{-| The frame `layer` of `animation` shows at `time`: its index (a layer's
`offsets` line up with it, `offsetAt`) and its name. `Nothing` for a layer
with no frames.

  - `Settled` shows the last frame.
  - `Playing` counts frames from `startTime`, at the layer's `fps`. A
    looping one wraps; otherwise it holds the last frame once played
    through.

-}
frameAt : Posix -> Playback -> Animation -> Layer -> Maybe { index : Int, name : String }
frameAt time playback animation layer =
    let
        frameCount =
            List.length layer.frames
    in
    if frameCount <= 0 then
        Nothing

    else
        let
            index =
                case playback of
                    Settled ->
                        frameCount - 1

                    Playing { startTime } ->
                        let
                            elapsedFrames =
                                (Time.posixToMillis time - Time.posixToMillis startTime) // frameDurationMs layer.fps
                        in
                        if loops playback animation then
                            modBy frameCount elapsedFrames

                        else
                            clamp 0 (frameCount - 1) elapsedFrames
        in
        layer.frames
            |> List.drop index
            |> List.head
            |> Maybe.map (\name -> { index = index, name = name })


{-| How far a layer's frame `index` is moved from the actor, in scene space:
its `offsets[index]` (none past the end of the list), with x mirrored
when the actor is drawn `flipped`, like the sprite, as TWP's
`Anim::update` applies it (`engines/twp/scenegraph.cpp`). The data is
already top-down (`scripts/convert_animation.py` flips DeloresDev's y-up
offsets once).
-}
offsetAt : Bool -> Int -> Layer -> Vec2
offsetAt flipped index layer =
    case layer.offsets |> List.drop index |> List.head of
        Just offset ->
            if flipped then
                vec2 -offset.x offset.y

            else
                offset

        Nothing ->
            Vector2.zero


{-| Whether `animation`, played as `playback`, is done at `time`: settled,
or not looping and played through, that is its slowest layer has shown
its last frame for a frame's time (TWP's `Anim` disables itself once all
its layers are). A looping one never is.
-}
isFinished : Posix -> Playback -> Animation -> Bool
isFinished time playback animation =
    case playback of
        Settled ->
            True

        Playing { startTime } ->
            not (loops playback animation)
                && (Time.posixToMillis time - Time.posixToMillis startTime >= playDurationMs animation)


{-| Whether a playback loops: asked to, or authored to. TWP's
`Anim::setAnim`, `_loop = loop || anim->loop`: a script can add a loop,
never take an authored one away.
-}
loops : Playback -> Animation -> Bool
loops playback animation =
    case playback of
        Playing { loop } ->
            loop || animation.loop

        Settled ->
            False


{-| How long `animation` takes to play through once, in milliseconds: its
slowest layer, each at its own fps.
-}
playDurationMs : Animation -> Int
playDurationMs animation =
    layers animation
        |> List.map (\layer -> List.length layer.frames * frameDurationMs layer.fps)
        |> List.maximum
        |> Maybe.withDefault 0


{-| How long one frame stays up, in milliseconds, at `fps`, or at
`defaultFps` when it isn't set.
-}
frameDurationMs : Maybe Int -> Int
frameDurationMs fps =
    round (1000 / (fps |> Maybe.map toFloat |> Maybe.withDefault defaultFps))
