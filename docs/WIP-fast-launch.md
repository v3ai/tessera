# Fast app launch: work in progress (paused a second time)

Branch `apps/fast-launch`, from `main` at 384b39d. Delete this file when the work is finished.
Design docs already written: `apps/kit/runner/README.md` (host), `modules/core/src/appprewarmer.h`,
`shell/src/appsuspender.h`, `modules/core/src/launchsnapshots.h`, `docs/CORE-CHANGELOG.md`.

## Latest numbers

Nested shell, `apps/tools/launch-bench.py --runs 4` (launch() to first frame, ms, best / median).
The host was at load average 70-140, so absolute numbers are about 3x a quiet run (earlier quiet
run: notes 125 -> 36, calculator 124 -> 38); the ratio is what counts.

| app | exec | prewarmed host | ratio |
|-----|------|----------------|-------|
| messages   | 400 / 428  | 138 / 215  | 0.34 |
| phone      | 499 / 715  | 154 / 305  | 0.31 |
| contacts   | 434 / 583  | 182 / 250  | 0.42 |
| settings   | 415 / 423  | 135 / 218  | 0.33 |
| photos     | 470 / 533  | 430 / 554  | 0.91 |
| notes      | 364 / 492  | 135 / 146  | 0.37 |
| music      | 573 / 694  | 170 / 229  | 0.30 |
| clock      | 510 / 828  | 211 / 401  | 0.41 |
| calculator | 342 / 379  | 99 / 198   | 0.29 |
| files      | 661 / 685  | 380 / 406  | 0.57 |
| weather    | 840 / 1274 | 770 / 1181 | 0.92 |
| reminders  | 351 / 573  | 228 / 301  | 0.65 |
| calendar   | 670 / 912  | 412 / 684  | 0.61 |

Photos, Weather, Files, Calendar and Reminders gain little: their own first screen dominates.
Not measured yet: the throttled profile (`--cpus 0 --quota 25` returned no rows: debug with
`--verbose` on one app; probably the timeline is too short for the throttled shell), content-ready
times, RSS and scroll frame times per app (`/tmp`-only helper used so far; `apps/tools/app-perf.sh
<app>` gives scroll and RSS, the runner now prints a `content` line).

AOT coverage (qmlcachegen `.aotstats`): 62-76 % of bindings compile in every module (Kit 68 %).
Reasons for the rest: calls to untyped JS functions (262 in the Kit), functions without type
annotations (179), outer ids used inside inline Components (118), token groups typed `QtObject`
(`KitTheme.spacing.x`). Not changed: the token groups are tied to `kit.token_sync`.

## Done since the first pause (all built; listed tests passed)

* `apps.launch_prewarmed` (label `perf`): fails only when an app never starts from the host
  (two extra rounds first); the exec/host ratio is a note unless `--strict`; on an emulated host
  (`TESSERA_TEST_TIMEOUT_SCALE` > 1) one round, informational.
* APKBUILD: `tessera-apphost` goes into the `tessera-kit` subpackage. Not built for aarch64.
* Docs: runner README, ARCHITECTURE ("App lifecycle"), CORE-CHANGELOG, shell / appswitcher /
  apps / kit / perf READMEs.
* `AppSuspender` (`shell/src/appsuspender.*`, `shell/tests/tst_appsuspender.cpp` passes): SIGSTOP
  for apps with `X-Tessera-Suspend=true` 30 s after they left the screen, SIGCONT on activate /
  switcher / relaunch / close; memory policy (MemAvailable below 12 % of RAM closes the least
  recently used background app, gives up the idle host). `SUSPEND_IN_BACKGROUND` set for
  contacts, settings, photos, notes, calculator, weather, calendar. New
  `AppWindowModel.closeRequested`, `AppPrewarmer::setSuspended`.
* `LaunchSnapshots` (core, `tst_launchsnapshots` passes) and the splash in `AppSwitcher.qml`
  shows the stored picture; a capture 1.5 s after a cold start
  (`test_launchSnapshotIsTakenAndShownByTheNextSplash` passes).
* Runner: `content` perf line (`mainToContentMs`, `interactiveMs`), `TESSERA_APP_PERF_EXIT=2`.
* Settings: the hostnamed lookup in `SystemInfo` is asynchronous (it blocked the start up to
  500 ms on the root page's battery row).

## Half-done / not verified

* `modules/appswitcher/qml/AppSwitcher.qml`: the splash fade was moved into `splashCheck()` with
  a `Connections` on the card's `readyChanged` (no more 40 ms polling delay). **Edited after
  the last build: not compiled, not tested.** Run `appswitcher.tst_appswitcher`.
* `apps/cmake/tests/check_desktop.cmake` and `modules/core/tests/tst_prewarm.cpp` got
  `X-Tessera-Suspend` checks: `apps.cmake_desktop` and `core.tst_prewarm` passed after that edit.
* The full suite has not been run since the first pause's run, which had 12 failures at load
  average 140: the 3 known ones, `apps.launch_prewarmed` (ratio, now a note) and 8 timing
  flakes (core.tst_singleinstance, two appswitcher gestures, homescreen.tst_paging,
  keyboard.tst_wordpredictor, search.tst_search, shell.nested_dialog, kit.tst_kitoverlays).
  Re-run those serially on a quieter host before calling the suite green.
* Suspender and snapshots are untested with real clients (nested run with a real app, GL path).

## Next steps

1. Build, run `appswitcher.tst_appswitcher`, then the whole suite; rerun flakes one by one.
2. Fix the throttled bench, then measure all 13 apps (launch-bench plain + throttled,
   app-perf scroll/RSS, content line) and write the before/after table into the runner README.
3. Per-app: Weather (pager `cacheBuffer: width` builds the neighbour page at start, and
   `DetailTiles` below the fold is created eagerly: make the buffer 0 until settled and load the
   tiles with an asynchronous Loader; `tst_weather.test_detailTiles` then needs `tryVerify`),
   then Photos, Calendar, Files, Reminders; then look at Messages / Phone / Contacts / Settings
   content-ready times.
4. Squash the two WIP commits into real commits per module (core, kit, shell, appswitcher,
   settings, clock, packaging, docs), rebase on `main`, push.

## Phone-only checks

Host starts and idles on freedreno (wakeups, PSS); app_id / comm after a hand-over; launch
latency from the journal hosted vs `TESSERA_APP_PREWARM=0`; SIGSTOP of a Wayland client for
minutes and continuing it (no disconnect, no stale frame); the memory limit on a 6 GB device;
snapshot crossfade on GL; Camera (hosted) and Browser (exec) still start.
