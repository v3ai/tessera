# Fast app launch: what is left

Done and documented elsewhere: the prewarmed host (`apps/kit/runner/README.md`), app freezing
and the memory policy (`shell/src/appsuspender.h`), launch snapshots
(`modules/core/src/launchsnapshots.h`), `KitSettings.startupDone` and the first-screen census
(`apps/kit/perf/README.md`), deferred tabs / sheets in ten apps.

## Numbers

Launch to first frame in the nested shell, exec -> prewarmed host (best of 4, host under load,
before the per-app work): messages 400 -> 138 ms, phone 499 -> 154, contacts 434 -> 182,
settings 415 -> 135, photos 470 -> 430, notes 364 -> 135, music 573 -> 170, clock 510 -> 211,
calculator 342 -> 99, files 661 -> 380, weather 840 -> 770, reminders 351 -> 228,
calendar 670 -> 412.

Standalone, offscreen, quieter host, before the per-app work (cold first frame / host first
frame / content settled / RSS): messages 75 / 35 / 75 ms / 89 MB, phone 129 / 91 / 908 / 112,
contacts 98 / 54 / 106 / 100, settings 75 / 33 / 75 / 87, photos 179 / 154 / 1318 / 189,
notes 94 / 47 / 95 / 78, music 107 / 109 / 496 / 98, clock 177 / 76 / 679 / 104,
calculator 74 / 24 / 1265 / 84, files 139 / 89 / 866 / 94, weather 90 / 57 / 1092 / 145,
reminders 125 / 96 / 126 / 94, calendar 218 / 190 / 2312 / 123.

Items built for the first frame, before -> after the per-app work: messages 630 -> 420,
phone 2419 -> 561, contacts 1478 -> 628, settings 722 -> 654, photos 2672 -> 1455,
notes 376 (unchanged), music 1199 -> 738, clock 2595 -> 1065, calculator 488 (unchanged),
files 1366 -> 454, weather 1081 -> 479, reminders 1479 -> 507, calendar 4052 -> 1078.

## Not done

1. **Timings after the per-app work were not taken** (the host was at load 90 with an emulated
   build running): rerun `apps/tools/launch-bench.py --runs 4` and
   `TESSERA_APP_PERF=1 TESSERA_APP_PERF_EXIT=2 tessera-app-<name>` on a quiet host. Scroll
   frame times (`apps/tools/app-perf.sh <app>`) were never measured in this work.
2. **Throttled bench** (`launch-bench.py --cpus 0 --quota 25`): the systemd-run scope got the
   bench's private XDG_RUNTIME_DIR; fixed in the script, not rerun.
3. Still hidden at the first frame (`TESSERA_APP_PERF_TREE=1` lists them): Kit `ActionSheet`
   (78 items each), `ContextMenu` (62-90), `Alert` (44) build their chrome at creation, not
   at the first present: the largest remaining Kit-level win, every app has two to four.
   Per app: clock (hidden analog faces in the city rows, 5 x 131), music (`NowPlayingCard`
   359), calculator (`sciPanel` 142, history sheet 117), photos (album / share sheets),
   phone (`CallScreen` 151, kept on purpose), settings (search sections).
4. AOT: 62-76 % of bindings compile; the token groups of `KitTheme` are typed `QtObject`
   (tied to `kit.token_sync`), many helpers lack type annotations.
5. Real clients: the suspender and the snapshot splash have only been tested with stand-ins;
   nothing was run on the phone or built for aarch64.
6. Photos: a tap on a photo in the first 100 ms after the first frame finds no viewer yet
   (`UiHost.viewer` is set when the deferred viewer is built). Make the tap build it.
