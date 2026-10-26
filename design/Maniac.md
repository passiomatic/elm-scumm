# Maniac Mansion Deluxe: porting it onto this engine

Design questions raised by porting Maniac Mansion Deluxe (an Adventure Game Studio fan remake) into `ManiacMansion/` as a second playable game alongside DeloresDev. This is a working design log, like the other `design/` docs. Asset extraction and tooling are in the sibling `Manic Mansion Deluxe Assets` checkout, not here.

Maniac Mansion Deluxe's own source — the AGS scripting language, its API vocabulary, its room/object model — is the reference for *what the game does*, the same role DeloresDev's `.dinky` source plays for `Delores/`. It is not a reference for *how this engine should work*: where the two games' own conventions conflict, this engine already has an answer from DeloresDev, and Maniac adapts to it.

## Settled

### Cross-scene persistent flags (AGS's `GetGlobalInt`/`SetGlobalInt`)

AGS keeps room-spanning story state as numbered global ints (`GetGlobalInt(1) == INTRO`), read and set from any room script. Nothing in DeloresDev's own port needed an engine mechanism for this before — every scene's state lives on its own objects/actors — so there was no existing answer to copy.

**Decision: a plain top-level table of named fields, in script, no engine change.** `ManiacMansion/Boot.zak` has a `Flags` table, included before any scene, holding just the fields a ported scene actually needs so far (`powerOn`, `wiresFixed` — Room24's own two, named from AGS flags 199 and 208, not ported wholesale from AGS's flag numbers). This is exactly the pattern DeloresDev's own port already uses for the same kind of state: `Delores/Globals.zak` is a flat file of top-level `let` globals (`hired_lenore_state`, `letter_mailed`, `a_reno_counter`, `heard_about_subjects`, …) — DeloresDev's own `GLOBAL(x)`/`YACK(x)` becoming plain globals, shared because they're declared once and every scene/actor/yack includes the same file. `Flags` is the same idea under one umbrella table instead of separate top-level lets; either shape works equally well in Zak (one shared world frame, per `Boot.zak`'s own doc), and nothing says the two games need to use the same shape as each other.

No engine mechanism needed: this stays a script-level convention, grown field by field as rooms need it, not a generalized "global flags" native.

### Verb UI: adapt Maniac to this engine, not the other way around

Maniac Mansion Deluxe ships AGS's own on-screen multi-verb UI: a verb coin plus a sentence line built from templates in the string pool (`"Walk to %s"`, `"Look at %s"`, …), the same family of interface TWP itself uses. This engine instead follows DeloresDev's own, different model: no on-screen verb list, a floating verb near the cursor and floating sentence text, already fully built (`design/Verb System.md`).

**Decision: Maniac's interaction model becomes DeloresDev's, not the reverse.** The port carries over AGS's game *logic* (hotspot/object verb responses, the verb vocabulary, room-enter behavior) but not its on-screen *interface* — Maniac Mansion plays through the same floating-verb/floating-text UI Delores already does, same as it already shares the same engine, the same `Actor.define`/`Scene.define`/verb-dispatch machinery, and the same `SystemHelpers.zak`-style helpers. No second UI gets built or maintained.

## Open

### An object's use position to an arbitrary point

Confirmed: `Actor.set_use_position(actor, target)` is a real native (`src/Engine/Natives/Actor.elm`), but `target` must already be a real actor/object the game has (`Engine.Natives.Shared.gameActor`) — it **copies** a position from another object already placed in the scene's own JSON (a `Spot`, in DeloresDev's own naming: `Diner.daveTalkSpot`, `AStreet.LenoreTalkSpot`, …), it doesn't **set** one to a literal `{x, y}`. `Actor.usePlace` otherwise comes from the scene's JSON once, at load, and nothing else writes it after.

Confirmed the hard way on Room24's hatch: AGS's own door helper never trusts a door hotspot's generic walk-to field either — it hardcodes its own real coordinate (cross-checked against Room22's reciprocal door call back to Room24) — so the ported door needed a coordinate correction that, today, only the scene's own `.json` can give. Tracked as a missing feature in `design/Unimplemented.md`.

### `verb_use_with`/`noun2` (two-object verbs)

AGS's "use X with Y" dispatch (`UsedAction(A_USE_WITH)`, `noun2`) has no settled Zak equivalent yet — the same open question already flagged in `design/Zak Language Implementation.md`, now blocking real content: Room24's flashlight-on-wires interaction is left unported specifically so porting it doesn't settle this as a side effect.

### Duplicate object names from extraction

Two distinct issues found by testing, both in the asset-extraction tooling, not the engine:

1. A hotspot sharing its display name with a same-named object silently broke Zak's name-based object-to-actor linking (`Engine.Boot`'s scene seeding). Fixed for 24 of 53 rooms by dropping the redundant hotspot entry (`decode_room_crm.py`).
2. 22 rooms have genuinely distinct sibling objects sharing one display name (for example Room16's three "cassette tape"s). These need disambiguating, not dropping — still open, deferred until those rooms are ported.

### The global script (AGS's shared logic)

Not a design gap, but worth a pointer here: AGS's global script (door/light-switch helpers, inventory-item behavior, dialog topics, cross-room flags) ships only as `SCOM` bytecode in `ac2game.dta`, no source text. `tools/decode_global_script.py` (Assets repo) disassembles it — names resolved, fixups annotated, readable pseudo-asm — so any of its functions can be read on demand as a room's port actually needs one. No structured control-flow reconstruction; read by hand at the opcode level, same incremental approach as everything else in this port.
