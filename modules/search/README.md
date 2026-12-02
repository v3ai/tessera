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

## Performance

- Result rows are a pool per section that only grows: a keystroke rebinds the rows to the new results
  instead of destroying and creating them (host: 1.7 -> 0.6 ms per keystroke). Spare rows are hidden
  and nameless. Guard: `test_typingKeepsTheRows`.
- The dimmer is folded into the veil's tint (exact at every strength, see the comment in
  SearchOverlay), so the open overlay blends one full-screen layer less per frame: 17.2 -> 14.9 Mfrag per
  frame opening, 18.3 -> 15.8 while typing (xvfb/llvmpipe at 2.75x; screenshots within 1 %). Software
  rendering and Reduce Transparency keep the separate dimmer.
- Opening still re-blurs every frame, because the home screen zooms under the veil (19 offscreen passes
  every other frame, most of them the home screen's own materials): docs/core-requests/search.md.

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
- Screens: `search.png`, `search-dark.png`, `search-results.png`, `search-results-dark.png`, `search-noresults.png`
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L search` passes with no QML warnings
- Existing tests in `modules/search/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/search/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Blurred wallpaper background (scrubs with the gesture)
- [x] Zero query (overlays spec 9.4): 8 suggested apps in 2 rows of 4, ranked by
      `SearchEngine.suggestionScore` (launches in the last 14 days decayed with a 3-day half-life, +1 for the
      same hour on 3+ days; ties alphabetical, no history: dock order), then up to 5 recent searches.
      No settings shortcuts.
- [x] Top hit (no header), then calculation, apps (4), settings (3), contacts (3), web; each capped section
      has a "Show More" / "Show Less" button (`showMore_<id>`); sections carry `limit` from
      `SearchEngine.sectionLimit()`
- [x] "No Results" (`noResults`) above the web row when nothing else matched
- [x] Rows 52 / 60 pt, top hit 76 pt with a 52 pt icon; the matched part of a title is drawn at full white,
      the rest at 85 %
- [x] Keyboard return key labelled Go (`EnterKey.type: Qt.EnterKeyGo`)
- [x] Results list follows the keyboard inset (spring-smoothed); field focuses as the overlay starts opening

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L search --output-on-failure
build/bin/tessera-shot --state '{"searchOpen":true}' --out modules/search/screens/search.png
build/bin/tessera-shot --state '{"searchOpen":true}' --script '[{"tap":[196,90]},{"wait":300}]' --out modules/search/screens/search-results.png   # then tap keys to type a query
build/bin/tessera-shot --component Tessera.Search/SearchOverlay --state '{"searchOpen":true}' --props '{"query":"o"}' --after-ms 1200 --out modules/search/screens/search-results.png
build/bin/tessera-shot --dark --component Tessera.Search/SearchOverlay --state '{"searchOpen":true}' --props '{"query":"not"}' --after-ms 1200 --out modules/search/screens/search-results-dark.png
build/bin/tessera-shot --component Tessera.Search/SearchOverlay --state '{"searchOpen":true}' --props '{"query":"zzzz"}' --after-ms 1200 --out modules/search/screens/search-noresults.png
build/bin/tessera-shot --dark --state '{"searchOpen":true}' --after-ms 900 --out modules/search/screens/search-dark.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place
```


See docs/core-requests/search.md for the settings URI scheme, contacts service and launch-count requests.
