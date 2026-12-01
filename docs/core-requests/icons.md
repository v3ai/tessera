# Core requests: app icons

## Dark and tinted app icon variants (foundations 7.4, homescreen 12.2 / CORE-6)
- Status: open
- Need: appearance-aware app icon lookup in the `appicon` image provider, a
  matching property on `AppIcon` / the `iconSource` role, and install rules for
  the variant files in `apps/cmake/TesseraApp.cmake`.
- Why: the Home Screen, dock, App Library, search and notifications show the
  same bright tiles in dark mode today. Every first-party app now ships
  `assets/icon-dark.svg` and `assets/icon-tinted.svg` beside `assets/icon.svg`
  (see `apps/ICONS.md`), but nothing reads them.
- File contract (all three are full-bleed, opaque, unmasked squares, so the
  existing full-bleed check in `TesseraImageProvider::renderAppIcon` holds):
  - `icon.svg`: default appearance (colour tile, white or coloured glyph).
  - `icon-dark.svg`: near-black tile `#1C1C1E -> #121214` (vertical), glyph in
    the app's own colours, lightened where needed. Used as is.
  - `icon-tinted.svg`: the same dark tile with a greyscale glyph; lightness
    encodes hierarchy (primary parts white, secondary parts mid grey). The
    provider colourises it with the user's hue.
- Proposed API:
  - URL: `image://tessera/appicon/<appId>?icon=..&appearance=dark|tinted&tint=RRGGBB`
    (`appearance` absent = default). `TesseraImageProvider::appIconUrl(...)`
    gains `appearance` and `tint` arguments.
  - Lookup: resolve `icon` to a path `P` as today; for `dark` try
    `<dir(P)>/<stem(P)>-dark.<ext>`, for `tinted` try `<stem(P)>-tinted.<ext>`.
    This works for the build tree (desktop `Icon=` is the absolute
    `apps/<app>/assets/icon.svg`) and for installed icons
    (`hicolor/scalable/apps/<id>.svg` next to `<id>-dark.svg`, `<id>-tinted.svg`).
  - Fallbacks when no variant file exists: dark = generated as in foundations
    7.4 (dark tile, glyph keeps its hue); tinted = dark variant converted to
    luminance, then the step below.
  - Tinting: render the tinted file, then `QPainter::CompositionMode_Multiply`
    a fill of the tint colour (lightened ~10%) over it, alpha preserved. White
    glyph parts become the tint, greys a darker tint, the near-black tile stays
    near-black with a trace of the hue.
  - `AppIcon { appearance }` (enum Default/Dark/Tinted), defaulting to a binding
    on a new `LiveSettings` key `homescreen.iconStyle`
    (`automatic|default|dark|tinted`, automatic = `ShellState.darkMode ? Dark : Default`)
    and `homescreen.iconTint` (colour). The appearance is part of the image URL
    so the pixmap cache keys on it and icons swap when the mode changes.
  - `tessera_add_app()`: if `assets/icon-dark.svg` / `assets/icon-tinted.svg`
    exist (or `ICON_DARK` / `ICON_TINTED` are given), install them to
    `share/icons/hicolor/scalable/apps/<DESKTOP_ID>-dark.svg` / `-tinted.svg`.
- Workaround meanwhile: none in the shell; variants ship next to `icon.svg` and
  are previewed by pointing `TESSERA_APPLICATIONS_DIRS` at copies of the build
  `.desktop` files whose `Icon=` names the variant file.

## Live date on the Calendar icon (P2)
- Status: open
- Need: optional dynamic glyph for `org.tessera.Calendar`: weekday and day of
  month from `Clock` instead of the static "TUE 17" in the artwork.
- Why: a calendar tile that shows a fixed date looks wrong six days a week.
- Proposed API: a provider hook `appicon/<appId>?dynamic=date` that draws the
  white tile, the weekday (red, `Theme` semibold caps) and the day number
  (light weight) with Inter at the tile's size; `AppIcon` adds `dynamic` for
  the Calendar entry and refreshes at midnight. Dark/tinted follow the same
  palette rules as the static files.
- Workaround meanwhile: static artwork.
