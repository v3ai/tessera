# Kit performance tools

The phone (Snapdragon 750G, Adreno 619) is roughly 4x slower per core than a desktop host and
has far less fill rate, so measure on the desktop and read the numbers relative to each other.

## Frame cost and startup of an app: `apps/tools/app-perf.sh`

```sh
apps/tools/app-perf.sh kit                    # this directory's ListPerf.qml: 2000 rows, push/pop, sheet, tabs
apps/tools/app-perf.sh contacts --runs 5      # an app with its built-in scenario (idle, finger scroll)
apps/tools/app-perf.sh photos --script @my-steps.json
apps/tools/app-perf.sh notes --startup-only --runs 10
```

It runs the app headless on a private Xvfb with llvmpipe (`--sw`: software renderer instead) in
the runner's `TESSERA_APP_PERF=1` mode and prints the median of N runs, one JSON line per section:

| field | meaning |
|-------|---------|
| `frameMeanMs` / `frameP95Ms` / `frameMaxMs` | GUI thread CPU per frame (input, timers, animations, delegate creation, polish, sync, render commands; the buffer swap is left out) |
| `framesOver4ms` / `framesOver8ms` | frames above 4 / 8 ms: at ~4x, 4 ms here is a dropped 60 Hz frame on the phone |
| `animInputMs` `polishMs` `syncMs` `renderMs` | the same per frame, split by render loop phase |
| `rasterMs` | CPU of the other threads (llvmpipe's rasterizer with `LP_NUM_THREADS=1`): a rough proxy for GPU fill cost |
| `wakeupsPerS` `cpuPct` | GUI thread sleeps per second and busy share (the `idle` section must stay near 0) |
| startup `mainToFirstFrameMs` | `main()` to the first frame on screen; `execToMainMs` is dynamic linking etc. |
| `rssKb` | resident memory at the end of the section |

Script steps are the screenshot steps (apps/README.md) plus `{"perf":"begin"}`,
`{"perf":"end","label":"x"}` and `{"flick":{"objectName":"list","vx":0,"vy":-5000}}`.
`items` in the startup line is the number of items the first screen consists of, `hiddenItems`
how many of them are not visible in it (other tabs, closed sheets: build those after
`KitSettings.startupDone`);
`TESSERA_APP_PERF_TREE=1` also prints the 25 most frequent item types (`tessera-perf-tree:` lines):
the quickest way to see what a slow first screen spends its time creating, and the 12 largest
hidden subtrees (`tessera-perf-hidden:` lines: item count, type, objectName).

After the startup line comes a `content` line: `mainToContentMs` is the last frame before the app
went quiet for 300 ms (data loaded and shown, images decoded, entry animations over; `settled`
is false when it never did within 5 s, e.g. a running clock hand), `interactiveMs` the first
moment the GUI thread had nothing left to do after the first frame, `startupFrames` how many
frames it took. `TESSERA_APP_PERF_EXIT=1` exits after the first frame, `=2` after the content
line. `cpuAt*Ms` in the startup line are process CPU times at the phase marks (QGuiApplication,
engine, Main.qml created): they barely change on a loaded machine, unlike the wall clock.
Launch latency under the shell, exec against the prewarmed host: `apps/tools/launch-bench.py`
(../runner/README.md).

On the phone: `TESSERA_APP_PERF=1 tessera-app-notes` prints the startup line (and the render loop
is the basic one while it is set, so frame numbers are comparable).

## Creation cost of components: `tessera-kit-bench`

```sh
build/bin/tessera-kit-bench apps/kit/perf/RowBench.qml --import build/qml
build/bin/tessera-kit-bench apps/kit/perf/OverlayBench.qml --import build/qml   # declared, unpresented overlays
```

Instantiates every component listed in the file's `benches` 300 times (best of 7 batches, GUI
thread CPU time, so a loaded machine barely changes it) and prints microseconds per instance,
the render time of the batch and the items per instance.

## Regression guards

`kit.tst_kitperf` counts what a list row costs (items, shapes, optional parts that must stay
lazy) and that a 2000-row GroupedListView only creates the rows near the viewport.
