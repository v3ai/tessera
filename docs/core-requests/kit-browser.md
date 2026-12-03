# Core / Kit requests from the Browser app (apps/browser)

## 0. Done in core / shell for the browser's fast launch (kept small, documented here)

The browser's engine stays alive without a window (apps/browser/README.md, "Fast launch").
Three things in shared code make that work; everything else is in the app:

* `.desktop` key `X-Tessera-Prewarm=true` -> `DesktopEntry::prewarm`.
* `AppModel::keepsBackgroundProcess(appId)` and `AppModel::startBackgroundApps()`: runs
  `Exec --background` of every such app that has no window, with no app id (not a launch:
  nothing pending, nothing recorded, never handed to the prewarmed app host).
* `shell/main.cpp`: calls it once, `TESSERA_APP_PREWARM_DELAY_MS` (default 8 s) after start when
  it is the compositor with real apps (`TESSERA_APP_PREWARM=0`: off), and exempts the pids of
  such apps from `ProcessReaper` (checked when a window is added and 300 ms later, because
  clients set their app_id after creating the toplevel).

`AppSuspender` needs nothing: the browser does not opt into freezing, and when memory is short
the shell closes its window like any other; the engine then ends itself by the same limit
(`TESSERA_APP_LOWMEM_KB`). Open wish: `tessera_add_app` could take `PREWARM` and write the key
(the browser appends it to its generated desktop files itself), and the shell's
"window N of pid: toplevel after ... ms" line counts from the background start for such apps.

## 1. Host dependency: QtWebEngine (docs/HOST-DEPS.md, packaging)

The Browser renders pages with QtWebEngine (`Qt6::WebEngineQuick`, QML module `QtWebEngine`). The app
builds and runs without it (CMake option `TESSERA_BROWSER_WEBENGINE=AUTO|ON|OFF`, default AUTO: use
it when found). Without it the app shows the mock web in mock mode and a clear "Web engine
unavailable" page otherwise. QtWebEngine was **not installed on the development host**, so the
engine path (`qml/WebPane.qml`, `qml/WebProfiles.qml`, the initialiser in `src/browserenv.cpp`) is
written against the Qt 6 API but has not been compiled or run yet.

Please add to `docs/HOST-DEPS.md` and the packaging:

| System | Packages |
|--------|----------|
| Debian / Ubuntu (build) | `qt6-webengine-dev`, `qt6-webengine-dev-tools`, `qml6-module-qtwebengine` |
| postmarketOS / Alpine (build + runtime) | `qt6-qtwebengine-dev` (build), `qt6-qtwebengine` (runtime, add to the `depends` of the browser package) |

Runtime notes for the phone: QtWebEngine needs `QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox"` only if the
compositor session cannot provide user namespaces; otherwise leave the sandbox on. GPU raster needs
EGL like the rest of the shell; the shell does not forward `QT_QUICK_BACKEND`, so an app on the
software renderer would be very slow with WebEngine (use `--disable-gpu` flags only as a fallback).

## 2. Kit bug: `SwipeActions` throws while a row is destroyed

`apps/kit/qml/SwipeActions.qml`, action button delegate: `height: parent.height` is evaluated after the
parent Row was torn down, giving `TypeError: Cannot read property 'height' of null` (the tests treat any
TypeError as failure). Every deleted/refilled list row triggers it.

Fix: `height: parent ? parent.height : 0` (also guard the other `parent`-dependent bindings in the same
file). The Browser carries a local copy, `qml/LibrarySwipe.qml`, with exactly that change; switch back to
`SwipeActions` after the Kit fix.

## 3. URL handler registration for apps (tessera_add_app)

`tessera_add_app()` cannot write `MimeType=` into the generated `.desktop`. The Browser should declare
`x-scheme-handler/http;x-scheme-handler/https;text/html;application/xhtml+xml;` so other apps (Messages,
Mail) can open links through the shell. Proposed: a `MIMETYPES` argument on `tessera_add_app`, and an
"open URL" launch path in the shell (`Exec=tessera-app-browser %u`; the Browser would then open `%u` in
a new tab, see "Known gaps" in its README).

Status: worked around locally. `apps/browser/CMakeLists.txt` post-edits the generated `.desktop` files
(the same way Settings claims `tessera-settings:`) to add `%u` and the MimeType list, and the app
forwards URLs from a second launch to the running one over the session bus (`org.tessera.Browser`,
method `Open`). Still wanted: the `MIMETYPES` argument (so the post-edit can go) and the shell's
"open URL" launch path calling the handler with the URL.

## 7. Permission store (location, camera, microphone)

The Browser asks per site ("<host> would like to use your location") and remembers the answer per host
in its own `browser.json`. The system-level per-app grant (spec apps-system "Core / shell requests":
permission store and enforcement) is still missing; when it exists, a site request should first check
that the Browser itself is allowed, and Settings > Privacy should list the Browser's per-site answers.
Proposed: `Permissions.check(appId, kind)` / `request(appId, kind)` in Tessera.Kit (backed by the shell).

## 4. Kit candidates (the Browser builds local versions)

* **Collapsing bottom chrome** (`qml/AddressBar.qml`): a bar that shrinks while the page scrolls down and
  returns on scroll up, driven 1:1 by the scroll delta and smoothed by a spring. Other apps with a long
  scrolling page (Reader, Files) would reuse it.
* **Tab-style swipe on a bar** (`AddressBar.swipe`): horizontal swipe with neighbour peeking.
* **Toast** (`qml/Toast.qml`): short transient message. The Kit has no non-modal feedback component.
  Proposed API: `Toast { id: t }`, `t.show("Link copied")`, `duration`.
* **Thumbnail card with swipe-to-close** (`qml/TabCard.qml`).
* **Hit-test pitfall for the docs** (apps/kit/README or APPS-AGENTS.md): in an Item that has a pointer
  handler (e.g. `DragHandler`) a child `MouseArea` with a **negative z** is hit-tested after the handler
  and never receives presses. Use z 0 and declare the MouseArea before the visible siblings.

## 5. Shell: nearby share / "Send to device"

The Share sheet has a "Send to Device" row that currently shows a toast ("Nearby share is not available
yet"). When the shell grows a share target service (D-Bus, `org.tessera.Share`?), the Browser would call
it with `{url, title}`.

## 6. Shell: download notifications

Downloads are written to `~/Downloads` (`QStandardPaths::DownloadLocation`); the app shows its own toast.
A notification through the shell's notification service ("Download complete", tap opens the Files app)
would be better when the app is in the background; this needs the Notifications D-Bus API of the shell.

## 8. Engine: clearing cookies from QML

**What**: a small C++ helper (in the app or a shared web module) that exposes
`QWebEngineProfile::cookieStore()->deleteAllCookies()` for a QML `WebEngineProfile`.
**Why**: "Clear History > All History" (spec 5.8) should also remove cookies. QML only offers
`clearHttpCache()`, so the Browser clears the cache and leaves cookies alone. The app can add the
helper itself (it links QtWebEngineQuick when found), but it needs a device check first because the
engine is not on the host.

