# tessera-appimage: AppImages as ordinary apps

Vera runs AppImages like the apps it ships: tap one in Files (or let Browser offer it when a
download finishes), tap **Install App**, and it is on the Home Screen and in the App Library, opens
full screen with its own icon and name, shows in the app switcher, and can be deleted again from
the Home Screen ("Delete App" in the remove dialog) or **Settings > Downloaded Apps**.

This replaces the former Android (Waydroid) support.

## Pieces

| Where | What |
| --- | --- |
| `tools/appimage/` | `tessera-appimage` (CLI) and `tessera_appimage` (static lib, `AppImageStore`: header check, install, remove, list, run command) |
| `apps/kit/src/appimageapps.*` | `AppImageApps` QML singleton: Files and Browser install through the CLI (async, mock in `TESSERA_MOCK=1`) |
| `apps/settings/src/appimageservice.*`, `AppImagesPage.qml` | Settings > Downloaded Apps: list (live), swipe to delete |
| `modules/core/src/appmodel.*` | roles `isAppImage`, `appImageId`; `AppModel.uninstall(appId)` (the Home Screen's "Delete App") |
| `modules/core/src/desktopentry.*` | reads `X-Tessera-AppImage` |
| `shell/src/serverdecoration.*` | KDE server-decoration protocol: GTK 3 apps drop their client-side title bar |
| `packaging/deb/tessera/debian/control` | binary package `tessera-appimage` (CLI; depends on squashfs-tools, recommends the libraries AppImages expect from the system) |

## The CLI

```sh
tessera-appimage install FILE [--json]   # unpack, register; prints the app id (JSON: the metadata)
tessera-appimage remove ID               # desktop entry, icon and files go; exit 5 if not installed
tessera-appimage list [--json]
tessera-appimage info FILE [--json]      # header only: type 2?, architecture, runs here?
tessera-appimage run [--dry-run] ID [ARGS...]   # what the desktop entry's Exec calls
```

Exit codes: 0 ok, 1 failed, 2 usage, 3 built for another architecture, 4 not an AppImage,
5 not installed.

### Install

1. The file must be a type 2 AppImage (ELF with `AI\x02` at byte 8) for this machine's
   architecture (ELF `e_machine`; `TESSERA_APPIMAGE_HOST_ARCH` overrides for tests). An x86-64
   build on the phone is refused with "built for x86-64 PCs" rather than failing at launch.
2. The squashfs after the ELF runtime (offset = end of the section header table) is unpacked
   with `unsquashfs -o OFFSET` into a staging directory: the app is never mounted (no FUSE on
   the phone) and starts without decompressing each time.
3. Its top-level `.desktop` file (Type=Application) gives the name and icon; the id is the
   desktop file's name (`io.github.v3ai.music`), sanitised to `[A-Za-z0-9._-]`. If an entry
   with that id exists that is not ours, ours is `appimage.<id>.desktop`.
4. The icon (top-level file, else the largest hicolor size, else `.DirIcon`) is copied next to
   the app; the desktop entry is rewritten (`Exec=tessera-appimage run <id> %U` in every
   group, `Icon=` absolute, `TryExec`/`DBusActivatable` dropped, `StartupWMClass=<id>` added
   when missing so the window maps to the icon, `X-Tessera-AppImage=<id>`) and saved to
   `$XDG_DATA_HOME/applications/`. AppModel watches that directory: the icon appears at once.
5. A reinstall (same id) swaps the new tree in atomically; the old one is deleted afterwards.

Layout: `$XDG_DATA_HOME/tessera/appimages/<id>/{app/, icon.<ext>, meta.json}`
(`TESSERA_APPIMAGE_ROOT` overrides). `meta.json`: id, name, version (`X-AppImage-Version`),
comment, arch, desktopId, icon, source, installedAt, bytes.

### Preinstalled AppImages

A package can ship an AppImage as a built-in app (Music: `packaging/deb/tessera-app-music`):

```sh
tessera-appimage install --system --destdir "$pkgdir" [--name Music] FILE.AppImage
```

unpacks it at build time into `$pkgdir/usr/lib/tessera/appimages/<id>/` (the system root;
`TESSERA_APPIMAGE_SYSTEM_ROOT` overrides) with `"system": true` in `meta.json`, and writes its
launcher entry to `$pkgdir/usr/share/applications/<id>.desktop`. Paths inside the files are the
final ones (no `$pkgdir`). `--name` replaces `Name` and its translations (Music's entry says
"music"; voice and search look for "Music"). The entry has no `X-Tessera-AppImage`: the shell
treats it as a built-in app (no Delete App) and Settings > Downloaded Apps does not list it.

On the phone `run <id>` and `meta` use the system copy unless the user installed their own
AppImage of the same id (theirs wins and is the one `remove` deletes); `remove` refuses the
system copy ("came with the phone"), `list` shows only the user's. In the sandbox (below) the
runtime's `/usr` covers the system root, so the AppDir is bound read-only at
`/run/tessera-appimage/<id>` and APPDIR points there.

### Run

Vera is an Ubuntu system, so AppImages (glibc programs) run on its own libraries.
`TESSERA_APPIMAGE_MODE=host|sandbox` forces a mode; by default it is **host** unless a runtime
directory exists (`/usr/lib/tessera/appimage-runtime/{usr/lib,etc}`, or `TESSERA_APPIMAGE_RUNTIME`).
Vera ships no runtime, so on the phone it is always host mode.

- **host**: `AppRun` directly. What an AppImage expects from the system (GTK 3, Mesa, Wayland and
  X11 client libraries, sound, NSS, fonts) is what the `tessera-appimage` package recommends.
- **sandbox**: for a system whose libraries AppImages cannot use (musl): `bwrap --new-session`
  with a glibc tree as `/usr`, `/etc`, `/bin`, `/lib`, and the system's `/dev`, `/sys`, `/proc`,
  `/tmp`, `$HOME`, `$XDG_RUNTIME_DIR` (Wayland, PipeWire/PulseAudio, D-Bus), `/run/dbus`,
  `/run/udev`, network and time config and fonts. Needs `bubblewrap`. No new PID namespace: the
  shell's process reaper and app suspender see the app's real processes. Tested, not used by Vera.

Before exec, `APPDIR`, `ARGV0`, `OWD` are set; `APPIMAGE`, `LD_LIBRARY_PATH`, `LD_PRELOAD`, the
shell's Qt/GStreamer/GTK/Python paths are unset (an app must not load the shell's plugins), and
`ELECTRON_OZONE_PLATFORM_HINT=auto` lets Electron apps use Wayland.

### Electron sandbox

An unpacked AppImage has no setuid `chrome-sandbox` (the files belong to the user), so Electron
sandboxes itself with unprivileged user namespaces. Vera's kernels have them (`CONFIG_USER_NS`)
and no AppArmor. On a computer with Ubuntu's own kernel, AppArmor restricts them, and such an app
needs an AppArmor profile or `kernel.apparmor_restrict_unprivileged_userns=0`.
Nothing here passes `--no-sandbox`: an app that cannot get a sandbox fails visibly.

## What makes an AppImage work well on the phone

- **Architecture**: it must be built for aarch64 (arm64). Most projects publish x86_64 only.
- **Size**: the shell maximises desktop windows to the app area (393x807 pt on the FP4) and
  scales down a window that insists on being larger. A minimum size above ~390 pt wide (GTK
  `gtk_widget_set_size_request`, Electron `minWidth`) makes the app look shrunk.
- **Wayland**: GTK 3/4, Qt 6, Flutter and Electron (Ozone) apps run on Wayland natively;
  X11-only apps use Xwayland when the session has it.

## Tests

`ctest -L appimage` (`tst_appimage`, needs `mksquashfs`/`unsquashfs`): builds small AppImages
from a hand-made ELF header plus a squashfs, then inspects, installs, lists, runs (host mode,
`--dry-run` and for real), reinstalls and removes them; refuses other architectures and
non-AppImages; never touches a desktop entry it did not write. Also `core.tst_launch`
(`appImageEntries`: roles, window mapping, `uninstall`), Files, Browser, Settings and Home Screen
QML tests.

Manual check on a PC, with a real AppImage, in a nested shell:

```sh
export XDG_DATA_HOME=/tmp/xdg
build/bin/tessera-appimage install ~/Downloads/music-linux-x86_64.AppImage
scripts/run-nested.sh --mode offscreen --scale 2.75 \
    --client "$PWD/build/bin/tessera-appimage run io.github.v3ai.music"
```

