# Startup and launch performance: requests to modules

From branch `perf/startup-launch` (shell + core). The shell now draws its first frame
before it creates the panels nobody sees at boot, and loads them one after the other
right after that frame (`Main.bootOrder`). The work below is what the deferred panels and
the boot-critical modules still do on the GUI thread. Each item gives the measured cost
(desktop, Xvfb/llvmpipe or offscreen, `qmlprofiler` on a real-services boot unless noted;
the phone is roughly 3-5x slower) and a proposed change. None of them is a shell change.

How to measure: the shell logs `tessera: startup: shell created at X ms, first frame at Y ms`
and `all slots ready at Z ms` (since exec), and for apps it started
`tessera: window <id> of pid <pid>: toplevel after <ms> ms, first frame after <ms> ms`.

## search: SearchEngine construction blocks the GUI thread (~240 ms)

The first read of `SearchEngine.recents` (SearchOverlay.qml, the recents Repeater) costs
240 ms: that is the singleton being constructed. `load()`, `loadContacts()` and
`detectSettingsHandler()` run synchronously; the latter starts `xdg-mime` and waits up to
400 ms (`QProcess::waitForFinished(400)`) when no handler is registered yet.

Since search is deferred this no longer delays the first frame, but it still freezes the
shell for a quarter second in the first second after boot (a swipe then stutters).

Proposed: run `xdg-mime` asynchronously (`QProcess::finished` -> `setSettingsAvailable`),
start with `settingsAvailable = SettingsLinks.available`, and load contacts lazily on the
first query (or on a worker thread).

## keyboard: KeySounds instantiates QtMultimedia at creation (~60 ms)

`KeySounds.qml` creation: 59 ms (4 instances), plus 17 ms compiling Keyboard.qml. Proposed:
create the sound effects on the first key press (or the first time the keyboard is shown),
behind a `Loader { active: ... }`.

## homescreen / applibrary: 512 AppIcon creations at boot (~90 ms)

`AppIcon.qml` creation: 89 ms for 512 instances, `Icon.qml` 17 ms, `ShellText.qml` 42 ms
(1118 instances). The home screen is boot-critical when unlocked; the App Library is not
on screen at boot. Proposed: build the App Library grid lazily (a `GridView`/`ListView`
with delegates, or a Loader activated on the first open / after `Main.bootSlotsLoaded`),
and keep pages other than the current one +/- 1 unloaded until paged to.

## widgets: WidgetHost creation (~32 ms for 244 instances)

Mostly the edit-mode picker previews. Proposed: create the picker's previews when the
picker opens.

## setup: pages created while setup is complete (~50 ms)

The setup slot is deferred when `setupComplete`, but when it loads it still builds every
page (`SetupRow.qml`: 1326 creations). Proposed: a Loader per page, active while setup runs.
Also: the deferred setup slot applies the automatic dark-mode schedule; if that ever has to
be right in the first frame, move it to the services module.

## appswitcher: splash fade waits on a 40 ms polling timer

`AppSwitcher.qml` `splashReady` polls `card.ready` every 40 ms after a launch, so the splash
fades out up to 40 ms after the window's first frame. Proposed: connect to the card's
`readyChanged` (or AppWindowModel's content signal) and fade at once; keep the timeout.

## core qml: Theme typed properties that block AOT

`Theme.spacing`/`Theme.radius` are typed as `QtObject`, so every `Theme.spacing.x` access
falls back to the interpreter (`Theme.qml` Javascript: 899 calls, 6 ms at boot; more in
apps through Kit). Proposed: give the token groups a named QML type (an inline component or
a small `TokenGroup.qml`) so qmlcachegen can compile the lookups. Owned by the core QML
files (`modules/core/qml`), not part of this branch.

## Kit apps: first page QML (~85 ms for Settings)

Settings to first frame: ~100-130 ms on the desktop, of which ~40 ms is Qt start-up
(libraries, platform plugin), ~60 ms fontconfig, ~85 ms QML (KitTheme JavaScript 1485 calls,
10 ms; 592 ListRow, 553 KitIcon, 240 KitShadow creations). Proposed for Kit: create tab
pages other than the first lazily, and make KitTheme lookups compile (same typing issue as
above).

## Measurements of this branch

| | before | after |
|---|---|---|
| Device-like boot (locked, real services), first frame | 869 ms | 298 ms |
| Device-like boot, everything loaded | 869 ms | 830 ms |
| Mock boot (home screen), first frame | 790 ms | 483 ms |
| Offscreen software boot, first frame | 549 ms | 281 ms |
| Frames rendered in the first 4 s of boot | 54 | 59 |
| CPU in the first 4 s (software renderer) | 730 ms | 740 ms |
| Max RSS (mock, GL) | 387 MB | 375 MB |
| Hidden-clock walk on each app launch/close | 1.74 ms | 0.106 ms |
