# Elm-adventure, an overview 

This project is an attempt to port some ideas of the Lucasgames' SCUMM system in the browser using the Elm language. The SCUMM system is a combination of engine and tools to create and run the early point & click adventure games (think Maniac Mansion and following 90's games). 

## High-level system description 

A SCUMM game is essentially a series of scenes, filled with actors which manipulate objects. Actors are guided by player or animated by the already mentioned scripts. The player progress in the game by solving pluzzles which are described/encoded in the game by these scripts. 

The difference between actors and objects is somewhat arbitrary. Broadbly speaking actors needs to move around by walking/flying/etc. and one or more of them can be controlled by player - or "impersonated" by him. Typically actors can exchange objects between them, pickup objects found in a scene, and use objects with other objects. 

Then come the verbs, which is a staple of those old point & click adventure games. A verb describe _what_ the player wants to do with a given object and actor in the current room: pick-up this, talk to that, etc. Objects and actors can respond to a given verb but not to another: this information is embedded in the object or actor themself via the mentioned script. The scripting language, called **Zak** (after Zak McKracken), has a full reference manual at `design/Zak Language Implementation.md`; see "On scripting: verbs, actors, and built-in functions" below for how Zak plugs into the game engine specifically (as opposed to the language itself, which the reference manual covers).

So visually, I imagine the top part of the screen filled by the current scene, the lower part holding the verb list and the current actor inventory (more about the inventory below).

## Inspirations 

Two major references here:

Squirrel: 
http://www.squirrel-lang.org/squirreldoc/reference/index.html

Quirrel - a Squirrel fork
https://quirrel.io/doc/introduction.html

You may want to accecss te GH repo directly since the HTTPS certificate of the official web site is expired:
https://github.com/albertodemichelis/squirrel

Lua:
https://www.lua.org/manual/5.5/

ScummVM has reverse-engineered Thimbelweed park:
https://github.com/scummvm/scummvm/tree/master/engines/twp

## The final goal 

Create a project, coupled with a mini game as demo/showcase, which renders the game in the browser, perhaps via SVG. The project will include a simple scripting language, called **Zak** (after Zak McKracken), to trigger game changes after user interaction. 

A nice open-source project which implemenent SCUMM for the Pico-8 "fantasy console" is https://github.com/Liquidream/scumm-8. Please take a look at the wiki (https://github.com/Liquidream/scumm-8/wiki) which describes the main ideas in greater detail. One thing I don't like about SCUMM-8 nomenclature is the use of "room", whereas I prefer "scene", which is a more generic term. 

In our project the in-browser game comes with a graphical editor to move, inspect the room objects, and write verb scripts. Developers can switch from game to editor mode via a button in the UI.

We need to implement the savegame feature too, to save and restore, a game in a point in time. Technically, the initial state of the game is a "init" savegame too.  So I imagine all the rooms, actor and objects stored into a JSON file which can be later loaded from disk via a HTTP get request.

## Open points

I have several open points about the architecture above that I haven't figured out yet.

* What is and how the inventory is managed? Is it associated to each impersonable actor? How does SCUMM-8 handle this?
* Do we really need to differentiate between actors and objects with a distinct Elm type? 
* There are a lot of grey areas when it comes to scripting: how much of the game can be scripted? Which UI game elements can be maniupaled via script? I can imagine that each actor, object and camera can be influenced by a single script. This can be detailed later.
* We need a clever way to encode scene pathfinding and describe scene "walkable" areas. Please ask me for great Elm packages to deal with this. 
* How do we handle dialog trees? Talking to an actor/NPC often needs a branching conversation (pick a reply among several options, options that can appear/disappear based on game state, lead to sub-branches, etc.) rather than a single scripted line. Need to figure out how this fits the scripting language and the UI (how are reply choices presented to the player).

## Current status

In this repo I've already did a lot of coding. We need to resume the project, by keeping a few things and throw away others. In particular: 

* Ditch the current rendering of the scene (still called "room" in the current code). It uses HTML canvas API which I don't like. There is great Elm package called EVG: https://package.elm-lang.org/packages/gampleman/evg/latest/ which should be used instead. We need to try out and understand if it can fill our needs. 
* Savegame code is in good shape but we need to revise it to adapt to included the new types we will introduce with the rewrite. In the past I've jumped thru hoops while loading game actors from JSON files. Unfortunately I needed to introduce Actor _and_ ActorDef types. We should avoid this and use a _single type_ to init and represent an actor (and one for a scene, etc.) in the game. If we need to encode more fields in the JSON so be it: allow to author them in the built-in editor and serialize them together with everything else. 
* Re-implment the scripting part from scratch. The current attempt to write Elm code as a script was lame and must be replaced by something more usable. There is a great series on how to implement an interpreter with Elm using `elm/parser`. You can find here all the articles in the series published until now: https://blog.tinyinterpreters.dev/posts/  - we need to follow this way of using elm/parser and building an interpreter his way. 
* In the current code the inventory is just a special room, let's remove this and use a per-actor inventory as decided.
* Load sprite atlases from TexturePacker's JSON export (see `game/items.json`) via an Elm decoder at startup, instead of hand-authored/generated frame-coordinate files like `src/Artwork/HeroFrames.elm` / `ItemsFrames.elm`. TexturePacker's "JSON (Hash)" format gives a `frames` list (`filename`, `frame: {x,y,w,h}`, `sourceSize`, ...) plus `meta.image` naming the spritesheet PNG. Need to decide how to group `filename` entries (e.g. `"Items/Bear/default.png"`) into per-actor/object `Atlas`es and per-animation-state frame sets, matching `Sprite.elm`'s `Sprite`/`Atlas`/`Frame`/`Animation` types, rather than treating each frame as a standalone entry.

# On path-finding

In the past I've used https://github.com/krisajenkins/elm-astar successfully coupled with [Janiczek/elm-graph](https://github.com/Janiczek/elm-graph), both installable via `elm install ...` to figure out the shorther distance from two game "tiles". In this project we don't have "tiles" but we can envision a way to come up with some othe algo to solve the issue.

Update: `elm-astar` actually ships two APIs — the grid-specific `AStar.findPath` (hardcoded to `(Int, Int)` tiles), and a generic `AStar.Generalised.findPath : (comparable -> comparable -> Float) -> (comparable -> Set comparable) -> comparable -> comparable -> Maybe (List comparable)`. The generalised variant takes any comparable node (e.g. a `Vec2`), a cost function, and a "neighbors of this node" function — no tiles required. So for our walkable-area polygons, the missing piece is just a `visibleNeighbors : Vec2 -> Set Vec2` function (line-of-sight neighbors within a walk area), which is exactly what the existing `src/Pathfinding.elm` visibility-graph sketch (concave-vertex extraction) is halfway toward. `Janiczek/elm-graph` likely isn't needed at all unless we want to persist/inspect the visibility graph as a structure (e.g. for the editor) rather than compute neighbors on the fly.

# On doors and linking scenes

Deep-dive into the SCUMM-8 wiki on how doors work and how two rooms get linked together:

* A door is just an object with `class_door` added to its `classes` list — "will allow easy linking to other rooms using `target_door` property."
* Rooms are NOT linked by room-id + spawn coordinate. Instead **two door objects reference each other**: each door's `target_door` property points at the door object standing on the other side, e.g. `me.target_door = obj_hall_door_library`.
* Two functions drive the actual transition:
  * `change_room(new_room, fade)` — switches the active room, running the old room's `exit()` then the new room's `enter()`.
  * `come_out_door(from_door, to_door, fade_effect)` — the door-specific helper: checks `from_door` is open, calls `change_room` under the hood, and places the (selected) actor at `to_door`'s own position/facing in the destination room — i.e. the entry point is derived from the destination door object itself, not a separate spawn marker.
* Full pattern: two paired door objects (one per room), each with `class_door` + `target_door` pointing at its counterpart; the door's "open"/"walkto" verb calls `come_out_door(thisDoor, thisDoor.target_door, fadeEffect)`.
* This maps cleanly onto our code: `Engine.Scene` already has `enter`/`exit` script hooks matching SCUMM-8's room `enter()`/`exit()` (the `Room`/`Scene` type split this used to bridge has since converged onto `Scene` alone). A door-as-entity would need a `targetDoor` reference to its paired door, whichever way the Actor/Object type-unification open point lands.

# On scripting: verbs, actors, and built-in functions

These are decisions about how Zak (the scripting language — see `design/Zak Language Implementation.md` for the language itself) plugs into the game engine specifically. They're deliberately out of scope for the language reference manual, which only covers the language proper, not game-specific integration.

* **A player-facing verb (look, use, talk-to, pick-up, ...) is just a function-valued field on the actor/object's own table** — there is no separate "verb script" form. When the player invokes a verb, the engine calls that field as a function, passing the actor's own table in as `self`. `self` plays the role SCUMM-8's implicit `me` would have played, but explicit rather than magic. This resolves the original Actor/ActorDef open point above: an actor is just a table, full stop — its "verbs" and its "slots" are both just fields, some of which happen to hold functions.
* **`define_actor(name, table)`** is the built-in function that adds a new actor to the game, e.g. `define_actor("Taylor", { health = 100, talk_to = function(self): ... end })`. It is only valid in a world/actor-definition context — the same place the initial roster of actors and their starting fields gets declared, akin to the "init savegame" mentioned above — and is not callable from a runtime verb script. There is no separate restriction on a verb script adding a *field* to an already-defined actor, though: an actor is just a table, and `design/Zak Language Implementation.md`'s "Tables" now lets assignment to any table create a new field, not only update an existing one — the same as every field on any other table. `define_actor` itself staying world-definition-only is a different, unrelated restriction (it's the one that adds a whole new *actor* to the game, not a field to one).
* **Built-in functions perform actions on actors/objects and change global game state** (scene, camera, ...), e.g.:
  ```
  walk_to(Taylor, 100, 200)      -- walk actor Taylor to the given x/y (top-left origin)
  say_line(Taylor, "...")        -- Taylor talks, animating its mouth
  camera_follow(Taylor)          -- camera follows Taylor's movements
  wait_for_message()             -- a zero-argument call, for symmetry
  ```
  These will roughly map to the SCUMM-8 "functions" listed at https://github.com/Liquidream/scumm-8/wiki/SCUMM-8-API%3A-Functions — built-in and user-defined functions share one namespace. This catalog is still to be designed in full once the engine integration actually happens; the examples above are illustrative, not final.




