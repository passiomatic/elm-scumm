# Lighting

What we know about room lighting in DeloresDev (and, for comparison, ScummVM's `engines/twp`), and where this engine currently stands. This is a working design log, like the other `design/` docs: it records findings and decisions as they're made and keeps settled points separate from open ones.

## Current engine status

| Piece | Status |
|---|---|
| Room `ambientLight` | **Applied to lit actors** (`Engine.Lighting.tintAt`). Background tiles, objects that aren't lit, and inventory icons stay pure white. **Scripts can change it** (`Scene.set_ambient_light`, see "The fluorescent flicker"). |
| Room lights | **Applied to lit actors**: `Engine.Lighting.tintAt` computes one tint per actor at its feet (`Main.actorEntities`), and the existing shader multiplies every pixel by it (`min(tint, 1)`). The model is the measured one (see "Measured against DeloresDev screenshots"). No limit on the number of lights, since nothing is passed to the shader per light. **SceneStudio also shows them** as outlines (the "Lights" toggle in the Scene section): outer radius solid, inner dashed, a cross and the `id` at the position, the clipping rect dotted, plus a read-only list (id, color, radii, clipped/flickers). No glow there: in DeloresDev a light tints actors, not the room. |
| Converter | `scripts/convert_wimpy.py` (`convert_light`) normalizes lights into the engine's shape once, at conversion time. The 4 rooms in `delores/Scenes/` have been regenerated. |
| Fire flicker | **Done**: a light with `color2`/`rate` picks a new color every `rate` seconds, each channel at random between its two colors (`Engine.Lighting.colorAt`). See "The fire's flicker". |
| On/off state | **Done**: `Light.on`, runtime scene state rather than data. Every light loads on, scripts switch it (`Scene.enable_light`, `Scene.disable_light`), and a light that's off doesn't tint anyone. See "Turning lights on and off". |
| Script API | `Scene.set_ambient_light(scene, color)`, DeloresDev's `ambientLight`, and `Scene.enable_light(scene, id)` / `Scene.disable_light(scene, id)` (or `Scene.set_light_enabled(scene, id, enabled)`), its `roomLightEnable`. Not yet: `objectUseLighting`, `actorUseLighting`, `roomLightPosition` (never called). |
| Which things get lit | `Actor.useLighting`, set by the constructors (`Actor.character`, `Actor.object`, `Actor.prop`): on for characters, off for objects and props. No native switches it yet (`design/Unimplemented.md`, "Lighting an object"). |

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
| `pos` | room pixels | Light center, **floor-up** like every other `.wimpy` position | **Confirmed** against DeloresDev's own dev build (see "DeloresDev's dev-build light panel"): MainStreet's street-lamp lights sit on the sidewalk at the foot of each lamp. |
| `color1` | alpha is 0 on all 61 | Light color; alpha unused | High (TWP reads rgb only too) |
| `iradius` / `oradius` | inner < outer always; ratio 0.0–0.95; 3 lights have `iradius = 0` | Radial falloff: inner radius to outer radius, reaching 0 at `oradius` | Medium: the exact curve is unknown |
| `color2` + `rate` | non-zero on only 2 lights (AStreet 0, Bank 4), both `rate 0.0105` with the same orange; never one without the other | A fire's flicker between `color1` and `color2`. Both are trashcan fires. | **Measured** (see "The fire's flicker"); `rate` read as seconds between picks, an inference |
| `clipping` | `((0,0),(0,0))` on 46; a rect on 15. Every rect contains the origin and has min < max; most extend well below the light and barely above | Rectangle relative to `pos` limiting where the light reaches; all zeros means "no clipping" | Medium: consistent in all 15, but undocumented |

**Lights start on.** Scripts only ever switch 6 of the 61 lights (below). If lights started off, the other 55 would never be visible.

## DeloresDev's light script API (`.dinky`)

| Call | Where it's used | What it tells us |
|---|---|---|
| `roomLightEnable(id, YES/NO)` | AStreet 0/1, Alleyway 1, Bank 4, CoronersOffice 0, QuickiePalOutside 3 | Toggles a `.wimpy` light by `id` in the current room |
| `ambientLight(room, 0xAARRGGBB)` / `ambientLight(0xAARRGGBB)` | Bathroom `adjustLights`, QuickiePal `flashFlourescentLight` (the light flickering) | Ambient is runtime state that scripts change, not a constant |
| `roomLightPosition(id, pos\|object)` | documented ("Set the position of a light for a room"), never called | Not needed for the ported content |
| `objectUseLighting(obj, YES)` | AStreet and Bank (`leatherChair`) | Room objects **opt in** to lighting |
| `actorUseLighting(actor\|object, state)` | documented ("Sets an actor to be lit by room lighting"), never called | Suggests actors are **lit by default** (inferred) |

There are two kinds of flicker:
- **Neon flicker is scripted:** loops that toggle `roomLightEnable` with `breaktime`s (Alleyway and CoronersOffice `flickerLight`, QuickiePalOutside `flashOpenSign`, AStreet's sale sign).
- **Fire flicker is data-driven:** `color2`/`rate`. A fire's `stateChange` also switches its light on and off with the fire (`AStreet.dinky:217`, `Bank.dinky:182`).

## DeloresDev's dev-build light panel

A screenshot of DeloresDev's own engine (1.0.6, dev build) in MainStreet, with its "Room Lights" debug panel open and the light radii drawn over the room, shared during this work:

- **The radii are drawn exactly where SceneStudio's overlay puts them.** The lamp light by the flower shop has its inner (23) and outer (100) circles centered on the foot of the lamp post, on the sidewalk. This confirms both that `pos` is floor-up and that the converter's flip is right.
- **The lights don't brighten the background art** under the circles, which matches the "ambient doesn't tint background tiles" decision.
- **The panel has 16 rows**: MainStreet's 9 lights, then 7 unused slots shown with outer 1, inner 0 and black colors. So the real engine apparently has a fixed **16-light table per room**. The most in any room surveyed is well under that.
- **Its columns** are a checkbox (the on/off state `roomLightEnable` sets), Color1, Color2, Rate, Outer, Inner and Clip, plus an editable ambient swatch ("Click on color swatches or drag values to change them dynamically"), and a Save button. Lights are tuned live in the dev build, then saved back to the `.wimpy` file.
- It doesn't settle the falloff curve: the circles are plain outlines there too.

## Measured against DeloresDev screenshots

Three dev-build screenshots shared during this work (two of the Diner, one of MainStreet), compared pixel by pixel against the raw costume art (our own unlit render). A pixel's ratio to the raw art is the tint DeloresDev applied there.

| Case | Ratio to the raw art | Reading |
|---|---|---|
| Dave, Diner, behind the kitchen window: face *and* apron | (0.58, 0.95, 0.84) and (0.61, 0.96, 0.85) | light #2's color, (0.58, 0.96, 0.85), at 100%, with no ambient |
| Delores, Diner, near the door (same in both Diner shots) | (0.94, 0.91, 0.69) on her hair | light #0's color, (0.97, 0.94, 0.73), at roughly 90% |
| Delores, MainStreet, between two lamps | (0.66, 0.74, 0.62) on her hair | 63% of the way from the ambient, (0.38, 0.59, 0.70), to the lamp, (0.83, 0.83, 0.53) |

What follows from it:

- **A light replaces the ambient instead of adding to it**: `tint = mix(ambient, lightColor, f)`. TWP's `ambient + light` can't produce Dave (the warm ambient on top would push him to near white). On MainStreet, TWP's formula needs a different `f` per channel (0.35 red, 0.18 green), while the mix gives one (0.63 for both; the hair's blue is too dark to measure).
- **One tint per actor, taken at the feet, not per pixel.** Dave's face and apron get the identical tint, though his face is outside light #2's radius and clipping rect; his feet, behind the counter, are inside both. On MainStreet, Delores's feet are 52 room px from the lamp light: `(outer − d) / (outer − inner)` = (100 − 52) / 77 = **0.63**, the measured value. Measured from her hair it would be 0.38, and TWP's curve would give 0.31.
- **So `f` is 1 inside `innerRadius`, falling linearly to 0 at `outerRadius`.** That's the plain meaning of the names, not TWP's "half at the inner radius".
- **The clipping rects are floor zones, tested at the feet.** The dev build draws them: lights #3–#5's cover the floor in front of the stools (room y 106–154), light #2's the strip behind the counter where Dave stands (y 73–105). A floor-only rect tested per pixel would light only actors' legs.
- **Not settled:**
  - Delores near the Diner door measures about 90% where the model predicts 100%. Her feet are right at light #0's inner radius (62), and my estimate of their position is rough.
  - Overlapping lights: the second Diner shot has Dave under lights #2 and #4, but in a different pose, so his pixels can't be matched to the raw art reliably. The ratios I got exceed 1 in green and blue, which hinted that overlapping lights add; a later recording settled it the other way (see "Overlapping lights").
- **An aside, camera:** the dev build's Room Info panel shows the Diner's camera center at 170,90, with bounds 170–310 in a 480-px room: DeloresDev's camera stops 10 px short of each edge. Ours goes to 160–320.

## The fire's flicker

Measured from a screen recording of DeloresDev's AStreet (2026-10-15, `fire light.mp4`, 8.8 s at about 59 fps): Delores and Lenore by the burning trash can, with the game paused for the first second. The average color of patches on Lenore (face, dress) was tracked frame by frame, with a patch of fence as a control.

- **Only the lit characters change;** the fence never does.
- **Nothing changes while the game is paused.** Lenore then shows `color1`, the pale yellow: her face sits at the top of both its green and blue ranges.
- **A new color nearly every frame:** 83% of frames differ from the one before, and a frame's value hardly predicts the next (lag-1 correlation 0.13 for the face's green, about 0 for the dress's blue).
- **Each channel is picked on its own:** green and blue correlate at only 0.25, so it isn't one mix between the two colors.
- **Each channel stays between the two colors' values,** spread evenly. Red never moves: both fire colors have full red (`#fff5a8`, `#ffab32`). No brightness swing beyond the two colors, unlike TWP's script.

So: every `rate` seconds, each channel is a random value between `color1`'s and `color2`'s (`Engine.Lighting.colorAt`). `rate = 0.0105` s is under a frame, which gives a new pick every frame, as recorded; reading `rate` as the time between picks is an inference, since both fires share the one value.

Checked in our game (Chromium, 12 screenshots by the AStreet fire): Lenore's face keeps a fixed red, green ranges 69–90 and blue 16–47, against the recording's 56–84 and 16–48; the fence never changes. Her red level differs from the recording (139 against about 121), which is the base lighting, not the flicker.

Not done: holding `color1` while paused (we have no pause screen yet).

## The fluorescent flicker

QuickiePal's `flashFlourescentLight` (`QuickiePal.dinky:83-95`) keeps the tube over the counter going out, and sets the ambient with it: `0xFF97B3A5` while it's out, `0xFFCBFAE3` (the scene's own, `#ccfae3`, give or take one step) once it relights.

**The state names are the reverse of what they show.** The script's `on` shows the frame `flicker_light_off`, a dull 8-px tube; its `off` shows `flicker_light_on`, the lit tube with a cone of light over most of the room. So `on` means "flickering": the tube is out.

Measured from a screen recording of DeloresDev's QuickiePal (2026-10-16, `flicker.mp4`, 19.7 s at about 30 fps), Delores standing still while Leonard talks, the game paused for the first second:

- **Two clean states,** the tube's brightness either about 240 or about 123, and nothing in between.
- **Lit for 0.03–0.2 s** (28 runs, mean 0.14 s) **and out for 0.1–0.97 s** (28 runs, mean 0.52 s): out about 79% of the time. That's the script's `breaktime(0.05,0.2)` and `breaktime(0.1,1)` read as a random wait between the two; at 30 fps a 0.05 s wait can show as one frame.
- **The characters dim on the same frame as the tube,** every time.
- **How much:** fitting `lit = out / ρ + k` on her shirt and jeans gives ρ = 0.754 for red and 0.722 for green, against the script's ambient ratio of 0.744 and 0.716. Blue gives 0.80 against 0.73, but h264 keeps color at half resolution, so it's the least reliable channel. `k` is a few levels: the cone overlay is drawn in front of her, which is why darker parts of her dim more (jeans 0.68, shirt 0.72).

So it's the script as written. `Scene.set_ambient_light(scene, color)` sets a scene's ambient (`Engine.Scene.setAmbientLight`). It applies to any scene, not only the current one: DeloresDev's Bathroom sets its own while Delores is outside. It keeps its value until changed, as TWP's `setAmbientLight` does; the scene's file only gives the first value. Saves don't keep it, which doesn't show: the Bathroom sets its ambient on every entry, and QuickiePal on every flicker.

Checked in our game (Chromium, 20 screenshots inside the QuickiePal): the same two states, out in 15 of 20; Delores's shirt dims by (0.747, 0.725, 0.737) and her jeans by (0.673, 0.686, 0.713), the same pattern as the recording, since our cone is drawn in front of her too.

## Turning lights on and off

DeloresDev's `roomLightEnable(id, YES/NO)` is `Scene.enable_light(scene, id)` / `Scene.disable_light(scene, id)` here (`Engine.Scene.enableLight`, `Engine.Lighting.enableLight`):

- **The scene is an argument**, as in `Scene.set_ambient_light`. DeloresDev's call has no room argument and acts on the current room; every real call runs in the room's own `enter` or in a thread it starts, so the ported calls pass `Scene.current()`: `Scene.enable_light(Scene.current(), 1)`. That's always the right scene there: a scene's threads stop as soon as a scene change is asked for, and the current scene is set before the new scene's `enter` runs.
- **The state is `Light.on`**, kept on the scene like the ambient: it lasts until a script switches the light again, isn't reset when the scene is entered again, and saves keep it. The scene's file doesn't have it, so SceneStudio's saves never change it.
- **An id the scene has no light for changes nothing.** Scripts can't see a scene's lights (they're loaded from its file), so the native only checks that the id is a whole number of 0 or more. Every call in DeloresDev names a real light.
- **What it shows:** a light that's off drops out of `tintAt`. Lights never tint the background art, so only the lit characters standing in that light change.

Checked in our game (Chromium, bursts of screenshots): in the Alleyway, outside the QuickiePal and on AStreet, Delores switches between two tints in step with the neon, the open sign and the sale sign, and the background never changes.

## Overlapping lights

The Alleyway's lights 0 and 1 share their position, radii and clipping rect: a dim purple (`#9962a5`) and a brighter one (`#9c81f0`). Only light 1 flickers with the neon, so with the neon lit Delores stands in both.

Measured from a screen recording of DeloresDev's Alleyway (2026-10-16, `neon.mp4`, 16.7 s at about 30 fps), Delores standing still about 97 px left of the lights (f ≈ 0.5 from the falloff), the neon going out five times for 2–4 frames. Every pixel on her dims by the same ratio each time: (0.865, 0.828, 0.682) on her jacket, (0.925, 0.843, 0.691) on her jeans, whose dark red is the least reliable channel.

Four ways of combining two lights, each fitted for `f`, against the jacket:

| Combination | Best fit | Error |
|---|---|---|
| **Mixed one after another, in id order:** `t = mix(mix(ambient, L0, f0), L1, f1)` | (0.872, 0.827, 0.683) at f = 0.54 | **0.009** |
| Pulls added (what we did): `ambient + f0·(L0 − ambient) + f1·(L1 − ambient)` | (0.820, 0.861, 0.681) at f = 0.35 | 0.079 |
| Mixed one after another, reverse order | (0.872, 0.899, 0.763) at f = 0.44 | 0.159 |
| The brighter light per channel | (0.986, 0.828, 0.742) at f = 0.63 | 0.181 |

So each light moves the tint so far toward its own color by its own `f`, in id order (`Engine.Lighting.tintAt`). With one light it's the same `mix(ambient, light, f)` as before, so the single-light measurements still hold. At full strength the light with the higher id wins. The order is only confirmed for this one pair; id order is also the order of the lights in every scene file.

Checked in our game (Chromium, Delores walked to the same spot): the neon going out dims her by (0.869, 0.839, 0.689).

## How `engines/twp` does it

- **Different light model.** TWP never reads lights from the room file (`room.cpp` has no light parsing). Lights are created by script with `createLight(color, x, y)` and shaped with `lightBrightness`, `lightConeDirection`, `lightConeAngle`, `lightConeFalloff`, `lightCutOffRadius`, `lightHalfRadius` and `lightTurnOn`. That's a spotlight/cone model; DeloresDev's lights are omnidirectional. Ambient is set by script (`setAmbientLight`).
- **What gets lit.** Only objects with `_lit = true` (default `false`, set via `objectLit`) are drawn with the lighting shader. Room tiles (`ParallaxNode`) use it **only in debug mode** (`scenegraph.cpp:303`, `434`). So in TWP, ambient and lights never touch the background art.
- **The shader** (`lighting.cpp`) computes `final = texture × min(ambient + Σ lights, 1)` per pixel, rgb only, alpha untouched. Each light's falloff is piecewise-linear: 1 at the center, 0.5 at `cutoff × halfRadius`, 0 at `cutoff`. Up to 50 lights.
- **Mapping to DeloresDev fields.** `oradius` ≈ `cutOffRadius`; `iradius / oradius` ≈ `halfRadius`, which TWP clamps to `0.01..0.99`. There is no brightness field in DeloresDev (so presumably 1) and no cone (omnidirectional). `color2`/`rate`/`clipping` have **no TWP equivalent**. TWP flickers a fire from a script instead: its own AStreet trash fire runs `williesFireLighting`, which sets `lightBrightness(light, random(0.4, 3.0))` every 2 frames (`AStreet.nut:246-251`, in TWP's game data); the BookRoom candles and MansionEntry's fire do the same.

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

- **Lighting follows DeloresDev's measured behavior, not TWP's shader.** One tint per actor, at the feet: the ambient, mixed toward each light in id order, `tint = mix(tint, lightᵢ, fᵢ)`, where `fᵢ` is 1 inside the light's inner radius, linear to 0 at its outer radius, and 0 when the feet are outside its clipping rect or the light is off. With one light that's the measured `mix(ambient, light, f)`; with two, the recording in "Overlapping lights". An earlier draft followed TWP's per-pixel additive shader with a 10-light limit; the screenshots ruled it out.
- **Characters are lit, objects opt in** (`Actor.useLighting`).

- **Ambient doesn't tint background tiles.** As in TWP, where only lit objects use the lighting shader, and as the DeloresDev screenshots show. DeloresDev's ambient values (e.g. Diner `#cc9c7e`) are meant to tint *actors* to match a background already painted with its lighting; applying them to the tiles darkened backgrounds by roughly 20–40%.

## Open questions

1. ~~**Is `pos` floor-up?**~~ **Yes, confirmed.** SceneStudio's overlay put MainStreet's lamp lights on the sidewalk at each lamp post's foot, and DeloresDev's own dev build draws them in the same place (see "DeloresDev's dev-build light panel").
2. **The falloff curve** between `innerRadius` and `outerRadius`. **Measured:** 1 inside the inner radius, linear to 0 at the outer one, taken at the actor's feet (see "Measured against DeloresDev screenshots"). Not TWP's curve.
3. ~~**The unit of `rate`**, and the exact fire-shimmer behavior.~~ **Measured** (see "The fire's flicker"): a new random color every frame, each channel on its own. `rate` read as seconds between picks.
4. **How `clipping` applies.** **Measured:** a floor zone that the actor's feet must be inside (implemented as a hard edge).
5. **Actors lit by default?** Inferred from `actorUseLighting` never being called; Dave, Delores and Sandy are all visibly lit in the screenshots.
6. ~~**How overlapping lights combine.**~~ **Measured:** mixed one after another, in id order (see "Overlapping lights").
7. **Delores by the Diner door** measures about 3% darker in DeloresDev than the model gives (our (156, 62, 9) against its (152, 60, 9) on her hair). Her feet are right at light #0's inner radius, so the exact anchor point may differ slightly.

## Next steps (proposed, in order)

1. ~~Render lights for lit things only~~ **Done** (`Engine.Lighting`). Checked live: Dave behind the Diner's kitchen window gets the same green as in DeloresDev ((114, 122, 75) against its (113, 122, 75)).
2. ~~Runtime on/off state and `roomLightEnable`~~ **Done** (`Scene.enable_light`). Script-settable ambient is **done** too (`Scene.set_ambient_light`). Still open: `objectUseLighting`/`actorUseLighting` setting `Actor.useLighting`.
3. ~~Fire flicker (`Flicker`)~~ **Done** (`Engine.Lighting.colorAt`).
