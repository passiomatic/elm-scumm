# Unimplemented

Engine features we know about and have deliberately left for after version 1. Each entry says what the feature is in DeloresDev (and TWP, when it differs), what our engine does instead, and what implementing it would take.

Work that is still being designed or built belongs in its own design doc; this list is only for what is parked.

## Objects on parallax layers

**What it is.** A scene's `layers` each have a `parallax` factor and a `zsort`, and the layer's `zsort` number is also its id. An object's `layer` field puts the object on one of them: `layer: 2` is the sky (`parallax: 0.25`), so the object scrolls with the sky instead of with the scene. Scripts can also move an object at runtime: DeloresDev's `objectAttachToLayer(object, layer)` (its scripts never call it), TWP's `objectParallaxLayer(obj, zsort)` (`objlib.cpp:595`). TWP's data has no `layer` field: every object starts on layer 0 (`room.cpp:336`).

**Where Delores uses it.**

| Scene | Objects with a `layer` |
|---|---|
| MainStreet, AStreet, BookStore, QuickiePalOutside | stars on the sky layer (78, 53, 51, 28) |
| Bank, Diner, Nickel, SheriffsOffice | stars on the sky layer (2 to 5 each) |
| Vista | 12 buildings in the distance (hotel, circus, mansion, radio tower…) on layer 2 |
| QuickiePal | `rat` and `pillowBearComic` on layer −1 (`foreground_shelves`, `parallax: 1`, so only their drawing order changes) |

**What we do.** `ObjectEntry.layer` is decoded and saved back, and nothing reads it. Scene layers do scroll with their parallax (`Scene.layerEntity`'s vertex shader, `position - cameraOffset * parallax`), but every object is drawn as an actor through `Sprite.toEntity`, whose shader has the same `parallax` uniform fixed at `1`, and is sorted among the other actors instead of inside its layer.

**What it takes.**

- The actor keeps its object's layer, and `Actor.toEntity` passes that layer's parallax to `Sprite.toEntity` instead of `1`.
- Sorting places the object inside its layer's band (`Scene.layerZOrder`), then by its own `zOrder`.
- Hit-testing, the hover text and the say line use the same translation, so a building in Vista is clicked where it is drawn.
- A native for `objectAttachToLayer`, only if ported content needs one.

Related: showing and hiding a whole layer (`roomLayer`) is listed in `design/Room Functions.md`.
