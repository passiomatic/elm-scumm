# Character switching

Maniac Mansion has three kids, and the player can switch between them at any time. This doc plans that for the engine. It follows TWP, which has the same feature, and doesn't depend on Maniac: a game where only one character can be picked, such as Delores, never shows it. Nothing here is built yet. The open choices are listed at the end.

The feature has three parts:

1. **The list** of characters the player can pick, kept by the engine.
2. **A row of heads** on screen, one per character on the list, with a rectangle around the current one.
3. **A click on another head** switches to that character. When they're in another scene, the scene changes behind a blinds-down/blinds-up effect.

## How TWP does it

- **The list:** `actorSlotSelectable(actor, ON|OFF)` marks an actor as one the player can pick (`HotelHelpers.nut:2233-2247`). `actorSlotSelectable(TEMP_UNSELECTABLE)` and `TEMP_SELECTABLE` turn picking off and back on for everyone, for a scripted stretch (`Helpers.nut:1536-1542`). That's not the same as input off.
- **The icons** (`ActorSwitcher`, `engines/twp/actorswitcher.cpp`) sit in the bottom-right corner:
  - Only the current actor's icon shows. With the mouse over it, the others slide out above it in 0.12 s, followed by a gear icon for the options.
  - The list is rebuilt every frame with the current actor first, so the order changes with each switch (`TwpEngine::actorSwitcherSlots`). Actors in the "Void" room are left out.
  - While picking is temporarily off, the icons are drawn half transparent and a click does nothing.
- **The switch:** `selectActor` calls `TwpEngine::setActor`, which:
  - resets the verb (`resetVerb`);
  - calls the game's `onActorSelected(actor, userSelected)`, then the room's one if it has it;
  - then `follow(actor)`: the actor's room becomes the current one (`setRoom`, with its exit and enter), and if the room changed the camera jumps to the actor.

  There's no effect in the engine. A script that wants one adds it.

## Proposal

### 1. The list

- **The engine keeps it** as `Game.selectableActors : List ActorId`, in the order the characters were added, so the row stays in place and only the rectangle moves.
- **A native** `Actor.set_selectable(actor, bool)`, TWP's `actorSlotSelectable(actor, ON|OFF)`, adds or removes a character.
- **A second native**, `Game.set_switching_enabled(bool)`, turns picking off and back on for everyone (TWP's `TEMP_UNSELECTABLE`/`TEMP_SELECTABLE`), for a scripted moment where the kids must stay put but the player still plays. Its name and table aren't settled.
- **Who is left out of the row:**
  - characters in no scene (`Actor.remove`), and later a dead kid, as TWP skips "Void";
  - the whole row, when fewer than two characters are on the list. Delores never shows it.
- **SaveGame saves** the list and the switching-off flag.

### 2. The row of heads

- **A new module `Engine.Ui.ActorSwitcher`**, built like `Engine.Ui.Inventory`:
  - `layout` places the heads in screen pixels;
  - `hitTest` finds the head under the mouse;
  - `entities` draws them as WebGL entities, plus the rectangle around the current character.
- **Unlike TWP, the row is always open**, as asked: every head shows, without hovering.
- **The row is dimmed and a click does nothing** while switching is off or input is off (`Game.input`): during cutscenes, yacks, `Thread.with_input_off`, and while the switch itself runs.
- **The head image:** each character names an animation of their costume, for example `head`, and the row draws its first frame. The engine doesn't hard-code a name: in Delores `head1` is a costume layer (frames such as `rstand_head1`), not something the row could draw on its own.

### Maniac's head art

Maniac's costumes have one `body` layer and no head, but MMD's kid-select screen has all of it. That's Room50, the title screen with START, where the player picks two kids (`Scripts/Room50.ags.txt` in the assets repo):

- **The seven heads** are drawn into Room50's background, not separate sprites. Left to right: Dave, Syd, Michael, Wendy, Bernard, Razor and Jeff. They're 40 px apart, objects 0–6 sit on their centers (x = 39.5 + 40·i, y = 121), and each is about 22×27 px.
- **The rectangle around a picked kid** is a sprite too: frame `room50_966`, a 32×32 white frame. Objects 0–6 show it over each head. `OtherPlayer` turns a kid's frame on when they're picked and off when they're dropped. That's the same look as the switcher's rectangle around the current character.
- **Frames `room50_967`–`973`** are the same seven heads pulling faces (eyes shut, tongue out). Objects 7–13 show them over the heads at random, from the room's timer. They aren't for the switcher.

So the assets tool can cut each plain head out of Room50's background into that kid's sheet, with a `head` animation in their costume, and take the rectangle from `room50_966`. Room50 itself is also where picking two kids out of six will be ported (see Known limits).

### 3. Click to switch

**The engine only reports the click.** It calls a Zak handler, `Game.on_actor_picked(actor)`, alongside the other `Game.on_*` handlers (`design/Event API cleanup.md`). A game without the handler gets a plain `Actor.select(actor)`. The effect is the game's choice, as with any scene change (`Engine.SceneFx`). Maniac's handler:

```
Game.on_actor_picked = function(kid):
    Thread.with_input_off(function():
        if Actor.in_scene(kid, Scene.current()):
            Actor.select(kid)
        else:
            Scene.transition(FX_BLINDS_DOWN, 0.4)
            Thread.wait_for(0.4)
            Actor.select(kid)
            Scene.transition(FX_BLINDS_UP, 0.4)
            Thread.wait_for(0.4)
        end
    end)
end
```

Turning input off for the whole switch keeps a second click from starting a second switch. A blinds-down cover already holds across a scene change (the `Scene.show` work), so the switch needs no new effect code.

**`Actor.select(actor)` becomes TWP's `setActor` plus `follow`.** Today it only sets `Game.currentActorId` (`Engine.Natives.Actor.select`). It would also:

- **when the character is in a scene that isn't on screen:** change the scene, as `Scene.enter_from` does but without moving anyone: `leaveScene`, then `enterScene sceneId (Camera.at position >> Camera.follow actorId)`;
- **in the scene on screen:** make the camera follow the new character from where it is, easing over, as TWP's `follow`;
- **when the character is in no scene:** only select them. Delores's boot does this, selecting her before any scene is entered, so the boot is unchanged.

Whether that's still `Actor.select` or a new native is open (see the end).

### What a switch resets

These follow from what the engine does today. Each one is a bug if left out.

1. **The old character's action stops.** A click-walk-react thread for kid A that runs on after the switch would see kid B in `Actor.current()`. The switch stops kid A's action threads, as a new click does (`cancelAction` in `Main.elm`), and TWP's `resetVerb`. It also closes the verb pop-up, drops a drag in progress, and clears the hover text.
2. **The triggers are armed again for the new character.** Triggers follow only the selected character (`Main.elm`, `Trigger.update`). `Trigger.arm` arms every trigger as "outside", so switching to a kid who stands inside a trigger zone would fire its `trigger_enter` on the next frame. The switch arms each trigger as inside or outside from the new character's position, in the same scene too.
3. **Leaving and entering the scene runs `exit` and `enter` again.** Sounds that aren't global stop, the ambient sound starts again, and Maniac's `update_objects` runs. That's correct, and TWP's `setRoom` does the same, but every scene's `enter` must be safe to run any number of times. Maniac's scenes need a check for this.

## Known limits

- **Characters in another scene freeze.** `Main.elm` updates the motors only of the actors in the scene on screen (`actorIds` in the frame update). A kid left mid-walk stops there, and a script waiting on them with `Thread.wait_while_walking` waits until the player goes back. That's fine for switching itself. It will matter when actors move between scenes on their own, such as Edna or Ed chasing a kid. That isn't part of this work.
- **Picking two kids out of six** on Room50's title screen isn't part of this work either. Until it's ported, Maniac's boot puts Dave and two fixed kids on the list. Their costumes exist already.
- **What carries over already:** the inventory, which is per character (`Inventory.view(actor)`), and kid-only state such as `trained`, a field on each kid.

## Phases

1. **Merge `rework` into `maniac`.** `maniac` doesn't have `leaveScene`/`enterScene`, `Scene.show`, holding transitions or `Game.isAway`.
2. **The engine:** the list and its natives, `Actor.select` changing scene, what a switch resets, `Game.on_actor_picked`, SaveGame, tests and guide pages.
3. **The row:** `Engine.Ui.ActorSwitcher`, hit-testing and the click.
4. **Maniac:** the other two kids, their heads cut from Room50, and the handler with the blinds.

## Open choices

- **Who draws the rectangle.** The engine can draw a plain outline itself, or the game can name a frame for it, such as MMD's `room50_966`. Delores never shows the row, so only Maniac's look matters for now.
- **Where the row goes.** The inventory row is at the bottom and the hover text follows the cursor. TWP uses the bottom-right corner, and the top-right corner is free in both games.
- **`Actor.select` or a new native** for the switch that changes the scene. Changing `Actor.select` is TWP's way and keeps one function. A new one keeps `Actor.select` as it is today.
- **The switching-off native:** its name, and whether it lives on `Game` or `Actor`.
