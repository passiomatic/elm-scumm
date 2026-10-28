module Test.Engine.DeloresSpriteSheetFixture exposing (json)

{-| A trimmed-down slice of the real `Delores/SpriteSheets/Delores.json` — just a
few real entries (`bstand_head1`/`rstand_head1`/`fstand_body1`, each
copied verbatim, `trimmed: true` and all), not the full 414-frame file —
so this fixture is quick to adjust by hand if the real TexturePacker
shape ever changes, while still exercising `Engine.SpriteSheet.codec`
against genuinely real data rather than an invented shape.

**This changes what `Test.Engine.SpriteSheet`'s "cross-checked against
the real ..." test actually proves**: it's no longer a live, ongoing
cross-check against the complete real atlas (that would need the full
414-frame file back), just a regression check that `SpriteSheet.frame`
still reproduces the same gaps this trimmed fixture was built to
reproduce (everything except `bstand_head1` absent on purpose, matching
the real, previously-confirmed gaps in the actual asset) -- see that
test's own updated wording.

-}


json : String
json =
    """
{
  "frames": {
    "bstand_head1": {
      "frame": {"x": 356, "y": 1408, "w": 22, "h": 31},
      "rotated": false,
      "trimmed": true,
      "spriteSourceSize": {"x": 21, "y": 23, "w": 22, "h": 31},
      "sourceSize": {"w": 64, "h": 100}
    },
    "rstand_head1": {
      "frame": {"x": 396, "y": 1170, "w": 24, "h": 34},
      "rotated": false,
      "trimmed": true,
      "spriteSourceSize": {"x": 20, "y": 23, "w": 24, "h": 34},
      "sourceSize": {"w": 64, "h": 100}
    },
    "fstand_body1": {
      "frame": {"x": 455, "y": 1016, "w": 24, "h": 50},
      "rotated": false,
      "trimmed": true,
      "spriteSourceSize": {"x": 19, "y": 46, "w": 24, "h": 50},
      "sourceSize": {"w": 64, "h": 100}
    }
  },
  "meta": {
    "app": "https://www.codeandweb.com/texturepacker",
    "version": "1.0",
    "image": "Delores.png",
    "format": "RGBA8888",
    "size": {"w": 510, "h": 1442},
    "scale": "1"
  }
}
"""
