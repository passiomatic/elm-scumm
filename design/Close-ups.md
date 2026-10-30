# Close-ups

DeloresDev's close-ups are full-screen scenes the player looks at instead of playing in: the assignment sheet, a book, a newspaper headline, the title cards, the start screen and the ending. None is ported yet. This doc says what they need from the engine and proposes how to do it.

Two separate problems hide in them:

1. **Showing a scene Delores isn't in.** Every close-up needs it, and it's the smaller job.
2. **Drawing text with a custom font over the scene.** Three of the six need it.

**One constraint (decided 2026-10-30):** a close-up's text is an HTML overlay, as the say lines, hover text and verb menu already are. The browser does the fonts and the layout, so we write little code and need no new toolchain: no glyph atlas, no font rasterizing script. Everything else is drawn with the scene, the exit button included: it's art, not text, so it's an actor.

## What each close-up does

DeloresDev draws all its text with `createTextImage(font, text, flags)`. That returns an image in screen pixels (1280×720, y pointing up), which scripts then place (`imageAt`), color, rotate, scale, fade and delete. Fonts are made once at boot with `createFont(file, size)` (`Boot.dinky:99-128`). The docs warn that pixel fonts must be created at their base size and only scaled by whole numbers.

| Close-up | Size | Text? | What it does | Opened by |
|---|---|---|---|---|
| **Note** | 640×360 | yes | The assignment sheet. | the assignment's "read" (`Inventory.dinky:300`) |
| **Book** | 640×360 | yes | Two fixed pages of the FORTRAN book. | the book's "read" (`Inventory.dinky:424`) |
| **Newspaper** | 640×360 | yes | A headline. | the Nickel's headlines (`Nickel.dinky:114`, `genericNewspaper`) |
| Ending | 320×180 | **no** | The second half of the ending cutscene. Its credits won't be done (`design/Unimplemented.md`). | Natalie's final turn-in (`Natalie.yack:176`, `startEnding`) |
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

### Ending (`Ending.dinky:67-191`)

- **The cutscene** (`startEnding`): glitch flashes, Delores collapses on AStreet, then in the Ending scene Ransome walks in from afar, the two talk and walk away. It uses `cameraAt`, `overlayColorTo`, `actorScaleTo`, `actorAlphaTo` and `actorOffsetTo`, none of which we have.
- **The credits won't be done** (`rollCredits`, `Ending.dinky:11-64`): they don't matter in the game, and scrolling 403 lines of text would add complexity for nothing (`design/Unimplemented.md`, "Won't do"). So the Ending draws no text.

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
  - **The button is an actor:** DeloresDev's `exit_cu` sprite at the top left, scaled ×3, drawn and hit-tested with the scene like any object. Clicking it runs its default verb.
  - **Its art:** `exit_cu` is in DeloresDev's `GameSheet` (`UI_SHEET`), which we haven't copied. It goes into a sprite sheet of ours.
  - **Input:** `Scene.show` turns input off while the selected actor is elsewhere, so a close-up must turn it back on, or nothing can be clicked.
  - **No walk:** nobody is in the close-up to walk to the button, so its click runs at once, as an inventory item's does (`exec_sentence`).
  - **The back key:** Esc, and maybe a right-click.
  - The button and the key run the same Zak handler, which shows the actor's scene again.
- **Full-screen fades** are there: since 2026-10-27, `Scene.transition("fade_out")` holds the screen black until a `"fade_in"`, and a time of 0 is instant, so it maps DeloresDev's `overlayColor(COLOR_BLACK/COLOR_NONE)` and `overlayColorTo`, the only overlay colors its scripts use.

This part is independent of text. TitleCards is ported.

## Problem 2: drawing the text

### Requirements

From the three uses above:

- **Fonts:**
  - Savior1 at 48 px. It's already a web font (`Misc/app.css`).
  - SpecialElite at 16 px, scaled ×3. It's Apache 2.0, so its `.woff2` can go in `Misc/` from Google Fonts.
- **Layout:**
  - left- or center-aligned;
  - wrapped at a width;
  - explicit line breaks.
- **Inline color:** the Note's green photographed stories.
- **Glyphs from sprites:** ✓ and ●.
- **Transforms:** position, color, scale (×3), rotation (−3.5°, −5°).
- **Lifetime:** created on entry, gone on exit.

### How the overlay covers them

Most of the list is plain CSS, so it goes in `Misc/app.css`, not in natives:

- **Fonts, size, color, alignment, wrap width and rotation** are one CSS class per text style: `.closeup-text--note`, `--book`, `--newspaper`. DeloresDev's numbers go in as they are, since `createTextImage` works in screen pixels as the overlay does.
- **Line breaks:** `white-space: pre-line`, so a line break in the text breaks the line. Zak has no `\n` escape, but a string can span lines.
- **Inline color:** Elm turns DeloresDev's `#{008000}…#{}` markup into `<span>`s with an inline color. That's the only markup the Note uses.
- **✓ and ●:** the browser draws a glyph Savior1 lacks from a fallback font. If that looks wrong, the two sprites can be cut out of DeloresDev's `GameSheet` as small images and drawn inline.
- **Position:** the text's scene point mapped to the screen, as the say line's is (`Engine.Ui.Placement`).
- **Fades:** `SceneFx` draws under the overlay, so the overlay takes `opacity: 1 − SceneFx.coverAmount`, and a `"fade_out"` takes the text with it.

What we give up, against DeloresDev:

- **Smooth text:** the browser draws the font's outline at its final size. SpecialElite ×3 comes out smooth instead of chunky, and the rotated pixel text gets antialiased.
- **No sorting with the scene:** the text always sits over the art. Nothing in Note, Book or Newspaper draws over the text, so it doesn't show.

### Natives: text on a scene object

A scene object shows text over its art. Text needs one new native:

- **`Actor.set_text(object, text, style)`** shows `text` at the object, styled by the CSS class for `style`; `Actor.set_text(object, nil)` takes it away. The engine keeps the text and style on the object, as typed Elm state.
- **Position:** from the object. The Newspaper already has `textSpot`; for Note and Book we add marker objects to their data (one per page for the Book), since we're free to reshape data files.
- **Lifetime:** the scene's. The text goes when the scene does, so there's no cleanup, and the Book's two pages need no parent image.
- **The rest:** the existing `Actor` natives. A hidden object hides its text.

The script side stays short. The Note's `enter`, for example, with a new `Note.sheet_text()` that builds the sheet from the stories (`Note.dinky:169-181`):

```
Actor.set_text(self.note_text, Note.sheet_text(), "note")
```

DeloresDev's image handles (`createTextImage`, `imageAt`, `imageColor`, …, `deleteImage`) aren't ported: they'd need a native per transform and a delete on every exit, for what one CSS class and the scene's lifetime already do.

## Proposal

1. **Problem 1 first:** the `closeup` flag, the way back, and the exit button and back key. It's a small native set, independent of text. Showing a scene and the fades are done, for TitleCards.
2. **Text:** `Actor.set_text` and its overlay, with the Note first. Its real close-up then replaces the read-aloud stand-in. Then the Book and the Newspaper, which only add a CSS class each, and SpecialElite.
3. **The two losses go in `design/Unimplemented.md`,** under "Won't do": smooth SpecialElite, and no sorting with the scene.
4. **The Ending last:** it needs no text, but it needs cutscenes and the camera and tween natives listed above.

## Open questions

- How to go back: a general `Scene.show(scene)` plus the actor's scene, or a dedicated `Scene.back()`?
- The exit button: one actor, defined once and placed in each close-up as it's entered, or an object in each close-up's data?
- The exit button's hover: DeloresDev colors it and wiggles it (`imageWiggle`), but our objects have no hover hook. Leave it out, or add one?
- ✓ and ●: are the fallback font's glyphs good enough?
