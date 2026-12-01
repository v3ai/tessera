# Camera

Full-screen viewfinder with Video and Photo modes (Photo in 4:3, 1:1 or 16:9) and an in-app review
of what was just captured. Original work; built on Tessera.Kit.

## Features

* Viewfinder with QtMultimedia (`Camera`, `CaptureSession`, `ImageCapture`, `MediaRecorder`); on the
  phone that is libcamera through the GStreamer / PipeWire backend. No camera, no permission or a
  missing QtMultimedia plugin shows "No camera available" and disables the shutter.
* Modes carousel `VIDEO  PHOTO` (Photo is the launch mode; Video sits to its left): swipe the
  viewfinder (or the labels) horizontally, or tap a label. Labels are content-sized and fade at the
  strip edges; a swipe moves one mode at most (projected release, a > 500 pt/s flick always tips).
  While the mode or aspect changes, the last frame stays up dimmed and cross-fades back to live.
* Aspect (`aspectButton`, Photo only): 4:3 (y 60, 524 pt), 1:1 (centred, 393 pt), 16:9 (top
  aligned, 699 pt, bottom chrome over a 60 % scrim). Photos are cropped to the frame shape after
  saving. Video is always 9:16 (699 pt). `setMode("square")` still means Photo + 1:1.
* Shutter with press spring, black "blink" over the frame on capture, haptics; red disc and rounded square while
  recording with a red timer pill; the carousel, thumbnail and flip button get out of the way.
  Photos fire on release of a press shorter than 350 ms.
* **Hold to record** (Photo mode): holding the shutter for 350 ms records a clip at the photo
  framing (red 54 pt disc, no mode or aspect change); a lock target (`lockTarget`) fades in where
  the flip button is. Releasing saves the clip; sliding right past 70 % of the way to the target
  locks the recording (haptic): the shutter becomes the stop button and a still button
  (`stillButton`) takes photos where the thumbnail was.
* Last-capture thumbnail (50 pt, newest photo or a video's poster frame, pops in after each
  capture) opens the **capture review**: a black viewer that grows out of the thumbnail, pages
  through the captures newest first, pinch / double-tap zooms, swipe down (> 90 pt or > 500 pt/s)
  throws the photo back into the thumbnail, Done flies it back, Delete asks first, Share is a
  placeholder. On the software renderer the preview stops while the review is open.
* Front/back flip with a squeeze animation (disabled when the
  device has one camera), flash (off / auto / on; torch in video), zoom capsule `1` / `2` (the
  nearest preset at or below the zoom is selected and shows the live value, e.g. `1.4×`), **zoom
  dial**: a long press (300 ms) or a sideways drag that starts on the capsule opens an arc ruler
  rising from the frame bottom (0.1× ticks, labelled presets, yellow needle and value); log mapping,
  120 pt per doubling, rubber band past the ends, haptic at presets; it stays `dialHoldMs` (1.5 s)
  after the last touch, then fades and folds down. Pinch zoom shows it too,
  tap to focus (72 pt yellow square that pops in, dims after 1.2 s and goes after 4 s; custom focus
  point when the camera supports it), **exposure**: while the square is up a vertical drag anywhere
  in the frame sets the bias (56 pt per EV, -2..+2, sun glyph on a 112 pt line beside the square,
  haptic at 0; reset by a new tap, a mode change or a flip), **long press (600 ms) locks** focus and
  exposure (`LOCKED` capsule, square pulses; a tap elsewhere unlocks; backends get
  `setExposureBias` / `setLocked`), self-timer (off, 3 s,
  10 s; tap the shutter again to cancel), rule-of-thirds grid.
* Saves photos to `$XDG_PICTURES_DIR/Camera/IMG_yyyyMMdd_HHmmss.jpg` and videos to
  `$XDG_VIDEOS_DIR/Camera/VID_....mp4`.
* **Top bar**: flash (left; off / auto / on, torch in video), the options chevron (`optionsButton`,
  centre) and, while a self-timer is set, a `3s` status (`timerStatus`, right). **Options strip**
  (`optionsStrip`): the chevron or a swipe up of more than 40 pt on the frame (vertical, only while
  no focus square is up; with one, a vertical drag sets the exposure) slides it in over the mode
  strip, which fades out (`snappy`). Photo: Flash (`flashOption`), Aspect (`aspectButton`, a text
  button), Timer (`timerButton`), Grid (`gridButton`); video: Torch and Grid. 44 pt targets, 24 pt
  glyphs, 11 pt caption with the current value. The chevron again, a swipe down, the shutter or a
  mode change closes it.
* Aspect, grid, timer and flash persist (`$XDG_CONFIG_HOME/tessera/camera.conf`); the mode does not.
* The chrome is black in light and dark alike (the viewfinder is the content); accents come from
  `KitTheme` (yellow = on, red = recording).

## Mock mode

`TESSERA_MOCK=1` (and screenshot mode) shows an animated test pattern instead of a camera. Captures
are real files: photos are grabs of the pattern, videos are small placeholder files with a PNG
poster, all in a private `QTemporaryDir` per process (removed at exit; never the real library, never
shared between runs). Settings go to a per-process temp file too (`TESSERA_CAMERA_SETTINGS=<file>`
overrides). `TESSERA_CAMERA_ROOT=<dir>` redirects the
folders (`<dir>/Pictures/Camera`, `<dir>/Videos/Camera`); `TESSERA_CAMERA_REAL=1` forces the real
QtMultimedia backend even in mock mode.

## Structure

```
src/mediastore.*        MediaStore (QML_ELEMENT): folders, unique file names, newest capture,
                        capture list, poster frames, delete, aspect crop, settings, duration format
qml/Main.qml            AppWindow + CameraScreen
qml/CameraScreen.qml    all state and UI: frame, gestures, top bar, zoom pill, shutter row
qml/MockViewfinder.qml  test pattern backend         }  same interface: available, canFlip,
qml/RealViewfinder.qml  QtMultimedia backend (lazy)  }  flashSupported, min/maxZoom, recording,
                                                        capturePhoto, startRecording, stopRecording, focusAt
qml/ModeCarousel.qml    VIDEO / PHOTO labels following the finger
qml/CaptureReview.qml   in-app review: hero from the thumbnail, pager, swipe-down dismiss, delete
qml/ReviewPhoto.qml     one zoomable review page (local copy of the Photos viewer page)
qml/ShutterButton.qml, qml/OptionButton.qml
assets/icon.svg         app icon (original work)
screens/                screenshots, `screens/make-screens.sh` regenerates them
```

## Tests (`scripts/test.sh -L app.camera`)

* `app.camera.tst_mediastore` (C++): paths and uniqueness, newest capture tracking, square crop,
  per-process mock root (`mockRootIsPerProcess`), capture list / posters / remove, open-in-Photos
  recording, duration format.
* `app.camera.tst_camera` (QML): exposure drag (+1 EV for 56 pt, clamp, reset on mode change),
  long-press lock (badge, survives a capture and the focus timeout, tap unlocks), hold to record (records at the photo framing, release saves, a
  short press is still a photo), slide to lock (keeps recording, still button, shutter stops),
  swipe and tap modes (order, content-sized labels), aspect cycling
  frame heights, frozen frame on a switch, settings persistence, option cycling, options strip
  (swipe up opens, captions, swipe down / chevron / shutter close, video has torch + grid), grid, zoom pill
  and clamp, live zoom label, zoom dial (long press opens, -120 pt = 2×, rubber band, hides after
  the hold time, preset tap still jumps), tap-to-focus square, flip, photo saved + thumbnail, capture review (opens on the
  thumbnail, swipe-down closes, small drag springs back, pages newest first, delete), video poster
  frame, self-timer
  count down and cancel, square photo is square, video recording timer + saved video, swipe locked
  while recording, haptics.
* `app.camera.shot`: smoke screenshot with the mock camera; `app.camera.real_backend`: the real
  QtMultimedia viewfinder loads without QML warnings and degrades to "No camera available".

## TODO / known gaps

* Real backend is untested on hardware (no camera here): flash, torch, zoom range, custom focus
  point and the mirrored front preview need a pass on the FP4.
* Pinch zoom is wired (`PinchHandler`) but untested (no pinch simulation in Qt Quick Test).
* No exposure slider, no video flash toggle UI beyond torch, no photo library of burst/live shots.
* `All Photos` in the review stays hidden until the shell can launch Photos with a file; see
  `docs/core-requests/kit-camera.md` (requests 2, 10, 11).
* The frozen frame is dimmed, not blurred (no blur on the software renderer; a GL blur is a TODO).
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
