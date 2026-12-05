# Halium track (family D): Vera on Android vendor kernels

Status: research and design, 2026-12-05. No shell code changes. Written for the "Halium platform
backend" step of [PORTING.md](../PORTING.md) ("Order of work", item 4).

Conventions: **[V]** verified from a primary or near-primary page fetched in this research,
**[S]** secondhand (press, forum, wiki mirror), **[?]** unverified or from memory. Anything not
marked should be read as [S]. Several primary pages (droidian.org device list, FuriOS docs,
Droidian wiki, nura.eco mirror of the pmOS Droidian page) could not be fetched; those gaps are
listed under "Open questions".

## 0. What Vera has to run on

Vera today: a Qt 6 (6.12 on pmOS) QtWayland compositor, `eglfs` + `eglfs_kms` on mainline Mesa,
client buffers via `zwp_linux_dmabuf_v1` (`shell/src/clientbuffers.h`), D-Bus clients for UPower,
NetworkManager, BlueZ, feedbackd, ModemManager, PipeWire, iio-sensor-proxy, libcamera (see
ARCHITECTURE.md, docs/DEVICE.md). Family D phones have vendor kernels (3.18 to 5.10 era), no
mainline GPU/KMS driver, and Android HALs for GPU, display, modem, camera, sensors, audio. Nothing
below `eglfs_kms` exists there: the GPU is reached through bionic blobs loaded by libhybris, and
the panel is driven by the Android hardware composer (HWC), not by DRM/KMS that a Linux process may
open.

## 1. Base distro

### Facts

- **Droidian**: Debian-based (glibc, systemd), Halium + libhybris. Releases track Debian sid; the
  trixie-based snapshot 27 (Sep 2023) was the first Debian 13 one, release 101 (Sep 2025) is "Debian
  sid as of 2025-08-08" with wlroots 0.17.4, phosh 0.49.0, phoc 0.47.0, GTK 4.18.4, **Qt 6.8.2**,
  Android 13 images and HALIUM_13 vendor images, Volla Phone 22 moved to api32 (Halium 12). Latest
  seen: 101 patchlevel 2026-10-23 (security update). [V] github.com/droidian-images/droidian/releases.
  Release 100: brightness moved to the Android Lights HAL through a new `libdroid`; 99: wlroots
  0.17.4 "hwcomposer backend improvements, triple buffering". [V]
  Droidian ships its own `qt6-base` fork (branch `feature/next/gles`, with `debian/`), a `mutter`
  fork and a `gnome-shell` fork. [V: repository listing only, patch content not inspected]
  Experimental: KDE Plasma Mobile 6.3.6 on wayfire (release 101). [V]
  Porting guide: devices launched with Android 9 or later can be ported; there are guides for
  kernel, rootfs and a host repo. [V] github.com/droidian/porting-guide
- **FuriOS** (FuriLabs FLX1/FLX1s): Debian-based on Halium/libhybris, monthly `apt full-upgrade`
  updates, phosh as the only official UI at the 2025 reviews [S: The Register], later "FuriOS
  14.0.2 rebases on GNOME 50 and Debian (Apr 2026)", external-display "convergence" via the FLH1 hub
  [S: release-note mirror]. Android apps through a custom Waydroid fork [S]. Heritage: described as
  inheriting from Droidian [S, disputed]. Flashing: fastboot of `super`/`userdata`/`logo` images
  published by FuriLabs (from a community guide for the Gigaset GX6, said to be hardware-identical
  to the FLX1) [S]. FuriOS's session compositor on the 2026 releases (phoc vs a mutter/GNOME
  Shell mobile build) is **[?]**; this changes which compositor Vera replaces but not the Halium layer
  underneath.
- **postmarketOS + Halium**: historical attempts only. pmaports MR "package wlroots with hwc2
  backend" (2020, WIP, archived) wanted phosh/sway on Halium; a pmOS plasma-mobile "libhybris
  backends" MR and a "kwin & hwcomposer packaging problems" issue exist; Plasma Mobile upstream
  dropped Halium support in 2020 and a 2026 KDE issue (#275) proposes bringing it back with an
  out-of-tree KWin hwcomposer backend. [V pages, no recent pmOS activity found] I found no maintained
  pmOS "downstream/halium" install path in 2026 [?: the pmOS wiki Droidian page now redirects to a
  mirror that blocks fetching].
  libhybris itself lists musl as a supported host libc [V README], but the practical problem is
  everything around it: vendor HALs and gbinder-based HAL plugins, droidmedia, gst-droid,
  pulseaudio-modules-droid, ofono-binder plugins and the Android container are all built and packaged
  for glibc distros (Debian, Mer/Sailfish, Ubuntu); on musl each would be an unmaintained pmaports
  port with no upstream CI. [reasoned, not tested]
- **UBports / Ubuntu Touch + Lomiri + Mir**: Ubuntu Touch 24.04-2.0 (Jul 2026) / 2.1 (Oct 2026), next
  milestone 26.04. Qt 6 is only partial (Morph browser); Qt 5 and Qt 6 both ship and some devices do
  not have room for both. [V Phoronix/UBports blog via search] The compositor is Mir/Lomiri (it
  talks to hwcomposer through Mir's android platform); it is not a QtWayland compositor we can
  replace. Read-only root, click packages, AppArmor confinement. A Qt 6 QtWayland compositor
  shell would mean replacing Lomiri entirely on a distro designed around it. Verdict: no, except as
  the device-support donor (UBports has the broadest Halium device list, and its device pages are the
  best public source for Halium versions per device).

### Options compared

| | Droidian / FuriOS (Debian) | pmOS downstream | UBports |
|---|---|---|---|
| libc / init | glibc, systemd | musl, systemd | glibc, upstart/systemd mix, read-only |
| Display stack | phoc on wlroots hwcomposer backend (Droidian), distro-maintained | none maintained | Mir (android platform) |
| HAL glue (telephony, audio, camera, sensors) | shipped, packaged, tested on ~20+ devices | would be ported by us | shipped but Lomiri-specific |
| Qt | 6.8.2 on Droidian 101 [V]; FuriOS [?] | 6.12 (pmOS) | Qt 5 mostly, Qt 6 partial |
| Vera packaging | `.deb` | `.apk` (same as today) | click/custom |
| Phones covered | FLX1/1s, Volla, Pro1, Cosmo, Xperia, ... | none shipping | many, old Halium 9 |

### Recommendation

**FuriOS first (FLX1/FLX1s/VX1), Droidian second (same `.deb`, same adaptation model), Debian
packaging as the single artifact.**

1. It is the only family-D base with real userland (glibc/systemd/apt) that someone else keeps
   running on the Halium HALs. Vera adds one session and one app set on top; we do not own the HAL
   glue.
2. FLX1/FLX1s are the family-D phones with a company shipping them as Linux phones with monthly
   updates: a real user base and a vendor to talk to.
3. Droidian and FuriOS share the architecture (Droidian origins [S]); one `packaging/debian` tree
   covers both, with the adaptation specifics left to each distro's existing `*-adaptation-*` packages.
4. pmOS-on-Halium would make us maintainers of libhybris + HAL plumbing on musl for no user gain;
   UBports means giving up the QtWayland shell.
5. The Qt version is the main risk: Droidian 101 has Qt 6.8.2, Vera targets 6.12. Either Vera depends
   on whatever Qt the distro has (needs a check of the lowest Qt API we use), or the Debian package
   brings its own Qt 6.12 in `/opt/vera/qt` (cost: image size, one more thing to rebuild with the
   hybris patches of option 2(i)).

## 2. Display path for a Qt 6 QtWayland compositor on hwcomposer

### What exists

- **libhybris** (LGPL/Apache mix, many contributors, ~1.7k commits [V]) loads Android bionic driver
  `.so` files from glibc/musl processes and provides EGL/GLES/hwcomposer wrappers. EGL "platforms"
  include a wayland one (a client uses Android EGL to render into buffers shared over the
  `android_wlegl` protocol) and `hwcomposer` (render straight to the panel through HWC). Since
  Android 8 many HALs moved to binder (libgbinder), graphics stays as direct blob use. [V README; the
  platform names are from memory]
- **mer-hybris `qt5-qpa-hwcomposer-plugin`** [V]: "derived from the eglfs plugin", renders on libhybris
  hwcomposer EGL platforms, license files GPLv3 + LGPLv2.1 with an LGPL exception, master only, 185
  commits, 8 open PRs. The hwcomposer API depends on the Android release (HWC1/HWC2 variants).
  **LuneOS (webOS Ports) already carries a `qt6-qpa-hwcomposer-plugin` recipe pinned at 6.3.0+git**
  [V layer index listing, build/runtime status unknown]. That is the closest "Qt 6 hwcomposer QPA"
  prior art, and it is old (6.3, 2022).
- **Droidian wlroots** 0.17.4 with a hwcomposer backend (refactored 2022 incl. external monitors;
  triple buffering and PowerVR fixes later), phoc on top. [V release notes] This is the production
  path today for all of Droidian/FuriOS (assuming FuriOS still uses phoc [?]).
- **Lindroid** (April 2026 update): replaced its KWin patches with `lindroid-drm`, a layer that
  emulates the standard Linux DRM and GBM APIs on top of an Android-hosted hwcomposer HAL
  emulation; "wlroots works with zero patches", Plasma 6 near production, mutter in progress. [V
  update; internals not described] It runs a Linux container inside Android (LXC), not Halium.
- Upstream Qt: no hwcomposer QPA in Qt 6 itself. qtwayland has a `libhybris-egl-server` buffer
  integration (client and compositor) [V repository listing; present in current Qt 6 [?]].

### Candidates, ranked

Rank = (effort to first light, steady-state performance, maintenance burden, risk), best first.

**A. (ii) Nested: Vera as a fullscreen Wayland client of the distro's compositor (phoc).**
Effort: days. The shell already runs under `-platform wayland` (`scripts/run-nested.sh`); the work
is a session package that starts phoc fullscreen with Vera as its only client (and a way to hide
phosh). All HAL display work, rotation, power, backlight, external monitor is the distro's.
Costs: (1) one extra composition pass (Vera composes into a buffer, phoc composites to the HWC
framebuffer target); for a single fullscreen client that is a texture copy/blend of one layer, a
power cost not a throughput problem on G57/G68-class GPUs [reasoned]. (2) Direct scanout:
Droidian's backend renders to an ANativeWindow framebuffer target via GLES; a client wl_buffer would
have to be an Android `native_handle` gralloc buffer to be handed to HWC as an overlay layer. That
needs the `android_wlegl` path on both ends and a compositor that maps client buffers to HWC layers
(wlroots direct-scanout is DRM-specific). I found no evidence the Droidian backend does it, so
**assume no direct scanout, no subsurface passthrough**. (3) Vera, as a client, renders with
whatever GL its client platform gives it: hybris wayland-egl (`android_wlegl`) or Mesa (llvmpipe,
software) [?: on Droidian, GTK/Qt clients are believed to commonly fall back to software GL or
shm; must be measured]. If software, Vera runs its `minimal` tier (`QT_QUICK_BACKEND=software`)
which the tier system already supports, but blur and animation budgets are then CPU-bound.
(4) Vera as compositor of its own clients is then a compositor-in-compositor with two buffer
hops for client windows: app -> Vera (shm or android_wlegl) -> phoc.
Maintenance: low (distro owns it). Perf: mediocre, fine for milestone 1.

**B. (i) Port the hwcomposer QPA plugin to Qt 6 (start from LuneOS' 6.3 recipe / mer-hybris
`master`, rebase to 6.8 then 6.12).** Effort: 3 to 6 person-weeks for first light on one HWC2
device (QPA internals changed: `QPlatformScreen`, `QEglFSDeviceIntegration`, `QOpenGLContext`
and render-loop changes since Qt 5.15; the eglfs-derived plugin is a few thousand lines); +2 to 4
weeks to have it track Qt releases (private API: `QtGui` private headers, same maintenance class as
`eglfs` itself). HWC2 coverage: libhybris provides the HWC2 wrapper; the plugin's own
HWC1/HWC2 support level is **[?]** and must be read from `hwcomposer_context.cpp` before committing.
License is compatible (LGPL with exception; Vera is GPL-3.0-or-later). Result: Vera is the
compositor, one GL context, no extra pass, power/brightness/blank through the plugin; clients
connect to Vera over wl_shm (and optionally `libhybris-egl-server`). This is the "right" end state
and the only one where Vera controls frame pacing. Risk: the plugin is effectively unmaintained
upstream (Sailfish moved on to a Qt 5 stack; LuneOS has the only Qt 6 trace), so we would carry it.
Maintenance: medium to high, but isolated in one out-of-tree package built per Qt version.

**C. (iii) `eglfs` + libhybris EGL ("eglfs_hwc" / `EGL_PLATFORM=hwcomposer`).**
Qt's stock `eglfs` expects `EGL_EXT_platform_*` display creation and a device integration class; the
hybris `hwcomposer` EGL platform instead hands out an `ANativeWindow` from a HWC wrapper. That is
exactly what the mer-hybris plugin implements, so C is B implemented as an eglfs device integration
plugin (`QEglFSDeviceIntegration` subclass, loaded with `QT_QPA_EGLFS_INTEGRATION=...`). Pros: less
code than a fork of the whole plugin, input and cursor logic reused. Cons: eglfs device integration
plugins use private API and Qt marks that interface as unstable; touch input goes through libinput
(works on Halium, vendor kernel exposes evdev). I found no existing Qt 6 eglfs_hwc plugin
(Droidian's `qt6-base` `feature/next/gles` branch is a place to look, content unverified), so
effort is ~B minus 1 to 2 weeks and maintenance the same. Treat B and C as one work item with
two shapes; decide after reading the plugin. Not found: Volla / Ubuntu Touch / Plasma Mobile Qt 6 work
for this (UBports uses Mir; Plasma Mobile dropped Halium).

**D. (iv) DRM shim over hwcomposer so `eglfs_kms` works unmodified.** The only live prior art is
Lindroid's `lindroid-drm` (April 2026), which is built for the Android-container model (it
implements a minimal HWC HAL that takes container buffers into Android's own display stack) and
needs a kernel driver [V]. On Halium the HWC HAL is a blob from the vendor, so the shim would have to
sit on libhybris' HWC client side and fake `/dev/dri` plus GBM through userspace emulation of
`drmModeAtomicCommit`, with `EGL_PLATFORM_GBM` on top of Android's EGL: the stack that Mesa-based
`eglfs_kms` expects (GBM bo import/export, `EGL_EXT_image_dma_buf_import`, modifiers) does not map to
gralloc buffers one for one. No Halium-side project does this today (I found none), and the
mixed Mesa/Android EGL situation is a research project. Effort: 2 to 4 months, uncertain.
Payoff: every Wayland compositor works unpatched, including Vera as is. Watch Lindroid; not a
plan for 2027 H1.

### Ranking and decision

| Rank | Option | Effort to first light | Perf | Maintenance | Take |
|---|---|---|---|---|---|
| 1 (milestone 1) | A nested in phoc | days | OK, extra pass, GL path maybe software | low | do first |
| 2 (target) | B/C hwcomposer QPA / eglfs integration | 3 to 6 weeks (+2 to 4 to harden) | best, no extra pass | medium-high (out-of-tree, private API) | do second, behind a build flag |
| 3 | D DRM shim | 2 to 4 months, uncertain | best | high | watch Lindroid |

The plan is A to prove everything above the display layer (session, services, touch, apps), then
B/C to replace it. The shell must stay platform-agnostic about which one it runs on: the QPA name
(`wayland`, `hwcomposer`, `eglfs`) is already an input to `ClientBuffers::choose`.

## 3. Client buffers

What `clientbuffers.h` assumes: the compositor asks QtWayland for `linux-dmabuf-v1` (Qt >= 6.12, no
bind-display needed) when the QPA is a real EGL platform (`eglfs`, `wayland`, `xcb`), falls back to
Qt's default otherwise, and always serves `wl_shm`. The motivating failure is Mesa 26 dropping
`EGL_WL_bind_wayland_display`. The same assumption set breaks on libhybris in three ways:

1. **There is no Mesa EGL.** The EGL is the vendor's, reached through libhybris. Whether it exports
   `EGL_EXT_image_dma_buf_import` (needed to import a dmabuf as an EGLImage on the compositor side)
   varies by vendor driver; Android requires dmabuf-capable gralloc, but exposure of the EGL
   extension to a hybris client is **[?]** per SoC (Mali blobs usually have it; verify with
   `eglinfo` via `EGL_PLATFORM=hwcomposer` on the device).
2. **libhybris' native client buffer protocol is `android_wlegl`**, in which a client uses the
   Android EGL to render into a gralloc buffer and sends the native handle (several fds plus ints) to the
   compositor [S: libhybris discussions]. Qt's server-side counterpart is the `libhybris-egl-server`
   hardware-integration pair in qtwayland [V listing; whether it still builds against Qt 6 is **[?]**].
   For Qt 6 apps using Qt's client plugin `libhybris-egl-server`, the compositor uses
   `QT_WAYLAND_HARDWARE_INTEGRATION=libhybris-egl-server`.
3. **GTK, foot, and most Wayland clients know only `wl_drm`/`linux-dmabuf`/`wl_shm`.** None of them
   speak `android_wlegl`. On Droidian today those clients therefore render on Mesa's software path
   (llvmpipe) or through hybris-only forks, and reach the compositor as `wl_shm` [?: believed, not
   verified on a 2025/2026 image; GTK 4.18 GL renderer on hybris is the thing to test].
   Wayland-native zero-copy to a hybris compositor requires the compositor to accept a
   linux-dmabuf buffer and import it with the Android EGL, i.e. point 1.

Consequences for Vera:

- `choose()` needs a decision by probe, not by device: add a probe-capable case that, for a
  hybris platform, requests `libhybris-egl-server` only if the plugin exists and
  `EGL_EXT_image_dma_buf_import` is exposed; otherwise returns the empty list so every client
  uses `wl_shm`. The existing "never for software renderer or offscreen" rule already encodes the
  fallback; the hybris case must default to "shm only" until measured.
- Under option A, the "compositor" for our clients is Vera itself, running as a client of phoc, so
  `platform == "wayland"` is the QPA and the existing dmabuf path would be requested; it must be
  refused when the client EGL is hybris (probe `EGL_EXT_image_dma_buf_import`, or `EGL_PLATFORM`
  environment), or the first dmabuf client crashes the shell.
- Expect the app set (QML apps in `apps/`) to run at the `lite`/`minimal` path on Halium unless
  Qt clients use hybris EGL; a per-app environment from the profile can pick the render backend
  (`TESSERA_TIER` already flows to apps).
- Tiny prototype for the probe (not committed as code): `eglinfo`/`es2_info` under
  `EGL_PLATFORM=hwcomposer` and `EGL_PLATFORM=wayland` on the phone, then
  `QT_WAYLAND_HARDWARE_INTEGRATION=libhybris-egl-server vera-shell`; logs decide the case.

## 4. Services map

DeviceCapabilities probes today use sysfs (`/sys/bus/platform/drivers/...`, V4L2, IIO) and
ModemManager over D-Bus. Several of those probes read nothing on a vendor kernel (no IIO sensors,
no V4L2 camera, a vendor GPU driver name). The design rule from PORTING.md applies: the
**interface** stays (D-Bus names Vera already speaks), the **backend** differs, and a probe must be
satisfied by whichever answers.

| Vera dependency | Mainline (today) | Halium (Droidian/FuriOS) | Second Vera backend needed? |
|---|---|---|---|
| Telephony: ModemManager | ModemManager, qcom modem drivers | Android RIL/HIDL radio reached through gbinder + ofono binder plugin; Droidian puts **oFono2MM** on top, which implements the ModemManager D-Bus API and replaces the ModemManager service [V forum thread: "ofono2mm (which replaces the ModemManager service)"; vendor-specific binder plugins for MTK and Qualcomm HIDL/AIDL: V forum] | **No**, if oFono2MM covers what Vera calls (voice, SMS, data bearer, signal). `hasModem` keeps asking ModemManager. Verify call/SMS API completeness; VoLTE caveat on devices ported from Halium 9 [V forum]. A plain-oFono backend only if oFono2MM proves too thin; Plasma Mobile docs say oFono is the only option on Halium [V], so nothing to do for the Sailfish/UBports flavour (not a target) |
| NetworkManager | NM + mainline WiFi | NM with the vendor WLAN driver and WiFi HAL; data bearer via oFono2MM / NM-ModemManager | no (verify WiFi hotspot, MAC randomization) |
| Audio: PipeWire + WirePlumber, callaudiod | PipeWire | Android audio HAL via `pulseaudio-modules-droid` (PulseAudio) or its PipeWire counterpart [?: could not verify which Droidian ships; FuriOS 14.0.2 fixed PipeWire crashes [S] so PipeWire is at least present] | **Likely not**, if `pipewire-pulse` is the front. callaudiod needs the card/profile naming of the droid module; per-device call-audio routing is where the pain is (forum thread "no sound in voice calls after a few days" [V thread title]). Keep the audio service behind an interface with an "absent" state |
| Haptics: feedbackd | feedbackd + input FF/LED | feedbackd on Droidian maps vibration to the Android vibrator HAL [?: not verified] | no; probe `hasHaptics` must also accept the feedbackd D-Bus presence, not only input FF devices |
| Sensors: iio-sensor-proxy | IIO via sysfs | Android sensors HAL, exposed by a hybris sensor shim as `net.hadess.SensorProxy` [?: not verified; Sailfish uses sensorfw] | **Probe change**, not a new backend: the capability probe for accelerometer / ALS / proximity should ask `iio-sensor-proxy` on D-Bus (`HasAccelerometer`, `HasAmbientLight`, `HasProximity`) first and keep sysfs as a fallback. Needs a design note in DEVICE.md |
| Camera: libcamera + `tessera-faced` | libcamera / V4L2 | droidmedia + `gst-droid` (`droidcamsrc`) or the Android camera HAL through `droidian-camera` (Halium 11+ camera stack enabled in Droidian bookworm 25 [V]) | **Yes**, a camera backend: `gst-droid` source pipeline behind the existing Camera interface; `faced` needs frames from the same source. Probe `hasCamera` must accept it. Largest piece of new service code (est. 3 to 5 weeks) |
| UPower | UPower / pmOS battery drivers | Batteries read from the vendor kernel power_supply nodes; UPower works if sysfs is standard; Droidian ships a battery-monitoring helper ("batman" [?]) for charge/health services | no, probably; verify charge-full/limit nodes |
| BlueZ | BlueZ + btusb/hci | BlueZ over the vendor HCI, or the Android bluetooth HAL through `bluebinder` [?] | no |
| Geoclue | Geoclue + gpsd / modem GNSS | Android GNSS HAL via a hybris location provider [?] | no (feature degrades to "absent") |
| Backlight, brightness | sysfs / logind | Android Lights HAL via `libdroid` (Droidian 100) [V] | **Yes, small**: `Display` backend writes sysfs backlight; on Halium, sysfs is often absent. Use whatever the distro's `brightnessctl`/gnome-settings-daemon path exposes (D-Bus `org.gnome.SettingsDaemon.Power.Screen`) or `libdroid`, behind the existing display-service interface |
| GPU probe | platform driver names + DT compatible | vendor Mali/Adreno kernel driver, names differ; GL_RENDERER arrives from hybris EGL | no: the `GL_RENDERER` refinement already exists; the driver-name probe must fall back to "unknown, assume `lite`" rather than `software` |
| Session / lock / power key | logind | logind; the vendor kernel's suspend works through Halium's `droid-hybris-system` suspend path | no |

How this ties into DEVICE.md: the new rows are `PlatformBackend` choices, not profile knobs. A
`halium` flag would be derived from a probe (presence of `/usr/lib/libhybris` or `ro.hardware` in
`/system/build.prop`, the Halium `/android` mount) and not from the profile id, in line with the
device-literal lint. Capability values stay the same, only their probe sources multiply. Concretely:

- `DeviceCapabilities` gains a `platform` value (`mainline` | `halium`) for diagnostics, exposed in
  Settings > About; behaviour switches only through backends, never through `if (halium)` in UI code.
- Backends added (each with mock + "absent"): `CameraGstDroid`, `SensorsViaSensorProxy` (probe
  layer), `DisplayBacklightLights`. Existing: ModemManager (works through oFono2MM), feedbackd, PipeWire.
- Profiles for D devices need `compatible` strings: vendor kernels often have a different
  `/proc/device-tree/compatible` or none (MTK vendor DT), so rule 3 of profile selection
  (`deviceinfo_codename`, pmOS) does not exist on Debian/Halium; add a rule reading the Halium
  device name (`ro.product.device` through `/usr/lib/droid-system/.../build.prop` or the
  `droidian-device` package file; exact source **[?]**) as another entry in the list, again
  data-driven.

## 5. Phased plan

Assumptions: one engineer, FLX1 or FLX1s in hand, FuriLabs/Droidian images unmodified at start.

| Phase | Work | Effort | Exit |
|---|---|---|---|
| 0. Recon on hardware | Confirm FuriOS compositor, Qt version, Halium/Android version, `eglinfo` under hybris, dmabuf import, is audio PulseAudio or PipeWire, which sensor/telephony services exist, how to flash and re-flash | 3 to 5 days | answers to every [?] in this doc |
| 1. Debian packaging | `packaging/debian/` (control, rules, a `vera-session` package, systemd user unit, Wayland session entry), arm64 `.deb` build in CI, Debian-side apt repo | 1.5 to 2.5 weeks | `apt install vera` on a FuriOS phone |
| 2. **Milestone 1** | Vera nested in phoc (option A), touch input, lock screen, mock backends allowed | 1 week after phase 1 | see below |
| 3. Real services | PipeWire audio, NM, UPower, backlight, feedbackd, ModemManager via oFono2MM; probe fixes (sensors, caps) | 3 to 4 weeks | status bar, quick settings, calls and SMS on one SIM |
| 4. Camera + faced | droidmedia/gst-droid backend | 3 to 5 weeks | camera app, face unlock |
| 5. Display B/C | Qt 6 hwcomposer QPA/eglfs integration, packaged out of tree, client-buffer decision | 3 to 6 weeks + 2 to 4 hardening | no phoc dependency, measured frame times |
| 6. Second distro/devices | Droidian rootfs image with the same `.deb`; Volla/Pro1/Xperia checks via data only | 2 weeks per distro, then days per device | CI image matrix entry |

Rough total to a usable daily-driver candidate on FLX1s: 4 to 5 months of one person, of which
milestone 1 is roughly 3 to 4 weeks after phase 0.

### First concrete milestone

**"Vera shell boots on FLX1 under FuriOS showing lock screen + touch."** Acceptance:

1. Image: stock FuriOS flashed per FuriLabs instructions, then `apt install vera-session` from our
   repo. phosh's greeter/session is disabled by the package (diversion or `Conflicts`/alternatives
   for the session file), not deleted.
2. Boot goes to Vera's lock screen, rendered at the profile's logical size (profile selected from
   the Halium device name or `/etc/tessera/device` as a stopgap).
3. Touch works (swipe up to unlock, passcode keypad, drag the shade); screen blanks on the power key.
4. Everything with no Halium backend yet runs in the "absent" state (no crash).
5. Stretch: launch one Qt 6 app (Settings) and a foot terminal as Wayland clients over `wl_shm`.

Hardware needed: FLX1 or FLX1s (the FP4 cannot stand in), a USB-C cable for ADB/SSH over USB
networking, a second phone or a SIM for later phases, a powered USB hub (the phone is the only
USB device-mode path), and a known-good recovery route (the vendor's fastboot images). A spare
Droidian-supported device is useful but not required for milestone 1.

### How it fits PORTING.md's one-tree rule

- Packaging is a new tree beside the pmOS one: `packaging/debian/` next to `packaging/pmos/`, built
  from the same source and the same `scripts/build.sh`. No device branches; Halium-specific
  behaviour is an additional backend plus data (the "Platform backend" row of the PORTING.md
  table already names hwcomposer, droidmedia, ofono).
- CI: a native arm64 `.deb` job (same runner as the apk job) producing Debian packages for
  `arch: arm64`, built in a Debian sid or trixie chroot matching Droidian/FuriOS (glibc 2.4x), with
  ctest run there. The image matrix gains Halium rows later (below). Qt: either linked against
  distro Qt 6.8 (if Vera's minimal Qt version allows) or an own Qt 6.12 build with the hwcomposer
  plugin; decide in phase 0.
- `devices.yaml` family D rows already carry `halium.distros`; the `.deb` job and a future image
  matrix read those, same as pmOS images are read from `pmos.image`.

### Image / install story and updates

- **FuriOS**: users already run FuriOS from the factory. Install is `apt` from our repo (one `sources.list.d` file + key) and switching the session; reverting is the opposite. FuriOS's own flashing (fastboot of its published images) is theirs; we document it, we do not rebuild it for the first milestone. Updates: the distro's monthly `apt full-upgrade` also upgrades Vera from our repo (FuriOS uses plain `apt` [S]); coordination risk is a FuriOS release moving Qt, glibc or the compositor under us (pin via our `Depends` and test against their release candidates; ask for a pre-release channel).
- **Droidian**: rootfs image plus a per-device adaptation package set (kernel, vendor images, `*-adaptation-*`); install = flash Droidian then `apt install vera`. Our own images later would be Droidian-built rootfs with Vera preinstalled, in the same CI as the apk images.
- **Ripple**: a change reaches Halium phones by one more repository (signed `apt` repo, channels `stable`/`edge` like the apk repo), published by the same release job. No change to the "tag vX.Y.Z" flow, only one more artifact. A Halium regression gets a `device:<id>` issue like any other family.

## 6. Per-device feasibility, family D

Columns: what exists for Halium, which distro could host Vera, confidence. "Halium base" is
Halium version/Android base where verified. Confidence is for "Vera can be brought up through the
plan above", not for the phone being good. A device with only Ubuntu Touch support is shown as
UBports-only (no host for Vera).

| id | Halium base / adaptation | Distro that could host Vera | Confidence |
|---|---|---|---|
| furilabs-flx1 | FuriOS ships it; Halium/Android version not verified [?] | FuriOS | medium (best candidate; a vendor ships it) |
| furilabs-flx1s | same, FuriOS; kernel/Android base [?] | FuriOS | medium |
| void-phone-vx1 | rebadged FLX1s per press [S] | FuriOS | low-medium (inherits FLX1s) |
| jolla-phone-2026 | Sailfish OS 5 only; hybris on MTK [?] | none (Sailfish is RPM, different compositor); only via a separate Sailfish packaging effort | low |
| volla-phone (yggdrasil) | Halium 9 / Android 9, kernel 4.4.146 [V UBports] | UBports (outdated); Droidian lists yggdrasilx and GS290 [S]; plain yggdrasil [?] | low |
| volla-phone-x (yggdrasilx) | Droidian-listed [V] | Droidian | low-medium (old Halium 9-era hardware, 4 GB, Helio P23) |
| volla-phone-x23 (vidofnir) | Halium 12 / Android 12 [V UBports]; Droidian 101 [V] | Droidian, Volla OS (not Debian) | medium |
| volla-phone-quintus (algiz) | Droidian 101 [V]; UBports 93%, focal only [V] | Droidian | medium-low (new in Droidian, Halium version [?]) |
| volla-phone-plinius | nothing found | none known | low |
| planet-astro-slide-5g | UBports claimed in census, nothing re-verified [?] | UBports only [?] | low |
| cosmo-communicator | UBports; Droidian listed in census [?], page not verified; Halium 9 [?] | Droidian [?] | low (dual screen, landscape slider UI is its own project) |
| fxtec-pro1 | Droidian official (qx1000/qx1050) [V]; UBports 69% xenial only [V] | Droidian | medium (Halium 9, SDM835; landscape slider UI) |
| zinwa-q25 | no Halium port found (census: false) | none | low (Android + LineageOS only; square panel UI work separate) |
| oneplus-billie (Nord N10) | availability unchecked [?]; SM6350 has mainline work, so family A/C route (pmOS) is the better bet | none known (consider mainline) | low |
| bq-krillin (E4.5) | legacy Halium 5.1; UBports 91.9% xenial only [V]; 32-bit, 1 GB | none | very low (Qt 6 shell not viable, tier unsupported) |
| sony-i4113 (Xperia 10) | Sailfish + UBports (census); Halium base [?] | UBports/Sailfish only | low (3 GB; no Debian host found) |
| sony-i4213 (Xperia 10 II) | Sailfish + UBports [?]; SM6125 has mainline | Droidian not verified [?]; mainline pmOS route may win | low |
| sony-xperia10iii | Sailfish + UBports [?]; SM6350 mainline kernel exists | as above | low |
| sony-xperia10iv | Sailfish + UBports [?] | as above | low |
| sony-xperia10v | Sailfish only [?] | none known | low |
| meizu-arale (MX4) | UBports; PowerVR closed driver [census] | none | very low |

Not in family D any more: Xiaomi Redmi 9 / 9 Prime (`xiaomi-lancelot`, pmOS package exists, family A), the
Xperia XA2 (family A) and the Nord N100 are pmOS devices. If a Halium-only phone appears (Droidian
adds Pixel 3a, PinePhone, Xperia 5 II to its list per a pmOS wiki table [S]) those are pmOS devices
first and need no Halium track.

`devices.yaml` changes made with this research (notes, sources, and one distro): Volla Phone
Halium 9; X23 Halium 12 and confidence medium; Quintus gained `droidian`; Pro1 and krillin UBports
status; Jolla Phone Sailfish-only note; FLX1 source caveat. `halium.available/distros` structure
unchanged, `devices-check.py` passes, `docs/DEVICES.md` regenerated.

## Open questions

1. FuriOS: is the shell phoc (phosh) or GNOME Shell/mutter on 2026 releases, which Qt, which Halium
   version and kernel for FLX1/FLX1s, and is there an apt repo policy for third-party session
   packages? Is FuriLabs willing to cooperate (pre-release channel, session conflict handling)?
2. Does Droidian's wlroots hwcomposer backend support `android_wlegl` clients or direct scanout
   in any form? Do GTK/Qt clients on Droidian use hybris EGL or llvmpipe? (Decides how fast the
   apps are and whether option A is acceptable beyond milestone 1.)
3. Lowest Qt version Vera actually needs: can the Debian package use Qt 6.8.2 from Droidian, or
   must it ship its own 6.12?
4. Is `libhybris-egl-server` still in qtwayland 6.x, and does it work with the vendor EGL on FLX1?
5. Does the mer-hybris `qt5-qpa-hwcomposer-plugin` have a working HWC2 path, and what is the state of
   the LuneOS `qt6-qpa-hwcomposer-plugin` (builds? 6.3 only?)
6. Telephony: does oFono2MM expose everything Vera calls on MTK (Helio G99 / Dimensity 900), voice
   call audio routing, VoLTE on the FLX1?
7. Audio on Droidian/FuriOS: PulseAudio droid modules or PipeWire, and does callaudiod work?
8. Sensors: what provides `net.hadess.SensorProxy` on Halium, if anything.
9. Product question for the owner: is the Halium track limited to FuriOS devices (FLX1, FLX1s,
   VX1) at launch, or are Droidian-supported Volla/Pro1 in scope? And do we want to support Sailfish-
   based devices (Jolla Phone 2026) at all (probably not)?
10. Hardware: is an FLX1 or FLX1s available to the project?

## Sources

- Droidian releases: https://github.com/droidian-images/droidian/releases
- Droidian org (porting guide, qt6-base, mutter, gnome-shell forks): https://github.com/droidian ; https://github.com/droidian/porting-guide ; https://github.com/droidian/qt6-base ; https://github.com/droidian/mutter
- Droidian blog: https://droidian.org/blog/state-of-droidian-week-36-2023/ ; https://droidian.org/blog/state-of-droidian-week-32-2022/
- Droidian forum (ofono2mm, VoLTE, call audio): https://forum.droidian.org/t/volte-and-5g-testing/64 ; https://forum.droidian.org/t/no-sound-in-voice-calls-after-a-few-days/68
- mer-hybris qt5-qpa-hwcomposer-plugin: https://github.com/mer-hybris/qt5-qpa-hwcomposer-plugin ; LuneOS qt6 recipe: https://layers.openembedded.org/layerindex/recipe/32393
- libhybris: https://github.com/libhybris/libhybris ; qtwayland libhybris-egl-server: https://code.qt.io/cgit/qt/qtwayland.git/log/src/plugins/hardwareintegration/client/libhybris-egl-server
- Halium graphics docs: https://docs.halium.org/en/latest/porting/debug-build/graphics.html
- pmOS wlroots hwc2 MR: https://gitlab.com/postmarketOS/pmaports/-/merge_requests/1463 ; kwin & hwcomposer: https://gitlab.com/postmarketOS/pmaports/-/issues/319
- KDE Plasma Mobile Halium issue: https://invent.kde.org/teams/plasma-mobile/issues/-/issues/275 ; Plasma Mobile telephony notes: https://develop.kde.org/docs/packaging/plasma-mobile/telephony/system-daemon-userland-dbus-ipc-level/
- Lindroid: https://opencollective.com/lindroid/updates/april-2026-update
- FuriOS/FLX1: https://theregister.com/2025/02/03/furiphone_flx1 ; https://theregister.com/2025/10/21/mobian_trixie ; https://canary.sitespawn.ai/blog/update-1402/ ; https://forums.ubports.com/post/85088
- UBports device pages: https://devices.ubuntu-touch.io/device/yggdrasil/release/focal ; https://devices.ubuntu-touch.io/device/vidofnir/release/focal ; https://devices.ubuntu-touch.io/device/algiz ; https://devices.ubuntu-touch.io/device/pro1 ; https://devices.ubuntu-touch.io/device/krillin
- Ubuntu Touch 24.04-2.x: https://phoronix.com/news/Ubuntu-Touch-24.04-2.1 ; https://ubports.com/blog/ubports-news-1/ubuntu-touch-24-04-1-3-release-and-updates-on-ubuntu-touch-24-04-2-0-3996
- Jolla Phone 2026: https://m.gsmarena.com/new_jolla_phone_features_price_sale_date-news-70598.php
- gst-droid / droidmedia (UBports forum): https://forums.ubports.com/topic/3257/how-to-test-gstreamer-droid-based-camera-support-in-ubuntu-touch-for-halium-7-1-based-port
