# Core / Kit requests from the Camera app

## 1. Kit icons: bolt, grid, flip, play (Kit)

Camera draws these locally with `KitIcon { path: "..." }` (24 x 24 grid, stroke 2). Worth adding
to `KitIcons.js` as `bolt`, `bolt-slash`, `grid`, `camera-flip`, `play` so other apps share them:

```
bolt        M13 2 L4 14 H11 L10 22 L20 9 H13 Z
bolt-slash  M13 2 L4 14 H11 L10 22 L20 9 H13 Z M3 3 L21 21
grid        M3 3 H21 V21 H3 Z M9 3 V21 M15 3 V21 M3 9 H21 M3 15 H21
camera-flip M20 7 H8 A4 4 0 0 0 4 11 M20 7 L17 4 M20 7 L17 10 M4 17 H16 A4 4 0 0 0 20 13 M4 17 L7 14 M4 17 L7 20
play        M8 5 L19 12 L8 19 Z   (filled)
```

## 2. Launching another app with a file (shell / compositor)

The thumbnail in Camera should open **Photos on that picture**. An app cannot launch another app
through the shell today, so Camera calls `QDesktopServices::openUrl(file://...)` (xdg-open). Wanted:
a documented way for an app to ask the shell to start/raise an app with a URL or file argument, e.g.
the `.desktop` `%u` Exec field honoured by `AppModel` plus an activation request over
`xdg_activation_v1`, or a `tessera-open://photos?file=...` style scheme like `tessera-settings://`.

## 3. Camera permission / privacy indicator (shell)

On a real device Camera reaches `/dev/video*` / PipeWire directly. A shell-level camera permission
(per-app allow, like the other privacy toggles) and a status-bar "camera in use" dot would need the
shell to know when an app holds the camera. Request: a small D-Bus or Wayland-side hook apps can call
when they start / stop streaming (`org.tessera.Privacy.CameraInUse(app_id, bool)`), so the status bar
can show the indicator.

## 4. Shutter haptic (Kit)

`KitHaptics.impact()` is used for the shutter. A dedicated short, crisp pattern (`KitHaptics.shutter()`)
would feel closer to a hardware shutter; vibration motors on the FP4 are slow, so tuning needs a
device.

## 5. Vector icons inside a clipped item (Kit, software renderer)

`KitIcon` (Shape + CurveRenderer) leaves ghost copies of itself when it sits inside an item with
`clip: true` and the item's geometry changes while the software renderer is used (screenshots, CI).
Camera works around it by keeping icons outside its clipped viewfinder frame. A fix or a note in the
Kit README would help other apps.

## 6. Foreground / background state for Wayland clients (compositor)

Camera stops streaming and finalises a recording when it is not in the foreground, but a client only
learns that from the compositor. `shell/Compositor.qml` never sends the `xdg_toplevel` `activated` and
`suspended` states, so `Qt.application.state` stays Active and the sensor keeps running after the user
goes home. Request: send `activated` for the focused toplevel and `suspended` for toplevels that are not
visible (home screen, switcher, locked). Qt 6.7+ maps `suspended` to the window being unexposed. Until
then Camera only reacts to the window being hidden / minimised and to `Qt.application.aboutToQuit`
(it stops and finalises a running recording there).

## 7. Camera stack on the phone: packages and backend (packaging, app launcher)

Qt Multimedia on Linux defaults to the FFmpeg backend, which only enumerates plain V4L2 nodes. The
Fairphone 4 cameras (qcom-camss, raw Bayer) are only usable through libcamera. Wanted:

* Runtime dependencies of the Camera package: `qt6-qtmultimedia`, the Qt Multimedia GStreamer plugin,
  `gst-plugins-good`, `gst-plugins-bad` and the libcamera GStreamer plugin (`gstreamer-libcamera`,
  or `pipewire-libcamera` plus `pipewire-gstreamer`). None is in any `packaging/pmos/*/APKBUILD` today.
* The launcher (`app_main.cpp.in` or the `.desktop` `Exec=`) should set `QT_MEDIA_BACKEND=gstreamer`.
  Camera already sets it itself when the GStreamer plugin is installed and the variable is unset, but
  the launcher is the right place and also covers other media apps.

## 8. Camera chrome tokens (Kit)

The camera UI is black with white glyphs in light and dark alike (the viewfinder is the content). It
uses literal `black`, `white` and a few `Qt.rgba(...)` scrims and fills. Wanted in `KitTheme`:
`cameraChrome` (black), `onCamera` (white), `onCameraDim` (white 60%), `cameraScrim` (black 42%) and
`cameraFill` (white 16%), identical in both appearances. Camera also needs `KitMotion` durations for a
whiteout flash (about 40 ms) and a focus-square hold (about 1.4 s); it derives them from `fast` / `slow` now.

## 9. Shutter-synchronised flash and EXIF writing (Kit / platform)

Qt cannot write EXIF. Camera bakes the EXIF orientation into the pixels and re-encodes only when it
has to crop or rotate, so those photos lose their other tags (time, camera). A small C++ helper in the
platform (for example through `libexif`) that copies the tags over when an image is rewritten would
let Camera keep them.

## 10. Shared zoomable image view and hero motion tokens (Kit)

The capture review (`qml/CaptureReview.qml`) pages, zooms and flies photos back into the
thumbnail exactly like the Photos viewer. Until the Kit has a shared `ZoomView` (spec
apps-media T31) Camera keeps a local copy of the Photos page as `qml/ReviewPhoto.qml`. It also
defines the hero springs locally; once Photos uses them as well they belong in `KitMotion`:
`heroOpen (0.42, 0.90)`, `heroTap (0.42, 1.0)`, `heroFlick (0.45, 0.80)` (spec T32).

## 11. Opening Photos on a capture (follow-up to 2)

The thumbnail no longer launches anything: it opens the in-app capture review. The review has a
hidden `All Photos` button (`reviewAllPhotos`) that calls `MediaStore::openInPhotos(file)`; it is
shown once the shell can launch Photos with a file (request 2, spec T33/T34).
