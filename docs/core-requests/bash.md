# Bash app requests (apps/bash)

The Bash app (`apps/bash`, package `tessera-app-bash`) replaces foot's three launchers with one
"Bash" entry: bash in foot with Tessera's configuration, app_id `org.tessera.Bash`, an original
icon. See `apps/bash/README.md`.

## Mock mode shows Bash instead of the "Terminal" placeholder
- Status: open (owner: core, `modules/core/src/appmodel.cpp`)
- Need: in `kMockApps`, turn `{"terminal", "Terminal", "Terminal", "#1F2024",
  "utilities-terminal-symbolic", "System", "shell;console"}` into
  `{"bash", "Bash", "Terminal", "#1F2024", "utilities-terminal-symbolic", "System",
  "shell;console;terminal"}`, rename the `kMockActions` entry's app from `"terminal"` to `"bash"`,
  and add `"bash"` to `kMockArtwork`, so `TESSERA_MOCK=1` shows `apps/bash/assets/icon.svg`.
- Why: the user asked for one terminal called Bash; mock screenshots should match the phone.
  The mock id changes from `org.tessera.mock.terminal` to `org.tessera.mock.bash`; grep the
  module tests and saved home layouts for the old id first (homescreen layout defaults, search).
- Meanwhile: with `TESSERA_APPLICATIONS_DIRS=build/share/applications` the shell lists the real
  entry and icon (`apps/bash/screens/home.png`).

## tessera-session: desktop entry overrides first in XDG_DATA_DIRS
- Status: done in this branch (the orchestrator assigned `shell/session/` for it; architect please
  review): `shell/session/tessera-session` prepends `/usr/share/tessera/xdg-override`
  (`TESSERA_XDG_OVERRIDE_DIR` for tests) to `XDG_DATA_DIRS` when its `applications/` exists, keeps
  the XDG default (`/usr/local/share:/usr/share`) after it when the variable was unset, never adds
  it twice and does not import it into systemd --user. `shell.session_env` case 10 covers it.
- Why: foot's package owns `/usr/share/applications/foot*.desktop`; a same-id NoDisplay copy in an
  earlier data dir hides them without touching foot, and any other package can use the same dir.

## Icon table
- Status: open (owner: kit/icons, `apps/ICONS.md`)
- Need: add a palette row: Bash | slate `#3C414B -> #121418` | white prompt chevron (stroke 92),
  green cursor bar `#5BE37D -> #2FC35A`.
