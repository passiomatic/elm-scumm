# Delores Engine Data Model — Overview

Research notes on how the (closed-source) Delores game engine glues together
Rooms, Actors, and Art, based on inspecting the data/script files in this
repo. Written to inform the design of a similar engine for the web.

Delores is "A Thimbleweed Park mini-adventure" — same engine lineage as
Thimbleweed Park (Ron Gilbert / Terrible Toybox). The engine binary itself is
not included in this repo; only game data, scripts, and art source/pipeline
are present.

## 1. Directory structure

```
DeloresDev/
├── README.md, LICENSE.md          — engine/tool docs, custom source-available license
├── Wimpy/*.wimpy                  — ROOM definitions (objects, hotspots, walkboxes, layers) — edited by the "Wimpy" GUI tool
├── Scripts/
│   ├── Rooms/*.dinky               — one script file per room: room logic, object VERB handlers, enter/exit
│   ├── Defines/                    — DefineActors.dinky, DefineRooms.dinky, DefineSounds.dinky, DefineYacks.dinky (global registries/imports)
│   ├── Helpers/                    — ActorHelpers, VerbHelpers, InventoryHelpers, YackHelpers, TranslationHelpers, etc. (engine-side library code, still authored as .dinky)
│   └── Yacks/*.yack                — dialogue trees (Yack/Ink-like DSL)
├── Animation/*.json                — per-actor animation/costume definitions (custom text format despite .json extension)
├── Images/<RoomOrActorName>/*.png  — raw, unpacked source art, one folder per room/actor/prop group
├── SpriteSheets/<Name>.png + .json — packed texture atlases (TexturePacker JSON-array/hash format) generated from Images/
├── Data/                           — Translations_*.tsv (localization strings by numeric ID), Credits.txt, BookNames.txt
├── Sounds/                         — FMOD .bank files go here (not included; audio via FMOD events, e.g. "event:/objects/doors/door_open")
├── Fonts/, HelpDocs/, HelpDocsHtml/— fonts and the "Dinky" language help docs (browsable HTML)
├── Templates/ROOMNAME.wimpy        — skeleton for new rooms
├── Bin/                            — Python art pipeline (munge_images.py driving TexturePacker, munge_psd.py/slice_psd.py for PSD extraction)
├── Source/                         — a *small* slice of engine C/C++ (Animation, FMODSound, Misc, Rooms) — NOT the full engine
├── Wimpy.app / DeloresDev.app      — the room editor and the game/dev-engine binaries (engine core itself is closed-source)
```

## 2. Room definitions (`.wimpy` files)

Custom, JSON-like-but-not-quite text format (no commas between array/object
elements, uses `key: value`, tuples like `(x,y)` and rects `((x1,y1),(x2,y2))`).

Template (`Templates/ROOMNAME.wimpy`):

```
background: "background"
name: "__ROOMNAME__"
sheet: "__ROOMNAME__"
room_scale: 3
room_bounds: "{{0,0},{428,240}}"
objects: [
]
```

Top-level room keys seen across real rooms: `background`, `name`, `sheet`
(sprite-sheet/atlas name to load — usually matches room name), `room_scale`,
`room_bounds`, `room_size`, `layers` (parallax/zsort layers), `objects`
(array of hotspot/prop/actor-anchor objects), `walkboxes` (array of polygons
defining where actors can walk).

**Example object** (`Bathroom.wimpy`):

```
{
    name: "bathroomDoor"
    usedir: "DIR_BACK"
    usedir2: "DIR_BACK"
    zsort: 100
    animations: [
        { name: "closed" frames: ["door_opening" "door_closed"] }
        { name: "open"   frames: ["door_opening" "door_open"] }
    ]
    hotspot: ((-18,-39),(18,39))
    pos: (102,115)
    usepos: (-4,-42)
    usepos2: (-2,-63)
}
```

- `hotspot`: local-space rect (relative to `pos`) defining the clickable area.
- `pos`: object anchor in room pixel space.
- `usepos`/`usepos2`: offsets where the actor should stand to interact from
  direction 1/2 (paired with `usedir`/`usedir2`, e.g. `"DIR_BACK"`,
  `"DIR_LEFT"`, `"DIR_RIGHT"`, `"DIR_FRONT"`).
- `animations`: named animation states, each a list of frame names
  (sprite-atlas keys) resolved against the room's sheet; `fps` and `loop`
  can be set per animation.
- `zsort`: draw order.
- `prop: 1`: purely decorative (non-interactive) layered art, no hotspot.
- `trigger: 1`: invisible zone objects used for camera/logic triggers
  (e.g. `SheriffsOffice.wimpy`: `fussyTriggerRight`, `fussyTriggerLeft`,
  `inJailTrigger`).
- `spot: 1`: named walk-to positions actors are moved to programmatically
  (e.g. `jumpSpot`, `jailSpot2`, `dance_spot`, `coronerSpot`), with a
  `usedir` for facing.
- `parent: "quickieToilet"`: attaches an object's transform to another object.
- `layer:`: assigns object to a named/zsort layer (foreground_light/dim/dark).

Room-wide geometry:

```
room_bounds: ((0,0),(320,240))
room_size: (320,180)
walkboxes: [
    { polygon: "(70,74);(123,74);(128,70);(165,70);(165,63);(81,63);(86,69);(67,69)" }
    ...
    { name: "jail" polygon: "(398,71);(460,71);..." }   // named walkbox, referenced from code
]
```

Walkboxes are semicolon-separated polygon vertex lists; some are named so
scripts can test/enable/disable them (e.g. jail cell walkbox toggled when
door opens/closes).

`layers` block (Bathroom):

```
layers: [
    { name: "foreground_light" parallax: 1 zsort: -1 }
    { name: "foreground_dark"  parallax: 1 zsort: -3 }
]
```

Large rooms (Diner 1117 lines, SheriffsOffice 964 lines) follow the same
schema at larger scale — many more objects, multiple `spot`/`trigger`
objects, doors linking rooms, and nested `walkboxes` with named regions for
special areas like the jail cell.

## 3. Actor definitions

Actors are **not** defined in `.wimpy` files — they live purely in code
(`Scripts/Defines/DefineActors.dinky`) and are given a starting room/position,
not baked geometry. Example (`sheriff`):

```dinky
DEFINE_ACTOR("sheriff", {
    name = TEXT(11033,"Sheriff")
    talk_color = 0xfff845
    jibber_sid = SOUNDID(jibber_sheriff)
    default_costume = "SheriffAnimation"      // -> Animation/SheriffAnimation.json
    default_verb = "verb_talkto"
    article = TEXT(12352,"the")
    bad_story = [ ["danger_job", SAY(11002,"...")], ["seeing_double", SAY(11003,"...")] ]

    function init() {
        actorAt(sheriff, SheriffsOffice, SheriffsOffice.sheriffSpot)  // room + named "spot" object from wimpy
    }
    VERB_OK(talkto) { return !isActorWalking(this) && !this?.busy }
    VERB(talkto) { startYack(selectedActor, sheriff, "Sheriff") }     // -> Scripts/Yacks/Sheriff.yack
    function endYack() { actorFace(this, DIR_FRONT) }
    function triggerSound(sound) { if (sound == "coin_flip") playSoundAt(SOUNDID(coin_flip), sheriff) }
})
```

Key fields across actors: `name` (localized via `TEXT(id, "…")`),
`talk_color` (hex, for subtitle text color), `jibber_sid`/`footstep_sound`
(FMOD `SOUNDID`s), `default_costume` (→ Animation JSON), `default_verb`,
`article`, `photo_name`/`for_story`/`bad_story` (game-specific photo-quest
metadata), `no_yack_face`, and lifecycle hooks: `init()`,
`endYack()`/`beginYack()`, `triggerSound(sound)` (fired by
animation-embedded sound-trigger events), plus `VERB_OK(x)`/`VERB(x)` pairs
(conditional-availability + handler) exactly like room objects use.

`actorAt(actor, Room, Room.someSpotObject)` and
`actorUsePos(actor, Room.someTalkSpotObject)` show how actors are tied to
room-defined `spot` objects from the `.wimpy` files — i.e. Wimpy room data
supplies coordinates, Dinky code supplies behavior.

## 4. Art asset organization & referencing

Pipeline: `Images/<GroupName>/*.png` (loose per-frame source PNGs, one
folder per room or actor/prop group, e.g. `Images/Bathroom/toilet_paper1.png`)
→ `Bin/munge_images.py` invokes **TexturePacker** to pack each folder into
`SpriteSheets/<GroupName>.png` + `<GroupName>.json` atlas (standard
TexturePacker JSON-hash format):

```json
"door_closed": {
  "frame": {"x":3,"y":1475,"w":40,"h":82},
  "rotated": false, "trimmed": false,
  "spriteSourceSize": {"x":0,"y":0,"w":40,"h":82},
  "sourceSize": {"w":40,"h":82}
}
```

Frame *names* (atlas keys) are exactly the `.png` basenames from `Images/`,
and these same string keys appear as `frames: [...]` entries in `.wimpy`
object `animations` and in `Animation/*.json` layer frame lists. So the
linking chain is: `wimpy object.animations[].frames[]` (string) → looked up
in `SpriteSheets/<room.sheet>.json` atlas → pixel rect in
`SpriteSheets/<room.sheet>.png`.

Rooms reference their sheet via `sheet: "Bathroom"` in the `.wimpy`. Actors
reference theirs indirectly via `default_costume: "SheriffAnimation"` →
`Animation/SheriffAnimation.json`, which itself declares `sheet: "Sheriff"`
→ `SpriteSheets/Sheriff.png/.json`.

`Animation/DeloresAnimation.json` (despite the `.json` extension, it's
actually written in the same Wimpy/Dinky-ish custom text format, not real
JSON):

```
sheet: "Delores"
animations: [
    {
        name: "accusatory_point_end_right"
        layers: [
            { name: "body" frames: ["accusatory_point3" "accusatory_point2" "accusatory_point1"] }
            { flags: 1 name: "head1" frames: ["rstand_head1"] }
            ...
            { name: "blink" frames: ["rstand_blink"] }
        ]
    }
    ...
]
```

Actors are layered rigs (body/head-variants/blink/hat overlays composited
per animation frame), unlike room props which are typically single-layer
frame sequences.

## 5. Scripting / logic ("Dinky" language)

Dinky is a Squirrel-derived custom scripting language (per README) used for
*everything* code-side: room logic, actor behavior, helpers, verb
definitions, dialogue triggers. File extension `.dinky`.

Room script example (`Scripts/Rooms/Bathroom.dinky`), showing enter/exit
hooks, coroutine-like `script`/`startthread`, and object VERB handlers wired
to the wimpy-declared object names:

```dinky
DEFINE_ROOM("Bathroom", {
    no_speck_of_dust = YES
    has_power = NO
    ...
    enter = function(from_door=null) {
        adjustLights()
        twinkleStar(star1, 0.01, 0.1, random(0,0.3), random(0.6, 1))
    }
    exit = function() { stopRoomMusic(); toilet.inUse = NO }

    script useToilet() {
        if (toilet.inUse) { sayLine(SAY(11493,"It's in use.")); return }
        toilet.inUse = YES
        inputOff(@{ actorWalkTo(selectedActor, toiletHandle); breakwhilewalking(selectedActor) })
        playAnimation(selectedActor, "reach_med")
        local toilet_sid = playSoundAt(SOUNDID(flush_toilet), toilet)
        breaktime(0.1)
        playAnimation(selectedActor, "stand")
        breakwhilesound(toilet_sid)
        toilet.inUse = NO
    }

    bathroomDoor = DEFINE_OBJECT({
        name = TEXT(11524,"bathroom door")
        door_verbs = YES
        to_door = @QuickiePalOutside.bathroomDoor   // linking two rooms' door objects
        function stateChange() { adjustLights() }
    })

    lightswitch = DEFINE_OBJECT({
        VERB(flip) {
            playSound(SOUNDID(light_switch))
            if (not Bathroom.has_power) { sayLine(...); return }
            objectState(this, (state == "on") ? "off" : "on")   // sets the "animations" state name from wimpy
        }
        function stateChange() { adjustLights() }
    })
})
```

Important glue mechanics:

- Every object *name* declared in the `.wimpy` file (e.g. `bathroomDoor`,
  `lightswitch`, `toilet`) becomes a global-in-room symbol in the `.dinky`
  file that code can attach `DEFINE_OBJECT({...})` behavior to — the wimpy
  file supplies geometry/animation-frame-lists, the dinky file supplies
  verbs/state/logic.
- `objectState(obj, "stateName")` switches which `animations[].name` entry
  is currently displayed — this is how doors/lights/props visually change
  state.
- Doors cross-link rooms via `to_door = @OtherRoom.otherDoorObject`.
- `VERB(verbname) { ... }` / `VERB_OK(verbname) { return bool }` pattern is
  used uniformly on inventory items, room hotspots, and actors to implement
  the point-and-click verb-coin interactions (walkto, lookat, use, pickup,
  talkto, etc.). The master verb list lives in
  `Scripts/Helpers/VerbHelpers.dinky` (`ROOT(master_verb_list)`).
- `trigger: 1` wimpy objects are invisible zones picked up in room code to
  fire logic when the player enters them (camera changes, ambient dialogue);
  `spot: 1` objects are named walk targets used with
  `actorAt`/`actorWalkTo`.
- Dialogue: `VERB(talkto) { startYack(selectedActor, sheriff, "Sheriff") }`
  launches a named dialogue tree from `Scripts/Yacks/Sheriff.yack`.

## 6. Dialogue (Yack) format

`Scripts/Yacks/Sheriff.yack` is a labeled, choice-based dialogue script
(Ink/Yarn-style), e.g.:

```
=== init ===
{ YACK(a_reno_counter) <- 0 }
-> exit

== start ===
if [sheriff?.locked_in_jail]
    sheriff: SAY(12280,"I'm not in a talking-a-reno mood, just let me out!")
    -> exit
endif
-> done [sheriff.busy]
delores: SAY(12281,"Hi Sheriff!")
other: SAY(12282,"Hello-a-reno Delores.")

=== main ===
1 SAY(12283,"...") -> a_reno [once]
2 SAY(12286,"...") -> crime
3 SAY(12287,"...") -> circus [hasHeardAbout("circus")]
5 SAY(12289,"Got to run... bye.") -> done
```

Syntax: `=== label ===` sections, `speaker: SAY(id,"text")` lines, numbered
player choice lines with `-> target` jumps and bracketed conditions
(`[once]`, `[showonce]`, `[GLOBAL(x)]`, `[YACK(counter)==n]`), inline code
blocks `{ ... }`, `parrot YES/NO` (dialogue-repeat control). `SAY(id, "text")`
/ `TEXT(id, "text")` reference the numeric string-table IDs found in
`Data/Translations_en.tsv` (and `_de`, `_es`, etc.) for localization.

## 7. README / engine identification

- Engine/game name: the game is "Delores: A Thimbleweed Park
  mini-adventure"; the engine itself has no separate public name in the
  docs beyond being referred to as the "DeloresDev engine" / Terrible Toybox
  engine — same lineage as the Thimbleweed Park engine.
- Scripting language: **Dinky**, "based on and inspired by Squirrel." Docs
  at `DeloresDev/HelpDocsHtml/home.html`.
- Room/actor placement tool: **Wimpy** (separate GUI app, drag a `.wimpy`
  file onto it to edit).
- Sound: **FMOD**, via `.bank` files placed in `Sounds/`; sound refs in code
  are FMOD event paths, e.g. `defineSound("event:/objects/doors/door_open")`.
- Art pipeline: Photoshop `.psd` → `Bin/munge_psd.py`/`slice_psd.py` →
  per-frame PNGs in `Images/` → `Bin/munge_images.py` (needs TexturePacker
  + env var `DELORES_GAMEROOT`) → packed atlases in `SpriteSheets/`.
- Credits: "Delores Programming by Ron Gilbert and David Fox." Art by Mark
  Ferrari, Octavi Navarro, Gary Winnick (reused/adapted from Thimbleweed
  Park assets).

## 8. Prefs.json

Not included in the repo (created by the engine on first run):

- macOS: `~/Library/Application Support/Terrible Toybox/DeloresDev/Prefs.json`
- Windows: `%AppData%\Terrible Toybox\DeloresDev\Prefs.json`
- Linux: `~/.local/share/Terrible Toybox/Delores/Prefs.json`

Required manual addition for dev: `devPath: "/Path/To/DeloresDev"` (points
engine at this repo's checkout so it loads source game data instead of
packaged data). Also supports `debugExtraScreenWidth: 550` to widen the
window for the ImGui-based debug console (toggle with `control-TAB`).

Format per `HelpDocsHtml/prefs.html`: plain key/value JSON file
(string/int/float/table/array values), read/write API in Dinky:
`getuserpref(key, default)`, `setuserpref(key, value)`,
`getprivatepref/setprivatepref/addprivatepref` (encrypted `Save.dat` for
private/achievement-style prefs), and `syncprefs()` to flush to disk/cloud.

## 9. Synthesized data model (for designing a similar web engine)

| Concept | Source of truth | Format | Key fields |
|---|---|---|---|
| Room geometry/art refs | `Wimpy/<Room>.wimpy` | custom text (JSON-ish, no commas) | `name`, `sheet`, `room_bounds`, `room_size`, `layers[]`, `objects[]`, `walkboxes[]` |
| Room object (hotspot/prop/spot/trigger) | inside `.wimpy` `objects[]` | — | `pos`, `hotspot` (local rect), `usepos`/`usepos2` + `usedir`/`usedir2`, `zsort`, `animations[]` (name→frames[]), `prop`/`trigger`/`spot` flags, `parent` |
| Room behavior | `Scripts/Rooms/<Room>.dinky` | Dinky (Squirrel-like) | `enter()/exit()`, per-object `DEFINE_OBJECT({VERB/VERB_OK, stateChange()})`, `script` coroutines |
| Actor identity/behavior | `Scripts/Defines/DefineActors.dinky` | Dinky | `DEFINE_ACTOR(id,{name,talk_color,jibber_sid,default_costume,init(),VERB/VERB_OK,triggerSound()})` |
| Actor animation rig | `Animation/<Name>Animation.json` | custom text (not real JSON) | `sheet`, `animations[].layers[].frames[]` (multi-layer: body/head-variants/blink/overlays) |
| Sprite atlas | `SpriteSheets/<Name>.{png,json}` | TexturePacker JSON-hash | `frames{name:{frame:{x,y,w,h}, sourceSize}}` |
| Raw art source | `Images/<Group>/*.png` | PNG per frame | filename == atlas frame key |
| Dialogue | `Scripts/Yacks/<Name>.yack` | Yack DSL (Ink-like) | labeled sections, `speaker: SAY(id,text)`, numbered choices with `-> target [cond]` |
| Localized strings | `Data/Translations_<lang>.tsv` | TSV keyed by numeric ID | referenced via `TEXT(id,"fallback")` / `SAY(id,"fallback")` |
| Sound events | `Scripts/Defines/DefineSounds.dinky` | Dinky | `SOUNDID(name) = defineSound("event:/path")` (FMOD event paths, actual audio in `Sounds/*.bank`) |
| User/save prefs | `Prefs.json` (runtime-created) / `Save.dat` | JSON / encrypted | key-value get/set API in Dinky |

Coordinate system: room-space pixel coordinates (origin top-left based on
`room_bounds`/`room_size`), with `room_scale` for pixel-art upscaling.
Hotspots are axis-aligned rects defined *relative to* the object's `pos`.
Walkboxes are arbitrary polygons (semicolon-delimited vertex lists) that
actors' pathfinding is constrained to; multiple walkboxes can be named and
toggled at runtime (e.g., enabling the jail-cell walkbox once a door
opens). Actor-to-object interaction uses paired "use position + use
direction" (`usepos`/`usedir`, and a second alternate
`usepos2`/`usedir2`) so the engine can pick whichever approach side is
walkable/closer.

## 10. Notes toward a web port

- `.wimpy` → JSON is a near-direct translation (custom text format is
  already JSON-adjacent).
- `.dinky` VERB/VERB_OK pattern → a per-object handler map keyed by verb
  string, dispatched from a verb-coin UI.
- TexturePacker atlases work as-is with common web sprite renderers
  (PixiJS, or raw canvas).
- Walkboxes/pathfinding → polygon + A* or navmesh, same approach as here.
- Yack dialogue → could reuse an existing Ink runtime (e.g. inkjs) instead
  of reimplementing the DSL.
