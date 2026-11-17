# Yack (dialog trees)

This document covers how DeloresDev handles dialog trees, which its code calls **Yacks** (`.yack` files). It is based on two sources:

* **DeloresDev** (`~/Projects/DeloresDev`): the 11 real `.yack` files, the Dinky scripts that drive them, and the strings in the shipped engine binary. The engine itself is closed-source.
* **ScummVM `engines/twp`**: the C++ Thimbleweed Park reimplementation (`yack.cpp`, `dialog.cpp`, `enginedialogtarget.cpp`, `genlib.cpp`), fetched via `gh api`.

Sections 1–5 are the research: they separate what is **verified** (read in source, files or binary strings) from what is **inferred**. The public Dinky API that Dinky sources use is what guides the port. TWP is a reference for runtime *semantics* only; it is not authoritative for DeloresDev-specific behavior. Sections 6–11 are what we built: the questions answered, our `.yack` format, the runtime, the Delores yacks, the decisions, and what's still waiting.

Status: built. Every yack the ported scenes reach plays (section 9). Natalie's turn-in waits for saving between sessions (section 11).

# Summary

* **Same runtime model, different surface syntax.** DeloresDev and TWP run dialogs the same way: flat labels, fall-through, numbered choice slots, once-tracking keyed by source line, parrot. But TWP parses a different dialect (`:label`, `!code`, `#`/`;` comments, no `if/else`), so porting its parser would be wrong.
* **The parser is small.** DeloresDev reads a yack file **one line at a time**, matching each line against a fixed set of regexes (section 2). Conditions and code blocks are plain Dinky, so in our version they go to the Zak parser.
* **The menu is drawn in script.** The engine calls Dinky callbacks (`_addYackChoice`, `_showYackChoices`, …) and the game's own `YackHelpers.dinky` draws the choices. TWP draws the menu in C++.
* **Ours keeps the model and the skeleton, with Zak inside.** Labels, gotos, slots, once markers and `pause`/`waitfor`/`parrot` stay yack syntax; texts, conditions and code are Zak (section 7). An Elm runtime plays them (`Engine.Conversation`, section 8), and the menu is an Elm view.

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

Our copies of the MainStreet and Diner calls are in `delores/Scenes/MainStreet.dinky:370-371` and `delores/Scenes/Diner.dinky:191`.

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

A say's blocking action is its own line: `EngineDialogTarget::say` returns the speaker's talking motor, which becomes the dialog's `_action`, and `running` does nothing else while it's enabled. So in TWP a say holds up everything after it, choices and menu included, until its line ends.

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
3. If parrot is on, the dialog's actor says the choice text, then the dialog jumps to the choice's label. The first statement there waits for the parroted line to finish, because of the "someone is talking" rule. In Delores only a say line, a pause and the menu wait like this (section 6, question 1), so a code block right after the label starts while the parroted line is still playing.
4. If parrot is off, it jumps straight to the label.

## Statements

* **say:** looks up the actor by global name (falling back to the current actor) and queues the line. In Delores it waits for earlier speech to end before it starts, and a code block after it doesn't wait for it (section 6, question 1).
* **pause:** a timed wait. In Delores it starts once no one is talking.
* **waitfor:** in TWP this is a no-op. Delores uses it after both walks and speech, so it presumably waits until that actor is idle.
* **shutup:** stops everyone talking. It is the only statement that doesn't wait on talking.
* **parrot, limit:** set the corresponding context field.
* **code:** runs Dinky (see section 5 for why this must be a thread).

## Ending

The state goes back to None. No callback fires in TWP; scripts poll with `indialog()` or `breakwhiledialog()`. Delores has `_endYack` and `breakwhileyacking` for this.

# 5. TWP behavior not to copy

* **`[once]` and the other markers only work on choices.** `run()` never records state, so `sandy: "..." [once]`, `-> x [once]` and `if [once]` always pass. Delores relies on all three.
* **`pause` is truncated to an int.** `YPause::_time` is an `int`, so `pause 0.5` becomes 0. Delores uses fractional pauses.
* **Every statement waits while anyone is talking** (main loop, line 4, and a say's `_action`). In Delores only say lines, pauses and the menu wait for earlier speech; a code block starts while the last line is still playing (section 6, question 1). TWP's rule would play Morena's curse animation after her line instead of during it.
* **`!code` runs synchronously**, so `break*` calls can't work inside it. Delores `{…}` blocks need a thread.
* **`waitfor` and `override` are not implemented.**
* **`temponce` is never cleared.** The line that would clear it is commented out, so it behaves like `showonce` for the whole session.
* **The number keys for choices never work.** The state check is inverted.
* **The parser can hang.** It loops forever on unexpected tokens or an unterminated `[`, and optional arguments swallow the next line's identifier because newlines are ignored.
* **Choice numbers outside 1–9 index out of bounds.**

TWP's dialect (`:label`, `!code`, `#`/`;` comments, bare `"strings"`, `@id` text, `waitwhile`, `dialog`, `allowobjects`) does not exist in DeloresDev. `dialog`, `allowobjects` and `waitwhile` are not in the Delores binary at all.

# 6. Open questions, answered

1. **Does a say line block the next statement?** Not all of them. **A say line, a pause and the menu wait for earlier speech to end before they start; a code block doesn't.** The evidence:
   * **Say lines never overlap.** Files constantly alternate speakers with nothing in between (Sandy's `life`: sandy, dave, sandy, dave), and no file puts a `waitfor` between two says. `sayLine` itself doesn't wait ("Causes the actor to start talking", `HelpDocsHtml/actor_functions.html`), so the yack engine must hold each say until the previous speech is over.
   * **A code block starts while the last line is still playing.** Morena:66-78 says a line and then jumps to `morena_point`. That block plays `curse_start`, loops `curse_loop` until `breakwhiletalking(morena)` returns, then plays `curse_end`, so the curse plays *during* the line. The other files agree: Sandy:122 starts its block with `breakwhiletalking(delores)`; `waitfor natalie` comes before `{ quitGame() }` and `{ startEnding() }` (Natalie:165, 174); and Natalie:143 has a commented-out `##waitfor natalie` before `{ Note.saveGame() }`, so the save deliberately runs during the line.
   * **A pause and the menu wait for the line before them.** A recording of DeloresDev's opening (2026-11-03) shows both. After "I can't wait to get started!" (Natalie:22), Delores stands still until the line ends and walks to the door 0.5 s later, so the `pause 0.50` before the walk waited for the line. The menu after "My, aren't we the eager beaver this morning." appears about 0.3 s after the line ends. The same recording backs the code-block rule: Delores turns to the front (`{ actorTurnTo(delores, DIR_FRONT) }`, Natalie:60) as soon as "Photojournalist! That makes it sound important!" starts. TWP holds its menu too, through the say's `_action` (section 4, "The main loop"). The waits were first built the other way, from a misreading of TWP's `Dialog::running` that looked only at its `isSomeoneTalking()` check, and from Natalie:170's `waitfor` before its `pause 1.0`, which turned out to be redundant.
   * **`-> exit` doesn't cut off a line still playing:** `meetWillie` waits for Willie's last line after `breakwhileyacking()`.
2. **Choice index base.** 1-based: slots 1 to 9, the keys that pick them, as the `_addYackChoice` doc says. We build both ends, so DeloresDev's 0-based `onKeyYack` doesn't matter.
3. **`temponce` and `showonceever`.** Neither is supported. `temponce` was, as once per conversation, until 2026-11-17 (section 10); `showonceever` is in no file.
4. **Missing `start` label.** `Yack.start` starts at `start` unless given a label. Natalie's and Sandy's files have none, and every call to them gives one. A label the yack doesn't have is `Yack.start`'s error.
5. **End of file.** Running off the end ends the conversation, as `-> exit` does.
6. **Room hook naming.** Confirmed dead upstream: `_startYack` only calls `currentRoom.beginYack`, so the SheriffsOffice's `startYack` never runs. Neither of its hooks is ported (section 9).
7. **Leonard:9's `=`.** Gone with the `init` labels: the `YACK()` variables are plain Zak globals.
8. **Macro pass or data change?** Data change: no macro pass (section 7).

# 7. Our `.yack` format

The yack skeleton (labels, gotos, choice slots, fall-through) has no Zak equivalent, because Zak has no goto, so it keeps its own line syntax. Everything inside a line is Zak: texts, speakers, conditions and code blocks. Every condition and code block in DeloresDev's files can be written in Zak, but the text inside them is Dinky, so each file is ported the way the `.dinky` → `.zak` scenes were.

### What carries over

* **78 expression conditions.** They only use comparisons, field reads, calls, string literals and logical operators. Lenore already mixes `and` with `&&`. `&&`, `||` and `!` become `and`, `or` and `not`.
* **45 code blocks** (27 one-line, 18 multi-line). All of them are calls and assignments. The waits map to the Zak thread functions: `breaktime` becomes `Thread.wait_for`, `breakwhilewalking` becomes `Thread.wait_while_walking`, and so on.
* **The names inside are already Zak in the port.** Examples: `Inventory.contains`, `Note.is_active_story`, `Scene.current()`, `Sheriff` (not `sheriff`), `true` (not `YES`). The yack text is rewritten either way, so the syntax can be fixed in the same pass.

### Where Dinky habits clash with Zak

| # | Problem | Fix |
|---|---|---|
| 1 | **Truthiness.** Zak conditions must be `Bool`. Coroner's `[YACK(asked_for_coroner_time)]` (×2, the value is 0 or a game time) and Lenore's `... \|\| GLOBAL(hired_lenore_state)` test numbers. `sheriff?.locked_in_jail` uses `?.`, which Zak doesn't have, and reading a missing field is a runtime error. | Compare explicitly (`!= 0`). Give the Sheriff a default `locked_in_jail` field. |
| 2 | **The `_` temp variable.** `{ _ <- randomfrom(...) }` followed by `lenore: $_` (×3, Lenore:170-171 and Natalie:55-56, 87-88). In Zak, `_` is the throwaway name and can't be read. A local variable in a code block wouldn't survive to the next line anyway (see "Reusing Zak"). | Let the say text be any Zak expression: `Lenore: Random.pick(["Nada!", ...])` and `Natalie: String.format("... %d ...", [n])`. |
| 3 | **`//` comments.** `//` is floor division in Zak, and Coroner:67 has a trailing `// TESTING` inside a code block. | Use `#` everywhere. It is already one of yack's two comment styles. |
| 4 | **`++`, `+=`, `++x`** (Coroner:39, Sheriff:46, Morena:59, Natalie:100, 159). Zak has no compound assignment or increment, and `++` is string concatenation. | `see_loop = see_loop + 1` |
| 5 | **`YACK(x)`, `GLOBAL(x)`, the `init` label, `<-` vs `=`.** Zak globals must be declared with `let` at the top level. A code block compiles to a function body, so a `let` inside it would be local. The YACK names are also one shared namespace: `asked_for_coroner_time` is set up in both Coroner and Sheriff, and read in `CityHall.dinky:20`, `SheriffsOffice.dinky:251-285` and `Boot.dinky:156`. | Make them plain globals, declared once in Zak (`delores/Globals.zak`). Remove the `YACK()`/`GLOBAL()` macros, the `init` labels and `defineYack`. |
| 6 | **`SAY(id,"text")`.** The port doesn't use translation ids (`Actor.say_line(Delores, "Just a drawer.")`). | Use plain `"text"`, so there is no macro pass at all. `TR(SAY(id,"^... %d ..."))` + `format` becomes `String.format`. |
| 7 | **`{ }` and `[ ]` delimiters.** Zak uses `{}` for tables and `[]` for arrays and indexing. The binary's rules ("a block ends at the first line ending in `}`", lazy `\[(.+?)\]`) would break on the first table or array inside a block or condition. No file has one today. | Find the end of each block or condition by bracket matching that skips over strings, not by regex. No syntax change is needed. |
| 8 | **`[once]` vs Zak's `once()`.** Zak already has a global `once()` function (`shared/Helpers.zak`). A bare `once` evaluated as a Zak expression gives a function, not a `Bool`. | Match the keywords exactly first; only other bracket text is treated as Zak. |

### Unnecessary complexity

* **The two-condition limit.** Allow any number of conditions, all ANDed.
* **Constructs in the grammar that no file uses:** `onceever`, `showonceever`, `shutup`, `limit`, `override`. Leave them out until a file needs one.
* **Two say forms (`"..."` and `$expr`).** A string literal is already a Zak expression, so a single `Speaker: <zak expr> [conds]` covers both, and the `$` goes. The same goes for choice text: `1 <zak expr> -> label [conds]`.
* **A label inside an `if`** (Lenore:18-32 only). Restructure that file and ban the pattern, so an `if` compiles to plain jumps.
* **`if` is written as in Zak:** `if cond:`, `else if cond:`, `else:`, `end`, not DeloresDev's `if [cond]`/`else`/`endif`. We can't have two syntaxes for the same thing. Lenore's `if [once]` becomes `if once:`; `once` and `showonce` work as an `if`'s condition when they stand on their own.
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

### Rules

* **Label names are Zak names, not keywords**, and can't repeat. Natalie's `401k` is `retirement`; Lenore's second `chuckie` is `bankteller_chuckie`. That removes TWP's "first label at or after the goto" rule.
* **`if` is Zak's:** `if cond:`, `else if cond:`, `else:` and `end`, nested as needed. The condition is a Zak expression, or `once` or `showonce` on its own. Each block starts on the line after its `:`, and a label can't be inside one.
* **Once markers:** `[once]` goes on any statement; `[showonce]` only on choices (anything else is a parse error, `if showonce:` included: no file needs it elsewhere). There's no `[temponce]` (section 10, 2026-11-17).
* **In a say's or a choice's text, the first `[` outside brackets starts the conditions,** so an index goes in parentheses: `Lenore: (lines[0])`.
* **`parrot` takes `on` or `off`.** `#` comments can also end a line, and `//` is an error.
* **Strings in yack lines and code blocks stay on one line.** Zak allows multi-line strings, but no yack needs one.
* **A code block that never closes is reported at the end of the file,** where the reading stopped, not at its `{`.
* **`-> exit`** ends the conversation; `exit` can't be a label.

# 8. The runtime

## Loading and compiling: `Engine.Yack.Compiler`, `Boot.compileYacks`

* **Reading** (`Engine.Yack.Compiler.parse`): elm/parser, modeled on elm-zak's own; the grammar is in `Engine.Yack.Parser`, the statements it makes in `Engine.Yack.Script`. It keeps the Zak inside each line as source, skipping over strings, comments and brackets. A line that can't be read stops the reading, as a syntax error does in Zak; mistakes in how the lines fit together are all reported at once, by line.
* **A `Yack code`** is `{ name, statements : Array (Statement code), labels : Dict String Int }`. Statements are one flat list, the way the conversation runs; a label is a statement of its own. `if` and `else` become `If { otherwise }` and `Else { endif }` jumps by index. `-> exit` jumps one past the last statement. A statement knows its line, its label and its position there (the label's own line is 0), the stable part of its once flag's key.
* **Compiling** (`Engine.Yack.Compiler.compile`) turns `Yack String` into `Yack Value`. elm-zak's API has `run`, `call` and `startThread`, and no way to parse a fragment, which is enough: each condition, text and speaker becomes `return function(): return (<expr>) end`, each code block `return function():\n<code>\nend`, run once to get the function back. Each piece is padded with newlines so it starts on its `.yack` line, so Zak's positions are the `.yack` lines, at compile time and when the function runs. Zak looks names up only when the code runs, so the pieces compile before `boot()` has defined `Sheriff` and the rest.
* **Loading:** the manifest has a `yacks` bucket (`Yacks/*.yack`, by name), fetched as text. `Boot.compileYacks` parses and compiles them before `Boot.run`. A mistake is `BootError.YackErrors`, which skips `Boot.run`, so the game stops at boot.

The first design ran the dialog itself as a Zak thread and emitted the whole file as one Zak source to include back. It was built and reverted (`df4b196`, reverted in `4fa6db5`): the source round trip and the runner's state in Zak globals were workarounds for that choice.

## Where conversations live, and who runs them: `Engine.Conversation`

`Yack.start` is a native, and natives only see `World Game`, so the conversations live in `Engine.Game`, which the Zak world carries, as one field, `conversations : Conversations`. `Engine.Conversation` holds that state and the runtime that plays it, generic over `World game`, as `Engine.Actor` and `Engine.Scene` are, so `Engine.Game` can import it. What it needs from the game comes through a `Host`; `Game.conversationHost` is the one for `Game`. `Engine.Natives.Yack` only gives scripts `Yack.start`, `Yack.stop` and `Yacks`.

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
type alias Conversation =
    { yack : Yack Value -- the yack it runs
    , actor : ActorId -- DeloresDev's actor1: the player's side; it parrots, and the once flags are its own
    , other : ActorId -- DeloresDev's actor2, for the start and end handlers
    , next : Int -- the statement to run next; a label is a statement, so this is all the position there is
    , menu : List Choice -- the choices collected so far, in source order, at most one per slot
    , parrot : Bool -- whether the player says the picked choice; on by default, as in TWP
    , waiting : Waiting
    }

type alias Choice =
    { slot : Int -- 1 to 9, the number key that picks it
    , text : String -- already evaluated, as shown
    , target : Int -- its label's statement index, or one past the end for `-> exit`
    , statement : Int -- its own index, for its once flag
    }

type Waiting
    = Ready -- run statements this frame
    | Silence -- a say, a pause or a menu's first choice whose conditions held, until no one is talking
    | ThreadEnd Value -- a code block's thread, or Game.on_yack_started's
    | Pause Float -- `pause`: the seconds left
    | ActorIdle ActorId -- `waitfor`: until the actor stops walking and talking
    | Pick -- the menu is showing, until the player picks
```

## Running

`Main` calls `update` every frame, right after the threads run, so it sees a thread that ended this frame and a `Yack.start` a script just called. It runs statement after statement until one has to wait. The runner only calls itself (`run` over `step`), and takes at most `maxStepsPerFrame` (1000) steps in a frame, so a loop of gotos with nothing to wait on ends with an error, not a hang, and can't overflow the stack.

| Statement | What the runner does |
|---|---|
| Say | Waits for `Silence`, then evaluates speaker and text and calls `Motor.say` directly, in the speaker's talk color, as `Actor.say_line` does. Doesn't wait for its own line (section 6, question 1). Any actor can speak, in the conversation or not. |
| Choice | If its conditions hold and its slot is free, adds it to `menu`: each slot shows its first passing choice (section 4). The first choice of a menu waits for `Silence` first. |
| Label, end of file, any other statement after choices | With a `menu`, shows it and waits for `Pick`; otherwise carries on (a label) or ends (the end). The menu shows once the last line is over, since its first choice waited for `Silence`. |
| Code `{ }` | Starts it as a thread of `Engine.Conversation.yackThreadsOwner` and waits for `ThreadEnd`, so `Thread.wait_for` and the other waits work inside it. It doesn't wait for earlier speech. |
| `pause` | Waits for `Silence`, then `Pause`, counted down by the frame's `dt` from the frame after it starts, as `Thread.wait_for` is. |
| `waitfor` | Evaluates its actor and waits while it walks or talks (`ActorIdle`); an actor the game doesn't have ends the wait. |
| `if`, `else` | A failed `if` jumps to `otherwise`, an `else` to `endif`. Neither ends a menu being built, so an `if` can sit among choices. |
| `parrot`, goto | Handled on the spot. |

* **Conditions** are called left to right and ANDed, stopping at the first `false`, as TWP's `acceptConditions` does. One giving anything but `true` or `false` is an error: Zak has no truthiness.
* **Picking** (`choose`, keys 1–9 or a click) spends the choice's `[once]`, has the player say its text if parrot is on, and jumps to its target. The next say, pause or menu waits for the parroted line. A slot the menu doesn't have does nothing.
* **Once flags:** a saved game keeps the `once` and `showonce` ones (`Engine.SaveGame.SaveGame`, `Conversation.restoreOnceFlags`). `once` is spent when the statement runs (a choice's when it's picked), `showonce` when the menu shows. TWP only spends a choice's `once` (`CondStateVisitor`), but DeloresDev puts `[once]` on 13 say lines and gotos. A flag's key is `OnceKey`: the yack, the player's side's name, and the statement's label and position there, so editing a yack only moves the flags of the label edited. `once` and `showonce` flags outlive the conversation, in `Conversations`.
* **A conversation ends** at `-> exit`, past the last statement, or by `Yack.stop()`. Ending clears it, stops `Engine.Conversation.yackThreadsOwner`'s threads (so a thread a code block started stops too: one that must outlive the conversation is started with `Scene.start_thread`), and starts `Game.on_yack_ended` as a thread of the current scene.
* **A runtime error** in a condition, text, speaker or code block before its first wait is logged with the yack's name and the statement's line, and ends the conversation.
* **Input:** while a conversation runs, `Main` ignores clicks, hover and drags on the scene and hides the inventory (`Main.isInputOff`), but the menu still takes clicks, and keys 1–9 go through `shortcutKey`. `Engine.Game.hasInputOffThreads` stays as it is.

## How scripts start a conversation and wait for it: `Yack.*`

```
Yack.start(Delores, Willie, Yacks.Willie)                 # from "start"
Yack.start(Delores, Natalie, Yacks.Natalie, "returning")
Thread.wait_while_yacking()                               # breakwhileyacking
Yack.stop()                                               # endYack
```

* **`Yacks`** is a constant table with one field per file, each holding the file's name. A typo (`Yacks.Wilie`) fails at the field read.
* **`Yack.start`** doesn't wait. Starting while a conversation runs is an error, as a cutscene inside a cutscene would be.
* **`Thread.wait_while_yacking()`** is a waiting native, like `Thread.wait_while_talking`, that checks `Conversation.isRunning`.
* **`Yack.stop()`** ends the conversation; cutscene override will use it.

## The start and end handlers: `Game.on_yack_started`, `Game.on_yack_ended`

```
Game.on_yack_started = function(actor, other): ... end
Game.on_yack_ended = function(actor, other): ... end
```

They follow the `Game` table's rule (`design/Event API cleanup.md`): a world event the game reacts to game-wide, named in the past tense. Native tables like `Yack` hold only engine functions. They're DeloresDev's `_startYack`/`_endYack` (section 3). `on_yack_started` runs as a thread of the conversation, which waits for it before its first statement, so the first line doesn't start while the actors are still turning; an error before its first wait is `Yack.start`'s.

## The menu: `Engine.Ui.ChoiceMenu`

```elm
view : { choose : Int -> msg, color : Color } -> List Conversation.Choice -> Html msg
```

* Named after the widget, as `VerbMenu` and `SayLine` are. It owns no state; `Main` draws it while `Conversation.menu` gives one.
* Clicks are DOM `onClick` events, not hit tests: the browser places the menu and finds the row.
* The hovered row turns yellow in CSS (`:hover`), as in DeloresDev. The CSS is `.choice-menu` in `misc/game.css`.
* The rows use the player's talk color, or white without one: verified, `_showYackChoices` (`YackHelpers.dinky:239-274`). The font is the say lines' (`YACK_FONT`, NokiaSmallBold, `Boot.dinky:107-108`).

## Known limitations

* **A code block that fails after its first wait** is dropped by `Zak.tick`, and `Main.tickZak` logs its error with the `.yack` line but not the file: a thread's error carries no file. The conversation then carries on as if the block had ended, since `Zak.isThreadRunning` can't tell a failure from an end. Fixing it needs `Zak` to say which thread failed (`design/Unimplemented.md`, Issues).

# 9. The Delores port

## Shared pieces

* **`delores/Globals.zak`:** `Globals.dinky`'s globals and the yacks' `YACK(x)`, each declared once: `hired_lenore_state`, `letter_mailed`, `dont_call_d`, `received_stamps`, `natalie_seen_work`, `knows_about_invicted` (DeloresDev's spelling), `heard_about_job`, `a_reno_counter`, `a_who_counter`, `asked_for_coroner_time`, `told_coroner_time`, `heard_about_count`, `see_loop`.
* **Clues:** `heard_about(subject, force = false)` flashes the screen half white and plays `learn_clue` the first time Delores comes across a subject, or every time with `force` (the flashbacks); the scenes call it. `has_heard_about(subject)` is for the yacks' conditions. `heard_about_count` counts every announcement, forced ones included, as DeloresDev's does; Morena's "noticed anything odd?" is its only reader.
* **`Game.on_yack_started`** (`YackHelpers.zak`): the two face each other when both are in the current scene, except one with `no_yack_face`, `true` or a function of the actor (Natalie's: while she types), read as DeloresDev's `getValue` does. Chuckie, Leonard, Lenore and the Coroner have it; Dave's cooking locks his facing. The actors' and the scene's `beginYack` aren't ported: only Dave has one, which moves his eyes (`actorEyesLook`, not ported).
* **`Game.on_yack_ended`:** each actor's own `end_yack(self)`, if it has one: the Sheriff and the Coroner turn front. The SheriffsOffice's own `startYack`/`endYack` aren't ported: DeloresDev never calls `startYack` (it calls `beginYack`), and `endYack` restarts the fussing, which returns at once since it's still running, except with the Sheriff in jail, where it starts a second pleading thread.
* **`Actor.remove(actor)`** is DeloresDev's `actorAt(actor, Void, ...)`: the actor leaves every scene until `Actor.place` puts it back. Willie after his goodnight, the Sheriff when the Coroner finds him gone. AStreet puts Lenore's family straight in the Bank, which its `enter` seats them in anyway.

## The yacks

Every file drops its `init` label (the variables are in `Globals.zak`) and any label that only exits. Speakers are the actors' names (`Sandy:`); `other:` becomes the actor it stands for.

| Yack | Started by | Changed from DeloresDev | Not ported |
|---|---|---|---|
| Willie | `MainStreet.meet_willie` (`WillieMeetTrigger`) | | waiting for a photo being taken first |
| Chuckie | his talk-to | | |
| Dave | his talk-to | his empty `main` dropped | |
| Sandy | the Diner's `enter` on the first visit (`start_first_time`), her talk-to (`returning`) | her sink dip is `{ x = 0, y = 10 }` (DeloresDev's y points up) | |
| Leonard | his talk-to | his ramble restarts through `QuickiePal.start_ramble` (a scene thread) | |
| Natalie | the opening (`start_assignment`), her talk-to (`returning`), giving her a photo (`see_work`) | `401k` is `retirement`; `last`'s ternary is an `if`/`else`; `assignment_done` only exits; `start_assignment` has no camera zoom | the turn-in, `nope`, `ok_quit`, `end_game` |
| Lenore | her talk-to, showing her the bank sign's photo (`show_photo`) | the opening is an `intro` label entered by `-> intro [once]`; the dead `yackChoices() == 0` "Nice weather." and its `weather`, the commented choice and the repeated photo choice dropped; the teller's `chuckie` is `bankteller_chuckie` | her `takefrom` of the nickel |
| Sheriff | his talk-to | the dead `talked_to_lenore` line dropped | |
| Coroner | his talk-to | the `// TESTING` re-set dropped | `actorFastWalk` |
| Morena | her talk-to (`start`) | DeloresDev's `== start ===` and `== abandoned_circus ===` are proper labels; the commented-out camera zooms stay out | |

# 10. Decisions

* **2026-10-19:** the menu is an HTML view at the bottom of the scene, growing upward, in Elm next to the other `Ui/` views, not drawn by script. Choice indexes are 1-based. Our files go in `delores/Yacks/*.yack`, in the format of section 7. (The runner as a Zak thread, decided the same day, was replaced on 2026-10-23.)
* **2026-10-23:** an Elm runner; the Zak pieces compiled one by one; `Yack.start`/`Yack.stop`, `Thread.wait_while_yacking`, `Yacks` and the `Game.on_yack_started`/`on_yack_ended` handlers; `Engine.Ui.ChoiceMenu`. `Yack.start` while a conversation runs is an error. The once-flag key is yack, actor name, label and position.
* **2026-10-23 (Phase 3):** a `[once]` on any statement is spent when it runs; `[showonce]` and `[temponce]` only go on choices.
* **2026-10-23:** `no_yack_face` is a field, not a facing lock, after Leonard, the Coroner and Natalie showed a lock doesn't fit an actor that walks. A code block's threads stop with the conversation; Leonard's ramble restarts through `Scene.start_thread`. The Coroner's fast walk, Natalie's opening and turn-in, and Morena are deferred; Lenore's dead code is dropped.
* **2026-10-26:** `Actor.remove` for DeloresDev's `Void`. The SheriffsOffice's yack hooks aren't ported. `invicted` keeps DeloresDev's spelling.
* **2026-10-26:** the runtime and its state in `Engine.Conversation`, generic over `World game` through a `Host`; the earlier types-only `Engine.Conversation`, with the runner in `Engine.Natives.Yack`, was the wrong partition.
* **2026-10-27:** Natalie's opening (`start_assignment`, `games`, `excited`), started by `Boot.zak`'s `start_opening` inside its cutscene. It changes scene partway, through the AStreet door's `verb_use`: the conversation's threads and the cutscene's survive the change, as only the scene's own stop. Its camera zoom isn't ported (`design/Unimplemented.md`).
* **2026-10-27:** Morena's yack, with the BookStore. Its `[showonce]` see-loop choices drop out once the menu has shown them, so picking anything else ends the loop, as in DeloresDev.
* **2026-11-03:** a pause and the menu wait for the line before them, as a say does (section 6, question 1). The menu showed during Natalie's first line of the opening, and picking a choice put the player's line on screen next to hers.
* **2026-11-05:** the `once` and `showonce` flags are saved with the game, keyed by yack, actor, label and position (`design/Save Games.md`, "Yacks"); `temponce` ones aren't.
* **2026-11-17:** `[temponce]` is gone from the engine (`design/Unimplemented.md`, "Won't do"). Natalie's two choices that had it keep their other conditions: "Want to see my work so far?" stays until it's picked (`natalie_seen_work`), and "How long will this assignment last?" can be asked again.

# 11. What's still waiting

* **Natalie's turn-in** (`assignment_done` onward): the completed stories kept between sessions, quitting (`ok_quit`) and the ending.
* **The Coroner's fast walk** (`design/Unimplemented.md`).
