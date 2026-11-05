# Stories

How DeloresDev's story system works, what we port, and where the work stands. It's a working design log, like the other `design/` docs. For which puzzles lead to which story, see `design/Puzzle Dependencies.md`.

**Sources:** DeloresDev's scripts in the local checkout (`~/Projects/DeloresDev/Scripts/`):
- `Rooms/Note.dinky` (**Note**): the story state and the assignment close-up;
- `Inventory.dinky`: the camera's `takePhoto`, the photo item and the assignment;
- `Rooms/Nickel.dinky` (`checkPhotos`) and `Yacks/Natalie.yack`: Natalie's review and the turn-in;
- `Boot.dinky` and `Settings.dinky`: the call at boot and the debug settings.

## How it works

The game is a photography job:
1. **The assignment.** Natalie's assignment lists **5 stories** for this session.
2. **Shooting.** A photo counts when its subject's `for_story` names one of them; the story is then ticked off.
3. **Turning in.** With 5 ticked, Delores turns the assignment in to Natalie. The ticked stories are saved as completed, and the session ends.
4. **The next session** deals 5 of the stories not completed yet.
5. **The ending.** There are 30 stories, so it takes six sessions. The turn-in that leaves none uncompleted plays the ending.

Most puzzles exist to make a story's subject photographable.

### The story state (`Note.dinky`)
- **Data.** `story_master_list` holds the 30 story keys "in order of difficulty", in six groups of five. `story_data` maps each key to its line on the assignment. `old_timey` has a line but isn't in the list, so it's never dealt.
- **Three arrays:**
  - `completed_stories`: every session's, persistent;
  - `active_stories`: this session's;
  - `active_photos_taken`: the active ones photographed so far.
- **`createStories`** (Note:103-159) runs once at boot (`Boot.dinky:132`):
  1. A ripple shuffle: each neighboring pair swaps on a coin flip, so a story moves at most one place earlier.
  2. The completed stories are filtered out, and the first 5 left are kept and shuffled. A session therefore deals roughly from the easiest stories left.
  3. Fewer than 5 left (a safety net) tops the deal up with random completed ones.
  4. All 30 completed (a crash before the ending) starts over.
- **Queries:**
  - `isActiveStory(list)` and `isStoryIn(story, list)` take a comma-separated list, since a `for_story` can name several stories (`"thimbleweed_county,videogames"`);
  - `isStoryPhotographed`;
  - `isDone`: 5 photographed, counting stories, not the photos Delores holds;
  - `totalLeftToTurnin`.
- **Updates:**
  - `takePhoto(story)` records an active story;
  - `saveGame` is "the only place data is saved": it merges the photographed stories into `completed_stories` and saves them, with `bathroom_power`, as private prefs.

### Taking a photo (`Inventory.dinky:98-231`)
1. **Refusals:** no film left; the dark Bathroom; a duplicate shot (keyed on the subject's key, scene, name and story).
2. **A new photo** clones `Inventory.photo`, with `photo_of` (article plus `photo_name` or name), `photo_good` (its story is active) and `keep_photo`.
3. **The shot:** Delores walks to the subject's `usepos2`, its `<key>PhotoSpot` or the subject itself (ours: its `photo_spot` or the scene's `<key>PhotoSpot`, which the scene files have in place of every `usepos2`), or just turns (`photo_no_move`/`photo_dir`). She plays the `take_photo_*` animations at the subject's `photo_reach`. There's a flash, and the photo is picked up.
4. **Scoring:** every story in `for_story` goes to `Note.takePhoto`. If one is active, the assignment icon bounces and she says a "good shot" line. Otherwise the subject's `bad_story` gives a hint: either one `[story, line]` pair or a list of them, the first whose story is active and not photographed yet.

### The photo item (`Inventory.dinky:261-288`)
- "It's a photo of %s."
- It can be tossed into an `is_trash` object, unless it's good or `keep_photo` ("I'd better hold onto this one.").

### Natalie (`Nickel.dinky:118-186`, `Natalie.yack`)
- **The review** ("Want to see my work so far?") grades each photo, then throws away the photos that are neither good nor kept.
- **"I think I'm done"** (when `isDone`) calls `saveGame`. Then comes either the ending or "The prototype is now over."
- **Film:** she gives +3 shots when 2 or fewer are left.

## Plan and status

| Phase | What | Status |
|---|---|---|
| 1 | Story state: `Delores/Note.zak`, `String.split` in elm-zak, `FORCE_STORY`, reading the assignment as a stand-in | done |
| 2 | Photos: `Items.photo`, the rest of `camera.take_photo` | done |
| 3 | Content: the story fields (`for_story`, `bad_story`, `photo_name`, `photo_reach`, `no_photo`, `article`, `is_trash`, `keep_photo`) on the four ported scenes' objects and actors, and the MainStreet subjects they need | done |
| later | With the Nickel: Natalie's review and turn-in, persisting `completed_stories`, the real assignment close-up | |

### Phase 1: what's where
- **`Delores/Note.zak`.** A plain `Note` table (DeloresDev's Note is a close-up room, which we don't have), so calls keep DeloresDev's shape: `Note.is_active_story(...)`. Its state is private, in `_`-prefixed globals.
  - **Functions:** `create_stories(force_story)`, `active_stories()` (a copy), `story_text(story)`, `is_active_story`, `is_story_photographed`, `is_story_in`, `take_photo`, `is_done`, `total_completed_count`, `total_tasks_count`, `total_left_to_turn_in`, `save_game`.
  - **`is_active_story(nil)`** is `false`, for a subject without a story.
- **`String.split(string, separator)`** (elm-zak) splits the comma lists. Dinky's `strsplit` takes a single-character marker; ours takes any separator.
- **`Delores/Boot.zak`:**
  - `include("Note.zak")`;
  - `main()` calls `Note.create_stories(FORCE_STORY)` right after `Actor.select(Delores)`, as `Boot.dinky:132` does.
- **`FORCE_STORY`** (DeloresDev's `DEBUG(force_story)`) adds a sixth story, to test a story that isn't dealt. A misspelled name stops boot with `FORCE_STORY: '<name>' is not a valid story.`
- **Reading the assignment** (`Items.assignment`'s `verb_read`) is a stand-in for the close-up: Delores says each active story's line, with "Got it." after the photographed ones (our text).

### Phase 2: what's where
- **`Items.camera.verb_take_photo`** (`Delores/Items.zak`) is DeloresDev's `takePhoto`:
  - **refusals:** no film, or a subject already photographed (`_photos_taken`, keyed on the subject's `_key`, `_scene_id`, photo name and `for_story`), with "them" for an actor (`is_actor`);
  - **the new photo:** a `Table.clone` of `Items.photo`, with `photo_of` (the article and `_photo_name`: `photo_name`, else `name`), `photo_of_key`, `photo_good`, `keep_photo` and `photo_for_story`;
  - **the shot, with input off:** an item turns her around; `photo_no_move` turns her to `photo_dir` (a direction) or towards the subject (`face_toward`); otherwise she walks to the subject. Then the `take_photo_*` animations at `photo_reach`, the `start_taking_photo`/`done_taking_photo` hooks (called as `subject.hook(subject, photo)`), and the photo goes into the inventory;
  - **scoring:** each story of `for_story` goes to `Note.take_photo`. An active one says a "good shot" line. Otherwise she says the first `bad_story` hint (one pair or a list, told apart with `is_string`) whose story is active and not photographed yet;
  - **film:** the "two shots left" and "one shot left" warnings wait for her current line to finish.
- **`Items.photo`:** "It's a photo of %s."; `verb_toss` into anything `is_trash`. A good or kept photo stays.
- **`is_actor(value)`** (`Shared/ActorHelpers.zak`, DeloresDev's `isActor`): `_base_actor` now carries `_is_actor = true`, as items carry `_is_inventory`.

### Phase 3: what's where
- **The four scenes** carry DeloresDev's story fields on every object that has them. The full list is in each scene's file, next to the object.
  - **Alleyway:** the Ransome poster ("ransome"), the poster edge (two "ransome" hints, the second after looking at it), the trash can ("trash", `is_trash`, the "round" and "disgusting" hints), the box (the "cats" hint), the ThimbleCon poster ("thimblecon").
  - **AStreet:** notes 2 and 5 ("trash"), note 7 ("poetry"), notes 1, 6 and 10 (hints), the burning trash can and the dumpster ("trash", `is_trash`, "disgusting" hints), the bottle ("trash"). Each note's headline now carries its article ("an official notice").
  - **MainStreet,** with 15 objects added: the Thimbleweed sign ("thimbleweed_county,videogames"), Willie's watch sign ("tiny_clock"), the PillowBear door and sign ("pillow_bears"), three traffic cones ("road_safety"), the bank's job posting (`keep_photo`, marks its photo `bank_sign_photo`), the realtor's office (the "mansion" hint), the hydrant's hints, and the shops and exits with their names and lines.
  - **Diner:** photo names, and the fireballs' "danger_job". With the valve cranked, Dave is a "danger_job" subject too ("Dave and the fireballs", `Diner.animate_fireball`).
- **Items:** the bottle is "trash" too.
- **Characters:** Lenore's photo name; Chuckie refuses a photo until he gets a present (his own `verb_take_photo`).
- **Two-object verbs,** two fixes to match DeloresDev, both needed by Chuckie:
  - `_drag_sentence`: the label comes from the noun whose `can_` accepted, but the target runs the verb whenever it has it (real `dragInventory`, `UIHelpers.dinky:227-260`). The camera on Chuckie reads "Take photo of Chuckie" and runs Chuckie's verb.
  - `_call_verb`: `noun1` runs a two-object verb when it has no `can_*`, or one that accepts `noun2` (real `_callVerb`). Only the drag's search requires a `can_*`.

### Divergences, deliberate
- **No sessions** (`design/Save Games.md`). DeloresDev's turn-in ends a session by quitting the game (`Natalie.yack:139-176`), and the next launch deals 5 new stories from two private prefs, `completed_stories` and `bathroom_power` (items 3-5 above). Sessions are Delores's own, and the engine's save is for any game, so here the turn-in will deal the next 5 stories and play goes on. `_completed_stories` is plain script state, which the save keeps, and there are no prefs. When the turn-in is ported, Natalie's "The prototype is now over." choice loop and her quit lines ("Play again and I'll have more photos for you to take.") get rewritten. Until then, nothing calls `save_game`, and `_completed_stories` lasts until the page reloads.
- **Forcing an already-dealt story** leaves the assignment alone. DeloresDev appends it anyway and lists it twice.
- **Arrays.** DeloresDev's `arrayresize` (only ever used to keep the first 5) and its four `arrayremovefirst` calls are `Array.slice`; `arrayfindremove` is `Array.remove`.

### Not ported
- `bathroom_power`: no Bathroom yet. With no sessions, the Bathroom's power is plain scene state, which the save keeps.
- `DEBUG(watch_ending)`, `DEBUG(unlimited_photos)`, `DEBUG(retake_photos)`.
- `debugCompleteAllAssignments`.
- **From the camera:**
  - the assignment's bounce (`bounceInventory`): deferred. The flash is `Scene.flash`, and the shutter and toss sounds play;
  - the dark Bathroom's refusal: no Bathroom yet;
  - `subject.photo_taken`, which DeloresDev sets: no script reads it.
