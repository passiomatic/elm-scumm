# Rendering

How the game draws a scene today, from the files to the screen, and where the code's words and boundaries don't fit what it does. It describes; it doesn't propose. The scene redesign (`design/Scene Graph.md`) is on hold until these words and the whole picture are agreed.

**Sources:** this engine as of 2026-11-10: `src/Engine/SpriteSheet.elm`, `Scene.elm`, `Sprite.elm`, `Actor.elm`, `Animation.elm`, `src/Main.elm`, `src/Tools/SceneStudio.elm`, `AnimationStudio.elm`; the sheets and scenes in `delores/SpriteSheets/` and `delores/Scenes/`. Points marked *(inferred)* are readings of the data, not something stated in it.

## 1. The art: sprite sheets

- **A sprite sheet** is a PNG with a JSON file in TexturePacker's hash format (`delores/SpriteSheets/<Name>.{png,json}`). Each named entry gives:
  - `frame`: where its pixels are in the PNG;
  - `spriteSourceSize`: where those trimmed pixels sat in the original picture;
  - `sourceSize`: the original picture's size.
- **`Engine.SpriteSheet`** decodes this into `FrameGeometry` (`frame`, `offset` from `spriteSourceSize`, `sourceSize`).
- **One sheet per scene and one per costume.** A scene's sheet (`scene.sheet`, e.g. "Diner") holds both its layers' pictures and its objects' animation frames. A character's costume has its own sheet (`costume.sheet`, e.g. "Delores").
- **`Main` loads every sheet and texture at start**, into `spriteSheets` and `textures`, keyed by sheet name. Every sheet is at most 2033 px on a side.

## 2. A scene's picture: a stack of layers

- **The scene file** (`delores/Scenes/<Name>.json`) has a `background` and a list of `layers`. Each layer lists sheet entry names, a `parallax` and a `zOrder` (`LayerEntry`).
- **The background is a layer** at zOrder 0 with parallax 1, but the data model stores it apart (`Scene.background`). `allSceneLayers` merges it back in for drawing.
- **A layer can be more than one entry.** The entries are placed side by side, each starting where the previous one's `sourceSize` width ends. Only AStreet (2600 px wide) and MainStreet (3050 px) do this. MainStreet's background is `background_left` (2000 px) then `background_right` (1050 px), and its hills and foreground are split the same way. *(inferred)* They're split because one picture that wide wouldn't fit in one of DeloresDev's sheets, which all stay within about 2048 px. That's a limit of DeloresDev's art pipeline, not of WebGL 1: its textures can be at least 4096 px on 99.96% of devices (Web3DSurvey, `MAX_TEXTURE_SIZE`). We place the pieces side by side only because the files come split. These pieces are a cut-up picture, not tiles: nothing repeats.

## 3. Building the layers' meshes, once per scene

- **`Main.initPlaying`** calls `Scene.layerMeshes` for every scene.
- **`Scene.tilesMesh`** turns a layer's entries into one WebGL mesh: two triangles per entry (`quad`), placed at the entry's trim offset, with texture coordinates into the sheet. The texture is loaded flipped (`Engine.Assets.fetchTexture`), so `quad` inverts V.
- **The meshes are kept** in `Main.sceneLayerMeshes`, keyed by scene name, so each mesh keeps its identity and its GPU buffers stay cached (elm-explorations/webgl caches buffers per mesh object).

## 4. Drawing a frame: two paths in the game

| | Layers | Actors and objects |
|---|---|---|
| Geometry | the prebuilt mesh, one per layer | one shared square (`Sprite.unitQuad`), placed and cropped by uniforms |
| Code | `Scene.entitiesWithZOrder`, Scene's own shaders | `Main.actorEntities` → `Actor.toEntity` → `Sprite.toEntity`, Sprite's own shaders |
| Camera | in the shader: position − camera × parallax | `Game.cameraOffsetFor` (camera × the layer's parallax), passed in |
| Scale | none | a character's, from the scene's curve at its feet, around its feet |
| Light | never: the light is painted into the art | `Lighting.tintAt` at the feet, if the actor uses lighting |

- **Objects take the second path.** A scene object's "costume" is the animations its scene file gives it, cut from the scene's sheet (`Actor.sceneObject`).
- **A sprite** is one sheet entry: its `sourceSize` box centered on the actor's position (`Sprite.spriteRects`), mirrored when the actor faces left.
- **A character draws one sprite per visible rig layer** of its current animation (body, head, blink…), each moved by its frame's offset (`Animation.offsetAt`). Hidden rig layers and the talking head are chosen by `Actor.visibleLayers`.
- **Draw order** is a sort on `Scene.DrawOrder`: the layer's band (`layerBand`), then a number within it: `layerArtOrder` for the layer's own picture, `objectZOrder` (`5000 - zOrder`) for objects, `actorZOrder` (from the feet) for characters, plus the rig layer's index.
- **One WebGL canvas** (`Main.webglLayer`) draws the sorted scene, then the inventory row (`Engine.Ui.Inventory`, in screen pixels), then the screen effects (`Engine.SceneFx`, sorted apart). The projection maps the camera's window, in scene pixels, to the canvas (`Main.projection`); the GPU scales it up.
- **HTML sits on top of the canvas:** the hover text, the verb menu, the say lines, the conversation's choices, the scene texts, the back and options buttons, and the debug overlay. Each converts scene points to screen points itself, with the camera's translation.

## 5. A third way: the studios

Scene Studio and Animation Studio don't use WebGL. They draw with HTML: each sheet entry is a `div` showing a crop of the PNG through CSS `background-position`. Scene Studio orders its layers and objects with its own CSS `z-index` rules (`zIndexFor`, `objectZIndexFor`) and applies parallax itself. That's a separate copy of the game's ordering rules.

## The words that don't fit

- **"Tile"** (`tilesMesh`, `quad`'s doc: "tiles never flip") names a piece of a cut-up layer picture. A tile normally means a small image repeated to fill a larger area.
- **"Frame" means three things:**
  - an animation frame: `Animation.frameAt` returns `{ index, name }`;
  - a sheet entry: `SpriteSheet.frame` returns a `FrameGeometry`;
  - the rect inside a sheet entry where its pixels are: `FrameGeometry.frame`.
- **"Layer" means two things:** a scene layer (`Scene.LayerEntry`) and a costume's rig layer (`Animation.Layer`). `Animation.Content` is `Frames | Layers`.
- **The background** is a layer everywhere but in the data model.
- **Stale comments:** `Main.SceneAssets`' doc still names `entitiesBehindActors` and `entitiesInFrontOfActors`, which no longer exist.

## `Engine.Scene` today: six jobs in one module

1,423 lines, 41 exports:

| Job | Exports |
|---|---|
| The scene file's data | `Scene`, `LayerEntry`, `ObjectEntry`, `ObjectKind(..)`, `codec`, `make`, `void`, `isVoid`, `parseScaling`, `scaleAt`, `inspect`, `layerWarning`, `walkboxWarning`, `objectLayerWarnings` |
| Editing one scene inside the game's list of scenes, by id | `find`, `setAmbientLight`, `enableLight`, `setLayerVisible`, `enableWalkbox`, `addText`, `clearTexts`; and `rebuildWalkRegions`, on a single scene |
| Zak glue | `SceneId`, `firstId`, `idOf`, `setZakBehavior`, `runEnter`, `runExit`, `sceneThreadsOwner` |
| Saves | `Saved`, `save`, `restore` |
| Layer queries | `isLayerShown`, `layerParallax` |
| WebGL drawing of layers | `LayerMesh`, `layerMeshes`, `shownLayerMeshes`, `entitiesWithZOrder`, `DrawOrder`, `layerBand`, `layerArtOrder`; privately its shaders, `Vertex`, `Uniforms`, `quad`, `tilesMesh`, `atlasSize` |

Its scene-editing functions take two shapes: some take a `Scene`, others a `SceneId` and the whole `Zipper Scene`.

## Next

1. **Agree on the words**, one per concept: a piece of a layer's picture, a sheet entry, an animation frame, a scene layer and a rig layer.
2. **Then the boundaries**: which of `Engine.Scene`'s six jobs stay together, and where the layers' drawing goes.
3. **Then the scene graph** (`design/Scene Graph.md`), redone with those words.
