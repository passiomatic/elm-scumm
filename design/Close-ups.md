# Close-ups

DeloresDev's close-ups are full-screen scenes the player looks at instead of playing in: the assignment sheet, a book, a newspaper headline, the title cards, the start screen and the ending. This doc says what they need from the engine, what's built, and what's left.

Two separate problems hide in them:

1. **Showing a scene Delores isn't in, and going back.** Every close-up needs it. Showing is done; going back is still to do.
2. **Drawing text with a custom font over the scene.** Three of the six need it. Done, merged into `rework` on 2026-11-02: `Scene.draw_text`.

## Status

| Close-up | Ours | Size | Text? | Status | Opened by |
|---|---|---|---|---|---|
| Note | `Assignment` | 640×360 | yes | Ported, shown only by the `"Read Note"` debug scenario: no way back yet. | the assignment's "read" (`Inventory.dinky:300`) |
| Book | `Book` | 640×360 | yes | Ported, shown only by the `"Read Book"` debug scenario. | the Fortran book's "read" (`Inventory.dinky:424`) |
| Newspaper | `Newspaper` | 640×360 | yes | Ported (`Newspaper.show_article`), shown only by the `"Read Newspaper"` debug scenario. | the Nickel's headlines (`Nickel.dinky:114`, `genericNewspaper`) |
| TitleCards | `TitleCards` | 640×360 | no | Done: the opening plays it. | the opening (`StartScreen.dinky:21`) |
| Ending | | 320×180 | no | Not ported: it needs cutscenes and camera and tween natives. Its credits won't be done. | Natalie's final turn-in (`Natalie.yack:176`, `startEnding`) |
| StartScreen | | 1280×720 | no | Won't do: the game starts with the opening. | boot (`Boot.dinky:197`) |

Until there's a way back, the read verbs keep their stand-ins: Delores reads the assignment's stories and the headlines' articles out, and the Fortran book has no `verb_read`.

## What each close-up does

DeloresDev draws all its text with `createTextImage(font, text, flags)`. That returns an image in screen pixels (1280×720, y pointing up), which scripts then place (`imageAt`), color, rotate, scale, fade and delete. Fonts are made once at boot with `createFont(file, size)` (`Boot.dinky:99-128`).

### Note, our `Assignment` (`Note.dinky:162-182`)

- **The art** is a blank sheet of paper on a dark background, so the close-up is worthless without its text.
- **The text** is built from the session's stories: the opening lines, then one line per active story (`add_story`), then the P.S. A photographed story is wrapped in `#{008000}…#{}` and ends in " ✓": green, with a check mark.
- **The style:** `NOTE_FONT`, Savior1 at 48 px, `ALIGN_LEFT|800`, at screen point (290, 580), black, rotated −3.5°.
- **Ours:** the scene is named `Assignment`, because `Note` is the story table (`Delores/Note.zak`, `design/Stories.md`). `Note.sheet_text()` builds the text, and the scene's `enter` draws it.

### Book (`Book.dinky:38-61`)

- **The text** is two fixed pages: the introduction, and a FORTRAN listing.
- **The style:** each page is a `NOTE_FONT` image, `ALIGN_LEFT|550`, black, rotated −5°, at (80, 540) and (670, 580).
- **Ours:** the scene's `enter` draws both pages with one shared look. **The first page runs off the bottom of the screen,** its last paragraph cut, as in DeloresDev: a screenshot of the real game shows the same lines with the same spacing.

### Newspaper (`Newspaper.dinky:15-26`)

- **The text** is the headline's article, upper-cased.
- **The style:** `NEWSPAPER_FONT`, SpecialElite at 16 px scaled ×3, black, `ALIGN_TOP|ALIGN_CENTER`, wrapped at (`marginRight.x − marginLeft.x`) / 1.5, at the scene's `textSpot` object.
- **Ours:** `Newspaper.show_article(text)` shows the scene, then draws the article on `textSpot`, wrapped at the margins' distance. That's DeloresDev's width once the ×3 scale is applied.

### Ending (`Ending.dinky:67-191`)

- **The cutscene** (`startEnding`): glitch flashes, Delores collapses on AStreet, then in the Ending scene Ransome walks in from afar, the two talk and walk away. It uses `cameraAt`, `overlayColorTo`, `actorScaleTo`, `actorAlphaTo` and `actorOffsetTo`, none of which we have.
- **The credits won't be done** (`rollCredits`, `Ending.dinky:11-64`, `design/Unimplemented.md`). So the Ending draws no text.

### TitleCards and StartScreen

TitleCards is ported (2026-10-27): `Delores/Scenes/TitleCards.zak`, with `show_titles`, on `Scene.show` and holding fades. The opening (`Boot.zak`'s `start_opening`) plays it. Its words are in the art: its objects switch between `show` and `hide` states between fades (`TitleCards.dinky:13-41`).

StartScreen won't be ported: the game starts with the opening (`design/Unimplemented.md`).

## Problem 1: showing a scene Delores isn't in, and going back

**How DeloresDev does it.**
- **Opening:** `enterRoom(Note)` moves only the camera into the close-up. The actor stays where she is.
- **Going back:** `cameraFollow(selectedActor)`, from the exit button or the back key (`keyDown` with `IS_BACK_BUTTON`). It moves the camera back to her scene, which runs that scene's `enter` again.
- **`closeup = YES`** on a scene: entering it hides the inventory (`startCloseup`, `hideInventory(PUSH|YES)`, `Helpers.dinky:9`), and leaving it restores it (`endCloseup`, `SystemHelpers.dinky:359, 401`). No dust speck is made (`SystemHelpers.dinky:383`).
- **The exit button** (`createExitButton`, `Helpers.dinky:19-45`): the `exit_cu` sprite at the top left, scaled ×3, tinted `EXIT_BUTTON_COLOR` (`#e492ff`), `EXIT_BUTTON_HICOLOR` (`#db6cff`) and a wiggle on hover. A click runs the given code.

**What we have.**
- `Scene.show(scene)` (2026-10-27) shows a scene without moving anyone: the camera parks at its center, and input is off while the selected actor is elsewhere.
- A 640×360 close-up at scale 2 fills the 1280×720 screen: checked live with the Assignment, Book and Newspaper.
- Full-screen fades: `Scene.transition("fade_out")` holds the screen black until a `"fade_in"`, DeloresDev's `overlayColor` and `overlayColorTo`.
- **The exit button's art:** DeloresDev's UI sheet, `GameSheet`, is copied as is into `Delores/SpriteSheets/` (2026-11-02). It has `exit_cu`, the options gear `icon_gear` and the cursors. Nothing draws from it yet.

**What's left.**
- **A way back** to the current actor's scene: `Scene.show(Actor.scene(Actor.current()))`, or a dedicated `Scene.back()`. Going back runs the scene's `enter` again, as DeloresDev's does, so our scenes must be fine with that.
- **A `closeup` field** that `Game.on_entered_scene` and `Game.on_exited_scene` read. The inventory row is Elm's, so hiding it needs an effect or a native (`design/Inventory.md` already lists hiding it during close-ups).
- **The exit button**, an actor drawn and hit-tested with the scene:
  - **Its art** is in `GameSheet`, not in the close-up's own sheet, so an actor must be able to draw from another sheet.
  - **Its color:** the art is gray, so it needs a tint.
  - **Input:** `Scene.show` turns input off while the selected actor is elsewhere, so a close-up must turn it back on, or nothing can be clicked.
  - **No walk:** nobody is in the close-up to walk to the button, so its click runs at once, as an inventory item's does (`exec_sentence`).
- **The back key:** Esc, and maybe a right-click. The button and the key run the same Zak handler.
- **Then the read verbs** open their close-ups: the assignment, the Fortran book (with "It's too dark to read in here." in the dark Bathroom), and the Nickel's headlines (`Newspaper.show_article`).

## Problem 2: drawing the text (done)

Merged into `rework` on 2026-11-02.

### `Scene.draw_text(at, text, options)`

Draws `text` over the scene on screen until the player leaves it (`guide/Scene.md`):

```
Scene.draw_text({ x = 145, y = 70 }, Note.sheet_text(), {
    font = "Savior1", size = 24, width = 400, rotation = -3.5
})
Scene.draw_text(Newspaper.textSpot, text, { font = "SpecialElite", size = 24, align = "center", width = width })
```

- **`at`:** an actor or object, read once when the call runs, or a `{ x, y }` point. The text hangs from it by the point of its top edge `align` picks, and turns about it.
- **`options`:** `font` (a font family the page has) and `size` are required. `color` (black), `align` (`"left"`, `"center"` or `"right"`), `width` (where lines wrap; none, no wrapping) and `rotation` (degrees, negative counter-clockwise) are optional. An unknown option or a bad value is an error.
- **Units are the scene's pixels**, as positions are. DeloresDev's screen numbers halve in our 640×360 close-ups: the Note's 48 px font is `size = 24`, its 800 px width `width = 400`.
- **Markup:** `#{rrggbb}…#{}` colors a piece of the text. Line breaks and tabs are Zak's `\n` and `\t`, kept as written, as are spaces.
- **Shared looks are plain Zak values:** the Book's two pages share one `const` table.
- **Lifetime:** the scene's. Leaving it clears its texts, and its `enter` draws them again. Nothing needs deleting, and the Book's pages need no parent image.

DeloresDev's image handles (`createTextImage`, `imageAt`, `imageColor`, …, `deleteImage`) aren't ported: they'd need a native per transform and a delete on every exit, for what one options table and the scene's lifetime already do.

### The engine side

- **`Engine.SceneText`:** the text type and the markup parser. `Scene.draw_text` parses once and keeps the text on the scene (`Scene.texts`), as typed Elm state.
- **`Engine.Ui.SceneText`:** one element per text, over the canvas, with the look as inline CSS and a `<span>` per colored piece. Its opacity is `1 − SceneFx.coverAmount`, so a `"fade_out"` takes the text with it.
- **One generic CSS rule**, `.scene-text` in `Misc/app.css`: `white-space: pre-wrap`, `tab-size: 4`, `line-height: normal`, no pointer events, no font smoothing.
- **Fonts** are `@font-face` rules in `Misc/app.css`, with their files in `Misc/`: Savior1 and SpecialElite. Later, Elm could write the rules itself, in a `<style>` element in the page, from the fonts the texts use.

### Checked against DeloresDev

- **The Assignment** fits its paper, with the text's top-left corner on DeloresDev's point and the tilt matching the art.
- **The Book** wraps both pages at the same words as the real game, with the same line spacing: Savior1's own, 0.8125 em, 39 px at 48 px. The first page is cut at the bottom in both.
- **The Newspaper's** longest article wraps into five centered lines below the masthead, top center on `textSpot`, in SpecialElite.

### What we give up

- **Smooth SpecialElite:** the browser draws its outline at the final size, instead of DeloresDev's chunky 16 px scaled ×3.
- **No sorting with the scene:** the text always sits over the art. Nothing in the Note, Book or Newspaper draws over their text, so it doesn't show.
- **Glyphs a font lacks** come from the browser's fallback font: the Assignment's `✓` is thinner than Savior1, and its line sits a little lower.
- **Font loading:** a font the browser hasn't loaded yet draws with a fallback for a moment.

## Settled

- **The renderer:** HTML overlays, not a glyph atlas in WebGL or a 2D canvas (2026-10-30). Little code and no toolchain.
- **The look comes from the script,** in the options table. There's no CSS per close-up.
- **The interface:** a scene keeps its texts; they're not a property of an actor (`Scene.draw_text`, not `Actor.set_text`).
- **Line spacing:** the font's own (`normal`). `1` pushed the Note off the screen, and the real game's Book confirms the font's spacing.
- **Line breaks:** Zak's `\n`, not DeloresDev's `⏎`.
- **Sprite glyphs (`fontAddImage`):** won't do (`design/Unimplemented.md`). A game picks fonts that have its characters. A Savior1 regenerated with a `✓` glyph would be a nice-to-have.
- **The credits:** won't do.
- **The exit button is an actor,** not an overlay: it's art, not text. Its art is DeloresDev's `exit_cu`, in `GameSheet`.

## Open questions

- How to go back: `Scene.show` with the actor's scene, or a dedicated `Scene.back()`?
- The exit button: one actor, defined once and placed in each close-up as it's entered, or an object in each close-up's data?
- How an actor draws from `GameSheet`, and how it's tinted.
- The exit button's hover: DeloresDev tints it and wiggles it (`imageWiggle`), but our objects have no hover hook. Leave it out, or add one?
