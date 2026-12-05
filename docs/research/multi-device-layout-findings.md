# Multi-device layout findings

Source: `scripts/shots-matrix.sh` (xvfb backend, 1 px per pt) on eight profiles: `samsung-a3`
(360x640 pt @1.5), `xiaomi-wt88047` (360x640 @2), `pine64-pinephone` (411x823 @1.75),
`oneplus-enchilada` (notch, 393x829 @2.75), `fairphone-fp4` (waterdrop), `oneplus-billie2` (punch-hole
top-left, 411x914 @1.75), `fairphone-fp5` (punch-hole centre, 408x900 @3), `lg-judyln` (notch,
411x891 @3.5). Contact sheet: `docs/screens/profile-matrix.jpg` (rows in that order; columns lock, home,
control center, notifications, app library, keyboard, settings). Date: 2026-12-05. Shell code was not
changed; these are for the layout wave. Screenshot names are `<profile>/<screen>.png` in the matrix output.

Profile data: no problems found (all 37 profiles pass the invariants test; sizes, scales and status bar
heights look right in the shots).

## Bugs on small screens (360x640)

1. `samsung-a3/home.png`, `xiaomi-wt88047/home.png`: the home grid keeps five rows of icons; the fifth row
   (Wallpapers, Text Editor) collides with the page-dots/"Search" pill and the dock, and the labels of that
   row are drawn over the pill. The grid should drop to four rows (or shrink the row pitch) when the
   height cannot hold five rows plus pill plus dock.
2. `samsung-a3/keyboard.png`, `xiaomi-wt88047/keyboard.png`: with the keyboard up in search, the
   "Suggested" panel runs under the predictive bar (its bottom edge is cut by the keyboard); the results
   area does not shrink to the space above the keyboard.
3. `samsung-a3/lock.png`: media card and the notification card nearly touch (the stacked-notification edge
   sits against the flashlight/camera buttons); the clock is large relative to the 640 pt height. Gaps need
   to scale with the available height.
4. `samsung-a3/app-library.png`, `xiaomi-wt88047/app-library.png`: the third row of folder tiles is cut at
   the bottom ("Information & Reading" label clipped by the screen edge). Probably just scroll, but there is
   no bottom fade or inset hinting that it scrolls.

## Odd screens

5. Cutouts are not drawn by the shot tool or the shell mock, so no screenshot can show a status-bar
   collision with a notch, waterdrop or punch-hole. In `oneplus-enchilada/home.png`, `lg-judyln/lock.png` and
   `oneplus-billie2/home.png` the clock and icons sit where a notch/punch-hole would be on the real
   panel (the notch at `x` 138..256 pt on enchilada is clear of the left/right groups, but the status bar
   content on the punch-hole top-left phone, billie2 x 33..51 pt, overlaps the "10:30" clock). Needs a
   cutout overlay in tessera-shot (`--show-cutout`) and status-bar insets taken from `Session.device.cutout`.
6. `oneplus-billie2/*`: the punch-hole is top-left, the status bar clock is also top-left, so the
   status bar needs a left inset (see 5).
7. `pine64-pinephone/*`, `fairphone-fp5/*` (scales 1.75 and 3): the blurred wallpaper behind control center,
   notification center and the keyboard renders as hard-edged blobs, much blockier than at 1.5 or 2.75
   (compare `samsung-a3/control-center.png`). Likely the blur downsample factor interacts with fractional
   or high scales; check on a real GPU before treating it as a bug (llvmpipe here).
8. `*/settings.png` shows the mock window placeholder, not the real Settings app (the shot tool's
   `--windows settings` does not launch the app), so Settings layout is not covered by this matrix yet.

## Fine

Control center, notification center and the app library are correct on every profile, from 360x640 at
1.5 to 411x914 at 1.75 and 408x900 at 3; the keyboard fits all widths (letters row at 360 pt is tight but
legible).
