# Template app

Starting point for a Tessera app. Do not edit it for your app: run

```sh
apps/tools/new-app.sh <name> "<Title>" "<Categories>"
```

which copies this directory to `apps/<name>`, renames the module (`TesseraApp.<Name>`), the desktop
id (`org.tessera.<Name>`), the test file, and removes `NODISPLAY` so the app shows in the launcher.
Then read `apps/APPS-AGENTS.md`.

| File | Purpose |
|------|---------|
| `CMakeLists.txt` | the single `tessera_add_app(...)` call |
| `assets/icon.svg` | replace with your own original icon (full-bleed square, the shell rounds it) |
| `qml/Main.qml` | `AppWindow` + `NavigationStack` |
| `qml/HomePage.qml`, `DetailPage.qml` | a large-title page with a list and a pushed inline-title page |
| `tests/tst_template.qml` | a behavioural test (taps, push, pop) |
| `screens/` | your screenshots (`apps/tools/app-shot.sh`) |

This copy is built (hidden from the launcher via `NODISPLAY`) so the template always compiles and
its tests keep working as Kit evolves.
