# Camera

Full-screen viewfinder with Video and Photo modes (Photo in 4:3, 1:1 or 16:9) and an in-app review
of what was just captured. Original work; built on Tessera.Kit.

## Features

* Viewfinder on one of three backends (see "Camera backends" below): the app's own GStreamer
  pipeline on libcamera (then PipeWire) for phone cameras, Qt Multimedia for a plain webcam, each the
  other's fallback. Raw camera-subsystem V4L2 nodes are never opened. While a camera starts (or waits
  for a busy one) a spinner shows; when nothing works the screen says "Camera unavailable" with the
  GStreamer / libcamera / Qt message, its debug detail and a **Retry** button (`cameraRetry`); with no
  camera at all it says "No camera available". The shutter is disabled meanwhile.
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
QtMultimedia backend even in mock mode, and `TESSERA_CAMERA_REAL=1 TESSERA_CAMERA_PIPELINE=test`
runs the real pipeline on a GStreamer test pattern (`videotestsrc`).

## Camera backends

`CameraSources::probe()` runs once at start (never in mock mode) and picks the backend:

1. **`libcamera`**: GStreamer has `libcamerasrc` and the cameras are libcamera ones (the phone).
   `PipelineViewfinder.qml` + `PipelineCamera` (C++): `libcamerasrc ! <head> ! videoconvert !
   appsink` into the `VideoOutput`'s sink; frames are wrapped without a copy. Its candidates
   (`CameraSources.pipelineCandidates(front)`) are the libcamera camera on that side, then the
   PipeWire node of that side (`pipewiresrc`).
2. **`pipewire`**: the same when only PipeWire offers cameras (PipeWire first, then libcamera).
3. **`qt`**: Qt Multimedia, when its camera is a plain V4L2 (UVC) webcam or there is no own
   pipeline. `RealViewfinder.qml`.
4. **`none`**: "No camera available"; the probe is repeated four times, 1.5 s apart (a PipeWire
   node or libcamera device that comes up after the app), and on Retry.

Why not Qt Multimedia for libcamera cameras (it was the first choice up to 0.2.1): its GStreamer
camera asks the source for one exact format with no converter in front, and libcamera adjusts sizes
it cannot stream, so it ends in `Internal data stream error ... reason not-negotiated (-4)`; it has no
flash, zoom or focus control for them either. It stays the last resort (`CameraSources.fallback` is
`qt`), and the own pipeline is the fallback of a Qt webcam.

A device is *raw* when it is a qcom-camss / other camera-subsystem node (driver or name), when its
sizes are ISP-like (8191 x 8191) or when its driver is not a webcam driver while libcamera is
installed. Opening those through V4L2 is what made the phone log
`Call to S_FMT failed for YUYV @ 8191x8191: Resource busy`.

When a backend fails (Qt: an error or no frame in 6 s; own pipeline: every attempt failed) the
screen switches to `CameraSources.fallback` unless that was tried already, and otherwise shows the
error with Retry. The one in use is released (`vf.release()`) before the next one opens the camera.
GStreamer is loaded with `dlopen` at run time, so the app builds and runs without it
(`TESSERA_CAMERA_GSTREAMER=0` disables it). `screens/pipeline-test.png` shows the pipeline on the
test pattern, `screens/camera-error.png` the error screen.

**Attempt ladder** (`PipelineCamera`): for each candidate source, in order,

1. the fixed sizes the GStreamer device lists (within `maxSize`, the three largest),
2. `fit`: `width/height=[16,maxSize]`, the source picks,
3. 1280x720 and 640x480,
4. `any`: whatever the source streams, then `videoconvert ! videoscale` to square pixels within
   `maxSize` (the preview is capped at 1920 px, `TESSERA_CAMERA_MAX_SIZE`).

An attempt fails when it cannot be linked or started, posts a bus error before its first frame, or
gives no frame in 6 s (`firstFrameTimeout`). A *busy* camera (`GST_RESOURCE_ERROR_BUSY`, "already in
use", EBUSY: face unlock, a PipeWire node, an app that has not let go) is tried again on the same
attempt after 0.5, 1, 2 and 4 s; a stream that dies after it ran is restarted twice. Then `state` is
`failed` and `errorString` / `errorDetail` / `attemptLog` say why. Going out of front and back, or
Retry, starts over. The attempt that worked is reused after a recording and after a suspend.

**Logs**: category `tessera.camera` (info, on by default) has every GStreamer device with its caps,
the backend decision, each attempt's full pipeline description, every bus error with domain, code
and debug string, and what was retried. `TESSERA_CAMERA_PIPELINE=test-unnegotiated` (and
`test-large`, `test-busy`) reproduces the failure paths on a desktop.

Recording restarts the pipeline with a `tee`: H.264 in
fragmented MP4 (`v4l2h264enc`, `x264enc`, `openh264enc`, first that works) or VP8 in WebM, audio from
the default source (`pulsesrc`, `pipewiresrc`, `autoaudiosrc`). Photos are the last frame converted on
the CPU and rotated by `CameraSources.rotationFor()`, a clockwise angle that the viewfinder uses as
well. A device's `api.libcamera.rotation` is libcamera's Rotation, the counter-clockwise correction,
so it is converted (FP4: front 90 -> 270 clockwise, back 270 -> 90); without it sensor cameras get
90 (back) / 270 (front); `TESSERA_CAMERA_ROTATION` (clockwise) overrides both.

Microphone: the recording starts with the default source; when that fails right away (`pulsesrc`
"No such entity", connection refused) the recording restarts video-only and says "No microphone
available: recording without sound". The Qt backend does the same with its `AudioInput`, which is only
attached while recording.

With no camera at all the screen says why when the probe can tell (`CameraSources.diagnosis`,
also one `sources: no camera: ...` line in the log): "No camera was found on this device", "This app
is not allowed to use the camera devices. The user has to be in the “video” group", "The camera
software is not installed ..." (no GStreamer or no `libcamerasrc`), or, when the camera subsystem's
nodes are there but libcamera lists no camera, "The camera hardware is there, but the system cannot
drive it yet: libcamera finds no supported sensor. This needs camera support in the device’s
kernel."

## Fairphone 4: what the camera needs (status December 2026)

The FP4 cameras (rear Sony IMX582, ultra-wide, front Sony IMX576, all behind qcom-camss) have no
hardware ISP path in mainline Linux. They work only as: sensor driver + CAMSS for SM6350/SM7225 in
the kernel, libcamera's `simple` pipeline handler with the software ISP on top, then
`libcamerasrc` (this app) or PipeWire.

* Kernel: the CAMSS support for SM6350 is a patch series still under review upstream (v1 October
  2025, v4 in 2026) and was tested by its author "on a Fairphone 4 with WIP sensor drivers (Sony
  IMX576 and IMX582)"; the sensor drivers are not upstream. postmarketOS carries the work in
  `linux-postmarketos-qcom-sm6350`; whether a given edge kernel has it is what `cam -l` shows.
  The FOSDEM 2026 Fairphone mainline talk still lists the FP4 camera as work in progress (focus
  coils missing; "stability/reliability is also not 100% there yet").
  Sources: https://lwn.net/Articles/1043258/ ,
  https://patchew.org/linux/20260213-sm6350-camss-v3-0-30a845b0b7cc@fairphone.com ,
  https://fosdem.org/2026/events/attachments/ZNAAZX-mainline_kernel_for_fairphones_-_2026_update/slides/266938/fosdem_20_rsemaak.pdf ,
  https://social.kernel.org/notice/AzZuJ4jgvWjoRMI568 (all three cameras with libcamera's software
  ISP, no autofocus, no OIS, untuned). The device's postmarketOS wiki page has the current feature
  table (not checked for this note): https://wiki.postmarketos.org/wiki/Fairphone_4_(fairphone-fp4)
* So on a kernel without those drivers there is no camera for any app, and this app says so
  (the last message above). No autofocus, flash control or tuned colours are to be expected even
  where it streams.
* What Tessera adds: the packages (`libcamera`, `libcamera-ipa`, `libcamera-gstreamer`,
  `pipewire-spa-libcamera`, GStreamer plugins), the user in `video`, and `/dev/udmabuf` for the
  session user (`70-tessera.rules`; the software ISP allocates its buffers there).

### Camera check (on the phone, over ssh as the session user)

```sh
uname -r; apk info -e libcamera libcamera-ipa libcamera-gstreamer libcamera-tools
ls -l /dev/media* /dev/video* /dev/udmabuf; id -nG          # video group, udmabuf access
cam -l                                # libcamera-tools: must list the cameras ("imx582 ...")
dmesg | grep -i -e camss -e imx5      # sensor / camss probe errors
gst-inspect-1.0 libcamerasrc | head -3
gst-launch-1.0 libcamerasrc ! fakesink num-buffers=10       # does a stream start at all
journalctl --user -b | grep tessera.camera                  # or ~/.local/state/tinydm.log:
                                      # "sources: ..." lines, each attempt and its bus error
```

`cam -l` empty: the kernel has no sensor driver (nothing an app can do). Cameras listed but the
`gst-launch` line fails: the error (and `LIBCAMERA_LOG_LEVELS=*:DEBUG cam -c 1 -C 5`) names the
layer; errors about a dma-buf provider or `/dev/udmabuf` permissions are the udev rule above.

## Running only in front (sensor lifecycle)

`AppActivity` (C++) decides `CameraScreen.running`; the camera streams only while it is true:

* the window is exposed (QtWayland makes a window unexposed when the compositor sends `suspended` or
  stops sending frame callbacks, e.g. screen off): released after 500 ms unexposed;
* the window is active, once it has ever been active (a compositor that never activates windows
  does not leave the camera dark): released after 1.5 s inactive;
* the window is shown, and logind is not preparing for sleep;
* SIGTERM quits the app normally, so the sensor and a running recording are released.

Going out of front cancels the self-timer and stops and finalises a recording. `reason` says why it
stopped (`suspended`, `unexposed`, `inactive`, `hidden`, `sleep`). Tests drive it with
`activity.simulate(what, on)`.

## Structure

```
src/mediastore.*        MediaStore (QML_ELEMENT): folders, unique file names, newest capture,
                        capture list, poster frames, delete, aspect crop, settings, duration format
qml/Main.qml            AppWindow + CameraScreen
qml/CameraScreen.qml    all state and UI: frame, gestures, top bar, zoom pill, shutter row
src/camerasources.*     CameraSources: probe, backend choice, raw-node filter, formats, rotation
src/pipelinecamera.*    PipelineCamera (own GStreamer pipeline) and PipelineCameraProbe
src/gstruntime.*        GStreamer loaded at run time, device listing
src/appactivity.*       AppActivity: in front or not (expose, activation, sleep, SIGTERM)
qml/MockViewfinder.qml  test pattern backend         }  same interface: available, canFlip,
qml/RealViewfinder.qml  QtMultimedia backend (lazy)  }  flashSupported, min/maxZoom, recording,
qml/PipelineViewfinder.qml  own pipeline backend     }  streaming, capturePhoto, startRecording,
                                                        stopRecording, focusAt, backendFailed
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
* `app.camera.tst_camera` lifecycle: suspended releases at once, unexposed after the delay (short
  gaps do not), focus loss only after being active, sleep and hidden, suspend while recording saves.
* `app.camera.tst_pipeline` (QML, skipped without GStreamer `videotestsrc`): the own pipeline streams
  only while active, photo saved, recording saved (with `audiotestsrc`), a broken microphone falls
  back to video-only with a notice, the whole screen on the pipeline, suspended releases it; the
  attempt ladder on fake sources: a source that only streams 2592x1944 ends on `any` scaled to
  640x480 (4:3 kept), a caps-less source fails every head with "not-negotiated" in the detail, is
  reported once and starts over on retry / re-activation, candidates fall through to the next
  source, a busy camera is waited for on the same attempt, and the screen shows the error, its
  detail and a working Retry.
* `app.camera.tst_camerasources` (C++): raw-node classification (camss, ISP sizes, libcamera ids),
  front / back hints, forced `none`, rotation override, libcamera rotation as a counter-clockwise
  correction (an FP4-mounted front sensor's photo comes out upright), custom-focus flag, photo rotation, the
  ladder order, busy-error classification, sizes in device caps, forced test candidates.
* `app.camera.qml_types`: no Qt types that redeclare Item members (Qt 6.12 load warnings).
* `app.camera.shot`: smoke screenshot with the mock camera; `app.camera.real_backend`: the real
  QtMultimedia viewfinder loads without QML warnings and degrades to "No camera available".

## TODO / known gaps

* Device check after the 0.2.1 "data stream error": which attempt streams on the FP4 (and whether
  the `fit` / listed sizes give a cropped field of view through the software ISP) is only known from
  a device log (`tessera.camera` lines).
* Real backends are untested on hardware (no camera here): flash, torch, zoom range, custom focus
  point and the mirrored front preview need a pass on the FP4. The sensor rotation follows the
  device tree (front imx576 `rotation = <90>`, back imx582 `<270>`, both counter-clockwise
  corrections) when the device reports it; the libcamera camera to front / back mapping is a guess;
  `TESSERA_CAMERA_ROTATION` overrides the rotation.
* The pipeline backend has no flash, focus, exposure or hardware zoom controls yet (libcamerasrc
  controls), and no video zoom.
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
* Video: audio from the default microphone (video-only with a notice when there is none),
  MPEG-4 / H.264 / AAC on Qt, MP4 / H.264 or WebM / VP8 on the pipeline. "Video saved" is only shown for a non-empty file the backend really wrote.
* Lifecycle: see "Running only in front"; also off while `backgrounded`. See core requests 6 and 7.
* Mock viewfinder knobs for tests: `flashSupported`, `canFlip`, `hwMaxZoom`, `digitalCapable`,
  `failCapture`, `failStart`, `failRecording`.
