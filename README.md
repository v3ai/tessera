# Vera

**A free, open-source alternative to iOS.** Vera is a complete phone OS, with a
polished home screen, lock screen, Control Center, notifications, keyboard and
its own apps. It runs on Ubuntu 26.04 with its own kernel; the Fairphone 4 is the
first and for now the only phone with an image (docs/OS-BASE.md). The Ubuntu images have not
been started on a real phone yet.

Under the hood, a single Qt 6 process is both the Wayland compositor and the phone
UI. Desktop Linux apps run as regular apps through AppImages.

<p align="center">
  <img src="docs/screens/hero.png" width="100%"
       alt="Vera's Lock Screen, Home Screen, Control Center, Settings and Weather">
</p>
<p align="center"><sub>Lock Screen · Home Screen · Control Center · Settings · Weather, rendered by Vera at the Fairphone 4's resolution</sub></p>

## See it in action

<p align="center">
  <a href="https://www.youtube.com/shorts/BeeHGuHVou8">
    <img src="https://img.youtube.com/vi/BeeHGuHVou8/hqdefault.jpg" width="320"
         alt="Video: Vera in action">
  </a>
</p>
<p align="center"><sub><a href="https://www.youtube.com/shorts/BeeHGuHVou8">Watch Vera in action (YouTube)</a></sub></p>

Grab a flashable image from [Releases](../../releases), or install it from the browser
with the [web installer](https://v3ai.github.io/tessera/flash.html) (Chrome or Edge on a
computer; see [docs/WEB-INSTALLER.md](docs/WEB-INSTALLER.md)). Install by hand:
[docs/INSTALL.md](docs/INSTALL.md).

## Quick start

```sh
scripts/build.sh                 # cmake + ninja -> build/
scripts/test.sh                  # all tests, headless
build/bin/tessera-shot --out /tmp/shell.png   # screenshot of the shell
scripts/run-nested.sh            # real client inside tessera inside headless weston
scripts/run-dev.sh               # run in a window on your desktop
```

Host packages: docs/HOST-DEPS.md.

## Layout

```
modules/core/        Tessera.Core: theme, motion, state, apps, windows, gestures (architect)
modules/<feature>/   one QML module per feature, one owner each
shell/               tessera executable: compositor + Main.qml (slot composition)
tools/               tessera-shot (screenshots), tessera-qmltest, tessera-testclient
scripts/             build, test, run-nested, run-dev
packaging/deb/       Debian source packages: Vera, its apps, what Ubuntu lacks
packaging/kernel/    kernel per SoC family
packaging/devices/   phone data (devices.yaml, flash plans, firmware, boot settings)
packaging/image/     builds the root file system and boot image of a phone
packaging/apt/       the signed apt repository for updates
docs/                device notes, testing, host deps, core requests
```

| Module | QML module | What |
|--------|-----------|------|
| core | Tessera.Core | Theme, Motion, ShellState, AppModel, AppWindowModel, gestures, Material |
| services | Tessera.Services | Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Telephony, Flashlight |
| wallpaper | Tessera.Wallpaper | home/lock wallpaper |
| homescreen | Tessera.HomeScreen | icon grid, dock, pages, folders, edit mode |
| applibrary | Tessera.AppLibrary | categorized app list |
| appswitcher | Tessera.AppSwitcher | app windows, home indicator, home/switcher gestures |
| statusbar | Tessera.StatusBar | clock, signal, battery |
| controlcenter | Tessera.ControlCenter | toggles and sliders |
| notifications | Tessera.Notifications | server, banners, center |
| lockscreen | Tessera.LockScreen | clock, unlock, passcode |
| search | Tessera.Search | app search |
| keyboard | Tessera.Keyboard | on-screen keyboard |
| widgets | Tessera.Widgets | widget frame and widgets |
| osd | Tessera.Osd | volume/brightness HUD |
| power | Tessera.Power | power key, power sheet |
| setup | Tessera.Setup | first-boot assistant |

Read ARCHITECTURE.md for the design and AGENTS.md before contributing.

## License

GPL-3.0-or-later. Fonts: Inter (SIL OFL), loaded from the system. Icons:
freedesktop icon themes from the system plus original artwork in this repo.
