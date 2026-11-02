# Close-ups

DeloresDev's close-ups are full-screen scenes the player looks at instead of playing in: the assignment sheet, a book, a newspaper headline, the title cards, the start screen and the ending. This doc says what they need from the engine, what's built, and what's left.

Two separate problems hide in them:

1. **Showing a scene Delores isn't in, and going back.** Every close-up needs it. Done: showing, and going back with ESC or the back button.
2. **Drawing text with a custom font over the scene.** Three of the six need it. Done, merged into `rework` on 2026-11-02: `Scene.draw_text`.

## Status

| Close-up | Ours | Size | Text? | Status | Opened by |
|---|---|---|---|---|---|
| Note | `Assignment` | 640×360 | yes | Ported: reading the assignment shows it, ESC or the back button leaves it. | the assignment's "read" (`Inventory.dinky:300`) |
| Book | `Book` | 640×360 | yes | Ported: reading the Fortran book shows it, ESC or the back button leaves it. | the Fortran book's "read" (`Inventory.dinky:424`) |
| Newspaper | `Newspaper` | 640×360 | yes | Ported (`Newspaper.show_article`): reading a headline shows it, ESC or the back button leaves it. | the Nickel's headlines (`Nickel.dinky:114`, `genericNewspaper`) |
| TitleCards | `TitleCards` | 640×360 | no | Done: the opening plays it. | the opening (`StartScreen.dinky:21`) |
| Ending | | 320×180 | no | Not ported: it needs cutscenes and camera and tween natives. Its credits won't be done. | Natalie's final turn-in (`Natalie.yack:176`, `startEnding`) |
| StartScreen | | 1280×720 | no | Won't do: the game starts with the opening. | boot (`Boot.dinky:197`) |

The three have `"closeUp": true` in their scene files. In the dark Bathroom, the assignment and the book say "It's too dark to read in here." instead. The inventory is hidden while they're on screen, and the back button shows at the top left. The `"Read Note"`, `"Read Newspaper"` and `"Read Book"` debug scenarios still show them, without the setup they need in play.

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
- `Scene.show(scene)` (2026-10-27) shows a scene without moving anyone. With the selected actor elsewhere, the camera parks at its center and input is off. With her in it, the camera starts on her and follows her (2026-11-02): that's going back, DeloresDev's `cameraFollow(selectedActor)`. The opening uses it too, as the real `actorAt` then `cameraFollow`, which removed a camera slide onto Delores after the title cards.
- **`"closeUp": true`** in a scene's file makes it a close-up (`Scene.isCloseUp`), DeloresDev's `closeup = YES`. It's what the scene is, not what it does, so it sits with the rest of the scene's data, not in its script. The inventory row is hidden while one is on screen (`Main.inventoryShown`), as DeloresDev's `startCloseup` hides it.
- **ESC on a close-up** shows the selected actor's scene again, as DeloresDev's close-ups' `keyDown` does. During a cutscene ESC skips it instead, and it does nothing during a conversation or a `Thread.with_input_off` block. Her scene's `enter` runs again, as in DeloresDev: it restarts the scene's threads, which leaving it stopped, and it's where Delores reacts to Franklin's headline, as she closes the newspaper. ESC only, not DeloresDev's Backspace, Delete and gamepad B.
- A 640×360 close-up at scale 2 fills the 1280×720 screen: checked live with the Assignment, Book and Newspaper.
- Full-screen fades: `Scene.transition("fade_out")` holds the screen black until a `"fade_in"`, DeloresDev's `overlayColor` and `overlayColorTo`.
- **The back button** (2026-11-02), DeloresDev's exit button, is the engine's own UI, not an actor: an HTML `<button>` over the scene (`Main.viewBackButton`), shown while ESC would leave the close-up (`SceneNatives.canLeaveCloseUp`), so not during a cutscene, a conversation or a `with_input_off` block. A main-button press on it does what ESC does; any other press stops at it.
  - **Its art and tints are the game's settings,** a required `[close_up]` table in its `Settings.toml`: the sheet, the frame, the color and the hover color. Delores's are DeloresDev's: `GameSheet`'s `exit_cu`, `#e492ff`, `#db6cff`. `make manifest` checks that the sheet has the frame. A game with no close-ups puts placeholder values there.
  - **Drawn by CSS:** the sheet as the button's background, multiplied by the tint (`background-blend-mode: multiply`), and as its mask, which cuts that to the frame's alpha. That's DeloresDev's `imageColor` on the shaded gray art. Scaled ×3 and centered at (60, 60) from the top left, as DeloresDev places it: checked live.
  - **Hover:** the hover color, and DeloresDev's `imageWiggle(image, 0.25, 2, 1)` as a CSS animation. A recording of the real game shows a shake, not a turn: the image moves about 2 px each way for 0.25 s, then stops, and doesn't rotate. Ours goes round a 2 px circle at 40 radians a second, as TWP's `Shake` motor does.
  - `GameSheet`, DeloresDev's UI sheet, is copied as is into `Delores/SpriteSheets/`; the button is the only thing drawn from it.
  - **Built on `Engine.Ui.Button`** (2026-11-02), the engine's graphical button, DeloresDev's `createButton`: a frame of a sheet (`Main.buttonArt` finds it and its URL), a center, a scale, the tints and a wiggle amount, drawn by the shared `.ui-button` CSS. The sheet's size comes from its JSON (`meta.size`), so nothing waits on its WebGL texture: the browser loads the image itself. The options button is one too (2026-11-02, `Main.viewOptionsButton`): DeloresDev's gear, `GameSheet`'s `icon_gear` at the top right, from the game's `[options]` settings; it opens the options dialog. Its `imageAlpha` (0.5 at rest, 1 under the mouse) is left out. Maniac's character switcher is meant to be a button too. What `imageWiggle`'s last argument does (1 for the exit button, 2 for the gear) is unknown.

**What's left.**
- **Triggers on the way back:** entering a scene arms every trigger as if Delores were outside it, so one she stands in fires its `trigger_enter` again when she comes back from a close-up (the BookStore's doll eyes). Arming them from where she stands, on the way back only, is undecided.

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
- **The back button is engine UI,** an HTML button, not an actor (2026-11-02): as an actor it needed a sheet of its own, a tint, clicks while input is off and a hover hook. A game gives it its art and tints in `Settings.toml`, and marks its close-ups in their scene files.
- **The way back is `Scene.show`** of the selected actor's scene, with the camera on her. There's no `Scene.back()`, and no scene history.
- **Which scenes are close-ups** is the scene file's own `"closeUp": true`, read by the engine, which handles ESC itself. No per-scene key hook, and no `close_up` field in the scene's script.
- **The back key:** ESC only, for now.

## Open questions

- Triggers on the way back: arm them from where Delores stands?
