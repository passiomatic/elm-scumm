# Scene Graph

**On hold** until the words and module boundaries in `design/Rendering.md` are agreed; this design will be redone with them.

How a scene is drawn and clicked: a tree of nodes, as in TWP, built fresh every frame from the game's state. It replaces the flat list of entities sorted by invented numbers. This is a design: nothing in it is implemented yet.

**Sources:**
- TWP (`engines/twp` in ScummVM, master as of 2026-11-10), fetched with `gh`: `scenegraph.{h,cpp}`, `object.cpp`, `room.cpp`, `twp.cpp`.
- DeloresDev, local checkout `~/Projects/DeloresDev`: `Scripts/` for which transform natives the game calls.
- The real game, DeloresDev 1.0.6: screenshots of the Vista and MainStreet, measured pixel by pixel against the sprite sheets (2026-11-10).
- This engine: `src/Engine/Actor.elm`, `Scene.elm`, `Sprite.elm`, `Game.elm`, `Ui/DebugOverlay.elm`, `Ui/SayLine.elm`, `Ui/SceneText.elm`, `src/Main.elm`.

## Why

The renderer grew one feature at a time: first a CSS renderer, then WebGL drawing one flat list of entities, sorted by a number that stood in for CSS `z-index`. Every feature since has been added to that list. Objects on parallax layers (`5a78aa9`) showed the cost: one rule, "an object moves with its layer", had to be written into four places.

| Rule | Where it lives today |
|---|---|
| A layer's camera shift | the layer shader (camera × parallax), `Game.cameraOffsetFor` for sprites, `Game.findActorUnderCursor`'s `pointFor`, the debug overlay's `actorTranslation`, plain `Camera.translation` in `SayLine` and `SceneText` |
| Draw order | invented numbers: `Scene.layerBand`, `Scene.layerArtOrder = -1000000`, `Actor.objectZOrder`'s `5000 - zOrder`, `Actor.actorZOrder` from the feet, `+ index` for rig layers |
| Hidden layers | checked twice: `Main.shownIn` and `Game.touchableActors` |
| Offset, flip, scale | inside `Actor.toEntity` only; hit-testing and the overlay rebuild their own versions |

The sort keys also have a bug: an actor's rig layers are keyed `zOrder + index`, so two characters whose feet are a few pixels apart get overlapping keys, and one's head can draw between the other's body and head.

The features still to come would each touch every one of those places: camera zoom (`cameraZoomFromTo`, once, in the opening), the ending's `actorScale`/`actorScaleTo` (4 calls) and `actorAlpha`/`actorAlphaTo` (4), the speck's `objectAlpha`/`objectAlphaTo` (4). In a tree, each is one field on one node.

## TWP's scene graph

- **A node** (`scenegraph.h`) has a position, an offset, a scale, a color with alpha, a visible flag, a zsort and children. It also has rotation and a shake offset, which DeloresDev's scripts never use.
- **Its transform** is its parent's, then its own: translate by position + offset, then scale (`Node::getLocalTrsf`, `scenegraph.cpp:256`).
- **Drawing a node** draws its own art, then its children (`Node::draw`, `:238`), sorted by zsort, highest first, ties kept in insertion order (`cmpNodes`, `:214`). An invisible node draws nothing, children included.
- **Color and alpha multiply down the tree** (`Node::updateColor`, `updateAlpha`, `:157-185`).
- **A layer** is a `ParallaxNode` whose transform adds −camera × parallax (`ParallaxNode::getTrsf`, `:284`). It draws its tiles, then its children, the objects on it. Layer nodes take their zsort from the layer (`twp.cpp:1505`).
- **An object's node** holds an `Anim` child (`object.cpp:89-90`), which holds a child per rig layer (`Anim::setAnim`, `scenegraph.cpp:336`). The flip for facing left happens when a frame is drawn (`Anim::drawCore`, `:409`).
- **Z-sorts:** an object's comes from its `zsort` in the room file (`room.cpp:321`); a script-made object's is 1 (`room.cpp:180`); an actor's is its y, bottom-up (`ActorNode::getZSort`, `scenegraph.cpp:459`).
- **An actor's scale** is the room's scale curve at its y (`ActorNode::getScale`, `:461`).
- **Clicks belong to the object, not the node.** `Object::contains` (`object.cpp:507`) tests the cursor against the object's own hotspot, placed at its node's `getAbsPos()`. `getAbsPos` adds up positions and offsets, but ignores scale and the parallax shift.

Two parts of TWP's graph we don't copy:
- **The graph isn't the state.** In TWP, objects own their nodes and positions live on the nodes. Here the state stays the flat `Dict ActorId Actor` that the Zak natives, the motors and the saves look up by id. The graph is a view of it, rebuilt every frame: a pure function, about 150 nodes on MainStreet with its 78 stars.
- **No `ParallaxNode`.** TWP needs one because its nodes persist while the camera moves. A layer here is a plain node whose position is −camera × parallax, worked out when the graph is built.

## The design

### Coordinates

Everything the walks return is in **view space**: scene pixels from the top left of the screen, after the camera, before `pixelScale`. The projection maps view space to the canvas, as now. A mouse event converts to view space by dividing by the scaling, without adding the camera.

### The node

`Engine.SceneGraph` has two types, both plain data:

```elm
type Node
    = Node
        { at : Vec2              -- where it is in its parent's space
        , scale : Float          -- scales its image and its children, around `at`
        , tint : Color           -- multiplied down the tree: the lights' color on a lit actor
        , zSort : Int            -- TWP's: higher draws first, ties keep build order
        , visible : Bool         -- False: neither it nor its children are drawn or found
        , image : Maybe Image    -- what it draws before its children
        , actorId : Maybe Int    -- the actor this node draws, if any
        , children : List Node
        }

-- What a node draws, as TWP's drawCore does
type Image
    = Tiles Int                                               -- a scene layer's tiles, by the layer's zOrder
    | Frame { sheet : String, name : String, flip : Bool }    -- one animation frame
```

- **The graph names, it doesn't hold.** Layer tiles are named by their layer's `zOrder`, not carried as a `Mesh`, and a frame by its sheet and frame names. So graphs can be compared in tests, and only the drawing step needs WebGL and the sprite sheets. `Tiles` and `Frame` mean what they already mean here: `Scene.tilesMesh` builds a layer's mesh from its tiles, and `Animation.frameAt` names a frame.
- **A node only knows its actor's id.** The hotspot and whether it can be clicked stay on the actor, as in TWP, where `Object::contains` belongs to the object. `actorId` is an `Int`, which is what `ActorId` is, so `Engine.SceneGraph` doesn't import `Engine.Actor`. `Engine.Actor` imports it.
- **Alpha joins later**, as a field multiplied down the tree like `tint`, with its first user: the ending or the speck of dust. A field that's always 1 is noise until then.

### The tree

```
root                                     at (0, 0), scale 1; camera zoom later
├─ sky          zSort 4   at = −cam·(0.25, 1)   image Tiles 4
│   └─ star1 … star78                            objects on this layer: zSort = their data zOrder
├─ valley       zSort 2   at = −cam·(0.75, 1)   image Tiles 2
├─ background   zSort 0   at = −cam             image Tiles 0
│   ├─ door           zSort 118                  (data zOrder)
│   ├─ Delores        zSort = scene height − feet y      (TWP: an actor's y, bottom-up)
│   │     at = feet + offset, scale = the scene's curve at the feet, tint = lights at the feet
│   │   ├─ body       at = sprite center − feet + this rig layer's frame offset, image Frame
│   │   └─ head1
│   └─ spots, triggers    no image, so the overlay finds them in the same tree
└─ foreground   zSort −1  at = −cam·(1.25, 1)   image Tiles −1
```

- **Layers** are the scene's layers, background included (`Scene.allLayers`). A layer hidden by `Scene.hide_layer` is a node with `visible = False`: its tiles and its objects go together, as in TWP.
- **An actor's node** goes under the layer it's on (`Actor.sceneLayerOf`). Characters, spots, triggers and script-made objects are on the background.
  - `at` = its feet (`Actor.absAnchor`) plus its offset (`Actor.set_offset`). An object's feet are its position.
  - `scale` = the scene's curve at the feet for a character, 1 for anything else.
  - `tint` = `Lighting.tintAt` at the feet for an actor that uses lighting, white otherwise.
  - `visible` = False for an actor a script hid (`Actor.hide`).
  - `zSort`, as TWP: an object's data `zOrder`; a script-made object's 1; a character's height above the scene's bottom, `scene height − feet y`, rounded as `actorZOrder` rounds it today.
  - `actorId` = its id; no image.
- **A rig layer** is a child of its actor's node, in the animation's layer order, all with zSort 0, so build order decides. Its `at` is relative to the feet: `position − feet + Animation.offsetAt flip index layer`. Its image is the frame `Animation.frameAt` picks at the frame's time. The talking head and hidden rig layers (`Actor.visibleLayers`) are left out.

### Building it

- **`Actor.toNode`** builds an actor's subtree, replacing `Actor.toEntity`. The costume, the frame and the rig are the actor's business. It applies the scene's scale only to characters.
- **`Game.sceneGraph`** puts the tree together, since it crosses the scene, the actors, the camera and the lights: the layers, each actor under its layer with its scale and tint, the camera in each layer's `at`. The scene's scale curve and `Lighting.tintAt` are read here, once per actor, instead of in `Main.actorEntities`.
- **The zOrders change meaning.** An object's stored `zOrder` becomes its data value as it is, not `5000 - zOrder`. A character has no stored `zOrder` any more: its zSort comes from where it stands at build time, so `Main`'s per-frame refresh (`Actor.setZOrder (Actor.actorZOrder …)`) goes. `objectSort` (1 call in DeloresDev, not ported) would set an object's.

### Walks

- **One traversal under all of them:** depth first, a node's image before its children, children sorted by zSort, highest first, stably. Each step composes the parent's position, scale and tint with the child's. That's TWP's `Node::draw`. A node with `visible = False` is skipped with its children.
- **`images`** returns every image with its view-space position, scale and tint, back to front: what to draw. A frame's position is its center.
- **`actors`** returns every actor node's id and view-space position, back to front: `getAbsPos`, which ignores the node's own scale.
- **`toView` and `fromView`** go through the background's transform, the node whose image is `Tiles 0` (the identity in a scene without one). They exist for what isn't in the tree: a click on the floor, the walkboxes and walk routes in the overlay, the scene texts, `Scene.actor_at`'s point.

### Clicks

`Game.actorAt` walks `SceneGraph.actors` front to back. For each one it places the actor's `localHotspot` (relative to its node: its feet plus offset) at the node's view-space position, and returns the first clickable actor whose hotspot holds the point, never the selected one. So "in front" means drawn in front, by construction, and an object on any layer is clicked where it's drawn. The hotspot isn't scaled by the actor's own scale, as in TWP.

## API by module

### `Engine.SceneGraph` (new): the tree, its order and its transforms

Knows nothing about actors, scenes, WebGL or Zak.

```elm
module Engine.SceneGraph exposing (Node(..), Image(..), images, actors, toView, fromView)

type Node = Node { at, scale, tint, zSort, visible, image, actorId, children }   -- see "The node"
type Image = Tiles Int | Frame { sheet : String, name : String, flip : Bool }

-- Back to front, in view space
images : Node -> List { image : Image, at : Vec2, scale : Float, tint : Color }
actors : Node -> List { actorId : Int, at : Vec2 }

toView : Vec2 -> Node -> Vec2      -- a background point to view space
fromView : Vec2 -> Node -> Vec2    -- a view-space point to the background
```

### `Engine.Actor`: one actor's subtree and hotspot

```elm
toNode : Posix -> { sceneScale : Float, tint : Color } -> Actor -> Node   -- new, replaces toEntity
localHotspot : Actor -> Maybe Rect   -- new: its hotspot relative to its node (feet + offset)
sceneLayerOf : Actor -> Int          -- stays: which layer its node goes under
zOrderOf, setZOrder                  -- stay, holding an object's data zOrder as it is
absHotspot                           -- stays, for the trigger natives

-- removed: toEntity, findAt, objectZOrder, actorZOrder; renderScale becomes private
```

### `Engine.Scene`: the layers' data and their WebGL tiles

```elm
allLayers : Scene -> List LayerEntry      -- new: the background plus `layers`
isLayerShown : Int -> Scene -> Bool       -- stays
layerMeshes : Texture -> SpriteSheet -> Scene -> Dict Int LayerMesh   -- changed: keyed by zOrder, was a List
layerEntity : Mat4 -> Texture -> { at : Vec2, scale : Float } -> LayerMesh -> Entity   -- new public: one layer's tiles, placed

-- removed: DrawOrder, layerBand, layerArtOrder, entitiesWithZOrder, shownLayerMeshes, layerParallax
```

### `Engine.Game`: puts the tree together, answers clicks

```elm
sceneGraph : Game -> Node                 -- new
actorAt : Vec2 -> Game -> Maybe Actor     -- new: the clickable actor under a view-space point
placedActors : Node -> Game -> List { actor : Actor, at : Vec2, hotspot : Maybe Rect }
    -- new: every visible actor with its node's position and its hotspot, in view space

-- removed: findActorAt, findActorUnderCursor, cameraOffsetFor (and the private touchableActors)
```

`placedActors` joins a node to its actor, which the say lines and the overlay both need. That join crosses modules, so it belongs in `Game`, not `Main`. It takes the graph, so `Main` builds the graph once per frame and passes it on.

### `Engine.Sprite`: one frame, already placed

```elm
-- before: projection, camera, tint, atlas, center, pivot, scale, flip
toEntity : Mat4 -> Vec2 -> Color -> Texture -> Vec2 -> Vec2 -> Float -> Bool -> FrameGeometry -> Entity
-- after
toEntity : Mat4 -> Texture -> Color -> { center : Vec2, scale : Float, flip : Bool } -> FrameGeometry -> Entity
```

The pivot goes: the scale was already applied around the feet when the graph was walked.

### The HTML overlays: no camera parameters any more

```elm
-- Engine.Ui.SayLine; was: … -> Float -> Vec2 (camera) -> List Actor -> …
view : { width : Float, height : Float } -> Float -> List { actor : Actor, at : Vec2, hotspot : Maybe Rect } -> List (Html msg)

-- Engine.Ui.SceneText; was: Float -> Vec2 (camera) -> Float -> …
view : Float -> (Vec2 -> Vec2) -> Float -> List SceneText -> List (Html msg)    -- gets `toView` for each text's point

-- Engine.Ui.DebugOverlay; was: { scaling, translation, actorTranslation, select, selected } -> Scene -> List Actor -> …
view : { scaling : Float, toView : Vec2 -> Vec2, select : ActorId -> msg, selected : Maybe ActorId }
    -> Scene -> List { actor : Actor, at : Vec2, hotspot : Maybe Rect } -> List (Html msg)
```

The overlay draws hotspots and feet from the placed actors, and walkboxes and walk routes through `toView`.

### Who calls what, in one frame

```
Main.view
  graph = Game.sceneGraph game
  SceneGraph.images graph  ──▶  Tiles z  → Scene.layerEntity, with the mesh for z
                                Frame …  → Sprite.toEntity, with the sheet's frame
  Game.placedActors graph game  ──▶  SayLine.view, DebugOverlay.view
  SceneText.view … (\p -> SceneGraph.toView p graph) …

Main.update, on the mouse
  Game.actorAt cursor game                   hover, clicks, drag targets
  SceneGraph.fromView cursor graph           a click on the floor

The Scene.actor_at native
  Game.actorAt (SceneGraph.toView point graph) game
```

`Main` keeps one private helper that turns an image into an entity, since it holds the textures and sprite sheets.

### What goes away

`Scene.DrawOrder`, `layerBand`, `layerArtOrder`, `entitiesWithZOrder`, `shownLayerMeshes`, `layerParallax`; `Actor.objectZOrder`, `actorZOrder`, `drawOrderOf`, `toEntity`, `findAt`; `Game.cameraOffsetFor`, `findActorAt`, `findActorUnderCursor`, `touchableActors`; `Main.shownIn`, `toScenePoint`, `actorEntities` and the per-frame zOrder refresh; the overlay's `actorTranslation`, and the camera parameters of `SayLine` and `SceneText`.

## Differences from TWP

- **The graph is rebuilt every frame** from the flat state rather than being the state (see above).
- **Clicks include the parallax shift.** TWP's `getAbsPos` ignores it, which never shows there because TWP's data never puts objects on a parallax layer. DeloresDev's does, and the real game clicks the Vista's buildings where they're drawn.
- **`Scene.actor_at` goes through the graph too**, so an object on a parallax layer answers where it's drawn. TWP's `findObjectAt` ignores parallax. The only caller, the speck of dust looking for things on the floor, never meets one.
- **Rig layers keep the animation's layer order** rather than a zsort each, which is what TWP's `Anim` children do too.

## Phases

Each phase changes nothing on screen. Its check is a pixel comparison of screenshots before and after, in the Diner, MainStreet, the Vista and the QuickiePal, using the PNG decoder that measured the real game.

1. **Build and draw.**
   - `Engine.SceneGraph` with `Node`, `Image` and `images`; `Actor.toNode`; `Game.sceneGraph`; `Scene.allLayers`, `layerMeshes` as a `Dict`, `layerEntity`.
   - `Main` draws from `images`; `Sprite.toEntity` and the layer shader take view-space placements.
   - The sort keys and the zOrder refresh go.
   - Tests on plain data: a sky star draws after the sky's tiles and before the hills; two characters' rig layers never interleave; a hidden layer hides its objects; a character scales around its feet; a lit actor's tint reaches its rig layers.
2. **Clicks and the overlay.**
   - `SceneGraph.actors`, `toView`, `fromView`; `Actor.localHotspot`; `Game.actorAt`, `placedActors`.
   - Hover, clicks, drag targets and `Scene.actor_at` use them; so does the debug overlay.
   - `Actor.findAt`'s tests move to `Game.actorAt`.
3. **Say lines and scene texts** read `placedActors` and `toView`.

Commit after each phase.

## Later, on top of it

These stay in `design/Unimplemented.md`, each now a field or two:
- **Camera zoom** (`cameraZoomFromTo`): the root's `scale`, around the screen's center. `actors` then also returns the scale a hotspot is seen at: its parents', not its own.
- **The ending's `actorScale`, `actorAlpha`**: a factor on the actor node's `scale`, and the `alpha` field.
- **The speck's alpha** (`objectAlpha`): the same field.
- **Scaling triggers**: the curve `Game.sceneGraph` reads for a character's scale.

## Open points

- **Names** may still change while the code is written. What's settled is the shape: one tree of plain data, built by `Game.sceneGraph`, read by a few walks.
- **Scene Studio** has its own renderer and its own z-index rules (`objectZIndexFor`). It could draw from the graph later, as a separate change.
- **Inventory, screen effects and HTML overlays** stay outside the graph, as now. TWP keeps its UI in a second scene graph; nothing here needs one.
