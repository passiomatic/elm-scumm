# Yack (dialog trees)

This document covers how DeloresDev handles dialog trees, which its code calls **Yacks** (`.yack` files). It is based on two sources:

* **DeloresDev** (`~/Projects/DeloresDev`): the 11 real `.yack` files, the Dinky scripts that drive them, and the strings in the shipped engine binary. The engine itself is closed-source.
* **ScummVM `engines/twp`**: the C++ Thimbleweed Park reimplementation (`yack.cpp`, `dialog.cpp`, `enginedialogtarget.cpp`, `genlib.cpp`), fetched via `gh api`.

This is a research log, not a finished spec. It separates what is **verified** (read in source, files or binary strings) from what is **inferred**. The public Dinky API that Dinky sources use is what guides the port. TWP is a reference for runtime *semantics* only; it is not authoritative for DeloresDev-specific behavior.

Status: nothing is implemented yet. `Delores/SystemHelpers.zak:98-101` notes that `breakwhileyacking` and the whole Yack system are not ported.

# Summary

* **Same runtime model, different surface syntax.** DeloresDev and TWP run dialogs the same way: flat labels, fall-through, numbered choice slots, once-tracking keyed by source line, parrot. But TWP parses a different dialect (`:label`, `!code`, `#`/`;` comments, no `if/else`), so porting its parser would be wrong.
* **The parser is small.** DeloresDev reads a yack file **one line at a time**, matching each line against a fixed set of regexes (section 2). Conditions and code blocks are plain Dinky, so in our version they go to the Zak parser.
* **The menu is drawn in script.** The engine calls Dinky callbacks (`_addYackChoice`, `_showYackChoices`, …) and the game's own `YackHelpers.dinky` draws the choices. TWP draws the menu in C++.

# 1. Files

* The 11 files are in `~/Projects/DeloresDev/Scripts/Yacks/`, 952 lines in total, one per NPC and named `<ActorName>.yack`. `BLANK.yack` is a template.
* `Scripts/Boot.dinky:12` calls `addfolder("Scripts/Yacks")`.
* `Scripts/Defines/DefineYacks.dinky:12-23` calls `defineYack("Natalie")` and so on, which runs each file's `init` label at boot. The comment there says: "For the released game, all .yack files in the ggpack file will get inited."
* The binary looks for both `%@.yack` and `%@.byack`, so there is also a precompiled form.
* Encoding is mostly ASCII. `Lenore.yack` and `Sandy.yack` are UTF-8 (curly quotes, "sauté").

`BLANK.yack`, in full:

```
=== init ===
-> exit

== start ===

delores: SAY(11998,"Hi there")
other: SAY(11999,"Hi back")

=== main ===

=== done ===
-> exit
```

Excerpt from `Coroner.yack`:

```
=== init ===
{ YACK(a_who_counter) <- 0
  YACK(asked_for_coroner_time) <- 0
  YACK(told_coroner_time) <- 0 }
-> exit
...
=== main ===
1 SAY(12006,"When did you start adding 'a-who' after everything?") -> a_who [once]
1 SAY(12007,"Right there! You just did it again!") -> a_who [YACK(a_who_counter) == 1] [showonce]
3 SAY(12011,"Did I read about someone named Boris being murdered?") -> boris [hasHeardAbout("boris")]
4 SAY(12012,"Sheriff wants to see you.") -> sheriff [once] [YACK(asked_for_coroner_time)]
5 SAY(12014,"Got to run... bye.") -> done
...
=== sheriff ===
coroner: SAY(12031,"Really? Me-a-who? That's exciting.")
waitfor coroner
{
	YACK(asked_for_coroner_time) = gametime()
	inputOff(@{
		actorFastWalk(coroner, YES)
		...
	})
}
```

# 2. Grammar (verified: DeloresDev binary)

The engine binary `DeloresDev.app/Contents/MacOS/DeloresDev` contains the line regexes verbatim. Run `strings -a` on it and look around the `once`/`showonce` strings. In the table below, `COND` stands for `(?:\[\s*(.+?)\s*\])?`, which always appears exactly **twice** at the end of a line.

| Construct | Regex |
|---|---|
| blank | `^\s*$` |
| comment (whole line only) | `^\s*(#\|//)(.*)\s*$` |
| say | `^\s*([a-zA-Z_][a-zA-Z0-9_]+):\s+"(.*?)"\s*COND\s*COND\s*$` |
| say `$expr` | `^\s*([a-zA-Z_][a-zA-Z0-9_]+):\s+\$(.*?)\s*COND\s*COND\s*$` |
| one-line code | `^\s*\{(.*?)\}\s*COND\s*COND\s*$` |
| multi-line code start | `^\s*\{(.*?[^\}])\s*$` or `^\s*\{\s*$` |
| multi-line code middle | `^\s*(.*?)\s*$` |
| multi-line code end | `^\s*(.*?)\}\s*$` or `^\s*\}\s*$` |
| label | `^\s*[=]+\s*([a-zA-Z0-9_]+)\s*[=]+\s*$` |
| goto | `^\s*->\s*([a-zA-Z_][a-zA-Z0-9_]+)\s*COND\s*COND\s*$` |
| choice | `^\s*([0-9])\s*(.*?)\s*->\s*([a-zA-Z0-9_]+)\s*COND\s*COND\s*$` |
| override | `^\s*override\s+([a-zA-Z_][a-zA-Z0-9_]+)\s*COND\s*COND\s*$` |
| limit | `^\s*limit[ \t]*([0-9]+)\s*COND\s*COND\s*$` |
| shutup | `^\s*shutup\s*COND\s*COND\s*$` |
| parrot | `^\s*parrot\s+(on\|ON\|off\|OFF\|yes\|YES\|no\|NO)\s*COND\s*COND\s*$` |
| pause | `^\s*pause\s+([\.0-9]+)\s*COND\s*COND\s*$` |
| waitfor | `^\s*waitfor\s+([a-zA-Z0-9_]+)\s*COND\s*COND\s*$` |
| if | `^\s*if\s*COND\s*COND\s*$` |
| else | `^\s*else\s*$` |
| endif | `^\s*endif\s*$` |

Other strings near the regexes:

* The condition keywords `once`, `showonce`, `onceever`, `showonceever`, `temponce`, with the state-key formats `?%@%d`, `#%@%d`, `&%@%d`, `$%@%d`, `^%@%d`.
* `if_label_%d`: `if/else/endif` is compiled into generated labels plus jumps (inferred from the name).
* Error messages: `Dialog %@(%d): Node can't be named 'exit'.`, `If/Else/Endif mismatch`, `Syntax error.`, `File '%@' not found.`, `Node '%@' not found.`, `Exec error.`, `Actor '%@' not found.`

## What the regexes imply

* **One construct per physical line.** The only exception is a multi-line `{ }` block, which ends at the first line ending in `}`.
* **At most two `[conditions]` per line.** No file uses more than two.
* **Choice slots are a single digit.** The files use 1–9; 9 is conventionally "goodbye".
* **Choice text is free-form** (`(.*?)`). In practice it is always an expanded `SAY(...)` string.
* **Label names may start with a digit** (`=== 401k ===`, Natalie:131), and so may choice targets (`-> 401k`, Natalie:79). A standalone `-> goto` target cannot.
* **The number of `=` doesn't matter.** `== start ===`, `=== rumor ==` and `== x ==` all appear in the files.
* **Indentation is ignored.**
* **Comments are whole-line only.** A trailing `//` on a say or choice line would match no regex.
* **Some allowed forms are never used:** conditions on one-line `{…}`, `pause`, `waitfor`, `parrot`, `shutup` and `limit`; `if` with no condition.
* **Never used anywhere:** `shutup`, `limit`, `override`, `onceever` and `showonceever` are in the grammar but appear in no file.

## Text and the macro pass

* All text is written as `SAY(id,"text")`, a Dinky macro (`Scripts/Defines.dinky:66`: `#macro SAY($a,$b) "$a:$b"`) that expands to `"12006:text"`.
* The say regex requires a literal `"..."`, so yack lines must go through Dinky's macro pass **before** the regexes run (inferred). `YACK()`, `GLOBAL()` and `SOUNDID()` also appear in yack lines.
* IDs map to `Data/Translations_<lang>.tsv`. `TR()` is in `Scripts/Helpers/TranslationHelpers.dinky:122-144`, and a leading `^` means "already translated", used for format strings (Natalie:55).
* There is no `@12345` syntax (that is TWP), and no interpolation apart from `actor: $var`.
* `YACK($a)` expands to `::_y_$a`, a global (`Defines.dinky:27`). It is also read outside yacks: `CityHall.dinky:20`, `SheriffsOffice.dinky:251-285`, `Boot.dinky:156`.

## Constructs by frequency across all 11 files

| Construct | Count |
|---|---|
| comment `//` | 89 (the copyright header) |
| comment `##` | 2 (Lenore:38, Natalie:143) |
| label | 115 |
| say `actor: SAY(...)` | 203 |
| say `actor: $_` | 3 |
| choice | 111 (slot 1 ×40, 2 ×24, 3 ×19, 4 ×11, 5 ×6, 6 ×3, 7 ×1, 8 ×2, 9 ×5) |
| goto | 91 (`exit` 30, `main` 36, `done` 15, others) |
| `{…}` one-line | 27 |
| `{…}` multi-line | 18 |
| `if` / `else` / `endif` | 12 / 4 / 12, never nested |
| `waitfor` | 9 |
| `pause` | 6 (1.50, 0.50, 0.75, 1.0, 0.2) |
| `parrot` | 6 (`NO`, `YES`, `OFF`, `ON`) |
| `[once]` / `[showonce]` / `[temponce]` / expression | 47 / 13 / 2 / 78 |

Notable idioms:

* **Conditional say:** `dave: SAY(...) [Alleyway.valve.position == "normal"]` (Dave.yack).
* **Say from a variable:** `{ _ <- randomfrom(SAY(...), ...) }` followed by `lenore: $_` (Lenore:170-171).
* **Conditional goto:** `-> skip_opening [once]` (Sandy:16), `-> bankteller [GLOBAL(hired_lenore_state) == 2]` (Lenore:14).
* **A label inside an `if` block:** Lenore:18-32. Labels are flat positions, not scopes.
* **Fallback choice:** `7 SAY(12054,"Nice weather.") -> weather [yackChoices() == 0]` (Lenore:44). `yackChoices()` counts the choices added **so far**, so conditions are evaluated in source order while the menu is built.
* **Cutscene-style blocks:** Sandy:98-134 and Natalie:15-36 use `breaktime`, `breakwhilewalking`, `sayLine`, `playAnimation`, `inputOff(@{…})` and `cutsceneCanOverride`.

# 3. Public Dinky API (verified)

## Engine natives

The binary holds these signature strings:

| Native | Semantics |
|---|---|
| `startYack(entity, entity, filename)` | Starts a dialog. `filename` is `"File"` or `"File:label"`, and the label defaults to `start`. **Does not block.** |
| `breakwhileyacking()` | Blocks the calling thread until the dialog ends. The error string says it must be called in a function started with `startthread()`. |
| `endYack()` | Kills the running dialog. `CutsceneHelpers.dinky:57-61` calls it from `_overrideCutscene`. |
| `yackChoice(index)` | Picks a choice. |

From `HelpDocsHtml/yacks.html`: "If no label is given, it will jump to `start`. The start node is required. … `init` is called by the system at the beginning of the game for every .yack file." `HelpDocsHtml/cutscenes.html` adds that starting a `cutscene()` from inside a yack ends the yack immediately.

## Script helpers (`Scripts/Helpers/YackHelpers.dinky`)

* `isYacking()`, `yackActor1()`, `yackActor2()`, `yackChoices()`, `areChoicesShowing()`.
* `defineYack(name)` runs `startYack(null, null, name + ":init")` (lines 60-62).

## Callbacks from the engine into script (implemented in YackHelpers.dinky)

| Callback | What it does |
|---|---|
| `_startYack(actor1, actor2)` (127-169) | Closes the verbs, pushes the `onKeyYack` key handler and hides the inventory. Sets the globals `player` and `other`. Calls `actor.beginYack()` if defined; otherwise `actorFace` both ways (unless `no_yack_face`) plus `actorEyesLook`. Calls `currentRoom.beginYack` with 0, 1 or 2 args. |
| `_endYack()` (177-206) | The mirror image: calls `actor.endYack()` and `currentRoom.endYack`, then nulls `player`/`other`. |
| `_beginYackChoices()` | Starts building the menu. |
| `_addYackChoice(index, text, label)` (285-291) | Draws `"● " + TR(text)` and increments `yack_choice_count`. |
| `_showYackChoices()` (239-274) | Stacks the lines; hover turns a line yellow; a click calls `yackChoice(user.index)`. |
| `_endYackChoices()` | Tears the menu down. |
| `onKeyYack` (95-118) | Keys 1–9 call `yackChoice(0..8)`. |

## Call sites

The argument is always `"File"` or `"File:label"`. `selectedActor` is the player's current actor.

| Where | Call |
|---|---|
| `Scripts/Defines/DefineActors.dinky:65, 72, 75` | `startYack(selectedActor, natalie, "Natalie:returning" / ":assignment_done" / ":see_work")` |
| DefineActors.dinky:115, 135, 163, 197, 233, 359 | `startYack(selectedActor, <npc>, "<Npc>")` for Leonard, Sheriff, Coroner, Dave, Morena, Chuckie |
| DefineActors.dinky:215 | `startYack(selectedActor, sandy, "Sandy:returning")` |
| DefineActors.dinky:299, 304 | `startYack(selectedActor, lenore, "Lenore" / "Lenore:show_photo")` |
| `Scripts/Rooms/MainStreet.dinky:370-371` | `startYack(selectedActor, willie, "Willie")`, then `breakwhileyacking()` |
| `Scripts/Rooms/StartScreen.dinky:25-26` | `startYack(delores, natalie, "Natalie:start_assignment")`, then `breakwhileyacking()`, inside a cutscene |
| `Scripts/Rooms/Diner.dinky:191` | `startYack(delores, sandy, "Sandy:start_first_time")` |

Our copies of the MainStreet and Diner calls are in `Delores/Scenes/MainStreet.dinky:370-371` and `Delores/Scenes/Diner.dinky:191`.

## How yack lines use Dinky

* **Speakers** are bare global actor ids (`delores`, `sandy`, …) or `other`. `player` is also set but no yack uses it. Actors outside the conversation can speak (`peter` at Lenore:57).
* **Conditions** are arbitrary Dinky expressions, probably compiled as `return <expr>` (the binary has the string `return %@`; inferred). Operators seen: `== != >= > && || ! and not ?.`. They reference `GLOBAL(x)`, `YACK(x)`, `hasHeardAbout("x")`, `yackChoices()`, `inInventory(...)`, `Note.*()`, `currentRoom == AStreet`, and object fields such as `Alleyway.valve.position` and `sheriff.busy`.
* **Code blocks** run ordinary Dinky and **can block**: `breaktime`, `breakwhilewalking`, `breakwhiletalking`, `breakwhilerunning(startthread(...))`. So they must run as a thread that the dialog waits on.

# 4. Runtime model (from TWP; apply with care)

DeloresDev's runtime is closed, so this section comes from TWP's `dialog.cpp`. Every point below is consistent with how the Delores files are written, but none of it is verified against DeloresDev itself.

## State

* `DialogState { None, Active, WaitingForChoice }`. There is one global dialog.
* The context holds `actor`, `dialogName`, `parrot` (default true) and `limit` (default `MAXCHOICES` = 6).
* On start, TWP loads and parses `<name>.byack`, selects the label, then runs.

## Labels and gotos

* **Labels are flat positions.** When a label runs out of statements, execution **falls through** to the next label in file order; after the last label the dialog ends. Delores depends on this: every `start` falls into `main`, and Sandy goes `returning` → `skip_opening` → `main`.
* **A goto to a name that doesn't exist ends the dialog.** In TWP that is how `-> exit` works. In Delores, `exit` is explicitly reserved.
* **Duplicate label names** resolve to the first label with that name **at or after the goto's line**. If there is none, the first one in the file is used.
  * Verified against Lenore: `weather` and `chuckie` are each defined twice (48/174, 65/183). The gotos at 43/44 come just before 48/65, and the gotos at 160/162 come just before 174/183, so this rule sends each branch to the right copy.

## The main loop (TWP's `Dialog::running`)

```
for each statement s in the current label, in order:
  if s's conditions fail:                  skip it (conditions are ANDed, left to right)
  elif s is a choice:                      add it to the menu slots, don't wait
  elif some choices have been collected:   show the menu, state = WaitingForChoice, stop
  elif someone is talking and s != shutup: wait (retry next frame)
  else:                                    run s; if it started a blocking action, wait for it
at the end of the label: if choices were collected, show the menu; otherwise fall through
```

What follows from this:

* **A block of choices ends** at the first statement after it that isn't a choice and passes its conditions, or at the end of the label. In the Delores files, choice groups always end at a label header.
* **Each slot number shows only its first choice that passes its conditions.** Later choices with the same number are skipped, but their conditions are still evaluated. This is the "alternatives" idiom: Coroner slot 1 ×4, Sandy `eat` slot 1 ×4, all `[once]`.
* **Slots are only added while fewer than `limit` are filled**, counting in source order.

## Once-tracking

Each state is a record `{mode, actor, dialog, line}`. The key is the **source line of the condition**, so editing a `.yack` file invalidates saved once-states. The Delores binary uses the same format strings.

| Condition | Recorded when | Scope | Key prefix |
|---|---|---|---|
| `once` | the choice is picked | per playing actor | `?` |
| `showonce` | the menu is shown | per playing actor | `#` |
| `onceever` | the choice is picked | all actors | `&` |
| `showonceever` | (TWP never produces it) | all actors (inferred) | `$` |
| `temponce` | the menu is shown | per conversation (intended; see section 5) | `^` |

## Choosing

`choose(slot)` works like this:

1. It calls the script hook `onChoiceClick()`.
2. It records the `once` and `onceever` states for the picked choice.
3. If parrot is on, the dialog's actor says the choice text, then the dialog jumps to the choice's label. The first statement there waits for the parroted line to finish, because of the "someone is talking" rule.
4. If parrot is off, it jumps straight to the label.

## Statements

* **say:** looks up the actor by global name (falling back to the current actor) and queues the line.
* **pause:** a timed wait.
* **waitfor:** in TWP this is a no-op. Delores uses it after both walks and speech, so it presumably waits until that actor is idle.
* **shutup:** stops everyone talking. It is the only statement that doesn't wait on talking.
* **parrot, limit:** set the corresponding context field.
* **code:** runs Dinky (see section 5 for why this must be a thread).

## Ending

The state goes back to None. No callback fires in TWP; scripts poll with `indialog()` or `breakwhiledialog()`. Delores has `_endYack` and `breakwhileyacking` for this.

# 5. TWP behavior not to copy

* **`[once]` and the other markers only work on choices.** `run()` never records state, so `sandy: "..." [once]`, `-> x [once]` and `if [once]` always pass. Delores relies on all three.
* **`pause` is truncated to an int.** `YPause::_time` is an `int`, so `pause 0.5` becomes 0. Delores uses fractional pauses.
* **`!code` runs synchronously**, so `break*` calls can't work inside it. Delores `{…}` blocks need a thread.
* **`waitfor` and `override` are not implemented.**
* **`temponce` is never cleared.** The line that would clear it is commented out, so it behaves like `showonce` for the whole session.
* **The number keys for choices never work.** The state check is inverted.
* **The parser can hang.** It loops forever on unexpected tokens or an unterminated `[`, and optional arguments swallow the next line's identifier because newlines are ignored.
* **Choice numbers outside 1–9 index out of bounds.**

TWP's dialect (`:label`, `!code`, `#`/`;` comments, bare `"strings"`, `@id` text, `waitwhile`, `dialog`, `allowobjects`) does not exist in DeloresDev. `dialog`, `allowobjects` and `waitwhile` are not in the Delores binary at all.

# 6. Open questions

1. **Does a say line block the next statement?** TWP makes every statement wait while anyone is talking. Delores files put `breakwhiletalking` inside code blocks after says (Sandy:122, Morena:76) and use `waitfor actor` after speech (Coroner:64-65), which suggests a say does **not** block in Delores. Test this in the real DeloresDev app.
2. **Choice index base.** `onKeyYack` sends `yackChoice(0..8)`, the mouse sends `yackChoice(user.index)`, and the `_addYackChoice` doc says the index is "1, 2, 3…".
3. **What `temponce` and `showonceever` mean exactly.** `temponce` is probably "once per conversation", i.e. cleared at each `startYack`.
4. **Missing `start` label.** The docs say it is required, but `Natalie.yack` and `Sandy.yack` have none. Every caller of those two files passes an explicit label.
5. **End of file.** Reaching the end of the last label presumably ends the dialog, as in TWP. Unverified.
6. **Room hook naming.** `SheriffsOffice.dinky:322-330` defines room members `startYack`/`endYack`, but `_startYack` only calls `currentRoom.beginYack`. The Sheriff hook looks like dead code upstream.
7. **Leonard:9 creates a YACK variable with `=`** (`{ YACK(dont_call_D) = NO }`); every other file uses `<-`.
8. **Macro pass or data change?** Either run `SAY()`/`YACK()` expansion before line-parsing, or restructure the `.yack` files so it isn't needed. We are free to change the data layout if it reduces engine code.

# 7. Proposed shape (not decided)

* **Parser:** line-based, with one matcher per row of the section 2 table. A small stack turns `if/else/endif` into generated labels plus conditional jumps, and reports mismatches the way the Delores binary does. Condition text and `{…}` code go to the Zak parser.
* **Runtime:** modeled on TWP's loop (section 4), with the section 5 bugs fixed:
  * Once-tracking on every statement type.
  * Fractional pauses.
  * Code blocks run as awaited Zak threads.
  * A working `waitfor`.
* **API:** the Dinky natives and callbacks from section 3, so the menu stays script-drawn as in `YackHelpers.dinky`.
* **Save games** (`design/Save Games.md`, "Yacks"): the once-flags must be saved, except `temponce`.
  * They're typed engine state, not a Zak global.
  * Their key must not be the source line, which shifts with every edit. Proposed: dialog name, text id (`SAY(12006, …)`), mode and actor, with label plus position for a choice that has no text id.
* **Before designing the runtime:** open questions 1 and 2 need an answer, ideally by testing the real DeloresDev app.
