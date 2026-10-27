# Close-ups

DeloresDev's close-ups are full-screen scenes the player looks at instead of playing in: the assignment sheet, a book, a newspaper headline, the title cards, the start screen and the ending. None is ported yet. This doc says what they need from the engine and weighs the options. Nothing here is decided.

Two separate problems hide in them:

1. **Showing a scene Delores isn't in.** Every close-up needs it, and it's the smaller job.
2. **Drawing text with a custom font into the scene.** Four of the six need it, and there's no clear design yet.

The scripting interface for text and the way it's drawn are separate choices too: the same interface can sit on either renderer, and the renderer can change later.

## What each close-up does

DeloresDev draws all its text with `createTextImage(font, text, flags)`. That returns an image in screen pixels (1280×720, y pointing up), which scripts then place (`imageAt`), color, rotate, scale, fade and delete. Fonts are made once at boot with `createFont(file, size)` (`Boot.dinky:99-128`). The docs warn that pixel fonts must be created at their base size and only scaled by whole numbers.

| Close-up | Size | Text? | What it does | Opened by |
|---|---|---|---|---|
| **Note** | 640×360 | yes | The assignment sheet. | the assignment's "read" (`Inventory.dinky:300`) |
| **Book** | 640×360 | yes | Two fixed pages of the FORTRAN book. | the book's "read" (`Inventory.dinky:424`) |
| **Newspaper** | 640×360 | yes | A headline. | the Nickel's headlines (`Nickel.dinky:114`, `genericNewspaper`) |
| **Ending** | 320×180 | yes | The credits, after the ending cutscene. | Natalie's final turn-in (`Natalie.yack:176`, `startEnding`) |
| TitleCards | 640×360 | **no** | The opening cards. | the opening (`StartScreen.dinky:21`) |
| StartScreen | 1280×720 | **no** | The reference card and "click to continue". Won't do (`design/Unimplemented.md`). | boot (`Boot.dinky:197`) |

### Note (`Note.dinky:169-181`)

- **The art** is a blank sheet of paper on a dark background, so the close-up is worthless without its text.
- **The text** is built from the session's stories:
  - the opening lines, then one line per active story (`add_story`), then the P.S.;
  - a photographed story is wrapped in `#{008000}…#{}` and ends in " ✓": green, with a check mark;
  - `⏎` is a line break.
- **The style:**
  - `NOTE_FONT`, Savior1 at 48 px (three times its pixel size of 16);
  - `ALIGN_LEFT|800`: left-aligned, wrapped at 800 px;
  - at screen point (290, 580), black, rotated −3.5°, with nearest-neighbor filtering (`imageFilter(image, 1)`).
- **Two glyphs come from sprites** rather than the font: `fontAddImage(NOTE_FONT, "●", UI_SHEET+":text_rarrow", …)` and `"✓"` → `text_checkmark_big` (`Boot.dinky:122-123`). Both sprites are in DeloresDev's `GameSheet`, which we haven't copied.
- The story state itself is already ported as `Delores/Note.zak` (`design/Stories.md`). Today the assignment's `verb_read` is a stand-in: Delores reads the list out.

### Book (`Book.dinky:38-61`)

- **The text** is two fixed pages: the introduction, and a FORTRAN listing.
- **The style:** each page is a `NOTE_FONT` image, `ALIGN_LEFT|550`, black, rotated −5°, nearest-neighbor. The pages sit at (80, 540) and (670, 580). Both are children of one parent image (`imageParentChild`), so `exit` deletes them together.

### Newspaper (`Newspaper.dinky:15-26`)

- **The text** is the headline's story, upper-cased.
- **The style:**
  - `NEWSPAPER_FONT`, SpecialElite at 16 px, scaled ×3, black;
  - `ALIGN_TOP|ALIGN_CENTER`, wrapped at (`marginRight.x − marginLeft.x`) / 1.5;
  - placed at the scene's `textSpot` object, doubled into screen pixels.
- **The look:** SpecialElite is a vector typewriter font, but drawn at 16 px and scaled ×3 it comes out in chunky pixels.
- The scene's data already has the markers: `textSpot`, `marginLeft` and `marginRight`.

### Ending (`Ending.dinky:11-64`)

- **The cutscene first** (`startEnding`, `Ending.dinky:67-191`): glitch flashes, Delores collapses on AStreet, Ransome walks in from afar, the two talk and walk away. It uses `cameraAt`, `overlayColorTo`, `actorScaleTo`, `actorAlphaTo` and `actorOffsetTo`, none of which we have.
- **Then the credits** (`rollCredits`): the 403 lines of `Data/Credits.txt`, one `scrollLine` thread started every second (`WAIT_TIME`).
  - **Each line** is Savior1 at 16 px, centered, color `#bd8cbf`, scaled ×3.
  - **Scrolling:** it moves linearly from the bottom of the screen to the top in 20 s (`SCROLL_TIME`), fading in over the first second and out over the last 1.5 s.
  - **Line prefixes:** `+` scales it ×4 and `-` ×2.
  - **Special lines:** `@floppy` and `@flush` play a sound, `@fmod` shows the FMOD logo from the UI sheet, and `$` quits the game.

### TitleCards and StartScreen

TitleCards is ported (2026-10-27): `Delores/Scenes/TitleCards.zak`, with `show_titles`, on `Scene.show` and holding fades. The opening (`Boot.zak`'s `start_opening`) plays it. StartScreen won't be ported: the game starts with the opening (`design/Unimplemented.md`, "Won't do").

- **No text drawing:** the words are in the art.
  - TitleCards' `date`, `title`, `line` and `text` objects switch between `show` and `hide` states, between fades to and from black (`showTitles`, `TitleCards.dinky:13-41`).
  - StartScreen's `refcard` is shown, and `clickToContinue` blinks every second (`showRefCard`, `StartScreen.dinky:59-76`). A click or Esc starts the opening.
- **They need:**
  - showing a scene without Delores (problem 1, below);
  - full-screen fades (`overlayColor`, `overlayColorTo`);
  - a scene-level click handler (`clickedAt`) and key handler (`keyDown`).
- The opening itself (`doOpening`) is a cutscene with a yack in it, so it waits for cutscenes and yacks.

## Problem 1: showing a scene Delores isn't in

**How DeloresDev does it.**
- **Opening:** `enterRoom(Note)` moves only the camera into the close-up. The actor stays where she is.
- **Going back:** `cameraFollow(selectedActor)`, from the exit button or the back key (`keyDown` with `IS_BACK_BUTTON`). It moves the camera back to her scene, which runs that scene's `enter` again.
- **`closeup = YES`** on a scene:
  - entering it calls `startCloseup`, which hides the inventory (`hideInventory(PUSH|YES)`, `Helpers.dinky:9`), and leaving it calls `endCloseup`, which restores it (`SystemHelpers.dinky:359, 401`);
  - no dust speck is made (`SystemHelpers.dinky:383`).
- **The exit button** (`createExitButton`, `Helpers.dinky:19-45`): the `exit_cu` sprite at the top left, scaled ×3, which wiggles and changes color on hover and runs the given code on click.

**What we have.**
- `Scene.enter_from(door)` places the selected actor at the door. Since 2026-10-27, `Scene.show(scene)` shows a scene without moving anyone: the camera parks at its center, and input is off while the selected actor is elsewhere.
- Scenes already carry their own `pixelScale` (`Main.sceneScalingFor`), so a 640×360 scene at scale 2 and a 1280×720 one at scale 1 should fill the 1280×720 screen. That needs checking live, hit-testing included.

**What it would take.**
- **A native to show a scene without moving anyone**: done, `Scene.show(scene)`. Still to do: a way back to the current actor's scene (`Scene.show(Actor.scene(Actor.current()))`, or a dedicated `Scene.back()`). Going back runs the scene's `enter` again, as DeloresDev's does; our scenes must be fine with that.
- **A `closeup` field** that `Game.on_entered_scene` and `Game.on_exited_scene` read. The inventory row is Elm's, so hiding it needs an effect or a native (`design/Inventory.md` already lists hiding it during close-ups).
- **The exit button and the back key.**
  - The button could be an engine UI element, drawn like the inventory row, or a scene object in each close-up's data.
  - The back key: Esc, and maybe a right-click.
- **Full-screen fades** are there: since 2026-10-27, `Scene.transition("fade_out")` holds the screen black until a `"fade_in"`, and a time of 0 is instant, so it maps DeloresDev's `overlayColor(COLOR_BLACK/COLOR_NONE)` and `overlayColorTo`, the only overlay colors its scripts use.

This part is independent of text. TitleCards is ported.

## Problem 2: drawing the text

### Requirements

From the four uses above:

- **Fonts:**
  - Savior1 at 16 and 48 px;
  - SpecialElite at 16 px. It's Apache 2.0, so we can take it from Google Fonts.
  - Savior1 is already a web font (`Misc/app.css`).
- **Layout:**
  - left- or center-aligned;
  - wrapped at a width;
  - explicit line breaks.
- **Inline color:** the Note's green photographed stories.
- **Glyphs from sprites:** ✓ and ●. Or just pick fonts that have them, or use `Note.zak`'s own markup.
- **Transforms:** position, color, scale (×2, ×3, ×4), rotation (−3.5°, −5°), alpha.
- **Movement over time** (the credits only): position and alpha tweens.
- **Lifetime:** created on entry, gone on exit.

### Renderer options

**A. HTML overlay.** This is how say lines, hover text and the verb menu already work (`Engine.Ui.SayLine`, `HoverText`, `VerbMenu`): an Elm-owned element positioned over the WebGL canvas, mapped from scene coordinates to the screen.

- **For:**
  - It's the least work.
  - Wrapping, alignment and inline color (`<span>`) come for free.
  - Rotation, scale and opacity are plain CSS.
  - It looks like the rest of our text.
- **Against:**
  - The text always sits on top of the canvas: it can't sort between scene layers, and `SceneFx` fades and transitions draw *under* it.
  - The browser renders the font at each final size, so SpecialElite ×3 comes out smooth instead of chunky, and rotated pixel text gets antialiased. That's a small loss of fidelity.

**B. Bitmap font atlas in WebGL.** A script rasterizes each font once into a glyph sheet at its base size. Elm lays out the text (word wrap by glyph advances, a color per glyph), and each glyph is a quad drawn with the existing sprite shader.

- **For:**
  - It looks exactly like DeloresDev: pixel fonts scaled by whole numbers with nearest-neighbor filtering, chunky SpecialElite, rotation like `imageFilter`.
  - Text sorts with the scene, and fades cover it.
  - Sprite glyphs (✓, ●) are just more atlas entries.
  - It's pure Elm, with no ports.
  - It's a route to drawing the say lines and hover text in WebGL too, as DeloresDev does.
- **Against:**
  - It's the most work: the atlas script (fontTools isn't installed yet), a layout module, a text entity, and tests.
  - Glyph coverage needs checking (•, “ ”, ö).

**C. A 2D canvas in JavaScript, uploaded as a texture.** It looks right and sorts with the scene, but it needs a port, asynchronous texture loading, and image handles Elm doesn't own. Ruled out.

### Interface options

**1. Image handles, like DeloresDev.**
- A family such as `Text.create(font, text, options)`, `Text.at`, `Text.color`, `Text.rotate`, `Text.delete`.
- It's a direct port of the scripts, but it adds many natives, and every script must delete its images on exit.

**2. Text as an object property.**
- A scene object shows text instead of art, either declared (`define_object("noteText", { text = ..., font = "note", width = 400, rotation = -3.5 })`) or set at runtime (`Actor.set_text(object, text)`).
- **Position:** from the object. The Newspaper already has `textSpot`; for Note and Book we'd add marker objects to their data, since we're free to reshape data files.
- **Lifetime:** the scene's, so there's no cleanup.
- **The rest:** visibility, offset and alpha use the existing `Actor` natives.
- **Sorting** with the scene happens only with renderer B; with A the text still sits on top.
- **Fonts:** a small table of named styles (font, size, color), like DeloresDev's boot-time `createFont` calls.

**The credits fit option 2 better than they look.** Every line starts one second after the last and moves at the same constant speed, so the lines are evenly spaced. That's one tall text block scrolling at a steady pace.
- **Line scale:** a `+` or `-` line is just a bigger or smaller line in the block.
- **The fade** at the top and bottom becomes a gradient mask on the block.
- **Special lines:** a script thread waits `i` seconds and then plays line `i`'s sound or quits.

So the credits need one text object, not 403 images.

## Proposal

1. **Problem 1 first:** showing a scene without the actor, the `closeup` flag, and the exit button and back key. It's a small native set, independent of text. The part TitleCards needed, showing a scene, and the fades are done.
2. **Text: interface 2, rendered with A (HTML) first.**
   - It's enough for Note, Book and Newspaper, where nothing draws over the text, and it matches how we already draw text.
   - Its two losses go in `design/Unimplemented.md`: smooth SpecialElite, and no sorting with the scene.
   - The Note's real close-up then replaces the read-aloud stand-in.
3. **Renderer B (the atlas) as a later upgrade,** behind the same interface. Worth doing if the credits under fades or the chunky newspaper look end up mattering. It's also the route to pixel-perfect say lines.
4. **The Ending last:** it also needs cutscenes and the camera and tween natives listed above.

## Open questions

- How much does the chunky pixel-font look matter, against having text sooner?
- Text as an object property (interface 2), or DeloresDev's image handles (interface 1)?
- The exit button: an engine UI element, or an object in each close-up's data?
- How to go back: a general `Scene.show(scene)` plus the actor's scene, or a dedicated `Scene.back()`?
