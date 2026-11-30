# Tessera.Wallpaper (wallpaper)

Home and lock wallpapers. Also the blur source for widgets and the dock (`Backdrops.wallpaper`).

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/wallpaper/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/wallpaper.md` (requests for changes in core, the shell or other modules)

Shell slot: `wallpaper` (z 0, inside the underlay).

## Public QML API (`import Tessera.Wallpaper`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Wallpaper**
  - `variant: string` - "home" | "lock"
  - `dim: real` 0..1 - darkening veil (folders, app library, CC)
  - `zoom: real` - scale used by the app-launch and unlock zoom (1.0 = rest)

## ShellState

Reads: darkMode (dark appearance variant); lockProgress, ccProgress, switcherProgress (to drive zoom/dim, optional)

Writes: - (read only)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Default wallpapers are original art (generated gradients/shapes or SVG made in-repo); light and dark variants
- `zoom` and `dim` animate without re-rendering the image (GPU transform only)
- Screens: `wallpaper-home.png`, `wallpaper-lock.png`, `wallpaper-dark.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L wallpaper` passes with no QML warnings
- Existing tests in `modules/wallpaper/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/wallpaper/screens/` (light + dark where relevant), made with `tessera-shot`

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Wallpaper picker (user image from ~/Pictures, crop/position)
- [ ] Perspective/parallax zoom on unlock and app launch
- [ ] Dims in dark mode
- [ ] Separate lock and home wallpaper with lock-style clock depth effect (later)

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L wallpaper --output-on-failure
build/bin/tessera-shot --component Tessera.Wallpaper/Wallpaper --out modules/wallpaper/screens/wallpaper.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
