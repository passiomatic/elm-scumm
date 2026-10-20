# Yack (dialog trees)

This document covers how DeloresDev handles dialog trees, which its code calls **Yacks** (`.yack` files). It is based on two sources:

* **DeloresDev** (`~/Projects/DeloresDev`): the 11 real `.yack` files, the Dinky scripts that drive them, and the strings in the shipped engine binary. The engine itself is closed-source.
* **ScummVM `engines/twp`**: the C++ Thimbleweed Park reimplementation (`yack.cpp`, `dialog.cpp`, `enginedialogtarget.cpp`, `genlib.cpp`), fetched via `gh api`.

This is a research log, not a finished spec. It separates what is **verified** (read in source, files or binary strings) from what is **inferred**. The public Dinky API that Dinky sources use is what guides the port. TWP is a reference for runtime *semantics* only; it is not authoritative for DeloresDev-specific behavior.

Status: nothing is implemented yet. `Game/SystemHelpers.zak:98-101` notes that `breakwhileyacking` and the whole Yack system are not ported.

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

Our copies of the MainStreet and Diner calls are in `Game/Scenes/MainStreet.dinky:370-371` and `Game/Scenes/Diner.dinky:191`.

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

* **Parser:** line-based, with one matcher per row of the section 2 table (minus the constructs section 8 drops). `if` is written as in Zak and turned into conditional jumps. Condition text and `{…}` code are found by bracket matching and compiled by Zak itself (section 8, "Reusing Zak without new API"). As built, see section 9.
* **Runtime:** modeled on TWP's loop (section 4), with the section 5 bugs fixed:
  * Once-tracking on every statement type.
  * Fractional pauses.
  * Code blocks run as awaited Zak threads.
  * A working `waitfor`.
  * Only say lines wait for earlier speech (section 6, question 1).
* **API:** the Dinky natives and callbacks from section 3, so the menu stays script-drawn as in `YackHelpers.dinky`.
* **Before designing the runtime:** open question 2 (choice index base) needs an answer, ideally by testing the real DeloresDev app. The minor parts of question 1 can be checked in the same session.

# 8. Fit with Zak

Can the yack syntax reuse Zak for its conditions and code, and what in it is unnecessary? This section is based on the 11 files (section 2), the Zak guide (`../elm-zak/guide/language`) and the names already ported in `Game/`.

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
| 8 | **`[once]` vs Zak's `once()`.** Zak already has a global `once()` function (`Game/SystemHelpers.zak:484`). A bare `once` evaluated as a Zak expression gives a function, not a `Bool`. | Match the keywords exactly first; only other bracket text is treated as Zak. |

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

The whole file is emitted as one Zak source that returns a table of these functions (`return` at the top level hands the value to the host), and `Zak.run` runs it once at load. Zak does the parsing and reports the errors. If each snippet is emitted on the same line number it had in the `.yack` file, padded with blank lines, Zak's error lines point straight at the yack line. Columns are off by the wrapper.

Threads constrain the runtime. A Zak function can only wait when it is called as a statement inside a thread (guide, `Threads.md`), so a code block called through `Zak.call` from Elm can't wait. This points toward running the dialog itself as a Zak thread: code blocks are then just called, `breakwhileyacking` becomes `Thread.join` and `endYack` becomes `Thread.stop`. Decided: the runner is a Zak thread (section 9).

# 9. Decisions and roadmap

## Decisions (2026-10-19)

1. **The runner is a Zak thread.** Elm only reads and compiles `.yack` files. Code blocks are called as statements inside the thread, so they can wait. `breakwhileyacking` becomes `Thread.join`, and `endYack` becomes `Thread.stop`.
2. **The menu is an HTML view** placed at the bottom of the scene, growing upward. It lives in Elm next to the other `Ui/` views, not drawn by script as in `YackHelpers.dinky`.
3. **Choice indexes are 1-based**, as the `_addYackChoice` docs say. We build both ends, so open question 2 no longer blocks anything.
4. **Our files go in `Game/Yacks/*.yack`**, in the format from section 8.

## Roadmap

1. **Parser and compiler** (`src/Engine/Yack.elm`). Done; see below.
2. **Minimal runtime, piloted on Willie.** Done; see below. Dave's file comes next.
3. **Conditions and once-tracking, piloted on Chuckie and Dave.** Chuckie's talk-to should also fix his missing default-verb boot warning.
4. **Code blocks, `pause`, `waitfor`, `parrot` and `if/else`, piloted on Sandy.** This unlocks her glass and retires the "Photograph Ransome Poster" debug stand-in.
5. **The remaining files, in puzzle order:** Leonard, Natalie, Lenore, Sheriff and Coroner, Morena.
   * Natalie's turn-in waits for somewhere to store completed stories between sessions.
   * Her `start_assignment` waits for cutscenes.
6. **Clean-up:** the debug stand-ins, the puzzle chart and `design/Unimplemented.md`.

## Phase 1: `Engine.Yack`

* **API:**
  * `parse : String -> String -> Result (List Error) Yack`, given the file's name and its source.
  * `toZak : Yack -> String`.
  * `errorToString`.
  * A `Yack` is `{ name, statements : Array Statement, labels : Dict String Int }`.
* **Statements are one flat list,** the way the conversation runs. A label is a statement of its own, and it ends the menu being built. `if` and `else` become `If { otherwise }` and `Else { endif }` jumps by index.
* **How it reads:** with elm/parser, modeled on elm-zak's own parser. It keeps the Zak inside each line (texts, conditions, code blocks) as source, skipping over strings, comments and brackets. A line that can't be read stops the reading, as a syntax error does in Zak. Mistakes in how the lines fit together are all reported at once, by line.
* **What `toZak` builds:** one Zak source that adds `{ name, labels, statements }` to the `Yacks` table, under the conversation's name (Phase 2). Texts, speakers, conditions and code are wrapped in functions. Each piece sits on its `.yack` line, so a Zak error, whether at load or when a function is called, reports the `.yack` line. `-> exit` jumps one past the last statement.

### Rules beyond section 8

* **Label names are Zak names, not keywords.** They become fields of the `labels` table. Natalie's `401k` needs renaming.
* **A label name can't appear twice.** Lenore's second `weather` and `chuckie` need renaming, which removes TWP's "first label at or after the goto" rule.
* **`if` is Zak's:** `if cond:`, `else if cond:`, `else:` and `end`, nested as needed. The condition is a Zak expression, or `once`, `showonce` or `temponce` on its own. Each block starts on the line after its `:`, and a label can't be inside one, so Lenore:18-32 needs restructuring (section 8).
* **In a say's or a choice's text, the first `[` outside brackets starts the conditions,** so an index goes in parentheses: `Lenore: (lines[0])`.
* **`parrot` takes `on` or `off`.** `#` comments can also end a line, and `//` is an error.
* **Strings in yack lines and code blocks stay on one line.** Zak allows multi-line strings, but no yack needs one.
* **A code block that never closes is reported at the end of the file,** where the reading stopped, not at its `{`.

## Phase 2: the runtime, piloted on Willie

Walking into MainStreet's `WillieMeetTrigger` plays Willie's conversation as in DeloresDev: Delores walks over, they talk, the player picks one of two choices, Delores repeats it, then Willie walks off and she says "Night Willie!". Verified live in Chromium, with both a click and a number key.

* **Loading.** A `.yack` file sits in `Game/Yacks/` and is fetched with the `.zak` sources (`scripts/manifest.py`). At boot, `Engine.Boot.compileYacks` turns each one into Zak with `Engine.Yack.toZak`, before any Zak runs. A file with mistakes fails the boot, with its path and lines. `Boot.zak` then includes it like a `.zak` file: `include("Yacks/Willie.yack")`.
* **Naming.** Including a conversation adds it to the `Yacks` table under its file's name, so a script refers to it as `Yacks.Willie`, apart from the actor `Willie`. The compiled source is `Table.set(Yacks, "Willie", { ... })`, which is valid Zak whatever the file is named.
* **Starting.** `start_yack(actor1, actor2, Yacks.Willie, label = "start")` (`Game/YackHelpers.zak`) starts the runner as a thread of its own owner, `Engine.yackThreadsOwner`, through the `_start_yack` native. It doesn't wait: it gives back the thread, so `Thread.join(start_yack(...))` is DeloresDev's `startYack(...)` followed by `breakwhileyacking()`. A missing label is an error naming the conversation and the label.
* **Input.** While a conversation runs (`Engine.isYacking`), input counts as off (`Engine.isInputLocked`): no walking, no verbs, no hover text. The inventory is hidden, as DeloresDev's `_startYack` hides it.
* **The runner** is Zak (`_run_yack`). It goes through the statements from the label, falling into the next label at the end of one. A label ends the choices gathered so far, and so does the end of the statements. When the menu shows:
  1. It waits for the last line to end.
  2. It shows the menu and waits for a pick.
  3. The player repeats the picked choice.
  4. It jumps to the choice's label.

  Only the first choice per slot is shown. A say line waits for the conversation's line before it; nothing waits for the last one, so a script after the conversation can walk the actor off while the line is still being said. At the start, the two actors face each other (`_face_toward`).
* **The menu** (`Engine.Ui.YackMenu`) is HTML at the bottom left of the scene, growing upward, in the selected actor's talk color, with the line under the mouse in yellow. It isn't an effect: the runner keeps the texts it shows in the global `_yack_choices`, which Elm reads, and waits for `_yack_chosen`, which a click or a number key from 1 to 9 sets. It only shows while a conversation's thread is running, so a runner that fails doesn't leave it up.
* **Not yet:**
  * Statements a later phase brings (conditions and once-markers, code blocks, `pause`, `waitfor`, `parrot`, `if`) stop the conversation with an error naming the statement and its line.
  * Also left out until a file needs them: `end_yack`, the `player`/`other` globals, and the `beginYack`/`endYack` hooks.
  * DeloresDev sends Willie to `Void` at the end; Zak has no table for it, so `meet_willie` hides him with `Actor.set_visible(Willie, false)`.
  * `meetWillie`'s wait for a photo being taken (`breakwhile(GLOBAL(taking_photo))`) isn't ported.

