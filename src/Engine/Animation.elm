module Engine.Animation exposing (Animation, Layer, codec)

{-| DeloresDev's real "Actor animation rig" format — `Animation/<Name>.json`
(confirmed against the real, complete `Animation/DeloresAnimation.json`,
101 named animations; matches `design/DeloresDev Engine Overview.md`'s own
documented shape, lines 187-215). Despite the `.json` extension this file
isn't valid JSON as authored — unquoted keys, no commas between entries,
a bare (unwrapped) pair of top-level fields instead of one root object,
and `NULL` instead of `null` — `Animation/DeloresAnimation.json` itself
has already been converted to real JSON (via a written parser, not by
hand); this module only ever decodes real JSON.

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

**`frames`/`offsets`/`triggers` are plain lists (default `[]`), not
`Maybe (List a)`** — checked against the same `engines/twp` struct: all
three are ordinary default-constructed arrays in the real C++ (`Common
::StringArray frames;`, no `Optional`/nullable wrapper there either), so
"absent" and "empty" aren't meant to be distinguished. `fps`/`flags` stay
`Maybe Int` though — those really are sentinel-default primitives in the
C++ (`float fps = 0.f; int flags = 0;`), and inventing a specific default
number in Elm without evidence of what it should mean would be guessing.

**Also found while checking the real data, independent of the flattening
question**: a top-level animation entry can carry `flags` too (e.g.
`{"flags": 1, "name": "stand_front", "layers": [...]}`, no `frames` key
at that level at all) — missed in an earlier pass of this module, fixed
here.

**Still not decoded, no evidence of need**: `loop`/`frameIndex` — both
real fields on `engines/twp`'s `ObjectAnimation`, but absent from every
entry in the real, complete `DeloresAnimation.json` (checked).

**Resolved: `offsets` decode as real `Vec2`s, not raw strings.**
DeloresDev's own `"{x,y}"` vector-string encoding (594 real occurrences,
all plain integer pairs, checked) doesn't match `AltMath.Vector2.Extra
.codec`'s `{"x": ..., "y": ...}` object shape directly — so, the same
reshaping this session has applied to `Bank.json` repeatedly
(`roomSize`/`roomBounds`/`objects[].position`/`kind`), `Animation/
DeloresAnimation.json` was changed to the object shape instead, letting
`offsets` reuse the one shared `Vec2` codec rather than a bespoke
string parser.
-}

import AltMath.Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Json.Decode as Decode
import Json.Encode as Encode


type alias Animation =
    { sheet : String
    , name : String
    , fps : Maybe Int
    , flags : Maybe Int
    , frames : List String
    , layers : List Layer
    }


type alias Layer =
    { name : String
    , flags : Maybe Int
    , fps : Maybe Int
    , frames : List String
    , offsets : List Vec2
    , triggers : List (Maybe String)
    }


{-| Reads the root `sheet` field once and copies it onto every decoded
`Animation` (see this module's own doc for why); everything else about
one `animations[]` entry fits ordinary `Codec.object` composition
(`entryCodec`, below) since only `sheet` is genuinely file-level, not
per-entry, in the real JSON.
-}
codec : Codec (List Animation)
codec =
    Codec.build encodeAnimations decodeAnimations


decodeAnimations : Decode.Decoder (List Animation)
decodeAnimations =
    Decode.map2 (\sheet entries -> List.map (toAnimation sheet) entries)
        (Decode.field "sheet" Decode.string)
        (Decode.field "animations" (Decode.list (Codec.decoder entryCodec)))


encodeAnimations : List Animation -> Encode.Value
encodeAnimations animations =
    Encode.object
        [ ( "sheet", Encode.string (animations |> List.head |> Maybe.map .sheet |> Maybe.withDefault "") )
        , ( "animations", Encode.list (toEntry >> Codec.encoder entryCodec) animations )
        ]


toAnimation : String -> Entry -> Animation
toAnimation sheet entry =
    Animation sheet entry.name entry.fps entry.flags entry.frames entry.layers


toEntry : Animation -> Entry
toEntry animation =
    Entry animation.name animation.fps animation.flags animation.frames animation.layers


{-| One `animations[]` entry's own JSON shape, minus `sheet` (see this
module's own doc — `sheet` is threaded in/out by `codec` above, not part
of this per-entry object at all).
-}
type alias Entry =
    { name : String
    , fps : Maybe Int
    , flags : Maybe Int
    , frames : List String
    , layers : List Layer
    }


entryCodec : Codec Entry
entryCodec =
    Codec.object
        (\name fps flags frames layers -> Entry name fps flags (Maybe.withDefault [] frames) layers)
        |> Codec.field "name" .name Codec.string
        |> Codec.optionalField "fps" .fps Codec.int
        |> Codec.optionalField "flags" .flags Codec.int
        |> Codec.optionalField "frames" (nonEmpty .frames) (Codec.list Codec.string)
        |> Codec.field "layers" .layers (Codec.list layerCodec)
        |> Codec.buildObject


layerCodec : Codec Layer
layerCodec =
    Codec.object
        (\name flags fps frames offsets triggers ->
            Layer name flags fps (Maybe.withDefault [] frames) (Maybe.withDefault [] offsets) (Maybe.withDefault [] triggers)
        )
        |> Codec.field "name" .name Codec.string
        |> Codec.optionalField "flags" .flags Codec.int
        |> Codec.optionalField "fps" .fps Codec.int
        |> Codec.optionalField "frames" (nonEmpty .frames) (Codec.list Codec.string)
        |> Codec.optionalField "offsets" (nonEmpty .offsets) (Codec.list Vector2.codec)
        |> Codec.optionalField "triggers" (nonEmpty .triggers) (Codec.list (Codec.nullable Codec.string))
        |> Codec.buildObject


{-| `Nothing` for an empty list, so `Codec.optionalField` omits the JSON
key entirely rather than writing e.g. `"frames": []` -- matching the
real `engines/twp` struct's own treatment of absent-vs-empty as the same
thing for these fields (see this module's own doc).
-}
nonEmpty : (a -> List b) -> a -> Maybe (List b)
nonEmpty get value =
    case get value of
        [] ->
            Nothing

        list ->
            Just list
