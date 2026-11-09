# Maniac Mansion Deluxe: porting it onto this engine

Design questions raised by porting Maniac Mansion Deluxe (an Adventure Game Studio fan remake) into `ManiacMansion/` as a second playable game alongside DeloresDev. This is a working design log, like the other `design/` docs. Asset extraction and tooling are in the sibling `Manic Mansion Deluxe Assets` checkout, not here.

Maniac Mansion Deluxe's own source — the AGS scripting language, its API vocabulary, its room/object model — is the reference for *what the game does*, the same role DeloresDev's `.dinky` source plays for `delores/`. It is not a reference for *how this engine should work*: where the two games' own conventions conflict, this engine already has an answer from DeloresDev, and Maniac adapts to it.

## Settled

### Cross-scene persistent flags (AGS's `GetGlobalInt`/`SetGlobalInt`)

AGS keeps room-spanning story state as numbered global ints (`GetGlobalInt(1) == INTRO`), read and set from any room script. Nothing in DeloresDev's own port needed an engine mechanism for this before — every scene's state lives on its own objects/actors — so there was no existing answer to copy.

**Decision: a plain top-level table of named fields, in script, no engine change.** `ManiacMansion/Boot.zak` has a `Flags` table, included before any scene, holding just the fields a ported scene actually needs so far (`power_on`, `wires_fixed` — Room24's own two, named from AGS flags 199 and 208, not ported wholesale from AGS's flag numbers). This is exactly the pattern DeloresDev's own port already uses for the same kind of state: `delores/Globals.zak` is a flat file of top-level `let` globals (`hired_lenore_state`, `letter_mailed`, `a_reno_counter`, `heard_about_subjects`, …) — DeloresDev's own `GLOBAL(x)`/`YACK(x)` becoming plain globals, shared because they're declared once and every scene/actor/yack includes the same file. `Flags` is the same idea under one umbrella table instead of separate top-level lets; either shape works equally well in Zak (one shared world frame, per `Boot.zak`'s own doc), and nothing says the two games need to use the same shape as each other.

No engine mechanism needed: this stays a script-level convention, grown field by field as rooms need it, not a generalized "global flags" native.

Only flags that span rooms go in `Flags`. A flag that belongs to one thing becomes that thing's field: the flashlight's batteries, on/off and dead-batteries flags (185, 198, 320) are `Items.flashlight.batteries_in`, `.on` and `Items.old_batteries.dead`.

### An object's use position to an arbitrary point

`Actor.set_use_position(actor, target)` only **copies** a place from another object already placed in the scene's own JSON (a `Spot`, in DeloresDev's own naming: `Diner.daveTalkSpot`, `AStreet.LenoreTalkSpot`, …) — `target` must be a real actor/object the game has (`Engine.Natives.Shared.gameActor`). It can't set a literal `{x, y}`. The real DeloresDev engine's own `actorUsePos(actor, pos[, facing])` is more general (`pos` can be a bare point), but every real call site in the shipped game still only ever passes a `Spot` — the engine allows more than the content ever uses.

This engine briefly had the literal-point form too (`Actor.set_use_position(actor, position, direction)`), removed on 2026-10-09 (commit `91e7395`) for the same reason: no real call site needed anything but a spot copy, so `UsePlace`'s `Fixed` case was narrowed to mean exactly that.

**Decision: stays narrowed, no engine change.** Room24's hatch — the one case that raised this — didn't actually need a *live* point setter either: it needed a one-time authoring correction, which belongs in the scene's own `.json` (done directly, matching this engine's existing precedent, not worked around with a script call). Re-litigate only if a real script someday needs a use position it computes at runtime rather than one already placed in the scene.

### `verb_use_with`/`noun2` (two-object verbs)

Delores already has real, working two-object verb dispatch: dragging an inventory item onto a target finds its sentence (`_drop_sentence`, `InventoryHelpers.zak`), and `exec_sentence`/`_call_verb` (`SystemHelpers.zak`) call the verb function as `fn(noun1, noun2)` — an explicit second parameter is this engine's own real, shipped convention, proven by Delores's own content (the camera on Chuckie, item drops, …).

What was actually unresolved, and the reason Room24.zak first left its wires unported, is narrower: whether `fn(noun1, noun2)` also matches *DeloresDev's own reference source's* calling convention. Two real `.dinky` files gave conflicting evidence (`CoronersOffice.dinky`'s `VERB_OK(loosen)` reads `noun2` as a bare global, never a declared parameter; another file has an always-unused `use_with=null` parameter, hinting every verb might get one silently) — `design/Zak Language Implementation.md` still marks this "not confirmed."

**Decision: moot for Maniac.** That open question is about matching DeloresDev's own reference fidelity — irrelevant here, since Maniac already adapts to this engine's existing conventions, not to AGS's or DeloresDev's own source internals (see "Verb UI" below).

MMD's own two-object verbs are "Use with" and "Give to" (see "Maniac's own verbs" below): AGS's `A_USE_INV` branch is the target's `verb_use_with`, with a `can_use_with` naming the items it takes ("Use tools with wires", "Use batteries with flashlight").

### Maniac's own verbs

DeloresDev has 57 verbs; MMD has ten, the ones its global script's `TranslateAction` builds a sentence for: Walk to, Look at, Talk to, Give, Pick up, Use, Open, Close, Push, Pull — plus "Use !s with %s", which its `UsedAction` makes of Use with an item selected (`A_USE_INV`), and "Give !s to %s".

**Decision: each game brings its own verb lists.** The lists `VerbHelpers.zak` reads (every verb in pop-up order, their labels, the two-object verbs, the walk/reach/distance exceptions, the default chain) are game data in each game's `Verbs.zak`; the code stays one file in `Shared/`, as do all the helpers. Maniac's lists follow MMD:

- the pop-up lists its verbs in MMD's own numbering (0 Walk to … 9 Pull);
- the two-object verbs are owned by their target, as AGS runs the target's handler: "Use $NOUN2$ with $NOUN1$", "Give $NOUN2$ to $NOUN1$";
- the engine doesn't walk for Look at (`verb_no_walk_to`): in MMD each room script decides. Most walk the kid to the object's walk-to point first (the global script's `any_click_walk_look`, `WalkedToLookedAt`, `MovedTo`), and those handlers call `walk_to_object` (`ManiacMansion/ActorHelpers.zak`); a few, like Room24's wires, answer where the kid stands;
- no verb reaches: MMD's kids have no reach animations;
- the default verb is Talk to on a character, Look at otherwise (`CheckDefaultAction`); an AGS name's suffix (`light>u`) gives an object its own `default_verb` when its room is ported.

### Objects' starting art, and AGS's `ObjectOn`/`ObjectOff`

Each `.crm` room object has a starting sprite and starts on (shown) or off. The extraction once kept only the graphics scripts set later, so 198 of 244 objects had no art at all.

**Decision: the starting sprite is a state, named after AGS's own on/off.** An object that starts on shows its sprite as `default`; one that starts off gets a frameless `default` and the sprite as `on`, so the art is there — the same pattern as Delores's frameless `gone` state, no engine change (`decode_room_crm.py`'s `object_animations`). Until its room is ported, an off object is invisible but still clickable. For an object merged with a same-named hotspot (Room24's `wires`: the broken wires are background art, the fixed ones object1's sprite), staying clickable is right.

**Porting a room: `ObjectOn`/`ObjectOff` are `Actor.set_visible`.** An object that starts on has no frameless state to switch to (Room2's door mat in place), so states can't hide it. A hidden object is neither drawn nor clicked, as in AGS. An object that starts off gets `initial_state = "on"` in its definition, so showing it shows its art. Like AGS's `room_a`, which works out from the flags which objects are on whenever the room is entered, a scene has an `update_objects(self)` that sets each one's visibility from its fields, called from `enter` and after each change (Room2).

### Scene object names

The engine links a scene table's fields to the scene's objects by name: an object whose JSON name isn't a field of its scene table gets an empty placeholder table and stops being clickable (`defineScene`, `Engine.Natives.Scene`). Delores never meets this, since its JSON names are its Zak field names (`hotDog1`). AGS names aren't identifiers (`light>u`, `boarded up window`), so Room24's `lightSwitch = define_object("light>u", …)` left the light switch, hatch and boarded window unclickable.

**Decision: the extraction names objects as Zak identifiers, no engine change.** Zak names characters and scenes in PascalCase and everything else in snake_case, and a scene object is a field of its scene's table, so `decode_room_crm.py` turns each AGS name into snake_case, the default-verb suffix dropped (`light>u` → `light`, `boarded up window` → `boarded_up_window`). Delores's camelCase object names (`hotDog1`), inherited from DeloresDev, are to be renamed too. Names shared within a room are numbered in scene order (`door_1` … `door_5`), which also settles AGS's sibling objects sharing one name (Room16's three "cassette tape"s). The AGS names stay in each room script's legend (`hotspot2 = light>u`); a hotspot merged with the object of the same AGS name adds no entry of its own, as before.

### Sound effects

MMD has 87 sound effects, `ManiacFiles/soundN.ogg` or `.wav`, and AGS knows them only by number: `PlaySound (72)` plays `sound72`. The Assets repo's `tools/convert_sounds.py` makes each an MP3, `soundN.mp3`, and lists its length in `Sounds.json`, the same list Delores's converter writes, which `scripts/manifest.py` compiles into `Manifest.sounds`. Whether a sound loops is the script's call, as in TWP (design/Sounds.md, "Simplifying toward TWP"): the six `PlayAmbientSound` plays are ambiences, which `start_ambient` loops (`Sound.loop_global`), the alarm among them, so it rings on across scenes; everything else is a one-shot (`Sound.play`). A file louder than −1 dBFS is scaled down to it, so a few effects play up to 3.7 dB quieter than AGS plays them (sound75, sound64, sound41, sound20…).

**Decision: the file keeps the AGS number, the field gets a name.** `Sounds.hatch_open = Sound.define("sound72.mp3")`: a ported `PlaySound (n)` finds its sound by number, and the Zak reads by name. A field is named after what the scripts play it for, `sound_N` where they don't make that clear. The ids the shared helpers play are MMD's own: `door_open`/`door_close` are the global script's door defaults (2, 3), `pickup` its pick-up sound (4).

### Doors (`any_click_on_door`)

An AGS door is a hotspot, its open art a separate unclickable object, and its state a global flag that both rooms' door calls share: 0 closed, 1 open, 2 locked. The global script's `any_click_on_door_special` takes the key item as its 12th argument (-1 none, -2 no handle) and the state to leave after closing as its 13th; plain `any_click_on_door` passes item 1, the house key, and 0.

**Decision: the hotspot is an `is_door` with the other room's door as `to_door`.** Its `state_change` shows the art object (the scene's `update_objects`). `autoclose = false`: AGS leaves a door open behind whoever walks through, where Delores's close. Arrival points are the door calls' own coordinates, hand fixes in the scene JSON. A lock both sides check is a `Flags` field (`front_door_locked`); a door with no handle is a plain object until its puzzle opens it (Room3's basement door).

### Walk-on exits (AGS regions)

AGS rooms lead into each other through regions: walking onto one runs its `regionN_a`, which calls `EnterRoom (room, x, y, dir)` (Room1's west edge into Room2, Room2's east edge back). The `.crm` keeps them in its RegionMask, 23 regions over the rooms.

Not every region is an exit: some run an event when walked onto (Room3's, Room25's Edna), and some change scene after one (Room3's region2).

**Decision: an exit region is a street exit, as Delores's; the rest stay triggers.** `decode_room_crm.py` makes each region a `Trigger` named `region_N` over its mask's bounding box. Porting a room turns each exit region into a fake door, as MainStreet's `alleywayDoor`: a hand fix in its scene JSON makes it `Default` (its `zOrder` behind everything else, as a hotspot's), and its Zak has `default_verb = "verb_walk_to"` and a `verb_walk_to` calling `exit_scene_from_door` with the other room's exit. The player clicks the exit rather than walking onto it.

An exit is named after where it leads, as Delores's are ("A Street", "alley"): Room1's is "mansion", Room2's "road". MMD's own exits have no name. Its sentence line names what `GetLocationName` finds under the mouse (the global script's `CheckDefaultAction`), which is never a region, so an exit reads "Walk to" like bare floor, in the original game too (checked in ScummVM). That makes exits hard to find; a named one shows "Walk to mansion" on hover.

The engine enters a scene only through an object, so where the other room's `EnterRoom` puts the player becomes this exit's `usePosition`, and its `useDirection` faces out (the arrival faces the opposite way, as through a door). Room2's `region_1` stands the player at (945,132), and Room1's exit calls `exit_scene_from_door(self, Room2.region_1)`.

A trigger isn't used to change scene: `Scene.enter_from` doesn't end the walk that crossed it, so the player would arrive still walking toward the point clicked in the old scene.

### Characters, and hunting

Characters are defined in `ManiacMansion/Actors.zak` (`define_all_actors`), as Delores's, from AGS's character records (`parse_ac2game.py`): name, costume, and talk color. AGS colors below 32 in a hi-color game are its standard palette, the 16 EGA colors first (Dave's 9 is `#5555ffff`, Edna's 7 `#aaaaaaff`).

The global script's hunting (`StartHunting`, `DoHunting`, `HunterSucceeded`) is a thread of the scene it starts in (`ManiacMansion/ActorHelpers.zak`): every 10 cycles the hunter walks to where the kid is, and `dx² + dy² <= 500` is a catch. AGS stops a hunt when the kid is in another room, so leaving the scene ends it, and `Game.on_exited_scene`, which Shared doesn't set, takes the hunter out of the scene, her own room not being ported. A catch for Edna goes to the dungeon (`ToDungeon`, Room32); until Room32 is ported, the kid is put back in the main hall instead, with a warning in the console.

Each AGS character has a walk speed, and here each actor has a `walk_speed`, in scene pixels per second, read when a walk starts (as TWP's `actorWalkSpeed`). The kids' and Edna's 3 is the engine's default (86); the Green Tentacle's 2 is two thirds of it, 57.

A character's state from the global script's flags is its own field, as a thing's is: the Green Tentacle's hunger and thirst (flags 89 and 90) are `GreenTentacle.appetite`, `.foods_eaten` and `.at_home`. His handlers (`character12_a`/`_b`) are his verbs, and where the kid stands to talk to him or give him something is a `Spot` in the scene JSON (`Room12.green_tentacle_spot`), copied with `Actor.set_use_position`.

### Walk-behinds: foreground props cut from the background

AGS draws parts of a room's background in front of characters through walk-behind areas: a mask over the background, each area with a baseline, and a character (or object) whose baseline is above an area's, further back in the room, is drawn behind its pixels. 38 of the 53 rooms have them: Room1's fence, Room12's pillars, Room8's piano. The decoder used to read the mask and the baselines and drop them, so nothing in a background ever covered a character.

**Decision: each walk-behind area is a `Prop`, no engine change.** `decode_room_crm.py` cuts the background's pixels under each area into a frame the size of the room (trimmed to the area's box) and adds a `Prop` named `walk_behind_N` with the zOrder of an object whose baseline is the area's (`scene height − baseline`). The engine already sorts objects and characters by that rule, so a walk-behind covers exactly the characters AGS's would. An area whose baseline is below 1 hides nothing and is skipped. Scenes don't need to name them.

What AGS changes at runtime isn't ported, and none of it is in a ported room: `SetWalkBehindBase` (Room47), and objects or characters ignoring walk-behinds (Room21, Room34). Room2's two objects raised to baseline 150 already sort in front of its walk-behinds.

### Verb UI: adapt Maniac to this engine, not the other way around

Maniac Mansion Deluxe ships AGS's own on-screen multi-verb UI: a verb coin plus a sentence line built from templates in the string pool (`"Walk to %s"`, `"Look at %s"`, …), the same family of interface TWP itself uses. This engine instead follows DeloresDev's own, different model: no on-screen verb list, a floating verb near the cursor and floating sentence text, already fully built (`design/Verb System.md`).

**Decision: Maniac's interaction model becomes DeloresDev's, not the reverse.** The port carries over AGS's game *logic* (hotspot/object verb responses, the verb vocabulary, room-enter behavior) but not its on-screen *interface* — Maniac Mansion plays through the same floating-verb/floating-text UI Delores already does, same as it already shares the same engine, the same `Actor.define`/`Scene.define`/verb-dispatch machinery, and the same helpers (`Shared/`). No second UI gets built or maintained.

### The screen: 1280×800

MMD's screen is 320×200, and every room is 200 pixels tall, its bottom 56 rows black: AGS draws its verb interface over them. At DeloresDev's 1280×720 the camera window was 180 pixels tall, so the camera panned up and down by up to 20 pixels with the kid, showing the art's black top rows high on Room3's stairs.

**Decision: `ManiacMansion/Settings.toml` sets the screen to 1280×800**, 320×200 at the rooms' `pixelScale` 4. Every room shows whole and never pans vertically, as in AGS, and the inventory row lands in the 56 black rows, where AGS puts its interface. In a browser window under 800 pixels tall, the page crops the canvas.

## Open

### Clickable AGS hotspots

Every `.crm` has a full-resolution hotspot mask, 266 hotspots over 53 rooms. The engine only knows rectangles (`Engine.Actor.findAt`), and AGS hotspot shapes don't fit them, measured over every room:

| | Rectangles (bounding box, smaller box wins) | Exact shapes |
|---|---|---|
| Hotspot pixels given to the wrong hotspot | 3,798 (0.5%, 11 rooms) | 0 |
| Empty pixels that would hit a hotspot | 124,760 (≈16% extra clickable area) | 0 |

With rectangles, empty floor inside a box names a hotspot on hover and runs a verb on click instead of walking (Room6's `wall lamp` fills 3% of its box).

**For now: rectangles, to unblock room porting.** `decode_room_crm.py` makes each hotspot a `Default` object with no art, its mask's bounding box as `hotspot`. Its `zOrder` is the scene height + 1 + its rank by box size: `findAt` clicks the highest key (`1000 − zOrder`), so a hotspot loses to every object and character, as in AGS, and a smaller box wins over a bigger one it overlaps. A hotspot merged with an object widens the object's click box to cover its own (Room2's mailbox, Room22's paint blotch, Room31's fuse box). The false hits above come with it.

Walk-to points: MMD leaves most unset, so a ported room sets each from its script's `MovePlayer` (or door/light-switch call) as a hand fix in its scene JSON, as Room24 does for the wires, the hatch and the light switch; otherwise the kid tries to reach the hotspot itself ("I can't reach that.").

**Still open: exact shapes.** They need an engine change: an optional polygon hotspot on an object, tested by `findAt` (Walkbox already has the point-in-polygon test). That's shared engine code under Delores too, which Delores itself wouldn't use. The extraction side would trace each hotspot's mask with the walk-area tracer, keeping holes.

### Music

MMD's 18 music tracks are MIDI, `ManiacFiles/musicN.mid` (no `music12`). The same `tools/convert_sounds.py` renders each through FluidSynth with the Roland SC-55 soundfont ScummVM ships, into `music/musicN.mp3`. Every room that plays music sets `SetMusicRepeat (1)`, so every track loops (`start_music_pool` plays it with `Sound.loop_music`), over the whole file: the converter cuts it at the MIDI song's end, leaving out the render's tail (reverb, released notes). The tracks are longer than the 4 s preload limit, so they load on first play.

**Decision: a room's own music is a music pool.** AGS's `PlayMusic` leaves a track that's already playing alone (ScummVM's `play_new_music`), as `start_music_pool` does, so `Sounds.zak`'s `music_pools` has one pool per area (`ground_floor`, `living_room`, `second_floor`, `third_floor`, `dungeon`, `lab`), and a ported room names its `music_pool`. A record or tape playing is a pool too (`old_record`, `piano`, `demo_tape`): AGS has one music channel, so a tape's music plays on until the next room's `PlayMusic`, as a pool does until the next scene's; Room4 picks its `music_pool` from what its cassette player plays. Cutscenes play their tracks directly. The fields follow the sound effects' rule: named after where the scripts play them, `music_N` for the four never played (5, 10, 15, 18).

### Darkness (AGS's `AdjustLights`)

MMD's rooms go dark. Each room's "lightsource" and "lightsource2" properties (custom properties, in each script's legend) name its light:
- none (`-1`): always lit, as outdoors;
- the mansion's power (flag 199): lit while the power is on, as in most of the house;
- its own switches' flags: lit while the power is on and a switch is on, as the library's lamps (195, 196), the second-floor hall's (190, 191), Room10 (192), the darkroom (182), the attic (183), Room24 (193) and the basement (197). These start off, so those rooms start dark.

The global script's `IsLightOn` reads that, and `AdjustLights`, run on every room entry and after every switch, sets the AGS flashlight plugin from it:
- lit: no darkness;
- unlit: the whole room, characters included, goes almost black (`GetFlashlightMinLightLevel () + 10`);
- unlit, with the kid carrying a lit flashlight (flags 185 and 198): a circle of light follows the mouse, bright to 20 pixels, fading out to 50.

The scripts read the light in only three places: the library's sign, fixing the library's phone, and reading in the basement. Everything else stays clickable in the dark. The darkness matters most when the power goes off (the breakers, Room31, or a timer): the whole mansion goes dark, and the wires (Room24) are fixed by flashlight.

The engine can't draw it. Its lighting (`Engine.Lighting`, `design/Lighting.md`) tints only characters, one color each, sampled at their feet; backgrounds and objects are never lit, by design. Nothing on screen can draw a darkness with a hole in it: the only screen-wide overlay is `SceneFx`'s fades and flashes, a flat color. The ported scenes keep the light state, and the scripts that read it work, but a room never looks dark, and the flashlight changes nothing on screen.

The ways to close it:
- **A. Dark art per room**, no engine change: a near-black foreground layer per room, shown while the room is unlit, as Delores's Bathroom swaps its layers. No flashlight beam.
- **B. A darkness overlay in the engine**: a screen-wide darkness with a soft circular hole, centered on the mouse or an actor, driven by Zak natives. MMD's look, beam included; a new engine feature, shared with Delores.
- **C. Nothing**: the state only.

**For now: A, as a placeholder,** in the seven rooms with their own switches only: the 20 rooms on the power go dark only for a 12-second blackout (timers 12 and 13, after Room19's hamster cutscene) and while a kid has the breakers off. `decode_room_crm.py` gives each of the seven a "darkness" foreground layer (zOrder -1), `export/Darkness.png` cropped to the room: pure black at 70%. `Lighting.zak` ports `IsLightOn`/`AdjustLights`: a scene's `lights_on` says when a switch is on, and the layer shows while the room is unlit, on entering and after each switch; `SHOW_DARKNESS` (Boot.zak) turns it off, to compare. The flashlight still lights nothing.

**Found with it: semi-transparent art leaks the page through the canvas.** The renderer (`Engine.Sprite`, `Engine.Scene`'s layers, `Engine.SceneFx`) blends with `Blend.add srcAlpha oneMinusSrcAlpha` for the alpha channel too, on a canvas created with `alpha True`: a pixel drawn at 70% leaves the canvas only 79% opaque there, and the browser mixes in the page behind it. The darkness comes out at about 40% instead of 70%, and a red page shows red through it. Delores's partly transparent art (the Diner's) leaks the same way. The fix is an engine one: blend the alpha channel separately (`one, oneMinusSrcAlpha`), or create the canvas without alpha.

### Unhandled verbs (AGS's `Unhandled`)

A verb an object doesn't handle runs the global script's `Unhandled` (`unhandled_event`), which answers by verb and by kid: Look at is "Fascinating." for some kids, "Neat." or "Bitchin'." for others; Push "I can't move it."/"It won't budge."/"Take that."; Pick up "I can't."/"I don't think I can pick that up."; and so on (global script, source lines 3450-3500). The port has none of these: as in Delores, the verb pop-up offers only the verbs an object defines (`Input.verb_menu`), so the kid is never asked to push a window. Offering all ten verbs with these answers would be Maniac game data (default verb responses, by kid), not an engine change, and needs the kid roster to pick the line.

### Delores's interface sounds and buttons

The engine plays two interface sounds itself, by Delores's file names (`ui/hover_object.mp3`, `ui/open_verb_menu.mp3`, `Main.elm`). MMD has no such sounds, so Maniac carries copies of Delores's two files under the same names (`Sounds/ui/`), which keeps each hover and pop-up from logging "Unknown sound". A real fix is an engine one: the game naming its interface sounds, or having none.

Likewise the close-up back button and the options gear, which each game's `Settings.toml` names: MMD has no art for them, so `SpriteSheets/Ui` holds copies of Delores's `exit_cu` and `icon_gear` frames, in Delores's colors, until Maniac has its own.

### Music and the rest of AGS's audio

Deferred, not converted with the sound effects:

- **Music control.** `SeekMIDIPosition` (19 calls) starts a track partway, and `SetMusicVolume` (49) changes its volume per room. Neither has an engine counterpart: a sound can't start at an offset, and the game has no per-sound volume. `StopMusic` (Room1, 2, 28-30 on entering) has no counterpart either: Delores's music pools only ever switch tracks, never go silent, so walking out of the main hall keeps its music playing in the front yard. Left for the sound model's rework, after the scenes are ported, rather than porting DeloresDev's `stopMusic` as it is. The tracks' own loudness varies a lot (about -14 to -28 LUFS) and is kept as rendered.
- **Footsteps and other frame sounds.** AGS plays a sound on an animation frame: `sound97` on every kid's walk, five more on other views. Playing them needs frame triggers in the extracted costumes.
- **Ambient volume and position.** `PlayAmbientSound (channel, sound, volume, x, y)` places a loop in the room at a volume; the loops play from nowhere at full volume.

### Cancelling a sentence

DeloresDev's `cancelSentence(actor)` (`SystemHelpers.dinky`) drops the sentence an actor is walking to run. Shared/SystemHelpers.zak doesn't port it, and Room12 needs it: the Green Tentacle pushes back a kid who walks past him, and without it the kid's arrival would run the clicked verb, or say "I can't reach that.". `ManiacMansion/ActorHelpers.zak` has it as `cancel_sentence(actor)` (clearing `actor._exec`, as DeloresDev's does) until Shared ports it, which is a change to Delores's shared helpers.

### The global script (AGS's shared logic)

Not a design gap, but worth a pointer here: AGS's global script (door/light-switch helpers, inventory-item behavior, dialog topics, cross-room flags) ships only as `SCOM` bytecode in `ac2game.dta`, no source text. `tools/decode_global_script.py` (Assets repo) disassembles it — names resolved, fixups annotated, readable pseudo-asm — so any of its functions can be read on demand as a room's port actually needs one. No structured control-flow reconstruction; read by hand at the opcode level, same incremental approach as everything else in this port.

Reading it: item N's handlers are `inventoryN_a`, `_b`, …; arguments are pushed last first; the verb numbers are `TranslateAction`'s (0 Walk to, 1 Look at, 2 Talk to, 3 Give, 4 Pick up, 5 Use, 6 Open, 7 Close, 8 Push, 9 Pull), and `UsedAction(A_USE_INV)` is −3: Use with an item selected.
