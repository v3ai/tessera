# Tessera.Search (search)

Pull down on home to search apps (and later settings/contacts).

Status: implemented. Top Hit, ranked apps, settings deep links, contacts, safe calculator/unit conversion, web row, suggested apps, interruptible spring pull/dismiss.

## Owner scope

The agent owning this module may edit only:

- `modules/search/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/search.md` (requests for changes in core, the shell or other modules)

Shell slot: `search` (z 25).

## Public QML API (`import Tessera.Search`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **SearchOverlay**
  - `shown: real` (readonly): 0..1 spring value; blur, dim and content scrub with it
  - `query: string`: field text (settable)
  - `dragging: bool` (readonly)
  - `focusRequests: int` (readonly in spirit): how often the field asked for keyboard focus (tests)
- **SearchEngine** (C++ singleton): `search(q)`, `suggestions(n)`, `activate(row)`, `launchCount(appId)`, `lastAction`
- Pure C++ `Calculator` (hand-written recursive-descent parser, no script engine)

## ShellState

Reads: searchOpen, searchProgress, keyboardVisible, keyboardHeight

Writes: searchOpen, searchProgress (closing); launchOrigin/launchingAppId when launching a result

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Follows searchProgress; tap outside dismisses (tests exist)
- Search field focuses and raises the keyboard (`searchInput` has active focus synchronously with `searchOpen`;
  `Qt.inputMethod.show()` is requested; e2e `tests/search-keyboard.json` -> ctest `search.e2e_keyboard`, registered
  when the virtual keyboard input-context plugin is installed, see docs/core-requests/search.md)
- Results from AppModel.search() ranked; Enter launches top hit
- Screens: `search.png`, `search-results.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L search` passes with no QML warnings
- Existing tests in `modules/search/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/search/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Blurred wallpaper background (scrubs with the gesture)
- [x] Suggestions row
- [x] Top hit, then apps list, settings, contacts, web
- [x] Results list follows the keyboard inset (spring-smoothed); field focuses as the overlay starts opening

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L search --output-on-failure
build/bin/tessera-shot --state '{"searchOpen":true}' --out modules/search/screens/search.png
build/bin/tessera-shot --state '{"searchOpen":true}' --script '[{"tap":[196,90]},{"wait":300}]' --out modules/search/screens/search-results.png   # then tap keys to type a query
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```


See docs/core-requests/search.md for the settings URI scheme, contacts service and launch-count requests.
