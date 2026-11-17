# Fonts

A game ships its fonts in a `Fonts` folder, with a stylesheet, `Fonts/fonts.css`, that declares them. When the game has one, the engine links it into the page before the game starts. A game without it gets the browser's sans-serif everywhere, and no error.

The stylesheet holds two kinds of rules:

1. **An `@font-face` rule for each font**, with its files' paths relative to `fonts.css` itself. Each family it declares can be used anywhere in the game: by the interface (below), and by `Scene.draw_text`'s `font` option (see [Text over a scene](Scene.md#text-over-a-scene)).
2. **Which font the interface uses**, as two CSS variables on `:root`, each a `font-family` list:
    - `--ui-font`: the hover text, the verb menu and the options;
    - `--talk-font`: the say lines and the conversation choices.

    Either one left out is `sans-serif`.

```css
:root {
    --ui-font: Savior1, sans-serif;
    --talk-font: NokiaSmallBold, sans-serif;
}

@font-face {
    font-family: "Savior1";
    src:
        url("./savior1.woff2") format("woff2"),
        url("./savior1.woff") format("woff");
    font-display: swap;
}

@font-face {
    font-family: "NokiaSmallBold";
    src:
        url("./nokia-small-bold.woff2") format("woff2"),
        url("./nokia-small-bold.woff") format("woff");
    font-display: swap;
}
```

The browser downloads a font the first time something uses it. With `font-display: swap`, the text shows in the next font of the list until then.

Run `make manifest` after adding `fonts.css`: the engine only links it when the manifest lists it. The font files themselves aren't listed, since the browser fetches them through the stylesheet.
