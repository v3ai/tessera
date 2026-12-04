# Tessera.Wallpaper (wallpaper)

Home and lock wallpapers. Also the blur source for widgets and the dock (`Backdrops.wallpaper`).

Status: **implemented** - six original procedural wallpapers (GLSL shaders, software-renderer fallback), light/dark palettes, separate lock/home selection with a picker model, tilt parallax.

## Owner scope

The agent owning this module may edit only:

- `modules/wallpaper/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/wallpaper.md` (requests for changes in core, the shell or other modules)

Shell slot: `wallpaper` (z 0, inside the underlay).

## Public QML API (`import Tessera.Wallpaper`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Wallpaper**
  - `variant: string` - "home" | "lock"
  - `dim: real` 0..1 - darkening veil. The home wallpaper computes it itself: `max(folderOpen || appLibraryOpen ? 0.35 : 0, 0.3 * searchShown)` with searchShown = searchOpen ? 1 : searchProgress (CC/NC/switcher use their own Material tint; no wallpaper dim)
  - `zoom: real` - 1.0 = rest. Home computes it itself: springs to 1.1 while `appVisible`, and is `1 + 0.1 * (1 - lockProgress)` while locked (unlock zoom)
  - `wallpaperId: string` - which wallpaper; follows `WallpaperStore.homeId/lockId` for this variant, assignable for previews
  - `dark: bool` - appearance, follows `ShellState.darkMode` (palettes crossfade with a spring)
  - `parallax: bool` - tilt parallax on/off (default on; auto-off under `ShellState.reduceMotion`, while an app covers home, while the screen is off, or when no accelerometer exists). Hand tremor is ignored: a dead band of about 1.6 degrees on a 150 ms low-pass (nothing published, no frame), the sensor drops to 4 Hz after 2 s without a deliberate tilt, and published steps are at least about one physical pixel
  - `blur: real` - blur radius in points. Home computes it itself: springs to 30 while `folderOpen || appLibraryOpen`, and is `30 * searchShown` (1:1 with the search pull). The blur radius is fixed at 30: a half-resolution blurred copy of the art is rendered once per art change (`objectName: wallpaperBlurred`) and `blur` is its opacity over the sharp art (`min(1, blur / 30)`), so a blur ramp, zoom and tilt never re-run a blur. Enabled only while blur > 0.2
  - `effectsAvailable: bool` - GPU blur usable (not the software renderer, no reduce transparency). Without it the blur becomes extra dim: the veil shows `veilOpacity = dim + 0.15 * min(1, blur / 30)`
  - `dim`/`zoom`/`blur` stay assignable only as overrides for tests/screenshots; no other module writes them or `Backdrops.wallpaper.*`

- **WallpaperThumbnail** `{ wallpaperId, dark }` - static preview for pickers
- **WallpaperStore** (singleton, C++) - `homeId`, `lockId` (read/write), `setHome(id)`, `setLock(id)`, `setBoth(id)` (unknown ids are rejected, return false), `idFor("home"|"lock")`, `entry(id)`, `ids()`, `has(id)`, `defaultId`, `count`, and `model` (a list model with roles `id name style seed light dark isHome isLock`, ready for a Settings grid). Selection persists in `<configDir>/wallpaper.ini` unless `Session.ephemeral`.
- **Parallax** (singleton, C++) - `available`, `enabled`, `x`, `y` (-1..1 smoothed tilt relative to a slowly adapting rest pose, published in steps of at least 0.03 (about one physical pixel, the dead band that keeps sensor noise on a still phone from repainting the scene) and at most every 50 ms, i.e. once per active sample). The wallpaper snaps the tilt target to whole physical pixels and glides there with a short critically damped spring (`tiltX`/`tiltY`, `tiltMoving`): sub-pixel and display-rate smooth while moving, no animation frames and a whole-pixel position at rest. Qt Sensors accelerometer (iio-sensor-proxy on the phone), started only while some wallpaper `retain()`s it; never touched in mock mode. `simulate(bool)` / `feed(ax, ay, dtMs)` are test hooks.

## Plain colours

Catalog entries with `style: "solid"` (black, graphite, navy, forest, plum, sand, blush, mint, sky, lavender, white) and any custom id `color:#rrggbb` (`WallpaperStore.customId(color)`, accepted by `has`/`setHome`/`setLock`). Black is true `#000000` in both appearances. A solid wallpaper is one Rectangle (`objectName: wallpaperSolid`): no shader, no cached layer, no blurred copy, and no extra no-GPU dim for blur (the blur of a plain colour is that colour; Materials still blur the shared backdrop once). Light plain colours get a faint veil (`legibilityVeil`, 0.55 per luminance above 0.6: white 0.22) so the white shell text stays readable. `Wallpaper.artLuminance` / `lightArt` (luminance above 0.62) give what the status bar will pick (dark content on light colours) without a readback; `WallpaperStore.luminance(id, dark)` and `isSolid(id)` for pickers. Model gets a `solid` role. More gradients: aurora, ember, lagoon, petal, slate (same shaders, new palettes).

## Settings app

`WallpaperStore` follows `wallpaper.home` / `wallpaper.lock` in the shared settings store (what the Settings app writes), live; unknown ids
are ignored. `wallpaper.ini` is still written for older builds and read at start-up when the store has no entry.

## Rendering

- Three fragment shaders in `shaders/` (`mesh`, `waves`, `orbs`), each a handful of ALU ops with no loops or texture reads, dithered against banding, compiled to `.qsb` by `qt_add_shaders`. Each catalog entry is a style, a seed and a 4-colour light and dark palette.
- `backdropSource` (read-only Item): what Materials' shared blurs capture instead of the wallpaper itself: the art at rest (no zoom, tilt, blur or dim), in the wallpaper's own coordinates. `backdropDim` (read-only, = `veilOpacity`) is the black veil Materials apply themselves when they sample the blurred copy, so zoom, tilt, blur and dim ramps never re-run a blur. `Backdrops` and `MaterialBackdrop` use it when a source offers it.
- The shader output is cached in a layer at half the physical resolution (`WallpaperArt.textureScale`): `zoom`, `dim` and parallax are GPU transforms of that texture, so animating them never re-runs the shader. Only a palette crossfade (dark-mode switch) or a resize re-renders it.
- Tilt only moves the art item (a transform of its cached layer): it does not re-render the shader, the blurred copy or the shared Material blurs (they capture the art at rest). Measured with `QSG_RENDER_TIMING` on llvmpipe (xvfb): a simulated tilt renders one scene-graph pass per frame at display rate (about 8 frames/s before, steps; now every vsync while moving) and 0 frames at rest.
- The art is oversized by `Theme.spacing.m` on every side so tilting never reveals an edge.
- With the Qt Quick software renderer (or unknown graphics API) `WallpaperArt` falls back to a gradient with soft discs built from Rectangles.

## ShellState

Reads: darkMode (dark appearance variant); folderOpen, appLibraryOpen, searchOpen, searchProgress (dim, blur); appVisible, locked, lockProgress (zoom)

Writes: - (read only)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Default wallpapers are original art (generated gradients/shapes or SVG made in-repo); light and dark variants
- `zoom` and `dim` animate without re-rendering the image (GPU transform only); bool-driven parts spring, finger-driven parts (search pull, unlock drag) follow 1:1
- Automatic dim/zoom rules above keep working (tests exist); changing a rule is a contract change: update this README and tell the homescreen/appswitcher owners
- Screens: `wallpaper-home.png`, `wallpaper-lock.png`, `wallpaper-dark.png`, `wallpaper-blur.png` (folder open, GL blur)
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L wallpaper` passes with no QML warnings
- Existing tests in `modules/wallpaper/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/wallpaper/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Wallpaper picker model + thumbnails (`WallpaperStore.model`, `WallpaperThumbnail`); user images from ~/Pictures with crop/position are a later extension (needs a Settings UI)
- [x] Zoom on unlock and app launch (existing rules) plus accelerometer tilt parallax
- [x] Dark mode: darker palettes for every wallpaper, crossfaded
- [x] Separate lock and home wallpaper selection
- [ ] Clock depth effect (subject in front of the clock) - later; needs segmented art

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L wallpaper --output-on-failure
build/bin/tessera-shot --component Tessera.Wallpaper/Wallpaper --out modules/wallpaper/screens/wallpaper-home.png
build/bin/tessera-shot --component Tessera.Wallpaper/Wallpaper --props '{"variant":"lock","wallpaperId":"tides"}' --out modules/wallpaper/screens/wallpaper-lock.png
build/bin/tessera-shot --component Tessera.Wallpaper/Wallpaper --dark --props '{"wallpaperId":"orchid"}' --out modules/wallpaper/screens/wallpaper-dark.png
build/bin/tessera-shot --component Tessera.Wallpaper/Wallpaper --state '{"folderOpen":true}' --after-ms 900 --out modules/wallpaper/screens/wallpaper-blur.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
