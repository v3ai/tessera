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
