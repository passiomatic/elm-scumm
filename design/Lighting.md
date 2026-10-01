# Lighting

What we know about room lighting in DeloresDev (and, for comparison, ScummVM's `engines/twp`), and where this engine currently stands. This is a working design log, like the other `design/` docs: it records findings and decisions as they're made and keeps settled points separate from open ones.

## Current engine status

| Piece | Status |
|---|---|
| Room `ambientLight` | **Decoded** (`Scene.ambientLight : Color`) but **not applied**: `Main.ambientLight` passes pure white to the shader for sprites and background tiles alike, with the room's value commented out. Ambient never tints the background (see "Decided" below), and nothing is lit yet. The shader still multiplies every pixel by `min(ambient, 1)`, so white leaves it unchanged. |
| Room lights | **Decoded** (`Scene.lights : List Light`, `Engine.Scene`). The game doesn't render them yet. **SceneStudio shows them** as outlines (the "Lights" toggle in the Scene section): outer radius solid, inner dashed, a cross and the `id` at the position, the clipping rect dotted, plus a read-only list (id, colour, radii, clipped/flickers). No glow on purpose: the falloff curve is still unknown. |
| Converter | `scripts/convert_wimpy.py` (`convert_light`) normalises lights into the engine's shape once, at conversion time. The 4 rooms in `Game/Scenes/` have been regenerated. |
| On/off state | Not modelled. It will be runtime scene state, not data, since lights start on (see below). |
| Script API | None yet: no `roomLightEnable`, `ambientLight`, `objectUseLighting` or `actorUseLighting`. |
| Which things get lit | Not modelled: no per-actor or per-object "lit" flag. |

## Sources

- **DeloresDev** (local checkout, `~/Projects/DeloresDev`): all 22 room `.wimpy` files (`Wimpy/`), all 21 room scripts (`Scripts/Rooms/*.dinky`), and the HTML help docs (`HelpDocsHtml/`). The checkout contains **no engine source** (`Source/` is art only), so the lighting shader itself can't be read. Everything below comes from data, scripts and docs.
- **`engines/twp`** (fetched via `gh api repos/scummvm/scummvm/contents/engines/twp/...`): `lighting.cpp`/`.h` (the shader), `room.cpp`/`.h` (the `Light` struct), `roomlib.cpp` (the script API), `scenegraph.cpp` (what gets drawn with lighting), `objlib.cpp` (`objectLit`).

Remember that TWP is a related but **different** engine (see the project memory on this): it's a good reference for rendering technique, not for DeloresDev's data format.

## DeloresDev's light data (`.wimpy`)

The survey covered **61 lights in 13 of 22 rooms**. Rooms with none are Bathroom, QuickiePal, and the UI/cutscene rooms (Book, Inventory, Newspaper, Note, StartScreen, TitleCards, Ending). Every light has exactly the same 8 keys:

```
{ color1: "{0.581027,0.955882,0.84513,0}"  color2: "{0,0,0,0}"
  id: 2  iradius: 42  oradius: 44  rate: 0
  clipping: ((-34,-17),(43,15))  pos: (268,92) }
```

| Field | What the data shows | Meaning | Confidence |
|---|---|---|---|
| `id` | contiguous `0..n-1` in every room | The handle used by `roomLightEnable(id, YES/NO)`. Every script call hits an existing id. | Confirmed |
| `pos` | room pixels | Light centre, **floor-up** like every other `.wimpy` position | Inferred: MainStreet's 3 evenly spaced street-lamp lights (x = 832/1327/1752, y ≈ 84) land on the sidewalk under the lamps only when read floor-up. **To confirm visually** once lights render. |
| `color1` | alpha is 0 on all 61 | Light colour; alpha unused | High (TWP reads rgb only too) |
| `iradius` / `oradius` | inner < outer always; ratio 0.0–0.95; 3 lights have `iradius = 0` | Radial falloff: inner radius to outer radius, reaching 0 at `oradius` | Medium: the exact curve is unknown |
| `color2` + `rate` | non-zero on only 2 lights (AStreet 0, Bank 4), both `rate 0.0105` with the same orange; never one without the other | A fire's shimmer between `color1` and `color2`. Both are trashcan fires. | Medium-high on purpose; `rate`'s unit is **unknown** |
| `clipping` | `((0,0),(0,0))` on 46; a rect on 15. Every rect contains the origin and has min < max; most extend well below the light and barely above | Rectangle relative to `pos` limiting where the light reaches; all zeros means "no clipping" | Medium: consistent in all 15, but undocumented |

**Lights start on.** Scripts only ever switch 6 of the 61 lights (below). If lights started off, the other 55 would never be visible.

## DeloresDev's light script API (`.dinky`)

| Call | Where it's used | What it tells us |
|---|---|---|
| `roomLightEnable(id, YES/NO)` | AStreet 0/1, Alleyway 1, Bank 4, CoronersOffice 0, QuickiePalOutside 3 | Toggles a `.wimpy` light by `id` in the current room |
| `ambientLight(room, 0xAARRGGBB)` / `ambientLight(0xAARRGGBB)` | Bathroom `adjustLights`, QuickiePal `exit` | Ambient is runtime state that scripts change, not a constant |
| `roomLightPosition(id, pos\|object)` | documented ("Set the position of a light for a room"), never called | Not needed for the ported content |
| `objectUseLighting(obj, YES)` | AStreet and Bank (`leatherChair`) | Room objects **opt in** to lighting |
| `actorUseLighting(actor\|object, state)` | documented ("Sets an actor to be lit by room lighting"), never called | Suggests actors are **lit by default** (inferred) |

There are two kinds of flicker:
- **Neon flicker is scripted:** loops that toggle `roomLightEnable` with `breaktime`s (Alleyway and CoronersOffice `flickerLight`, QuickiePalOutside `flashOpenSign`, AStreet's sale sign).
- **Fire shimmer is data-driven:** `color2`/`rate`. A fire's `stateChange` also switches its light on and off with the fire (`AStreet.dinky:217`, `Bank.dinky:182`).

## How `engines/twp` does it

- **Different light model.** TWP never reads lights from the room file (`room.cpp` has no light parsing). Lights are created by script with `createLight(color, x, y)` and shaped with `lightBrightness`, `lightConeDirection`, `lightConeAngle`, `lightConeFalloff`, `lightCutOffRadius`, `lightHalfRadius` and `lightTurnOn`. That's a spotlight/cone model; DeloresDev's lights are omnidirectional. Ambient is set by script (`setAmbientLight`).
- **What gets lit.** Only objects with `_lit = true` (default `false`, set via `objectLit`) are drawn with the lighting shader. Room tiles (`ParallaxNode`) use it **only in debug mode** (`scenegraph.cpp:303`, `434`). So in TWP, ambient and lights never touch the background art.
- **The shader** (`lighting.cpp`) computes `final = texture × min(ambient + Σ lights, 1)` per pixel, rgb only, alpha untouched. Each light's falloff is piecewise-linear: 1 at the centre, 0.5 at `cutoff × halfRadius`, 0 at `cutoff`. Up to 50 lights.
- **Mapping to DeloresDev fields.** `oradius` ≈ `cutOffRadius`; `iradius / oradius` ≈ `halfRadius`, which TWP clamps to `0.01..0.99`. There is no brightness field in DeloresDev (so presumably 1) and no cone (omnidirectional). `color2`/`rate`/`clipping` have **no TWP equivalent**.

## Engine data model

Converted JSON (`convert_light`):

```json
{ "id": 2, "position": {"x": 268, "y": 88}, "color": "#94f4d8",
  "innerRadius": 42, "outerRadius": 44,
  "clipping": {"x": -34, "y": -15, "width": 77, "height": 32} }
```

- `position` is flipped to top-down (`room_height - y`).
- `color` is rgb-only hex.
- `flicker` (`{"color", "rate"}`) is written only when `rate > 0`.
- `clipping` is converted with the same `convert_hotspot` transform as object hotspots, so it's a top-down-additive rect relative to `position`, and it's omitted for the all-zero sentinel.

Elm (`Engine.Scene`):

```elm
type alias Light =
    { id : Int
    , position : Vec2
    , color : Color
    , innerRadius : Float
    , outerRadius : Float
    , flicker : Maybe Flicker
    , clipping : Maybe Rect
    }

type alias Flicker = { color : Color, rate : Float }
```

`Scene.lights` is optional in the JSON and defaults to `[]`. The codec tests in `tests/Test/Engine/Scene.elm` use real converted values: Diner 2 (clipping), AStreet 0 (flicker), Bank 0 (plain), plus an `innerRadius = 0` case.

## Decided

- **Ambient doesn't tint background tiles.** As in TWP, where only lit objects use the lighting shader. DeloresDev's ambient values (e.g. Diner `#cc9c7e`) are meant to tint *actors* to match a background already painted with its lighting; applying them to the tiles darkened backgrounds by roughly 20–40%. Until lit actors are rendered, everything is drawn with pure white ambient.

## Open questions

1. **Is `pos` floor-up?** **Very likely**, from SceneStudio's overlay: MainStreet's five lamp lights (#0–#4) sit on the sidewalk at the foot of each lamp post, and the Diner's #3–#5 under the three counter lamps, their clipping rects reaching down to the floor. Read without the flip, MainStreet's would float halfway up the poles. Some rooms (the Diner's teal kitchen-window light, #2) can't tell the two readings apart, being near the room's vertical middle. Final confirmation is lights rendering in the game.
2. **The falloff curve** between `innerRadius` and `outerRadius`: TWP's piecewise-linear curve, or something else?
3. **The unit of `rate`**, and the exact fire-shimmer behaviour.
4. **How `clipping` applies**: a hard cut at the rect's edge, or something softer?
5. **Actors lit by default?** Inferred from `actorUseLighting` never being called.

## Next steps (proposed, in order)

1. Render lights for lit things only: actors by default, plus objects that opt in. Start from TWP's shader formula, with DeloresDev's omnidirectional lights and `clipping`. This is also where open question 1 gets its final confirmation. (The SceneStudio overlay, done, was the check before it.)
2. Runtime on/off state plus `Scene.light_enable(id, on)`-style natives (DeloresDev's `roomLightEnable`), then script-settable ambient.
3. Fire flicker (`Flicker`), once `rate`'s behaviour is understood well enough.
