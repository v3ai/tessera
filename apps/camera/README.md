# Camera

Full-screen viewfinder with Photo, Video and Square modes. Original work; built on Tessera.Kit.

## Features

* Viewfinder with QtMultimedia (`Camera`, `CaptureSession`, `ImageCapture`, `MediaRecorder`); on the
  phone that is libcamera through the GStreamer / PipeWire backend. No camera, no permission or a
  missing QtMultimedia plugin shows "No camera available" and disables the shutter.
* Modes carousel: swipe the viewfinder (or the labels) horizontally, or tap a label. The frame
  springs between 4:3 (Photo), full height (Video) and 1:1 (Square); Square photos are cropped to
  the centre square after saving.
* Shutter with press spring, white flash feedback, haptics; red disc and rounded square while
  recording with a red timer pill; the carousel, thumbnail and flip button get out of the way.
* Last-capture thumbnail (opens Photos), front/back flip with a squeeze animation (disabled when the
  device has one camera), flash (off / auto / on; torch in video), zoom pill 1x / 2x plus pinch,
  tap to focus (yellow square; custom focus point when the camera supports it), self-timer (off, 3 s,
  10 s; tap the shutter again to cancel), rule-of-thirds grid.
* Saves photos to `$XDG_PICTURES_DIR/Camera/IMG_yyyyMMdd_HHmmss.jpg` and videos to
  `$XDG_VIDEOS_DIR/Camera/VID_....mp4`.
* The chrome is black in light and dark alike (the viewfinder is the content); accents come from
  `KitTheme` (yellow = on, red = recording).

## Mock mode

`TESSERA_MOCK=1` (and screenshot mode) shows an animated test pattern instead of a camera. Captures
are real files: photos are grabs of the pattern, videos are small placeholder files, all in
`$TMPDIR/tessera-camera-mock` (never the real library). `TESSERA_CAMERA_ROOT=<dir>` redirects the
folders (`<dir>/Pictures/Camera`, `<dir>/Videos/Camera`); `TESSERA_CAMERA_REAL=1` forces the real
QtMultimedia backend even in mock mode.

## Structure

```
src/mediastore.*        MediaStore (QML_ELEMENT): folders, unique file names, newest capture,
                        square crop, open-in-Photos, duration format
qml/Main.qml            AppWindow + CameraScreen
qml/CameraScreen.qml    all state and UI: frame, gestures, top bar, zoom pill, shutter row
qml/MockViewfinder.qml  test pattern backend         }  same interface: available, canFlip,
qml/RealViewfinder.qml  QtMultimedia backend (lazy)  }  flashSupported, min/maxZoom, recording,
                                                        capturePhoto, startRecording, stopRecording, focusAt
qml/ModeCarousel.qml    PHOTO / VIDEO / SQUARE labels following the finger
qml/ShutterButton.qml, qml/OptionButton.qml
assets/icon.svg         app icon (original work)
screens/                screenshots, `screens/make-screens.sh` regenerates them
```

## Tests (`scripts/test.sh -L app.camera`)

* `app.camera.tst_mediastore` (C++): paths and uniqueness, newest capture tracking, square crop,
  open-in-Photos recording, duration format.
* `app.camera.tst_camera` (QML): swipe and tap modes, frame resize, option cycling, grid, zoom pill
  and clamp, tap-to-focus square, flip, photo saved + thumbnail, thumbnail opens Photos, self-timer
  count down and cancel, square photo is square, video recording timer + saved video, swipe locked
  while recording, haptics.
* `app.camera.shot`: smoke screenshot with the mock camera; `app.camera.real_backend`: the real
  QtMultimedia viewfinder loads without QML warnings and degrades to "No camera available".

## TODO / known gaps

* Real backend is untested on hardware (no camera here): flash, torch, zoom range, custom focus
  point and the mirrored front preview need a pass on the FP4.
* Pinch zoom is wired (`PinchHandler`) but untested (no pinch simulation in Qt Quick Test).
* No exposure slider, no video flash toggle UI beyond torch, no photo library of burst/live shots.
* Opening Photos goes through `xdg-open`; see `docs/core-requests/kit-camera.md`.
* Captures are not geotagged; Qt cannot write EXIF, so rewritten photos lose their tags (core request 9).

## Capture pipeline and lifecycle

* File names are reserved when handed out (`MediaStore::newPhotoPath`), so captures started in the
  same second never collide. A failed capture gives its name back.
* What to do with a photo (square crop, digital zoom) is tracked per request (path -> job), never in a
  single flag. After saving, `MediaStore::processCapture` bakes the EXIF orientation into the pixels,
  crops, and replaces the file atomically on a worker thread; the thumbnail updates when it is done.
* Zoom: hardware zoom when the backend offers it; otherwise stills use digital zoom (preview scaled,
  saved photo cropped to the zoomed region, not upscaled). Video has no digital zoom, and the zoom pill
  is hidden when 2x is not possible.
* Video: audio from the default microphone (a notice when there is none), MPEG-4 / H.264 / AAC at
  1080p30. "Video saved" is only shown for a non-empty file the backend really wrote.
* Lifecycle: the sensor is off when the window is hidden or `backgrounded`; the self-timer is
  cancelled and a running recording is stopped and finalised when the app leaves the foreground, is
  quit or is destroyed. See core requests 6 and 7.
* Mock viewfinder knobs for tests: `flashSupported`, `canFlip`, `hwMaxZoom`, `digitalCapable`,
  `failCapture`, `failStart`, `failRecording`.
