# Bash

The terminal on the Home Screen: one "Bash" launcher that opens a bash login
shell in [foot](https://codeberg.org/dnkl/foot), styled for the phone. It
replaces foot's own three launchers (Foot, Foot Client, Foot Server), which
the phone used to show in the App Library.

Not a Kit app: there is no QML. The directory ships a launcher script, a
desktop entry, the icon and a foot configuration.

| File | Installed as | What |
|---|---|---|
| `tessera-app-bash` | `/usr/bin/tessera-app-bash` | `foot --app-id=org.tessera.Bash --title=Bash --config=<foot.ini> -- bash -l` (`sh -l` without bash), started in `$HOME` |
| `org.tessera.Bash.desktop.in` | `/usr/share/applications/org.tessera.Bash.desktop` | Name=Bash, Categories=System;TerminalEmulator;, StartupWMClass=org.tessera.Bash |
| `foot.ini` | `/usr/share/tessera/bash/foot.ini` | font, padding, dark palette (below) |
| `assets/icon{,-dark,-tinted}.svg` | `hicolor/scalable/apps/org.tessera.Bash{,-dark,-tinted}.svg` | the icon, three appearances |
| `xdg-override/applications/foot*.desktop` | `/usr/share/tessera/xdg-override/applications/` | NoDisplay copies of foot's launchers |

Package: `tessera-app-bash` (depends on `bash`, `foot`, `fonts-dejavu-core`), pulled
in by `tessera-phone`.

## How foot's launchers are hidden

foot installs `foot.desktop`, `footclient.desktop` and `foot-server.desktop`
in `/usr/share/applications`. Bash ships entries with the same desktop ids and
`NoDisplay=true` in `/usr/share/tessera/xdg-override/applications`, and
`tessera-session` puts `/usr/share/tessera/xdg-override` first in
`XDG_DATA_DIRS` (only for tessera and the apps it starts, and only when the
directory exists). The shell's AppModel follows XDG precedence (the first data
dir wins for a desktop id), so it lists Bash and none of foot's entries.
foot's package is untouched; NoDisplay (not Hidden) keeps foot usable for
anything that opens it by id. `sudo apt remove tessera-app-bash` brings the three
launchers back.

## Window matching

foot runs with `--app-id=org.tessera.Bash`, the desktop id, so the shell maps
the window to the Bash entry: one instance (tapping the icon again brings the
window back), the Bash icon on its app switcher card.

## foot configuration

- Font: DejaVu Sans Mono 9 (Inter has no monospace cut). Tessera gives clients
  output scale 3 and a 360 x 740 surface on the FP4 (393 x 807 pt at dpr 2.75);
  with `dpi-aware=no` size 9 is a 12 px em (36 device px, about Theme.footnote)
  and about 49 columns.
- Padding 8 x 6 (scaled), grid centred.
- Palette: Tessera's dark appearance: black background, `#F2F2F7` text, the
  dark system colours for the eight regular ANSI colours and their Increase
  Contrast variants for the bright ones.
- Beam cursor that does not blink (a blinking cursor redraws twice a second at
  idle), 4000 lines of scrollback, pointer hidden while typing.
- The colour section is `[colors-dark]` (foot 1.26+; 1.28 dropped `[colors]`).
  For older foot the launcher writes a copy with `[colors]` to
  `$XDG_RUNTIME_DIR/tessera-bash-foot.ini`.
- Your own: copy the file to `~/.config/tessera/bash/foot.ini`; that copy is
  used instead.

## Icon

Original work drawn for Tessera from basic shapes: a white prompt chevron and a
green cursor bar on a slate tile (`#3C414B -> #121418`); dark: the standard dark
tile; tinted: greys. No foot imagery, no third-party artwork. Glyph box 538 x
444 on the 1024 tile, stroke 92.

## Tests

- `app.bash.launcher` (+ `app.bash.launcher_busybox`, a BusyBox shell, run when `busybox` is installed):
  `tests/launcher_test.sh` runs the launcher with a fake foot: app id, title,
  config, `bash -l` / `sh -l`, the user's config, the `[colors]` copy for old
  foot, missing foot (exit 127). With foot installed it also runs
  `foot --check-config` on foot.ini.
- `app.bash.tst_entries`: AppModel with XDG_DATA_DIRS = override, system: foot's
  three entries hidden, Bash listed and found by "terminal", the window's
  app_id resolves to Bash; with the override last (or absent) foot shows.
- `apps.discovery` covers the build-tree entry like every app's.
- `shell.session_env` case 10: `tessera-session` prepends the override dir.

## Screens

`screens/shots.sh` regenerates them (build tree apps, scale 2):

- `icon-180.png`: default, dark, tinted at 180 px on the real tile mask, next to
  Calculator, Clock and Settings.
- `home.png`: the Home Screen with the build tree's apps.
- `library-dark.png`: App Library, dark.

Mock mode (`TESSERA_MOCK=1` without `TESSERA_APPLICATIONS_DIRS`) still shows
core's generic "Terminal" placeholder; `docs/core-requests/bash.md` asks core to
turn it into Bash with this artwork.
