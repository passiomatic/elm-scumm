# Yack (dialog trees)

This document covers how DeloresDev handles dialog trees, which its code calls **Yacks** (`.yack` files). It is based on two sources:

* **DeloresDev** (`~/Projects/DeloresDev`): the 11 real `.yack` files, the Dinky scripts that drive them, and the strings in the shipped engine binary. The engine itself is closed-source.
* **ScummVM `engines/twp`**: the C++ Thimbleweed Park reimplementation (`yack.cpp`, `dialog.cpp`, `enginedialogtarget.cpp`, `genlib.cpp`), fetched via `gh api`.

This is a research log, not a finished spec. It separates what is **verified** (read in source, files or binary strings) from what is **inferred**. The public Dinky API that Dinky sources use is what guides the port. TWP is a reference for runtime *semantics* only; it is not authoritative for DeloresDev-specific behavior.

Status: the parser (`Engine.Yack`, Phase 1) is built. The runtime is designed (section 9, "The runtime") but not built. `Delores/SystemHelpers.zak:98-101` notes that `breakwhileyacking` and the whole Yack system are not ported.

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
3. If parrot is on, the dialog's actor says the choice text, then the dialog jumps to the choice's label. The first statement there waits for the parroted line to finish, because of the "someone is talking" rule. In Delores only a say line waits like this (section 6, question 1), so a code block right after the label starts while the parroted line is still playing.
4. If parrot is off, it jumps straight to the label.

## Statements

* **say:** looks up the actor by global name (falling back to the current actor) and queues the line. In Delores it waits for earlier speech to end before it starts, but doesn't hold up the statements after it (section 6, question 1).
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
* **Every statement waits while anyone is talking** (main loop, line 4). In Delores only say lines wait for earlier speech; a code block starts while the last line is still playing (section 6, question 1). TWP's rule would play Morena's curse animation after her line instead of during it.
* **`!code` runs synchronously**, so `break*` calls can't work inside it. Delores `{…}` blocks need a thread.
* **`waitfor` and `override` are not implemented.**
* **`temponce` is never cleared.** The line that would clear it is commented out, so it behaves like `showonce` for the whole session.
* **The number keys for choices never work.** The state check is inverted.
* **The parser can hang.** It loops forever on unexpected tokens or an unterminated `[`, and optional arguments swallow the next line's identifier because newlines are ignored.
* **Choice numbers outside 1–9 index out of bounds.**

TWP's dialect (`:label`, `!code`, `#`/`;` comments, bare `"strings"`, `@id` text, `waitwhile`, `dialog`, `allowobjects`) does not exist in DeloresDev. `dialog`, `allowobjects` and `waitwhile` are not in the Delores binary at all.

# 6. Open questions

1. ~~**Does a say line block the next statement?**~~ Mostly settled by the files, since the docs leave "Yack Commands" as TBD and the binary has nothing on it. **A say line waits for earlier speech to end before it starts, but doesn't hold up what comes after it.** The evidence:
   * **Say lines never overlap.** Files constantly alternate speakers with nothing in between (Sandy's `life`: sandy, dave, sandy, dave), and no file puts a `waitfor` between two says. `sayLine` itself doesn't wait ("Causes the actor to start talking", `HelpDocsHtml/actor_functions.html`), so the yack engine must hold each say until the previous speech is over.
   * **A code block starts while the last line is still playing.** Morena:66-78 says a line and then jumps to `morena_point`. That block plays `curse_start`, loops `curse_loop` until `breakwhiletalking(morena)` returns, then plays `curse_end`, so the curse plays *during* the line. The other files agree: Sandy:122 starts its block with `breakwhiletalking(delores)`; `waitfor natalie` comes before `{ quitGame() }` and `{ startEnding() }` (Natalie:165, 174); and Natalie:143 has a commented-out `##waitfor natalie` before `{ Note.saveGame() }`, so the save deliberately runs during the line.
   * **Still open, minor:**
     * Whether `pause` waits for speech. Natalie:170 puts `waitfor natalie` before `pause 1.0`, which suggests it doesn't, but that is weak evidence: the `waitfor` could just be redundant.
     * Whether the menu appears while the last line is still playing. This only affects how it looks.
     * Whether `-> exit` cuts off a line that is still playing.
2. **Choice index base.** `onKeyYack` sends `yackChoice(0..8)`, the mouse sends `yackChoice(user.index)`, and the `_addYackChoice` doc says the index is "1, 2, 3…".
3. **What `temponce` and `showonceever` mean exactly.** `temponce` is probably "once per conversation", i.e. cleared at each `startYack`.
4. **Missing `start` label.** The docs say it is required, but `Natalie.yack` and `Sandy.yack` have none. Every caller of those two files passes an explicit label.
5. **End of file.** Reaching the end of the last label presumably ends the dialog, as in TWP. Unverified.
6. **Room hook naming.** `SheriffsOffice.dinky:322-330` defines room members `startYack`/`endYack`, but `_startYack` only calls `currentRoom.beginYack`. The Sheriff hook looks like dead code upstream.
7. **Leonard:9 creates a YACK variable with `=`** (`{ YACK(dont_call_D) = NO }`); every other file uses `<-`.
8. ~~**Macro pass or data change?**~~ Settled in section 8: the data changes. `SAY(id,"text")` becomes a plain string and `YACK(x)`/`GLOBAL(x)` become plain Zak globals, so there is no macro pass.

# 7. Proposed shape (not decided)

The first sketch, kept for the record. Section 9 supersedes it: the API and the runtime as decided are in "The runtime".

* **Parser:** line-based, with one matcher per row of the section 2 table (minus the constructs section 8 drops). `if` is written as in Zak and turned into conditional jumps. Condition text and `{…}` code are found by bracket matching and compiled by Zak itself (section 8, "Reusing Zak without new API"). As built, see section 9.
* **Runtime:** modeled on TWP's loop (section 4), with the section 5 bugs fixed:
  * Once-tracking on every statement type.
  * Fractional pauses.
  * Code blocks run as awaited Zak threads.
  * A working `waitfor`.
  * Only say lines wait for earlier speech (section 6, question 1).
* **API:** the Dinky natives and callbacks from section 3, so the menu stays script-drawn as in `YackHelpers.dinky`. (Dropped: the menu is an Elm view, and the natives are `Yack.*`; section 9.)
* **Save games** (`design/Save Games.md`, "Yacks"): the once-flags must be saved, except `temponce`.
  * They're typed engine state, not a Zak global.
  * Their key must not be the source line, which shifts with every edit. Proposed: dialog name, text id (`SAY(12006, …)`), mode and actor, with label plus position for a choice that has no text id. (Our format has no text ids, so this is open again; section 9.)
* **Before designing the runtime:** open question 2 (choice index base) needs an answer, ideally by testing the real DeloresDev app. The minor parts of question 1 can be checked in the same session.

# 8. Fit with Zak

Can the yack syntax reuse Zak for its conditions and code, and what in it is unnecessary? This section is based on the 11 files (section 2), the Zak guide (`../elm-zak/guide/language`) and the names already ported in `Delores/`.

**Short answer: yes, but not verbatim.** Every condition and code block in the files can be written in Zak. The text inside them is Dinky, though, and needs porting the same way the `.dinky` → `.zak` scenes were. The yack skeleton (labels, gotos, choice slots, fall-through) has no Zak equivalent, because Zak has no goto, so that part keeps its own line syntax.

## What carries over

* **78 expression conditions.** They only use comparisons, field reads, calls, string literals and logical operators. Lenore already mixes `and` with `&&`. `&&`, `||` and `!` become `and`, `or` and `not`.
* **45 code blocks** (27 one-line, 18 multi-line). All of them are calls and assignments. The waits map to the Zak thread functions: `breaktime` becomes `Thread.wait_for`, `breakwhilewalking` becomes `Thread.wait_while_walking`, and so on.
* **The names inside are already Zak in the port.** Examples: `in_inventory`, `Note.is_active_story`, `Scene.current()`, `Sheriff` (not `sheriff`), `true` (not `YES`). The yack text is rewritten either way, so the syntax can be fixed in the same pass.

## Where Dinky habits clash with Zak

| # | Problem | Fix |
|---|---|---|
| 1 | **Truthiness.** Zak conditions must be `Bool`. Coroner's `[YACK(asked_for_coroner_time)]` (×2, the value is 0 or a game time) and Lenore's `... \|\| GLOBAL(hired_lenore_state)` test numbers. `sheriff?.locked_in_jail` uses `?.`, which Zak doesn't have, and reading a missing field is a runtime error. | Compare explicitly (`!= 0`). Give the Sheriff a default `locked_in_jail` field. |
| 2 | **The `_` temp variable.** `{ _ <- randomfrom(...) }` followed by `lenore: $_` (×3, Lenore:170-171 and Natalie:55-56, 87-88). In Zak, `_` is the throwaway name and can't be read. A local variable in a code block wouldn't survive to the next line anyway (see "Reusing Zak"). | Let the say text be any Zak expression: `Lenore: Random.pick(["Nada!", ...])` and `Natalie: String.format("... %d ...", [n])`. |
| 3 | **`//` comments.** `//` is floor division in Zak, and Coroner:67 has a trailing `// TESTING` inside a code block. | Use `#` everywhere. It is already one of yack's two comment styles. |
| 4 | **`++`, `+=`, `++x`** (Coroner:39, Sheriff:46, Morena:59, Natalie:100, 159). Zak has no compound assignment or increment, and `++` is string concatenation. | `see_loop = see_loop + 1` |
| 5 | **`YACK(x)`, `GLOBAL(x)`, the `init` label, `<-` vs `=`.** Zak globals must be declared with `let` at the top level. A code block compiles to a function body, so a `let` inside it would be local. The YACK names are also one shared namespace: `asked_for_coroner_time` is set up in both Coroner and Sheriff, and read in `CityHall.dinky:20`, `SheriffsOffice.dinky:251-285` and `Boot.dinky:156`. | Make them plain globals, declared once in Zak, the way `hired_lenore_state` already is. Remove the `YACK()`/`GLOBAL()` macros, the `init` labels and `defineYack`. Open question 7 (Leonard's `=`) goes away. |
| 6 | **`SAY(id,"text")`.** The port doesn't use translation ids (`Actor.say_line(Delores, "Just a drawer.")`). | Use plain `"text"`, so there is no macro pass at all (open question 8). `TR(SAY(id,"^... %d ..."))` + `format` becomes `String.format`. |
| 7 | **`{ }` and `[ ]` delimiters.** Zak uses `{}` for tables and `[]` for arrays and indexing. The binary's rules ("a block ends at the first line ending in `}`", lazy `\[(.+?)\]`) would break on the first table or array inside a block or condition. No file has one today. | Find the end of each block or condition by bracket matching that skips over strings, not by regex. No syntax change is needed. |
| 8 | **`[once]` vs Zak's `once()`.** Zak already has a global `once()` function (`Delores/SystemHelpers.zak:484`). A bare `once` evaluated as a Zak expression gives a function, not a `Bool`. | Match the keywords exactly first; only other bracket text is treated as Zak. |

## Unnecessary complexity

* **The two-condition limit.** Allow any number of conditions, all ANDed.
* **Constructs in the grammar that no file uses:** `onceever`, `showonceever`, `shutup`, `limit`, `override`. Leave them out until a file needs one.
* **Two say forms (`"..."` and `$expr`).** A string literal is already a Zak expression, so a single `Speaker: <zak expr> [conds]` covers both, and the `$` goes. The same goes for choice text: `1 <zak expr> -> label [conds]`.
* **A label inside an `if`** (Lenore:18-32 only). Restructure that file and ban the pattern, so an `if` compiles to plain jumps.
* **`if` is written as in Zak:** `if cond:`, `else if cond:`, `else:`, `end`, not DeloresDev's `if [cond]`/`else`/`endif`. We can't have two syntaxes for the same thing. Lenore's `if [once]` becomes `if once:`; `once`, `showonce` and `temponce` work as an `if`'s condition when they stand on their own.
* **Statements to keep as yack syntax:** `pause`, `waitfor` and `parrot`. Each is shorter than the Zak it would expand to.

Coroner, ported this way:

```
=== main ===
1 "When did you start adding 'a-who' after everything?" -> a_who [once]
1 "Right there! You just did it again!" -> a_who [a_who_counter == 1] [showonce]
4 "Sheriff wants to see you." -> sheriff [once] [asked_for_coroner_time != 0]

=== a_who ===
Coroner: "Hey, the 'a-who' bit is mine!" [a_who_counter == 2]
{ a_who_counter = a_who_counter + 1 }
-> main
```

The globals it uses are declared in a `.zak` file:

```
let a_who_counter = 0
let asked_for_coroner_time = 0
```

## Reusing Zak without new API

The elm-zak public API has `run`, `call` and `startThread`, and no way to parse a fragment, which is enough. The yack parser finds where each snippet starts and ends (clash 7) and wraps it:

* a condition becomes `function(): return (<expr>) end`
* a code block becomes `function(): <code> end`
* a say or choice text becomes `function(): return (<expr>) end`

Each wrapped snippet is compiled on its own with `Zak.run "return function(): ... end"`, which hands the function value back to Elm (`return` at the top level gives the value to the host). Zak does the parsing and reports the errors; adding the snippet's starting line to the error's line points it at the `.yack` line. Columns are off by the wrapper.

Threads constrain the runtime. A Zak function can only wait when it runs inside a thread (guide, `Threads.md`), so a code block called through `Zak.call` from Elm can't wait. Conditions, texts and speakers don't need to, so they're called. A code block is started as a thread (`Zak.startThread`), and the runner waits until it ends (`Zak.isThreadRunning`), as `Thread.with_input_off` waits for its body. Section 9 has the runtime.

The first design ran the dialog itself as a Zak thread and emitted the whole file as one Zak source to include back. It was built and reverted (`df4b196`, reverted in `4fa6db5`): the source round trip and the runner's state in Zak globals were workarounds for that choice.

# 9. Decisions and roadmap

## Decisions (2026-10-19)

1. ~~**The runner is a Zak thread.**~~ Replaced on 2026-10-23 by an Elm runner ("The runtime", below). Built this way, it forced a Zak source round trip and runner state in Zak globals (section 8, end of "Reusing Zak without new API").
2. **The menu is an HTML view** placed at the bottom of the scene, growing upward. It lives in Elm next to the other `Ui/` views, not drawn by script as in `YackHelpers.dinky`.
3. **Choice indexes are 1-based**, as the `_addYackChoice` docs say. We build both ends, so open question 2 no longer blocks anything.
4. **Our files go in `Delores/Yacks/*.yack`**, in the format from section 8.

## The runtime (2026-10-23)

### Where conversations live: in `Game`, as `Conversations`

`Yack.start` is a native, and natives only see `World Game`, so the conversations live in `Engine.Game`, which the Zak world carries. Scenes and actors live there for the same reason; `PlayingModel` holds only rendering assets. `Game` has one field for them, as it has `triggers` for `Engine.Trigger`:

```elm
, conversations : Conversations   -- Engine.Conversation's, opaque
```

`Conversations` holds the yacks, compiled at boot, the conversation running, if any, and the `once` and `showonce` flags, which outlive a conversation and must be saved. The `temponce` flags are cleared by each start, so they're in the running conversation. Nothing about a yack is kept in Zak.

### Who runs them: `Engine.Conversation`

An Elm state machine. A step in `Main`'s per-frame pipeline, right after the threads run, runs statements until one has to wait. `Engine.Conversation` holds the state and the runtime, generic over `World game`, as `Engine.Trigger` and `Engine.Scene` are, so `Engine.Game` can import it. What it needs from the game comes through a `Host`; `Game.conversationHost` is the one for `Game`. `Engine.Natives.Yack` only gives scripts `Yack.start`, `Yack.stop` and `Yacks` (decided 2026-10-26, Phase 6a).

```elm
module Engine.Conversation exposing
    ( Conversations, Choice, OnceKey, Host
    , init, isRunning, menu, onceFlags
    , start, stop, update, choose
    )

type Conversations -- opaque: { yacks, running : Maybe Conversation, once : Set OnceKey }

type alias Host game =
    { get : game -> Conversations
    , set : Conversations -> game -> game
    , actors : game -> Dict ActorId Actor
    , updateActor : ActorId -> (Actor -> Actor) -> game -> game
    , sceneId : game -> SceneId -- the scene Game.on_yack_ended runs in
    }

init : Dict String (Yack Value) -> Conversations
isRunning : Conversations -> Bool
menu : Conversations -> Maybe { actor : ActorId, choices : List Choice }
onceFlags : Conversations -> Set OnceKey

start : Host game -> { actor : ActorId, other : ActorId, yack : String, label : String } -> World game -> Result Problem (World game)
stop : Host game -> World game -> World game
update : Host game -> Float -> World game -> World game
choose : Host game -> Int -> World game -> World game
```

Inside it, not exposed:

```elm
{-| The conversation that's running. -}
type alias Conversation =
    { -- The yack it runs.
      yack : Yack Value

    -- DeloresDev's actor1: the player's side. It says the picked choice
    -- while parrot is on, and the `once`/`showonce` flags are its own.
    , actor : ActorId

    -- DeloresDev's actor2, for the start and end handlers.
    , other : ActorId

    -- The index of the statement to run next, in `Yack.statements`.
    , next : Int

    -- The choices collected so far, in source order: at most one per slot.
    -- Shown when the runner reaches a label or the end of the file.
    , menu : List Choice

    -- Whether the player says the picked choice before the jump (`parrot
    -- on|off`). On by default, as in TWP.
    , parrot : Bool

    -- The `temponce` statements already seen, by index.
    , tempOnce : Set Int

    -- What the runner is waiting for before it carries on.
    , waiting : Waiting
    }


type alias Choice =
    { slot : Int -- 1 to 9, the number key that picks it
    , text : String -- already evaluated, as shown
    , target : Int -- the statement index of the choice's label, or one past the end for `-> exit`
    , statement : Int -- the choice's own index, for its `once` flag
    }


type Waiting
    = Ready -- run statements this frame
    | Silence -- a say whose conditions held, until no one is talking
    | ThreadEnd Value -- a code block's thread, or `Game.on_yack_started`'s
    | Pause Float -- `pause`: the seconds left
    | ActorIdle ActorId -- `waitfor`: until the actor stops walking and talking
    | Pick -- the menu is showing, until the player picks
```

* **No current label.** `next` is enough: a label is a statement. Reaching one ends the menu being built, or, with no menu, falls through to the next label.
* **`Silence` is its own state** so that a waiting say checks its conditions once. Its speaker and text are evaluated when it runs, not before.
* **Each statement:**

| Statement | What the runner does |
|---|---|
| Say | Waits for `Silence`, then evaluates speaker and text and calls `Motor.say` directly, as `Actor.say_line` does. Doesn't wait for its own line (section 6, question 1). |
| Choice | If its conditions hold and its slot is free, adds it to `menu` (section 4: each slot shows its first passing choice). |
| Label, end of file | With a `menu`, waits for `Pick`; otherwise carries on. |
| Code `{ }` | Starts it as a thread of `Engine.yackThreadsOwner` and waits for `ThreadEnd`, so `Thread.wait_for` and the other waits work inside it. |
| `pause`, `waitfor` | `Pause`, `ActorIdle`. |
| `parrot`, `if`/`else`, goto | Handled on the spot. |

* **Picking** records the choice's `once` flag, has the player say its text if parrot is on, and jumps to its target. The next say waits for the parroted line.
* **Once-tracking:** `once` is recorded when the statement runs or the choice is picked, `showonce` and `temponce` when the menu is shown.
* **A conversation ends** at `-> exit`, past the last statement, or by `Yack.stop()`. Ending clears the running conversation, stops `Engine.yackThreadsOwner`'s threads and starts `Game.on_yack_ended`.
* **A runtime error** in a condition, text, speaker or code block is logged with the yack's name and the statement's line, and ends the conversation.
* **Input:** while a conversation runs, `Main` ignores clicks on the scene and hides the inventory, but the menu still takes clicks. `Engine.isInputLocked` stays as it is.

### How the Zak pieces become callable: compiled one by one

`toZak` goes. Each condition, text, speaker and code block is compiled on its own (section 8, "Reusing Zak without new API"):

```
Zak.run "return function(): return (<expr>) end"   -- condition, text, speaker
Zak.run "return function():\n<code>\nend"          -- code block
```

* `Engine.Yack`'s type gains a parameter for the Zak pieces: `parse` gives `Yack String`, and `compile` turns it into `Yack Value`. The parser stays as it is.
* Zak looks names up only when the code runs, so the pieces can be compiled before `main()` has defined `Sheriff` and the rest.
* A compile error's line is offset by the piece's starting line, so it reports the `.yack` line.
* Boot fetches the `.yack` files listed in the manifest, then parses and compiles them. A yack error stops the boot as a script error does.

### How scripts start a conversation and wait for it: `Yack.*`

```
Yack.start(Delores, Willie, Yacks.Willie)                 # from "start"
Yack.start(Delores, Natalie, Yacks.Natalie, "returning")
Thread.wait_while_yacking()                               # breakwhileyacking
Yack.stop()                                               # endYack
```

* **`Yacks`** is a constant table with one field per file, each holding the file's name. A typo (`Yacks.Wilie`) fails at the field read.
* **`Thread.wait_while_yacking()`** is a waiting native, like `Thread.wait_while_talking`, that checks `Conversation.isRunning`.
* **`Yack.stop()`** ends the conversation; cutscene override will use it.

### The start and end handlers: `Game.on_yack_started`, `Game.on_yack_ended`

```
Game.on_yack_started = function(actor, other): ... end
Game.on_yack_ended = function(actor, other): ... end
```

They follow the `Game` table's rule (`design/Event API cleanup.md`, step 3): a world event the game reacts to game-wide, named in the past tense. Native tables like `Yack` hold only engine functions. They're DeloresDev's `_startYack`/`_endYack` (section 3): closing the verbs, making the actors face each other. The conversation waits for `on_yack_started`'s thread (`ThreadEnd`) before its first statement, so the first line doesn't start while the actors are still turning.

### The menu: `Engine.Ui.ChoiceMenu`

```elm
view : { choose : Int -> msg, color : Color } -> List Conversation.Choice -> Html msg
```

* Named after the widget, as `VerbMenu` and `SayLine` are. It owns no state; `Main` draws it while `waiting == Pick`.
* Clicks are DOM `onClick` events, not hit tests: the browser places the menu and finds the row.
* The hovered row turns yellow in CSS (`:hover`), as in DeloresDev. The CSS is `.choice-menu` in `Misc/app.css`.
* Keys 1–9 go through `Main`'s `shortcutKey`, as the same message as a click.
* The rows use the player's talk color (`color`), or white without one: verified, `_showYackChoices` (`YackHelpers.dinky:239-274`). The font is the say lines' (`YACK_FONT`, NokiaSmallBold, `Boot.dinky:107-108`).

### Open

* ~~**The once-flag key for save games.**~~ Yack, actor name, label, and position in the label (decided 2026-10-23, built in Phase 3). Saving the flags waits for save games to be hooked up (`Engine.SaveGame`).
* ~~**`Yack.start` while a conversation runs.**~~ An error, as a cutscene inside a cutscene would be (decided 2026-10-23).

## Roadmap

1. **Parser and compiler** (`src/Engine/Yack.elm`). Done; see below.
2. **Minimal runtime, piloted on Willie.** Done; see "Phase 2: as built". First `toZak` gives way to `compile` (the type parameter above). Then labels, fall-through, say lines that wait for earlier speech, the choice menu (`Engine.Ui.ChoiceMenu`), parrot and `-> exit`. On the script side: `Yack.start`, `Yack.stop`, `Thread.wait_while_yacking` and the `Game.on_yack_started`/`on_yack_ended` handlers. Dave's file comes next.
3. **Conditions and once-tracking, piloted on Chuckie and Dave.** Done; see "Phase 3: as built". Chuckie's and Dave's yacks only have conditions: every yack with a `[once]` also has code blocks, so once-tracking is unit-tested only, and Sandy's yack in Phase 4 is its first live use.
4. **Code blocks, `pause`, `waitfor`, `parrot` and `if/else`, piloted on Sandy.** Done; see "Phase 4: as built". Sandy's yack has no `waitfor`: it's unit-tested only, and Coroner's or Natalie's yack will be its first live use.
5. **The remaining files, in puzzle order:** Leonard, Natalie, Lenore, Sheriff and Coroner, Morena.
   * Natalie's turn-in waits for somewhere to store completed stories between sessions.
   * Her `start_assignment` waits for cutscenes.
6. **Clean-up:** the debug stand-ins, the puzzle chart and `design/Unimplemented.md`.

## Phase 1: `Engine.Yack`

* **API:**
  * `parse : String -> String -> Result (List Error) Yack`, given the file's name and its source.
  * `toZak : Yack -> String`. Replaced in Phase 2 by `compile` ("The runtime").
  * `errorToString`.
  * A `Yack` is `{ name, statements : Array Statement, labels : Dict String Int }`.
* **Statements are one flat list,** the way the conversation runs. A label is a statement of its own, and it ends the menu being built. `if` and `else` become `If { otherwise }` and `Else { endif }` jumps by index.
* **How it reads:** with elm/parser, modeled on elm-zak's own parser. It keeps the Zak inside each line (texts, conditions, code blocks) as source, skipping over strings, comments and brackets. A line that can't be read stops the reading, as a syntax error does in Zak. Mistakes in how the lines fit together are all reported at once, by line.
* **What `toZak` builds** (as built in Phase 1; goes in Phase 2): one Zak source that returns `{ name, labels, statements }`. Texts, speakers, conditions and code are wrapped in functions. Each piece sits on its `.yack` line, so a Zak error, whether at load or when a function is called, reports the `.yack` line. `-> exit` jumps one past the last statement.

### Rules beyond section 8

* **Label names are Zak names, not keywords.** They become fields of the `labels` table. Natalie's `401k` needs renaming.
* **A label name can't appear twice.** Lenore's second `weather` and `chuckie` need renaming, which removes TWP's "first label at or after the goto" rule.
* **`if` is Zak's:** `if cond:`, `else if cond:`, `else:` and `end`, nested as needed. The condition is a Zak expression, or `once`, `showonce` or `temponce` on its own. Each block starts on the line after its `:`, and a label can't be inside one, so Lenore:18-32 needs restructuring (section 8).
* **In a say's or a choice's text, the first `[` outside brackets starts the conditions,** so an index goes in parentheses: `Lenore: (lines[0])`.
* **`parrot` takes `on` or `off`.** `#` comments can also end a line, and `//` is an error.
* **Strings in yack lines and code blocks stay on one line.** Zak allows multi-line strings, but no yack needs one.
* **A code block that never closes is reported at the end of the file,** where the reading stopped, not at its `{`.

## Phase 2: as built

* **Modules:**
  * `Engine.Conversation`: `Conversation`, `Choice`, `Waiting` and `init`, with no `Game` import, so `Engine.Game` can hold a conversation.
  * `Engine.Natives.Yack`: the `Yack` and `Yacks` natives and the runner (`update`, called every frame after `tickZak`, and `choose`), which work on `World Game`.
  * `Engine.Ui.ChoiceMenu`, `Thread.wait_while_yacking` in `Engine.Natives.Thread`, and `Engine.yackThreadsOwner`. `Engine.handler` is exported so `Yack.start` starts `Game.on_yack_started` itself and gets its thread, as `Thread.with_input_off` does with its body.
* **Only what this phase uses is in the types.** `Waiting` has `Ready`, `Silence`, `ThreadEnd` and `Pick`. `Pause` and `ActorIdle` come with Phase 4. `tempOnce`, `Choice.statement` and `Game.yackOnce` come with Phase 3.
* **Loading:** the manifest has a `yacks` bucket (`Yacks/*.yack`, by name), fetched as text. `Boot.compileYacks` parses and compiles them before `Boot.run`, into `Game.yacks`. A mistake is `BootError.YackErrors`, which skips `Boot.run`, so the game stops at boot.
* **Compiling:** each piece is padded with newlines so it starts on its `.yack` line; Zak's positions are then the `.yack` lines, at compile time and when the function runs.
* **Running:**
  * The runner only calls itself (`run` over `step`), so its cap, `maxStepsPerFrame` (1000), can't overflow the stack.
  * A statement the phase doesn't support (conditions, code, `pause`, `waitfor`, `if`, `else`) ends the conversation with an error naming the line.
  * The menu shows at the first non-choice statement, a label or the end, while the last line is still playing; picking parrots at once. That is TWP's order (`Dialog::running` checks `choicesReady()` before `isSomeoneTalking()`; `Dialog::choose`), checked in `engines/twp/dialog.cpp`.
  * `-> exit` doesn't cut off a line still playing: `meetWillie` waits for Willie's last line after `breakwhileyacking()`.
* **Input:** `Main.isInputOff` is `Engine.isInputLocked` or a conversation running. It gates the scene's clicks, hover and drag; the inventory is hidden. The menu takes its own DOM clicks, and keys 1–9 go through `shortcutKey`.
* **Delores:** `Yacks/Willie.yack`, `Game.on_yack_started` (the two face each other, `_face_toward`), and MainStreet's `meet_willie`, `WillieMeetTrigger` and Willie's placement. No `Game.on_yack_ended`: `_endYack` only calls hooks no ported actor or scene has.
* **Checked live** in Chromium: Willie's conversation plays from the trigger to "Night Willie!", picking by key; the menu is at the bottom left in Delores's talk color, yellow under the mouse.

## Phase 3: as built

* **What DeloresDev and TWP do (checked in `engines/twp/dialog.cpp`):** conditions are ANDed left to right, stopping at the first false (`acceptConditions`). `once` is recorded when a choice is picked, `showonce` and `temponce` when the menu shows (`CondStateVisitor`, `updateChoiceStates`). TWP never records a non-choice's `once`, yet DeloresDev puts `[once]` on 13 say lines and gotos (Sandy's welcome, `-> skip_opening [once]`): ours records it when the statement runs.
* **`Engine.Yack`:** a statement knows its `label` and its `position` there (the label's own line is 0), the stable part of its flag's key. `[showonce]` and `[temponce]` on anything but a choice are a parse error, `if showonce:` included: no file needs them elsewhere.
* **State:** `Game.yackOnce`, a `Set` of `Conversation.OnceKey`, `( yack, actor name, ( label, position ) )`: the `once` and `showonce` flags, the player's side's own. `Conversation.tempOnce`: the `temponce` choices shown, by statement index, empty at each start. `Choice.statement` is back, for the flag a pick spends.
* **Running:** `passes` checks the flag, then the conditions; a condition giving anything but a boolean ends the conversation with an error naming the line. A non-choice statement spends its `once` when it runs, not when it's only passed over for the menu; `choose` spends a choice's; `showMenu` spends the menu's `showonce` and `temponce`.
* **Not saved yet:** `Engine.SaveGame` doesn't capture `Game.yackOnce`; that waits for save games to be hooked up.
* **Delores:** `Yacks/Chuckie.yack` (`[Scene.current() == AStreet]`, `[Scene.current() == Bank]`) and `Yacks/Dave.yack` (`[Alleyway.valve.position == "normal"]` and `!=`), started by their talk-to. DeloresDev's `no_yack_face` (don't turn this actor to whoever talks to it) was first done with a facing lock (`Actor.lock_facing`), Chuckie locked to `FRONT` where he sits. Phase 5 brings the field back (see there). Dave's cooking already locks his facing, which also matches DeloresDev, where his `beginYack` replaces the turn. Chuckie's talk-to ends the "Default verb for Chuckie" boot warning.
* **Checked live** in Chromium: Chuckie on AStreet and in the Bank ("Lenore in bank"), Dave with the valve normal and cranked, each saying the right lines, with no warnings.

## Phase 4: as built

* **Code blocks** start as threads of `Engine.yackThreadsOwner` (`Zak.startThread`), and the conversation waits for them (`ThreadEnd`). They don't wait for earlier speech (section 6, question 1). An error before the first wait ends the conversation with the yack's name.
* **Known limitation:** a block that fails after its first wait is dropped by `Zak.tick`, and `Main.tickZak` logs its error with the `.yack` line (the pieces are padded to it) but without the file: a thread error carries no file identity. The conversation then carries on as if the block had ended, since `Zak.isThreadRunning` can't tell a failure from an end. Fixing it needs `Zak` to say which thread failed (decided 2026-10-23: note it, accept it for now; listed in `design/Unimplemented.md`, Issues).
* **`pause`** is `Waiting.Pause`, counted down by the frame's `dt` from the frame after it starts, as `Thread.wait_for` is; `update` now takes `dt`. It doesn't wait for speech. **`waitfor`** evaluates its actor and waits while it walks or talks (`Waiting.ActorIdle`); an actor the game doesn't have ends the wait.
* **`if`/`else`:** a failed `if` jumps to `otherwise`, an `else` to `endif`; `if once:` spends its flag when taken. Neither ends a menu being built, so an `if` can sit among choices.
* **Delores:** `Yacks/Sandy.yack`, her talk-to (from `returning`), the Diner's `first_time` and `enter` (`start_first_time` on the first visit while the valve is normal, as `Diner.dinky:189-192`), and the "Rotate Valve" scenario's `Diner.first_time = false`. The Diner's old "Something smells delicious." entry line, not DeloresDev's, is gone. DeloresDev's `objectOffsetTo(sandy, point(0,-10), …)` is `{ x = 0, y = 10 }`: its y points up (checked live, she bends down to the sink).
* **Found, not fixed:** after drinking, Delores turns right while her settled animation is `drinking_end`, which has no `_right` version, so nothing is drawn until her next walk. TWP keeps showing the old animation (`design/Unimplemented.md`, "Turning an actor mid-animation").
* **Checked live** in Chromium: Sandy's welcome at boot; the specials, each `[once]` hot dog giving way to the next in slot 1; the water, glass in the inventory; "See ya!"; and, with the valve cranked, the early exit.

## Phase 5: plan (2026-10-23)

* **Order, one commit each:**
  * 5a: the shared pieces.
  * 5b: Leonard and Natalie, the light-switch chain.
  * 5c: Lenore, the bank job.
  * 5d: the Sheriff and the Coroner, seeing double.
* **`no_yack_face` is a field again.** A facing lock suits Chuckie, who sits still, but not Leonard, who walks while he rambles, the Coroner, who walks out mid-yack, or Natalie, who keeps facing her desk only while she types. `Game.on_yack_started` skips the turn of an actor with the field, as `_startYack` does.
* **A code block's threads stop with the conversation** (`Engine.yackThreadsOwner`). Leonard's ramble, which his yack restarts, goes through `Scene.start_thread` instead.
* **Deferred:**
  * The Coroner's fast walk (`actorFastWalk`). He walks at normal speed.
  * Natalie's `start_assignment`, turn-in, `end_game` and `ok_quit`, until cutscenes, saving between sessions and the ending exist. Her turn-in keeps its stand-in.
  * Morena, until the BookStore scene is ported.
* **Lenore's dead code is dropped:** her first `weather` only shows when the menu is empty (`yackChoices() == 0`), which its conditions rule out, and line 40 repeats line 39.

## Phase 5a: as built

* **`Delores/Globals.zak`**, for `Globals.dinky`'s globals and the yacks' `YACK(x)`. `hired_lenore_state` moves there from `Actors.zak`.
* **Clues:** `heard_about(subject, force = false)` flashes the screen half white and plays `learn_clue` the first time, or every time with `force` (the flashbacks). It's called where the seven ported scene stubs were: hydrant, phone, willie1, franklin, boris, ai and circus. `hasHeardAbout` and `heard_about_count` come with the yacks that read them.
* **`no_yack_face`:** Chuckie has the field, and his facing locks on AStreet and in the Bank are gone.
* **The yack hooks** (`beginYack`, `endYack`) come with 5d: only the Sheriff, the Coroner and the Sheriff's office have ones that do something.

## Phase 5b: as built

* **No engine change.** Both yacks use what Phases 2–4 built: say text as an expression (`Natalie: (String.format(...))`), code blocks and gotos inside `if`, conditional gotos, `[temponce]`.
* **Leonard** (`Yacks/Leonard.yack`): his talk-to starts it. `QuickiePal.leonard_ramble` became `start_ramble`/`stop_ramble`, a `Scene.start_thread` with its id kept, as Nickel's typing is. So the restart in `done` belongs to the scene and outlives the conversation. He has `no_yack_face = true`.
* **Natalie** (`Yacks/Natalie.yack`): her talk-to starts it from `returning`, and giving her a photo from `see_work`. `start_assignment`, `games` and `excited` are left out (no opening). `assignment_done` only exits, as giving her the finished assignment does; its `nope`, `ok_quit` and `end_game` and the `nope_count` global are left out. `401k` is `retirement`. The ternary in `last` is an `if`/`else` with two lines.
* **`no_yack_face`** can be a function of the actor, read with `get_value` as `getValue` does: Natalie's is `self.typing`.
* **Globals:** `letter_mailed`, `dont_call_d`, `received_stamps`, `natalie_seen_work`. The "Bathroom Power On" scenario sets `received_stamps`, as `Boot.dinky:156` does.
* **Items:** `letter` (icon and name by `has_stamps`, dropped into anything that `accepts_mail`) and `stamps` (put on the letter, licked). The PostOffice mail drop's look-at and the postal worker's take-from for both are ported with them.
* **Checked live** in Chromium: Leonard's "D" and the switch, the letter given and the ramble back after; Natalie's supplies and stamps, `last` ("30 more original photos"), the film with its review and the typing back after, `see_work` from her give verb, and the `[temponce]` choices hidden for the rest of a conversation; neither turns. Stamping the letter, mailing it without and with stamps (the Bathroom's power on, the letter gone), the postal worker's line, and Leonard's thank-you.

## Phase 5c: as built

* **No engine change.**
* **Lenore** (`Yacks/Lenore.yack`): her talk-to starts it, and showing her the bank sign's photo (`can_show`/`verb_show`, while `hired_lenore_state <= 1`) starts `show_photo`. `show_photo` and `photo_proof` hire her: `hired_lenore_state = 1` and `Bank.open`, which the scenes already follow (MainStreet's sign and door, AStreet emptied, the Bank's `enter`). She has `no_yack_face = true`. Not ported: her `takefrom` of the nickel, which isn't an item yet.
* **Changed from DeloresDev's file:** the opening, an `if [once]` holding the `doing` label, is an `intro` label entered by `-> intro [once]`; the dead first "Nice weather." choice (`yackChoices() == 0`) with its `weather` label, the commented choice and the photo choice's repeat are dropped; the teller's `chuckie` is `bankteller_chuckie`; the `done` label that only exits is gone. `invicted` keeps DeloresDev's spelling (decided 2026-10-26).
* **Globals:** `knows_about_invicted`, `heard_about_job`.
* **Checked live** in Chromium: the opening once; the three slot-1 choices taking turns; `[showonce]` on "bunk with", with `parrot off`; "Bank teller?" only once the sign is read; hiring through `job_opening` and `photo_proof`, and, in another run, by showing the photo, twice; at the Bank, the first-time lines with Peter's "I hear.", the balance, weather and Chuckie, no "So..." while the mansion stands, and no showing the photo there; neither Lenore nor Peter turns.

## Phase 5d: as built

* **Engine:** `Actor.remove(actor)` takes an actor out of its scene, into none (DeloresDev's `Void`); `Actor.place_at` puts it back (decided 2026-10-26).
* **The Sheriff** (`Yacks/Sheriff.yack`): with seeing_double active and not yet photographed, every goodbye ends with him asking for the Coroner (`asked_for_coroner_time`). Dropped: the line gated on `GLOBAL(talked_to_lenore)`, which nothing sets, and the `get_coroner` label that only exits.
* **The Coroner** (`Yacks/Coroner.yack`): told, he walks out (a code block under `Thread.with_input_off`, the first live `waitfor`), is put in the SheriffsOffice and sets `told_coroner_time`. Dropped: the `// TESTING` re-set of `asked_for_coroner_time`. Not ported: `actorFastWalk` (`design/Unimplemented.md`). He has `no_yack_face = true`.
* **`Game.on_yack_ended`** calls each actor's `end_yack(self)`: both turn front. The SheriffsOffice's own `startYack`/`endYack` aren't ported: DeloresDev never calls `startYack`, and `endYack`'s restart of the fussing returns at once, except with the Sheriff in jail, where it starts a second pleading thread (decided 2026-10-26).
* **The scenes:** the SheriffsOffice's `sheriff_coroner_chat` (the Sheriff locked in: the two argue through the bars, the seeing_double photo) and `coroner_waiting` (the Sheriff free: he's removed, and the Coroner leaves), the reset zeroing both times; CityHall's door closing behind the Coroner within 10 s.
* **Globals:** `a_reno_counter`, `a_who_counter`, `asked_for_coroner_time`, `told_coroner_time`, and `has_heard_about`.
* **Checked live** in Chromium: the Sheriff's a-reno rounds, crime, circus (with its clue), agent and the request; the Coroner's a-who rounds and comedy team, deaths, Boris (with its clue) and the walk-out, Delores turning left; both turning front after, the Coroner not turning to Delores; CityHall's door open then closed; the chat through the bars, and photographing it marks seeing_double photographed; the Coroner finding no Sheriff and leaving through the door, and the reset bringing the Sheriff back.
* **Found, not fixed:** walking to the Sheriff, who has no use position, puts Delores on his feet: `exec_sentence` walks to the use position as a point, which skips the engine's approach (`design/Unimplemented.md`, Issues). It predates this phase.

## Phase 6a: as built

* **The runtime moved into `Engine.Conversation`** with its state, generic over `World game` through a `Host` ("Who runs them"). `Game`'s `yacks`, `conversation` and `yackOnce` became one `conversations` field, and `Game.conversationHost` is its `Host`. `Engine.Natives.Yack` keeps only the natives. The types-only `Engine.Conversation` of Phase 2 is gone.
* **The running conversation holds its yack**, not the yack's name, so the runner never looks it up.
* **No behavior change.** The tests moved to `tests/Test/Engine/Conversation.elm` with the natives' own (`Yack.start`'s errors, `Yacks`), since every case starts through `Yack.start`. Checked live: Sandy's welcome and specials.
