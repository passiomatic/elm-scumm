# Talking

How a character's mouth moves while it talks: what DeloresDev does, what TWP does, and what this engine does. A working design log, like the other `design/` docs.

## The heads

Every talking character's costume has alternative head layers, `head1` to `head6`, one mouth shape each. Most have 6; Chuckie and Peter have 5. They're in the `stand_*`, `walk_*` and `reach_*` animations and some gestures. Natalie's front-facing ones:

| head1 | head2 | head3 | head4 | head5 | head6 |
|---|---|---|---|---|---|
| closed | slightly open | open, teeth | wide, teeth and tongue | tall "O" | small "oo" |

DeloresDev's scripts only set the resting state: `base_actor.hideDefaultLayers` (`Scripts/Helpers/ActorHelpers.dinky:22-35`) shows `head1` and hides `head2` to `head6`. Nothing in the scripts touches the heads while a character talks, so DeloresDev's engine animates them itself. Its source isn't public.

## TWP

ScummVM's `engines/twp` (`motor.cpp`, `object.cpp`, `lip.cpp`):
- `Talking::onUpdate` reads a `.lip` file, timed letters, and shows the head for the current one: A→1, B→2, C→3, D→4, E→5, F→6, G→1, H→4, X→1 (`letterToIndex`).
- `Object::setHeadIndex(i)` shows `head{i}` and hides the other heads; it does nothing when the layer doesn't exist.
- `Talking::disable` goes back to `setHeadIndex(1)`.
- Without a `.lip` file (`Lip::letter` returns `'A'`), the mouth stays closed.

TWP's game data has a `.lip` file for every voiced line (`ggpack2`/`ggpack3`). DeloresDev has no voice and no `.lip` files, yet its characters move their mouths: its engine makes the movement up.

## DeloresDev, measured

From two recordings of DeloresDev, 2026-10-15, at about 60 fps: Natalie at the Nickel News (`mouth anim.mp4`, 36.8 s), and Leonard at the QuickiePal (`mouth anim 2.mp4`, 21.6 s), whose lighting changes during the clip. Each frame's mouth was classified by fitting the character's own sprite-sheet heads onto the video (scale, position, and the lighting tint per frame from the rest of the face).

| | head1 | head2 | head3 | head4 | head5 | head6 | Beat |
|---|---|---|---|---|---|---|---|
| Natalie, 132 picks | 21% | 25% | 17% | 15% | 21% | never | 6.50 frames, 0.108 s |
| Leonard, 59 picks | 19% | 27% | 8% | 24% | 22% | never | 6.67 frames, 0.111 s |
| **Both, 191 picks** | **20%** | **26%** | **15%** | **18%** | **21%** | **never** | |

- **One of `head1` to `head5`, evenly at random:** the shares are within chance of 20% each. `head6` never shows.
- **A new pick every 6 or 7 frames,** about 0.11 s, held for whole multiples of that (13, 14, 19–21, 26 frames). 26% of picks repeat the previous head, near the 20% a fair pick gives.
- **A line starts on any head;** between lines, and after them, the mouth rests on `head1`.
- The five heads match TWP's letters A to E (A→1 … E→5), so DeloresDev may pick random letters A–E. An inference.

A first pass that grouped Natalie's mouths by looks merged `head3` with `head4`, and suggested four heads; fitting the tint per frame, needed for Leonard, separated them.

## This engine

`Engine.Actor.visibleLayers`: while an actor talks, of its heads, `head1` to `head5` (`talkingHeads`), only `talkingHead`'s draws. `head6` isn't one of them: DeloresDev never shows it, so it's an ordinary layer, which the scripts keep hidden. A new one is picked every 110 ms (`mouthBeatMs`), seeded from the actor's id and the time slot, so it's a function of the time alone and two actors don't move their mouths together. `head1` shows when the animation lacks the head picked. When the line ends, or `Actor.shut_up` cuts it short, the layers follow `hiddenLayers` again, which the scripts left on `head1`. An actor whose scripts hid `head1`, resting on another head set, keeps following `hiddenLayers` while it talks.

Checked in Chromium (Delores saying "I don't think she wants to chat right now." in the Diner, 17 screenshots): her five distinct mouths are `head1` to `head5`, in the sequence 3, 4, 4, 3, 4, 2, 5, 2, 2, 1, 1, 4, 5, then `head1` once the line ended.

## Not done

- **Ransome's second head set** (`head_nm1` to `head_nm6`). TWP switches head sets with `setAnimationNames`; Ransome isn't in a ported scene yet.
- **Holding the mouth while the game is paused.** We have no pause screen yet.
