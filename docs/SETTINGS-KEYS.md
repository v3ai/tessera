# Settings keys

Every preference the Settings app (`apps/settings`, `PrefsStore`) writes, who consumes it in the running
shell, and whether a change takes effect without a restart. The shell and the apps never need a restart for
anything below; a row says "no consumer" where the feature itself does not exist yet.

Two files in `~/.config/tessera/` carry them:

| File | Format | Watched by (in the shell) |
|------|--------|---------------------------|
| `settings.json` | JSON, dotted keys, mode 0600, one patched key per write | `SettingsStore` (core), through `LiveSettings` (typed view) |
| `shell.conf` | INI, flat keys, the persisted part of `ShellState` | `ShellState` (core): merges external edits within ~50 ms, writes back only the key that changed |

Apps (separate processes, no core) watch the same files through `KitSettings` (`apps/kit`): dark mode and
reduce motion from `shell.conf`; text size, bold text and haptics from `settings.json`.

How a change travels: Settings writes the file -> the watcher in the shell fires -> `ShellState` /
`LiveSettings` update their properties -> modules bind to those (nothing polls). In the other direction a
Control Center toggle (or the shell itself, e.g. the auto appearance schedule) changes `ShellState`, which writes
its own key to `shell.conf`; Settings' `PrefsStore` watches that file and its rows re-read.

Defaults depend on the phone: the keys marked *tier default* below take the default of the phone's
performance tier (`full`, `lite`, `minimal`; `modules/core/assets/tiers.json`, docs/DEVICE.md) while
nobody has stored a value. The shell's `SettingsStore` / `ShellState`, the apps' `KitSettings` and the
Settings app's `PrefsStore` all answer an unset key with that default; a value the user sets always wins,
and the default is never written to the file. `full` defaults are the values listed here.

End-to-end tests write the files the way Settings does (`ExternalSettings` in core: read, patch one key,
atomic replace, without touching the in-process singletons) and assert the shell reacts within 1 s.

## shell.conf

| Key | Type | Writer | Consumers | Live? | Test |
|-----|------|--------|-----------|-------|------|
| `appearanceMode` | `light` / `dark` / `auto` | Settings > Display, setup, shell | `ShellState.appearanceMode` (applies `darkMode`; `auto` follows 19:00-07:00 and flips `darkMode` at each edge) | yes | `core.tst_livesettings` appearance_* |
| `darkMode` | bool | Settings > Display, Control Center, setup, the auto schedule | `ShellState.darkMode` -> `Theme.dark` (every module), `KitSettings.dark` -> `KitTheme` (running apps) | yes, also in apps | `core.tst_livesettings` appearance_*, `kit.tst_kitsettings` watchesTheFileForLiveChanges, `controlcenter` tilesFollowAndFeedBack... |
| `doNotDisturb` | bool | Settings > Focus, Control Center, the Focus schedule | `NotificationStore` (no banners), status bar moon, Notification Center header, Control Center tile | yes | `core` dnd_lowpower..., `statusbar` settingsAppDoNotDisturbShowsTheMoonLive, `controlcenter` |
| `lowPowerMode` | bool | Settings > Battery, Control Center, power (low battery alert) | `ShellState.lowPowerMode`: status bar battery colour, battery widget, `DisplayService` (auto brightness 20 % dimmer), Control Center tile | yes | `core` dnd_lowpower..., `statusbar`, `controlcenter` |
| `reduceMotion` | bool, *tier default* (on for `minimal`) | Settings > Accessibility, setup | `ShellState.reduceMotion` -> `Motion.reduced` (core springs and durations), home screen/overlays; `KitSettings.reduceMotion` -> `KitMotion`, `KitSpring` (apps) | yes, also in apps | `core` dnd_lowpower..., `kit.tst_kitsettings` |
| `rotationLocked` | bool | Control Center (shell) | `ShellState.rotationLocked`, status bar, Settings shows nothing yet | yes (shell -> file) | `controlcenter` tilesFollowAndFeedBack... |
| `setupComplete` | bool | setup | `ShellState.setupComplete` | n/a (not a Settings key) | - |

## settings.json

| Key | Type | Writer | Consumers | Live? | Test |
|-----|------|--------|-----------|-------|------|
| `wallpaper.home`, `wallpaper.lock` | wallpaper id | Settings > Wallpaper (also mirrored in `wallpaper.ini` for older builds) | `WallpaperStore.homeId/lockId` -> `Wallpaper` items (home, lock screen, thumbnails); unknown ids ignored | yes | `wallpaper.tst_wallpaper` settingsAppChangesWallpaperLive |
| `passcode` | object `{algo, iterations, salt, hash, length}` (written by `Passcode` / `PasscodeStore`) | Settings > Passcode, setup | core `Passcode` (isSet, length); `LockAuth` (lock screen) uses it instead of PAM/mock whenever it is set, with its length | yes (set, change, remove) | `lockscreen.tst_lockscreen` settingsAppPasscodeRecordGuardsUnlockLive |
| `passcodeBackoff` | object `{failed, until}` | Settings (its own back-off) | none: the lock screen keeps its own counters | no consumer (see gaps) | - |
| `notifications.apps` | object `{<desktop id>: {allow, banners, sounds}}` (one key, ids contain dots) | Settings > Notifications > app | `NotificationStore.post`: `allow` false drops (critical still passes), `banners` false lists without banner, `sounds` false marks `silent`. Matched by the `desktop-entry` hint only: a sender without it (no app id) is not affected by these switches. Critical notifications (Clock alarms) ignore all three switches | yes (read at post time) | `notifications.tst_notifications` settingsAppPerAppPrefsApplyLive |
| `notifications.previews` | bool | Settings > Notifications | `NotificationCard` hides the message text everywhere (banners, lock screen, Notification Center) | yes | `notifications` settingsAppPreviewsHideTheBody |
| `sound.haptics` | bool | Settings > Sounds & Haptics, Accessibility | `Haptics.enabled` (shell, via `LiveSettings`); `KitHaptics` (apps) | yes, also in apps | `core.tst_livesettings` haptics, `kit.tst_kitsettings` followsSettingsJsonLive |
| `sound.keyboardClicks` | bool | Settings > Sounds & Haptics | `Keyboard.clicksEnabled` (flag only: the keyboard has no key sound yet) | flag live, no sound to apply it to | `keyboard.tst_keyboard` settingsAppKeyboardClicksApplyLive |
| `sound.lockSound` | bool | Settings > Sounds & Haptics | `LiveSettings.lockSound` (flag only: the shell plays no lock sound yet) | no consumer | `core` sound_keys |
| `sound.ringtone` | string id | Settings > Ringtone | `LiveSettings.ringtone` (flag only: the shell plays no ringtone yet; feedbackd rings) | no consumer | `core` sound_keys |
| volume (not a key) | - | Settings > Sounds (`wpctl`/`pactl`, not the store) | `Audio` follows the sound server (`pactl subscribe`), OSD shows it | yes (system level) | `services` audio tests |
| `focus.scheduled`, `focus.fromHour`, `focus.toHour` | bool, hour 0-23 | Settings > Focus | `LiveSettings`: turns `ShellState.doNotDisturb` on at the window start and off at its end (a manual toggle in between holds until the next edge; enabling the schedule outside the window never clears a manual Do Not Disturb) | yes | `core` focus_schedule_* |
| `focus.allowCalls`, `focus.repeatCalls` | 0/1/2, bool | Settings > Focus | `LiveSettings.focusAllowCalls/focusRepeatCalls` | exposed, no consumer: the call overlay does not filter yet | `core` focus_options |
| `display.autoLock` | seconds, 0 = never | Settings > Display > Auto-Lock | `PowerController.unlockedTimeoutMs` (blank + lock after idle; the lock screen keeps its 10 s) | yes | `power.tst_power` settingsAppChangesAutoLockLive |
| `display.blurQuality` | `"efficient"` (default, *tier default*) / `"full"` | Settings > Display & Brightness > Blur Quality | `LiveSettings.blurQuality` -> `Theme.blur*` tokens -> `Material` / `MaterialBackdrop` / `Backdrops` (shell), `KitSettings.blurQuality` -> `KitTheme` -> `KitMaterial` / `Backdrop` (apps); efficient = low-resolution blur, snapshot of what is behind | yes, also in apps | `core.tst_livesettings`, `kit.tst_kitsettings`, `kit.tst_kitoverlays`, `app.settings` |
| `display.textSize` | 0..6 (3 = normal) | Settings > Display, Accessibility (larger text = 6) | `LiveSettings.textScale` (0.82 ... 1.4) -> `Theme` font tokens (shell), `KitSettings.textScale` -> `KitTheme` (apps) | yes, also in apps | `core` text_size_scales_theme, `kit.tst_kitsettings` |
| `accessibility.boldText` | bool | Settings > Accessibility | `Theme` / `KitTheme` raise light weights to DemiBold | yes, also in apps | `core` bold_text, `kit.tst_kitsettings` |
| `developer.showTouches` | bool, default false | Settings > Developer > Show Touches | `LiveSettings.showTouches` -> `TouchVisualizer` (shell slot `touches`; also `TESSERA_SHOW_TOUCHES=1`) | yes | `core.tst_livesettings`, `app.settings` test_developerShowTouches |
| `developer.perfOverlay` | bool, default false | Settings > Developer > Performance Overlay | `LiveSettings.perfOverlay` -> shell slot `perf` (`PerfOverlay`, modules/osd); also logs to `~/.local/state/tessera/perf.log` | yes | `core.tst_livesettings`, `osd.tst_perfstats`, `osd.tst_perfoverlay`, `app.settings` test_developerPerformanceOverlay |
| `developer.renderLate` | bool, default false | none yet (edit settings.json; `TESSERA_RENDER_LATE=<margin ms>` also turns it on) | `LiveSettings.renderLate` -> `RenderLate` (shell/src/renderlate.*): frames start just before the vblank, experiment P3 | yes | `shell.tst_renderlate` |
| `voice.enabled` | bool, default false | Settings > Vera > Voice Assistant | `LiveSettings.voiceEnabled` -> `VeraController.allowedNow` and the wake word `Binding` in the shell: off means nothing listens and the long power press opens the power menu; the other `voice.*` options only count while it is on. Keyboard dictation does not depend on it | yes | `core.tst_livesettings` voice_options, `voice.tst_vera` assistantOffDoesNothing, `shell.tst_shell` assistantIsOffByDefault, `app.settings` test_veraPage |
| `voice.wakeWord` | bool, default true (*tier default*: off for `lite` and `minimal`) | Settings > Vera > Listen for "Hey Vera" | `LiveSettings.voiceWakeWord` -> shell `Binding` on `VoiceEngine.wakeWordEnabled` (with screen on, setup done, no call, and while locked `voice.whenLocked`) -> `VoiceEngine.wakeWordDetected` starts Vera | yes | `core.tst_livesettings` voice_options, `shell.tst_shell` wakeWordFollowsSettingScreenSetupAndCalls, `app.settings` test_veraPage |
| `voice.pressPower` | bool, default true | Settings > Vera > Press and Hold Power for Vera | `LiveSettings.voicePressPower` -> `VeraController.handlesPowerButton` -> `PowerLayer` (long press starts Vera; the power menu moves to power + volume up; off, or no speech engine: the long press opens the power menu) | yes | `voice.tst_vera`, `power.tst_power`, `shell.tst_shell` voiceSlotAndTriggers |
| `voice.speakReplies` | `"always"` / `"silent"` (default, not in silent mode) / `"never"` | Settings > Vera > Voice Replies | `LiveSettings.voiceSpeakReplies` -> `VeraController` (`VoiceEngine.speak`) | yes | `voice.tst_vera` speakRepliesSettings, `app.settings` test_veraPage |
| `voice.whenLocked` | bool, default true | Settings > Vera > Allow Vera When Locked | `LiveSettings.voiceWhenLocked` -> `VeraController.allowedNow`, the wake word binding (locked: only harmless intents run) | yes | `voice.tst_vera` wakeWordIgnoredWhenNotAllowed, `app.settings` test_veraPage |
| `voice.timers` | list of `{id, kind, label, endMs, seconds}` | written by Vera (timers and alarms she keeps), not by Settings | `VoiceActions` restores and rings them | n/a | `voice.tst_voiceactions` |
| `accessibility.reduceTransparency` | bool, *tier default* (on for `minimal`) | Settings > Accessibility | `Material.effectsAvailable` false -> opaque fallback tints, no blur | yes | `core` reduce_transparency (property); Material path is the existing software fallback |
| `display.parallax` | bool, default true (*tier default*: off for `lite` and `minimal`) | none yet (edit settings.json) | `LiveSettings.parallax` -> `Wallpaper.parallax` (also needs `DeviceCapabilities.hasAccelerometer`) | yes | `core.tst_device` settingsDefaultsFollowTier |
| `apps.prewarm` | bool, default true (*tier default*: off for `minimal`) | none yet | `LiveSettings.appPrewarm` -> shell `main.cpp`: `AppPrewarmer.enabled` (idle tessera-apphost) and the start of `X-Tessera-Prewarm` background apps | yes (the host stops/starts) | `core.tst_device` |
| `face.prewarm` | bool, default true (*tier default*: off for `lite` and `minimal`) | none yet | `LiveSettings.facePrewarm` -> `FaceAuth`: Prepare the face engine when the phone locks; off, it starts with the first scan | yes (next lock) | `services.tst_facewake` wakeAction |
| `accessibility.largerText` | bool | Settings > Accessibility | only a switch state; the effect is `display.textSize` = 6 written next to it | yes (via textSize) | - |
| `homescreen.iconStyle` | `default` / `dark` / `auto` / `tinted` | Settings > Home Screen | `LiveSettings.iconStyle` -> `AppIcon.appearance` (`auto` follows the appearance) | yes | `core` appIconAppearance |
| `homescreen.iconTint` | hue 0..359, default 210 | Settings > Home Screen, with the tinted style | `LiveSettings.iconTintHue` -> `AppIcon.tint` | yes | same |
| `homescreen.iconPack` | id of an installed pack, default `""` | Settings > Home Screen > Icon Pack | `LiveSettings.iconPack` -> `AppIcon.pack` (docs/ICON-PACKS.md) | yes | `core` appIconPack, `tst_appicons` iconPackPicturesComeFirst |
| `home.labels` | bool | Settings > Home Screen | `HomeItem` label visibility | yes | `homescreen` settingsAppLabelsAndBadgesApplyLive |
| `home.badges` | bool | Settings > Home Screen | `HomeScreen.badgeFor` (home icons and dock) | yes | same |
| `home.newApps` | `home` / `library` | Settings > Home Screen | `HomeLayoutModel.reconcile`: apps installed later go to the last page, or only to the App Library | yes (applies to the next install) | `homescreen` settingsAppNewAppsDestinationAppliesLive |
| `home.suggestions` | bool | Settings > Home Screen | search "Suggested" row | yes | `search` settingsAppSuggestionsToggleApplyLive |
| `usage` | removed by "Reset Launch History" | Settings > Home Screen, `AppModel` writes it | `AppModel` reloads usage (recents, launch counts, suggestions) | yes | `core` reset_launch_history |
| `lock.requirePasscodeAfter` | int seconds: 0 (immediately), 60, 300, 900, 3600 | Settings > Face Unlock & Passcode (shown while face unlock is off) | lock screen: a lock shorter than this opens without the pad; never before the first unlock after a restart, never while locked out or after the power menu's lockdown | yes | `lockscreen.tst_lockscreen` requirePasscodeAfter* |
| `datetime.use24h` | bool | Settings > Date & Time | `Clock.use24h` (status bar, lock screen, widgets) wins over the locale once set | yes | `core` use24h |
| `datetime.autoZone` | bool (default true) | Settings > Date & Time | `tessera-time-sync` (root dispatcher script reads settings.json) | script runs on connect | `packaging.time_sync`, `settings` dateTimeAutoZone |
| `datetime.automatic` | bool | Settings > Date & Time | none (the shell cannot set the clock or zone) | no consumer | - |
| `locale` | BCP-47 tag | Settings > Language & Region | `Session.locale` (applies `QLocale`, `Clock`, date formats) | yes | `core` locale |

## Open gaps

- `passcodeBackoff`: Settings keeps its own failed-attempt count; the lock screen / `Passcode` count in memory and
  do not share it.
- `sound.lockSound`, `sound.ringtone`, `sound.keyboardClicks`: exposed (`LiveSettings`, `Keyboard.clicksEnabled`) but the
  shell plays no sounds yet, so there is nothing to apply them to.
- `focus.allowCalls`, `focus.repeatCalls`: exposed, the call overlay does not filter by them yet.
- `datetime.automatic`: no consumer; time zone and clock are not settable from the shell.
- `Material` with `reduceTransparency` is covered through the property only (tests run on the software renderer, where the
  fallback tint is already what is drawn).
- Text size scales font tokens only; layouts that hard-code row heights around text do not grow with it.
