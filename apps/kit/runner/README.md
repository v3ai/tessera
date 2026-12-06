# The app runner and the prewarmed app host

Every Kit app is a tiny generated `main()` that calls `tessera::runApp()` (apprunner.h): it
creates the QGuiApplication and the QML engine and loads `<module>/Main`. That is the path of
a plain start (`build/bin/tessera-app-notes`, a terminal, tests, screenshots, any launcher that
is not the Tessera shell).

Under the shell there is a faster path. A cold start spends most of its time on work that is
the same for every app, whatever the app is:

| step (Calculator, desktop host, CPU ms)             | cold | from the host |
|------------------------------------------------------|------|---------------|
| exec, dynamic linking, QGuiApplication, engine       | 14   | -             |
| QtQuick / Kit imports, plugins, type loading, fonts  | ~35  | ~5 (the app's own types) |
| creating the first page                              | ~20  | ~15           |
| first frame                                          | 5    | 5             |
| **total**                                            | 73   | 26            |

## tessera-apphost

`tessera-apphost` (`runHost()`) is one idle process that has done that common work already:

1. QGuiApplication (platform plugin, Wayland connection, D-Bus session connection),
2. the QML engine with the Tessera.Kit module: plugin, type registration, the singletons
   (`KitSettings`, `KitTheme`, `KitMotion`), the compilation unit of every Kit type,
3. fonts: family matching, font files and shaping for the text styles in use,
4. a warm-up scene (a stack with a page, a list section, rows, buttons, a search field ...)
   that is created and thrown away: the first instantiation of a type pays for property
   caches and binding lookups, so the app's own first page costs about half,
5. the GL driver (EGL, the DRI driver, its relocations): a context is made current once on an
   offscreen surface. Not with the software renderer; `TESSERA_APPHOST_GL=0` skips it.

Then it sleeps in its event loop (no timers) until one line arrives on its standard input:

```json
{"module":"TesseraApp.Notes","desktopId":"org.tessera.Notes","title":"Notes","argv":["/usr/bin/tessera-app-notes","file:///home/user/a.txt"]}
```

and it **becomes** that app, in the same process:

* `argv` is what `QCoreApplication::arguments()` returns from then on (the app's executable
  first, then the arguments of the launch: URLs, `--options` of desktop actions),
* `/proc/<pid>/comm` is the app's executable name and `/proc/<pid>/cmdline` its command line
  (`ps`, `pgrep -f`, the journal and `top` show the app, not the host),
* application name, display name and desktop file name are the app's, so the Wayland `app_id`,
  `QStandardPaths::AppDataLocation` and `QSettings` are too,
* `qApp->property("tesseraAppExecutable")` is the app's executable.
  `QCoreApplication::applicationFilePath()` is **not**: it is the host's path. An app that
  starts itself again (the clock's alarm units) reads the property (`tessera::kExecutableProperty`;
  `runApp()` sets it too),
* `<module>/Main` is loaded into the warm engine. The app's library and plugin are loaded at
  that moment, so static initialisers and `Q_COREAPP_STARTUP_FUNCTION`s of the app run with
  the application object already there and the final arguments in place (the single-instance
  forwarding of Settings works unchanged).

A launch that arrives while the host is still warming up is served at once (the host looks at
its input between the steps). End of input without a message ends the host (the shell is gone
or turned prewarming off). Exit status 2: malformed message; 3: the app could not be loaded.

What the host cannot do: run code of the app *before* QGuiApplication exists. An app that
needs that (Qt WebEngine must be initialised first) is never hosted: see `NO_PREWARM` below.

## Who starts it: AppPrewarmer (core)

`modules/core/src/appprewarmer.h`. The shell keeps exactly one idle host: it starts the first
one 5 s after its own start and the next one 3 s after a host was used. `AppModel` hands a
launch to it when

* the app's `.desktop` file has `X-Tessera-App=true` and `X-Tessera-Module=TesseraApp.<Name>`
  (`tessera_add_app()` writes both),
* the command line starts with the app's own executable (not a terminal or wrapper),
* the app has no window yet (a second process of a running app only forwards its arguments),
* a host is idle and its environment still is what the app would get now.

Everything else, and every failure, is the old path: the Exec line is started as a process.
The log tells which: `tessera: launch org.tessera.Notes pid 1234 (prewarmed host): ...`.

Properties of the design, deliberately the same as for an exec'd app:

| | |
|---|---|
| process | one per app; the host that takes a launch is the app (pid known to the shell before the launch, mapped to the app like any started pid). The next host is a new process: nothing is forked from a running app. |
| isolation | a crash or a kill takes one app. Apps share only read-only file mappings. |
| environment | the host starts with the environment of a Kit app (`AppModel::hostEnvironment()`: the child environment plus `TESSERA_SAFE_AREA`). A launch whose environment would differ discards the host and execs. |
| privileges | the session user, like every app; no setuid, no capabilities, nothing to share. The control channel is an anonymous socket pair the host inherits as stdin: only the shell can write to it. The host accepts one message and loads only an app module by name (`^TesseraApp\.[A-Za-z][A-Za-z0-9]*$`) from its import paths: no path in the message is executed or loaded. |
| OOM | `oom_score_adj` 200 like every app; own session (`setsid`), cwd = home, stdin `/dev/null` after the hand-over. |
| memory | one idle host is about 70 MB RSS on the desktop (software renderer), most of it file-backed and shared with the running apps. Under memory pressure the shell gives it up first (`AppSuspender`, `AppPrewarmer::setSuspended`). |
| failure | a host that dies idle is replaced with a growing delay; three in a row turn prewarming off for the session. |

Hosts and exec'd apps are started with vfork semantics (`QProcess::UnixProcessFlag::UseVFork`):
the child borrows the shell's address space until it execs, instead of copying the page tables
of the whole compositor. On a desktop host that took the shell's GUI thread 8-17 ms per start
(0.3-0.9 ms now); `TESSERA_LAUNCH_VFORK=0` goes back to fork. With
`QT_LOGGING_RULES=tessera.launch.debug=true` the shell logs what each launch and host start cost
its GUI thread.

Switches: `TESSERA_APP_PREWARM=0` (off), `TESSERA_APP_PREWARM_DELAY_MS` (start and respawn
delay), `TESSERA_APPHOST=<path>` (host program; default: `tessera-apphost` next to the app
executables, else in `PATH`). Off in mock mode (there are no app processes).

### Opting out, and the browser

`tessera_add_app(... NO_PREWARM)` leaves `X-Tessera-Module` out of the `.desktop` file, and so
does any app whose `QT` list has `WebEngineQuick`: the browser built with Qt WebEngine is always
exec'd, because `QtWebEngineQuick::initialize()` has to run before QGuiApplication. For the
browser to start quickly the useful tools are different: keep its process (its engine) alive in
the background, started at boot, and let a launch only show a window. That is independent
of this host; the two do not conflict (`AppModel::hostMessage()` returns an empty object for
an app without the module key, and a running app is never hosted).

## Measuring

```sh
apps/tools/launch-bench.py                       # all apps: exec vs host, launch() -> first frame in the nested shell, shell GUI-thread cost
apps/tools/launch-bench.py notes --cpus 0 --quota 25    # one throttled core: a stand-in for the phone
TESSERA_APP_PERF=1 tessera-app-notes             # the runner's own startup line (apps/kit/perf/README.md)
journalctl --user -t tessera | grep 'first frame after'   # on the phone: the shell's launch trace
```

ctest `apps.launch_prewarmed` (label `perf`) runs the bench for three apps and fails when one
no longer starts from the host; `core.tst_prewarm` and `kit.tst_apphost` cover the hand-over.
