# Objects

How a scene object is drawn and clicked: the rules to follow when writing a game's scenes and scripts.

## Where objects come from

Every entry in a scene's file (`delores/Scenes/<Scene>.json`, converted from DeloresDev's `.wimpy` by `scripts/convert_wimpy.py`) becomes an object, numbered from 3000 in file order (`Engine.Game.init`), whether or not a script mentions it. Its `kind` comes from the file:

| Kind | What it is | Drawn | Clickable |
|---|---|---|---|
| `Default` | an object with a hotspot | by the rules below | once a script defines it |
| `Prop` | decorative art | by the rules below | never |
| `Spot` | a named position, for walking and placing | never (no art) | never |
| `Trigger` | a zone that fires when an actor walks in or out | never (no art) | never |

A script defines an object with `define_object` inside its scene's `define_scene`. One no script defines still gets a table (`MainStreet.fireHydrant`, `Diner.daveSpot1`), so scripts can reach it (`Scene.define`, `Engine.Natives.Scene`).

## Drawing

1. **An object shows its `default` animation, or the state a script gives it.** Nothing else: there's no falling back to some other animation of its art (`Engine.Animation.resting`).
2. **A script gives a state** with `initial_state` in the object's definition, for how it starts, or with `Actor.set_state(obj, state)` later. The state is the name of the animation shown. Doors and drawers start `CLOSED` (`base_door`, `base_drawer`).
   - A state the object's art has no animation for draws nothing, and logs a console warning naming the art it has (`Engine.Actor.stateWarning`): most likely a typo. An object with no art at all (a hotspot-only street exit) can still hold a state as plain data, without a warning. Only objects and props have a state: `Actor.set_state` refuses a character, a spot or a trigger, and an `initial_state` on a spot or a trigger is warned about.
3. **A state is shown at rest when the scene starts:** settled on its last frame, or looping if its art is authored to loop (the Diner's hot dogs). `Actor.set_state` plays it from the start; with `true` (`INSTANT`) it settles at once.
4. **`Actor.set_visible(obj, false)` hides an object**, and it can't be clicked while hidden. Use it to hide something on purpose; the `gone` state is a convention of the art (usually empty frames).
5. **Only the current scene's visible objects are drawn**, in `zOrder`.

So, for a new object:

- to show it from the start, give it a `default` animation in the scene file, or an `initial_state` in its definition;
- to show it later, leave it without either and set its state from a script when it should appear;
- to change what it shows, `Actor.set_state`; to hide it, `Actor.set_visible`.

### Why there's no fallback

DeloresDev's scene files still carry Thimbleweed Park's objects that the game never uses: MainStreet's pizza flyer, wrench, tool bag, dime and hydrant tube, the CoronersOffice Trons' lights and screens, the Diner's flies. Their art has no `default` animation (only TWP-style `state0`, `on`), and no script gives them a state, so they stay off screen, as in DeloresDev. A new game's leftover or unfinished objects behave the same way: nothing shows until the data or a script asks for it.

DeloresDev itself is less explicit. Its `objectState` doc says "If state is null, it plays the "default" animation", and every object starts with a null state, which hides the leftovers. But an object its script defines falls back to its first animation: the Alleyway's ThimbleCon poster, with only `on`/`off` art and no state set anywhere, shows `on` there (the background has the Ransome poster painted where it hangs). Here those objects say so instead, with `initial_state`: the ThimbleCon poster (`ON`), the Diner's hot dogs (`"state0"`), MainStreet's traffic cones and bank sign (`HERE`), QuickiePal's candy dispenser (`HERE`), AStreet's ninth note (`"state1"`).

## Clicking

- An object can be clicked when its kind is `Default`, a script defines it, it's visible, and it's interactive.
- `Actor.set_interactive(obj, on)` switches it; setting the state `GONE` also makes it unclickable, until `Actor.set_interactive` makes it clickable again (as in DeloresDev and TWP).
- An object no script defines can't be clicked (`Scene.define`), as in TWP, whose `defineRoom` makes such objects untouchable.
