# App icons

Every first-party app ships three SVGs in `apps/<app>/assets/`:

| File | Appearance | Used today |
|---|---|---|
| `icon.svg` | default: colour tile, white or coloured glyph | yes (`tessera_add_app` `ICON`, installed as the app icon) |
| `icon-dark.svg` | dark: near-black tile, glyph in the app's colours | not yet, see `docs/core-requests/icons.md` |
| `icon-tinted.svg` | tinted: near-black tile, greyscale glyph the shell colourises | not yet, see `docs/core-requests/icons.md` |

All of them are **original work**, drawn for Tessera from basic shapes
(rectangles, circles, ellipses and hand-placed paths). Nothing was traced or
copied from another platform's or company's artwork, and no trademarks or
third-party assets are used. The metaphors (handset, speech bubble, gear,
compass, folder, ...) are the generic ones every platform shares.

## Canvas and shape

- 1024 x 1024 viewBox, **full-bleed and unmasked**: the tile background fills
  the whole square. The `appicon` image provider detects full-bleed artwork
  (opaque corners) and clips it to the superellipse tile itself
  (foundations 7.1); never pre-round the corners.
- Only features QtSvg renders: linear/radial gradients (bounding-box or
  user-space), `clipPath`, transforms, `fill-rule`, opacity. No filters, masks,
  text or embedded images (glyph letters and numerals are stroked paths).
- Each file has a unique set of gradient ids (`tile`, `glyph`, ...).

## Grid (fractions of the 1024 tile)

| Element | Value |
|---|---|
| Square glyph box | ~0.56-0.62 (gear, camera lens group, rosette, key grids: 568 px) |
| Wide glyph box | width ~0.64, height <= 0.50 (bubble, camera body, folder) |
| Circular glyphs | diameter 0.62-0.66 (avatar, compass dial); the clock face is the exception at 0.79 |
| Full-tile artwork | paper/sky tiles (Calendar, Notes, Reminders, Photos, Files, Weather) |
| Stroke weights | 40-56 for glyph lines (calculator symbols, template outline, numerals); 20-30 for fine detail (weekday letters, clock hour ticks) |
| 2 x 2 key grids | 262 px keys, 44 px gap, 78 px corner radius (Calculator, Kit Gallery) |
| Optical centre | geometric centre; the handset sits 8 px right of centre to balance its heavy back |

## Palette

Tile gradients run top to bottom (top lighter).

| App | Tile | Glyph |
|---|---|---|
| Phone | green `#67E27C -> #1FAF41` | white handset |
| Messages | green `#6AE37E -> #1FAF41` | white speech bubble with swept tail |
| Contacts | grey `#C7CAD1 -> #8C919B` | white bust clipped to an avatar circle (white 0.2 disc) |
| Settings | light grey `#D3D6DB -> #999EA7` | graphite 12-tooth gear `#62666E -> #3A3D43`, six lightening holes |
| Camera | light grey `#F3F4F6 -> #C5C8CE` | graphite body, light lens ring, blue glass, amber dot `#FFC23D` |
| Photos | white `#FFFFFF -> #F0F0F4` | six-petal pinwheel, petals at 0.86 opacity: `#FF5B61 #FFAE1F #A2D838 #1FC7B3 #3E8CFF #A660F3` |
| Music | pink-red `#FF6C86 -> #F2264C` | white beamed eighth notes |
| Clock | black `#2C2C2E -> #0B0B0C` | white face, ink `#1C1C1E` ticks and hands at 10:09, orange `#FF9500` seconds hand |
| Calendar | white `#FFFFFF -> #EFEFF3` | red `#FF3B30` "TUE", ink `#1C1C1E` "17" (stroked) |
| Reminders | white `#FFFFFF -> #EFEFF3` | ring-and-dot bullets `#0A84FF #FF3B30 #FF9500`, grey `#D4D4D9` lines |
| Notes | white `#FFFFFF -> #F2F2F5` | yellow header `#FFDA55 -> #FFC414` with `#E5A800` edge, ruled lines `#CFCFD5` |
| Calculator | graphite `#46464A -> #1E1E20` | 2 x 2 keys: grey `#9C9CA2 -> #7C7C82` (+ - x), amber `#FFAE2E -> #FF8A00` (=) |
| Files | white `#FFFFFF -> #EDF0F5` | blue folder: back `#2F8FF5 -> #1666D9`, front `#62BBFF -> #2A86F2` |
| Browser | blue `#52B7FF -> #1561E0` | white dial, blue `#3A7DEB` ticks, red `#FF3B30` / slate `#AEB7C6` needle pointing north-east |
| Weather | sky `#2A6FE4 -> #73BBF3` | sun `#FFE766 -> #FFBE12` with soft glow, white cloud |
| Bash | slate `#3C414B -> #121418` | white prompt chevron (stroke 92), green cursor bar `#5BE37D -> #2FC35A` |
| Kit Gallery | navy `#343A5C -> #151829` | four shapes: blue square, green circle, orange capsule, pink triangle |
| Template | indigo `#7C84F6 -> #464DD3` | white rounded-square outline with a plus |

## Dark and tinted

- Dark tile for every app: `#1C1C1E -> #121214` (rgb 28,28,30 -> 18,18,20,
  foundations 7.4).
- Dark: white glyphs take the app's base colour (Phone/Messages green, Music
  pink, Template lavender `#9DA3FF`); paper tiles drop the paper and keep their
  coloured parts (Notes header, Reminders bullets, Calendar weekday); white
  faces become `#2C2C2E` (Clock) and dark parts turn light (Camera body,
  Settings gear) so they stay legible on the dark tile.
- Tinted: same layout as dark, glyph colours mapped to greys whose lightness
  follows their luminance (`0.34 + 0.66 * Y^0.75`), so the shell can multiply a
  single hue over the whole tile. Where two colours would collapse into one grey
  the artwork picks distinct greys (Photos petals, the Calculator "=" key).

## Checking

Render at 60 and 180 px with the real mask, and in the shell:

```sh
TESSERA_APPLICATIONS_DIRS=$PWD/build/share/applications \
  build/bin/tessera-shot --state '{"locked":false}' --out /tmp/home.png
TESSERA_APPLICATIONS_DIRS=$PWD/build/share/applications \
  build/bin/tessera-shot --component Tessera.AppLibrary/AppLibrary --dark --out /tmp/library.png
```

To preview a variant in the shell before the provider supports it, copy
`build/share/applications/*.desktop` to a scratch directory, point `Icon=` at
`icon-dark.svg` / `icon-tinted.svg`, and pass that directory instead.
