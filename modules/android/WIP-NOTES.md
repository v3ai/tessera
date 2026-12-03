# Bundled Android: work in progress (paused)

Branch `android/bundled`, based on main 384b39d. Remove this file when the work is handed in.

## State

Code, tests, screenshots and docs are committed (c4b3e81 packaging, 229122d android, ff83893 settings,
11e591b test fix). Design: `docs/specs/android.md` section 15, `packaging/pmos/README.md` "Android apps".

Done and verified on the host:

- `tessera-android-images` aport (Waydroid VANILLA system 20260927 + MAINLINE vendor 20261022 + F-Droid 2000053,
  pinned). `pmbootstrap build --arch aarch64 tessera-android-images` passed: 989 MB apk, 2.43 GB installed.
  The two images are 767 MB after `zstd -19`, so `fairphone-fp4.img.zst` should go from 642 MB to about 1.4 GB
  (estimate; no image built yet).
- Helper (`vanilla` offline from the packaged images, `gapps` download next to them via
  `tessera-waydroid-init --download`, `firstboot`), first-boot units, post-install, `build-local.sh` with
  `PMBOOTSTRAP=`. ctest `packaging.android_setup` (78 checks), `packaging.android_download`.
- `modules/android`: ready without setup, self-setup fallback, F-Droid launcher ahead of its installation,
  install on first open, `enabled`, boot progress on the splash. `apps/settings`: new Android Apps page.
  `ctest -L android` and the settings Android tests pass.
- Full `scripts/test.sh` on the host: only the 3 known host failures remained once the load-related flakes were
  rerun alone (the machine had a load average of 60 to 80 from other builds).

Not done:

1. **aarch64 build of `tessera` + `postmarketos-ui-tessera` from this branch.** It was started from 11e591b with
   `PMBOOTSTRAP="pmbootstrap --config ~/.config/pmbootstrap_android.cfg --work ~/.local/var/pmbootstrap-android" sh packaging/pmos/build-local.sh HEAD`
   and left running. Result: `/tmp/abund/build-aarch64.rc` (`rc=0` = passed), log `/tmp/abund/build-aarch64.log`.
   If `/tmp` was cleaned, run the command again (about an hour, emulated ctest included). The work dir has its own
   pmaports copy (`aports =` in the config); the images package is already built there and is not rebuilt.
2. **Image size, measured.** After 1: `pmbootstrap --config ... --work ... -y install --password 147147`, `export`,
   `zstd -19` the image, compare with 642 MB; check in the rootfs chroot that `tessera-android-images` was
   installed through `_pmb_recommends` and that `tessera-android-init.service` is enabled
   (`/etc/systemd/system/multi-user.target.wants/`).
3. **Rebase onto the crash fix.** `android/crash-fix` (bed2587, released as 0.3.8) changes
   `modules/core/src/appwindowmodel.*`, `shell/src/processreaper.*`, `shell/tests/*`, `shell/CMakeLists.txt`;
   no file overlaps with this branch, a rebase onto the new main should be clean.
4. Decide the open licensing point in `packaging/pmos/README.md` (mirror the GPL sources or keep pointing upstream).
5. Phones that upgrade with `apk upgrade` do not get `tessera-android-images` (a recommendation only applies at
   `pmbootstrap install`); say so in the release notes or make `tessera-android` depend on it.

Only the phone can show: `waydroid init` working that early in the boot, the first-boot unit's timing, the
real boot time and memory use, `waydroid app install` of the packaged APK on the first session, the launcher
written ahead being replaced by Waydroid's own, GAPPS download next to the packaged images.

No half-written files: the tree was clean at the pause.

## Shell segfault seen on the host (not fixed, not on any branch)

While testing the crash fix, `tessera` itself crashed in nested runs: `shell.nested_reap` and other
`shell.nested_*` / `keyboard.e2e_*` tests fail with "run-nested: tessera exited with status 139" about 2 to 4 s
after start, roughly 1 run in 6 to 25 through ctest while the host is heavily loaded. 30 runs of
`scripts/run-nested.sh` by hand without the ctest environment did not crash; a second loop with the ctest
environment (`TESSERA_EPHEMERAL=1`, `QML_IMPORT_PATH`/`TESSERA_QML_DIR=build/qml`, ...) was still running at the
pause (`/tmp/abund/loop2.sh`, output `/tmp/abund/crash-run.log` if it caught one).

Backtrace (LD_PRELOAD handler `/tmp/abund/segv.c`, log `/tmp/abund/segv.log`), SIGSEGV at address 0x20:

```
QQmlConnections::connectSignalsToMethods()+0x430      libQt6QmlMeta
QQmlObjectCreator::finalize(QQmlInstantiationInterrupt&)
QQmlIncubatorPrivate::incubate(...)                   (nested once)
QQmlIncubationController::incubateFor(int)
IncubationController::timerEvent(QTimerEvent*)        libtessera_shell (shell/src/incubationcontroller.cpp)
```

Reading: 0x20 is the offset of `function` in a V4 function object, so `vmeMetaObject->vmeMethod()` gave no
function for a `function onX()` handler of a `Connections` in a component that is being created asynchronously.
`QQmlVMEMetaObject::method()` returns undefined when the object's context is invalid or when its method storage
(a weak value) was collected. Suspects, in this order:

1. JavaScript garbage collection between incubation slices collecting the method storage of an object that is not
   complete yet (deferred `LazySlot` creation in `shell/Main.qml`, in use since 0.3.0; also every
   `Loader { asynchronous: true }`: `NotificationCard`, `NotificationIcon`, `NotificationLongLook`, `CCMedia`,
   `LockMediaPlatter`).
2. A slot or loader being cleared while its incubation is still running (context invalidated).

Not Android-specific, but a shell crash ends every app, and it is more likely under load, which is what an
Android boot is; Waydroid also forwards Android's notifications to the shell (`notification_manager.py`), each of
which creates a card through an asynchronous loader.

Next steps: get the crashing run's stderr (is "QQmlVMEMetaObject: Internal error - attempted to evaluate a
function in an invalid context" printed just before? then it is suspect 2); find which `Connections` it is
(build Qt-side symbols or run under gdb: neither gdb nor coredumpctl is installed on the host);
`QV4_MM_AGGRESSIVE_GC=1` made the run too slow to reach the point within the test timeout, try it with a longer
`DELAY`; as a mitigation to test, create the lazy slots synchronously one per frame (`asynchronous = false` in
`LazySlot.prepare()`), and check on the phone with `coredumpctl info tessera`.
