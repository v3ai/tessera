# Tessera.AppLibrary (applibrary)

Automatic category folders plus an alphabetical list with search.

Status: **stub** - renders a placeholder and satisfies the minimal contract below.

## Owner scope

The agent owning this module may edit only:

- `modules/applibrary/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/applibrary.md` (requests for changes in core, the shell or other modules)

Shell slot: hosted by HomeScreen (DEPENDS Tessera.AppLibrary) as the page after the last home page.

## Public QML API (`import Tessera.AppLibrary`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **AppLibrary**
  - signal `launchRequested(string appId)`

## ShellState

Reads: appLibraryOpen

Writes: launchOrigin, launchingAppId before launch

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Categories from AppModel `categories` role (freedesktop main categories) mapped to a small set of folders
- Search field filters via AppModel.search(); list view grouped A-Z with section index
- Screens: `applibrary.png`, `applibrary-search.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L applibrary` passes with no QML warnings
- Existing tests in `modules/applibrary/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/applibrary/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Category tiles: 3 big icons + 4 small
- [ ] Suggestions / recently added
- [ ] Search field at top, alphabetical list on focus
- [ ] Scrub section index on the right edge

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L applibrary --output-on-failure
build/bin/tessera-shot --state '{"appLibraryOpen":true}' --out modules/applibrary/screens/applibrary.png
build/bin/tessera-shot --state '{"appLibraryOpen":true}' --script '[{"tap":[196,90]},{"wait":500}]' --out modules/applibrary/screens/applibrary-search.png   # tap your search field
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```
