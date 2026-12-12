# Camera

Full-screen viewfinder with Video and Photo modes (Photo in 4:3, 1:1 or 16:9) and an in-app review
of what was just captured. Original work; built on Tessera.Kit.

## Features

* Viewfinder on one of three backends (see "Camera backends" below): the app's own GStreamer
  pipeline on libcamera (then PipeWire) for phone cameras, Qt Multimedia for a plain webcam, each the
  other's fallback. Raw camera-subsystem V4L2 nodes are never opened. While a camera starts (or waits
  for a busy one) a spinner shows; when nothing works the screen says "Camera unavailable" with the
  message in plain words (`CameraSources.friendlyError`; the raw GStreamer / libcamera / Qt text and its debug detail stay in a small line below, and the log file path is shown), and a **Retry** button (`cameraRetry`); with no
  camera at all it says "No camera available". The shutter is disabled meanwhile.
* Modes carousel `VIDEO  PHOTO` (Photo is the launch mode; Video sits to its left): swipe the
  viewfinder (or the labels) horizontally, or tap a label. Labels are content-sized and fade at the
  strip edges; a swipe moves one mode at most (projected release, a > 500 pt/s flick always tips).
  While the mode or aspect changes, the last frame stays up dimmed and cross-fades back to live.
* Aspect (`aspectButton`, Photo only): 4:3 (y 60, 524 pt), 1:1 (centred, 393 pt), 16:9 (top
  aligned, 699 pt, bottom chrome over a 60 % scrim). Photos are cropped to the frame shape (on
  the own pipeline before the JPEG encode, see "Photo quality"; other backends after saving). Video is always 9:16 (699 pt). `setMode("square")` still means Photo + 1:1.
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

* **eSIM codes**: in Photo mode the preview is searched for a carrier's QR code (`CodeScanner`, zxing-cpp, one frame every
  350 ms on a worker thread). `LPA:1$...` shows an "Add eSIM" button at the top of the frame (`esimPill`) that opens
  Settings > Add eSIM with the code (shell launcher `OpenUri`). Other QR codes are ignored; codes are not stored or logged.
  Built without zxing-cpp (`libzxing-cpp-dev` / `zxing-cpp-dev`) it does nothing. On a fixed-focus camera hold the code about
  an arm's length away, or type the details in Settings.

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

1. `full`: when the device can give a frame larger than `maxSize` (up to 13.5 MP), that frame
   whole: `caps(WxH) ! tee ! (queue ! appsink "still") + (queue ! videoscale ! caps(preview))`.
   The preview has the same shape within `maxSize`; photos come from the `still` sink
   (`fullSizeStills`). Left out with `TESSERA_CAMERA_FULL=0`. How the preview is scaled is the
   *preview path* (`PipelineCamera.previewPath`, `TESSERA_CAMERA_PREVIEW`): `cpu-fast` (default;
   `videoscale method=nearest-neighbour`), `cpu` (bilinear) or `gpu` (no scaler: the whole frame
   goes to the video sink and the scene graph scales it; a recording is always encoded from the
   scaled branch). libcamera 0.8's software ISP cannot give a smaller picture that is not a crop
   (both debayers read a centred window of the sensor frame, `outputSize` only limits it), so
   scaling cannot move into libcamerasrc; see "Start-up" below for the measurements,
2. the fixed sizes the GStreamer device lists (within `maxSize`, the three largest),
3. `fit`: `width/height=[16,maxSize]`, the source picks,
4. 1280x720 and 640x480,
5. `any`: whatever the source streams, then `videoconvert ! videoscale` to square pixels within
   `maxSize` (the preview is capped at 1920 px, `TESSERA_CAMERA_MAX_SIZE`).

An attempt fails when it cannot be linked or started, posts a bus error before its first frame, or
gives no frame in 6 s (`firstFrameTimeout`; the attempt that worked last time gets 4x its previous
first-frame time, 2.5 s at least, and one more try with the whole 6 s before it counts as failed). A *busy* camera (`GST_RESOURCE_ERROR_BUSY`, "already in
use", EBUSY: face unlock, a PipeWire node, an app that has not let go) is tried again on the same
attempt after 0.5, 1, 2 and 4 s; a stream that dies after it ran is restarted twice. Then `state` is
`failed` and `errorString` / `errorDetail` / `attemptLog` say why. Going out of front and back, or
Retry, starts over. The attempt that worked is reused after a recording and after a suspend.

**Frames**: the buffer's own `GstVideoMeta` strides / offsets are used when present (padded libcamera lines would otherwise shear the picture and put YUV chroma on the wrong rows), and the caps' `colorimetry` sets the Qt colour matrix (BT.601 / 709 / 2020).

**Logs**: category `tessera.camera` (info, on by default) has every GStreamer device with its caps,
the backend decision, each attempt's full pipeline description, every bus error with domain, code
and debug string, and what was retried. `TESSERA_CAMERA_PIPELINE=test-unnegotiated` (and
`test-large`, `test-busy`) reproduces the failure paths on a desktop.

Recording restarts the pipeline with a `tee`: H.264 in
fragmented MP4 (`v4l2h264enc`, `x264enc`, `openh264enc`, first that works) or VP8 in WebM, audio from
the default source (`pulsesrc`, `pipewiresrc`, `autoaudiosrc`). Photos are the last frame (the
full-size one on a `full` attempt) converted on
the CPU and rotated by `CameraSources.rotationFor()`, a clockwise angle that the viewfinder uses as
well. A device's `api.libcamera.Rotation` (libcamera's own GStreamer devices; PipeWire spells it
`api.libcamera.rotation`) is libcamera's Rotation, the counter-clockwise correction,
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

## Diagnosing on the phone

When the picture is wrong (green, dark, sheared) or the screen says "Camera unavailable", the app
writes what it did to `~/.local/state/tessera/camera.log` (`tessera.camera` lines: devices, every
pipeline, every bus error with its debug string), plus `camera-libcamera.log` (libcamera at INFO:
the tuning file it picked, sensor helper warnings, the software ISP / IPA lines) and
`camera-gst.log` (GStreamer warnings) beside it. Nothing is written in mock mode or tests;
`TESSERA_CAMERA_LOG_FILE=0` turns it off, `=<path>` moves it. Open the Camera app once (let it fail
or show the green picture), close it, then paste the output of this into the Bash app. Close the
Camera app first: a second client gets "already in use".

```sh
# 1. versions and packages
apk info -v | grep -E '^(libcamera|linux-postmarketos|gst-plugins-base|gstreamer|pipewire|qt6-qtmultimedia|tessera-app-camera)-[0-9]'
apk info -e libcamera libcamera-ipa libcamera-gstreamer libcamera-tools pipewire-spa-libcamera
ls /usr/lib/libcamera/ipa /usr/lib/libcamera 2>&1 | head -20
ls /usr/share/libcamera/ipa/softisp /etc/libcamera/ipa/softisp 2>&1
# 2. what libcamera sees, and its own log of the software ISP / tuning file
cam -l
LIBCAMERA_LOG_LEVELS='*:INFO' cam -c1 --capture=5 --file=/tmp/f-#.bin 2>&1 | grep -i -E 'tuning|helper|ipa|softwareisp|debayer|gpu|egl|format|error|warn' | head -40
ls -l /tmp/f-*.bin | head -3
# 3. GStreamer: element present, and a frame through the same path the app uses
gst-inspect-1.0 libcamerasrc | head -8
GST_DEBUG=2 gst-launch-1.0 -e libcamerasrc num-buffers=10 ! videoconvert ! jpegenc ! multifilesink location=/tmp/g-%d.jpg 2>&1 | tail -25
GST_DEBUG=2 gst-launch-1.0 libcamerasrc num-buffers=10 ! videoconvert ! fakesink 2>&1 | tail -15
# 4. what the app logged
tail -n 80 ~/.local/state/tessera/camera.log
tail -n 60 ~/.local/state/tessera/camera-libcamera.log
tail -n 30 ~/.local/state/tessera/camera-gst.log
journalctl --user -b --no-pager | grep -i -E 'camera|libcamera' | tail -50
# 5. the kernel side and device access
dmesg 2>/dev/null | grep -i -E 'camss|imx5|cci' | tail -20
ls -l /dev/media* /dev/video* /dev/udmabuf /dev/dri/renderD* 2>&1; id
# or all of it at once, with frames to look at:
sh /usr/share/tessera/camera/fp4-camera-check.sh
```

What the answers tell:

* `cam -l` empty or the `ipa` directory missing: libcamera or its IPA module is not installed or
  does not load; the picture then has no white balance or black level (green, dark).
* In `camera-libcamera.log`: `Configuration file 'imx582.yaml' not found ... falling back to
  'uncalibrated.yaml'` and a missing camera sensor helper mean the software ISP runs with a guessed
  black level / gain model and no colour matrix: expect a green or flat picture (the likely cause,
  see "Fairphone 4"). `Using tuning file` with a sensor name means a tuning file was found.
* A `cam` frame that is fine but the `gst-launch` JPEG green: the problem is between libcamerasrc
  and the app (format, stride). Both green: it is libcamera's software ISP (tuning). Open
  `/tmp/g-*.jpg` to see.
* `Internal data stream error` / `not-negotiated` in `camera.log`: which attempt (size, format)
  libcamerasrc refused, and libcamera's reason in `camera-libcamera.log`.

Experiments worth one line each (set in the Bash app, then start `tessera-app-camera` there):
`LIBCAMERA_SOFTISP_TUNING_FILE=/path/x.yaml` (libcamera reads `LIBCAMERA_<IPA name>_TUNING_FILE`,
then `/etc/libcamera/ipa/softisp/<sensor>.yaml`, then `/usr/share/libcamera/ipa/softisp/`, then
`uncalibrated.yaml`) and `LIBCAMERA_LOG_LEVELS='*:DEBUG'`.

### Measuring: fp4-camera-bench.sh

`/usr/share/tessera/camera/fp4-camera-bench.sh` (source: `tools/`) measures how fast the camera
starts and how good the first frames are. Close the Camera app, aim the back camera at an evenly
lit grey or white sheet, and run it over ssh (about 3 minutes; it only writes its own directory):

```sh
ssh user@172.16.42.1 'GREYCARD=1 sh /usr/share/tessera/camera/fp4-camera-bench.sh'
scp -r user@172.16.42.1:tessera-camera-bench/<the directory it printed> .
```

Per camera (`cam -l` index) it reports, in `report.md` (summary table first) with every raw file
beside it (`results.txt` has all numbers as `key=value`):

* time to first frame, three ways: `cam` on libcamera (with the camera enumeration time),
  `gst-launch libcamerasrc ! fakesink`, and the app itself (it starts `tessera-app-camera` for
  `APP_SECS`, 15 by default, and reads the new lines of `camera.log`: the phase lines newer builds
  print are copied to `app-phases.txt`; older builds just have no phase lines);
* frame rate at the full size (the size the app tries first), at the full size scaled down the way
  the app does, and at a small size (1280x720, or 960x720 on the front camera), with CPU use of the
  process and of the whole machine while streaming;
* GPU or CPU software ISP, from libcamera's debug log (`camN-isp-lines.txt` has the evidence);
* convergence: the first 60 frames after start become tiny RGB files, per frame mean brightness and
  G/R, G/B, and the frame and the milliseconds from which both stay within 5 % of where they
  settle (`stable_frame`, `stable_ms_from_first`);
* which tuning file and sensor helper libcamera used or failed to find, and how often the AWB
  `colourGains` tuning parameter failed to parse.

Knobs: `CAMS="1 2"`, `DUR=8` (seconds per frame rate run), `CONV_FRAMES=60`, `SKIP_APP=1`,
`GREYCARD=1` (judges G/R and G/B). Targets ("good"): first frame under 1.5 s, at least 24 fps,
stable within 10 frames, G/R and G/B between 0.8 and 1.25 on a grey card after AWB. On the phone it
needs only busybox, `cam` and `gst-launch-1.0` (python3 is not used); the frame rate needs
`fpsdisplaysink` (gst-plugins-bad), otherwise it falls back to `cam`'s own frame rate.

### Calibrating: fp4-camera-calibrate.sh and analyze_raw.py

The software ISP's tuning file needs a black level and white balance gains per sensor. They come
from raw Bayer frames of known scenes. On the phone:

```sh
ssh user@172.16.42.1 sh /usr/share/tessera/camera/fp4-camera-calibrate.sh --cameras "1 2 3"
```

For each camera it asks for three scenes (without a terminal it waits `--wait` seconds, 25, after
each prompt instead of Enter; the person holding the phone does what the prompt says): lens covered
(black level), a white or grey sheet filling the frame in daylight, and the same sheet under warm
indoor light. It captures with `cam --stream role=raw` (the processed stream when the camera has no
raw stream, noted in the manifest), skips the first 20 frames so exposure settles (`cam` cannot pin
the exposure; what AGC settled on is recorded), keeps the last 3, and writes `manifest.ini`
(camera, libcamera id, sensor, light, pixel format, size, stride, exposure, gain, colour gains)
plus `<directory>.tar.gz` (about 100 MB for three cameras: raw frames are 11 MB). Options: `--lights
dark,daylight`, `--keep N`, `--settle N`, `-y` (no waiting), `--out DIR`.

Send it back (the person's computer, with the repository checked out):

```sh
scp user@172.16.42.1:tessera-camera-calibration/<stamp>.tar.gz . && tar xzf <stamp>.tar.gz
python3 apps/camera/tools/analyze_raw.py <stamp> --json <stamp>/summary.json   # needs numpy
```

The tool prints the black level per Bayer channel (from the covered-lens frames; an upper
estimate from the darkest pixels without them), per light the mean channel values after black
subtraction, the white balance gains (R x, B x; G/R, G/B), clipping, lens shading, and the values
for the tuning file (`blackLevel` on 16-bit and 8-bit scales, `colourGains`). To share the data:
commit `summary.json` and the printout (small) on a `device-report/camera-<date>` branch
(`git switch -c device-report/camera-<date>; git add device-report; git push origin HEAD`), or
paste them into an issue; the raw archive is too large for an issue, so attach it to the branch
as a split (`split -b 90m <stamp>.tar.gz <stamp>.tar.gz.part-`) or keep it and offer it on request.
Supported raw formats: Bayer 8/10/12 bit, CSI-2 packed (`SRGGB10_CSI2P`) or unpacked; the tests
(`tools/tests/`, ctest `app.camera.kit` and `app.camera.analyze_raw`) run it against synthetic
frames with a known black level and gains, and the two scripts against fake `cam` / `gst-launch`.

## Fairphone 4: the camera stack (checked December 2026)

The FP4 has three cameras behind qcom-camss, none with a hardware ISP path in Linux: main Sony
IMX582 (back, CCI bus 0, CSIPHY 2), ultra-wide IMX582 (back, CCI bus 1, CSIPHY 0) and front Sony
IMX576 (CSIPHY 3). They work as: sensor driver + CAMSS for SM6350/SM7225 + CCI in the kernel,
libcamera's `simple` pipeline handler with the software ISP on top, then `libcamerasrc` (this app),
libcamera directly (`tessera-faced`) or PipeWire.

**The kernel comes from postmarketOS as is; libcamera is pmaports' 0.8.0 rebuilt with two
Tessera patches and two tuning files** (`packaging/pmos/libcamera/`, below). (An earlier version of
this note said the kernel support was missing. It is missing in *mainline*; the device kernel is
the FP4 mainlining tree itself.)

* Kernel: `device-fairphone-fp4` depends on `linux-postmarketos-qcom-sm6350`, built from
  https://github.com/sm6350-mainline/linux (tag `v7.3.0-sm6350` for 7.3.0-r0), the tree of the
  author of the upstream CAMSS SM6350 series. Its config has `CONFIG_VIDEO_QCOM_CAMSS=m`,
  `CONFIG_VIDEO_IMX582=m`, `CONFIG_VIDEO_IMX576=m`, `CONFIG_I2C_QCOM_CCI=y`, `CONFIG_SM_CAMCC_6350=y`,
  `CONFIG_UDMABUF=y`, and `sm7225-fairphone-fp4.dts` has the three sensors (with `orientation` and
  `rotation`: back 270, front 90), their regulators, EEPROMs, both CCI buses and the CAMSS ports.
  `packaging/pmos/tests/fp4_camera_kernel_test.sh <kernel.apk> [libcamera apks]` checks a kernel
  package for exactly these pieces (run on 7.3.0-r0: all found). Each sensor driver has one mode:
  IMX582 4000x2256 10-bit Bayer (binned, 16:9), IMX576 2880x2156 (binned, 4:3). The focus motors
  are not driven (`lens-focus` is commented out in the device tree; no VCM driver is enabled for the DW9800W node,
  `CONFIG_VIDEO_DW9719` is off), there is no OIS and no flash control through the camera.
* libcamera: pmaports carries `libcamera` 0.8.0 (`pkgver` 99990.8.0) with two software-ISP
  patches (output size limits in tuning files, quad-Bayer layouts). `qcom-camss` is in the simple
  pipeline handler's device list; the software ISP runs on the GPU (EGL) when it can and on the
  CPU otherwise (`EGL not available, falling back to CPU debayer` in the log). Its IPA module is
  called **`softisp`** in 0.8 (it was `simple` up to 0.7). libcamera 0.8 has no sensor helper,
  static properties entry or tuning file for imx582 / imx576, upstream or in pmaports; Tessera adds
  them ("Tuning the software ISP" below).
* **Dark, green start that slowly gets better (0.6.0 to 0.7.0).** Read against the libcamera 0.8
  sources, the phone log explains it:
  * `Failed to create camera sensor helper for imx582`: without a helper the IPA uses its fallback
    AGC (`AgcMSV`), which treats the gain *code* as the gain and moves at most 10% per frame from
    the driver's default exposure at minimum gain, and it guesses the black level from the darkest
    2% of each histogram (shadows crushed and tinted when nothing in the scene is black). At a few
    frames per second that is seconds of a dark picture creeping brighter.
  * `Failed to parse 'colourGains' parameter` is only a warning: grey-world AWB does run. But with
    no gain curve it starts at red = blue gain 1.0, the raw sensor colour, which is strongly green,
    and closes 20% of the gap per frame. That is the green first second or more.
  * `uncalibrated.yaml` has no colour matrix: colours stay flat (the Sony colour filters overlap)
    even after AWB has settled.
  * `No static properties available for 'imx582'`: libcamera then assumes a gain delay of 1 frame,
    while these drivers apply exposure and gain together, 2 frames later; the AGC misreads its own
    steps and can overshoot.
  * `The sensor kernel driver needs to be fixed` / `Unable to get rectangle 0 on pad 0/0`: the
    drivers have no crop-bounds selection, so libcamera uses the whole frame. Harmless here; a
    kernel fix.

  The app side was checked as well: frame strides come from `GstVideoMeta`, the colour matrix from
  the caps. A missing IPA module gives the same green symptom, which "Diagnosing on the phone"
  separates. Background: libcamera's developers see "a heavy green tint" with `uncalibrated.yaml`
  on other sensors (OV2740, https://patchwork.libcamera.org/api/patches/26239/comments/), and the
  FOSDEM 2026 talk "Raw to Real and Green to Great"
  (https://fosdem.org/2026/schedule/event/libcamera-tuning) explains why raw colour is green.
* **"Internal data stream error"** is GStreamer's wording for a failed source element (here
  libcamerasrc not negotiating or the camera stopping); the screen now says what happened in plain
  words and the log has the element, domain, code and debug string.
* Evidence from the phone so far: face enrolment showed the front camera's picture (dark and
  turned, fixed in `tessera-faced` since), and this app got as far as libcamera's stream errors
  in 0.2.1. So sensors, CAMSS and the software ISP do run on the shipped kernel. What has not
  been seen on the phone yet is this app's viewfinder with the changes below.
* What Tessera adds: its libcamera build (below), the packages (`libcamera`, `-ipa`, `-gstreamer`,
  `-tools`, `pipewire-spa-libcamera`, GStreamer plugins and tools), the user in `video`, and
  `/dev/udmabuf` for the session user (`70-tessera.rules`; the software ISP allocates its buffers
  there).

What follows from the software ISP for this app:

* **It crops, it does not scale.** Asked for 1920x1080 from the 4000x2256 sensor frame it returns
  the middle 1920x1080: half the field of view. So the first attempt (`full`) asks for the
  largest frame the device offers (3996x2256 / 2876x2156 after the debayer border), scales the
  preview down with `videoscale`, and keeps the full frame in a second sink for photos (9 MP back,
  6 MP front instead of 2 MP crops). Recordings use the scaled preview stream.
* **Three cameras, two on the back.** The order libcamera lists them in is not something to rely on (the
  ultra-wide sits on CSI port 0). The app takes the side from libcamera's `Location` property and, of
  two cameras on one side, the first by name: `.../i2c-bus@0/camera@1a` (main) before
  `.../i2c-bus@1/camera@1a` (ultra-wide). `TESSERA_CAMERA_BACK=i2c-bus@1` shows the ultra-wide;
  there is no lens switch in the UI yet.
* No autofocus, flash, exposure control or hardware zoom; colours are not calibrated yet (below).

Sources: https://lwn.net/Articles/1043258/ (CAMSS SM6350 series) ,
https://patchew.org/linux/20260213-sm6350-camss-v3-0-30a845b0b7cc@fairphone.com ,
https://social.kernel.org/notice/AzZuJ4jgvWjoRMI568 (all three cameras with the software ISP, no
autofocus, no OIS, untuned) ,
https://fosdem.org/2026/events/attachments/ZNAAZX-mainline_kernel_for_fairphones_-_2026_update/slides/266938/fosdem_20_rsemaak.pdf ;
the kernel config, device tree and driver sources named above were read from pmaports and the
`v7.3.0-sm6350` tag, the modules and device tree from the built `linux-postmarketos-qcom-sm6350`
package, libcamera from the v0.8.0 sources with the pmaports patches.

### Photo quality: where it is lost (reviewed December 2026)

From photon to file on the FP4 back camera, and what the app does at each step:

| Step | Now | Quality effect | Who can change it |
|---|---|---|---|
| Sensor mode | IMX582 4000x2256 10-bit, 2x2 binned from the 8000x4512 quad-Bayer array; IMX576 2880x2156 binned | the one mode the drivers have; no full-resolution (remosaic) mode, so 9 MP / 6 MP is the ceiling | kernel driver (a remosaic mode would also need libcamera's quad-Bayer path and is 4x the pixels for the CPU / GPU debayer) |
| ISP | libcamera `simple` pipeline + software ISP (GPU debayer, CPU fallback); no hardware ISP path for qcom-camss in Linux | bilinear-class demosaic, no denoise, no sharpening, no lens-shading correction in 0.8's soft ISP (`Lsc` needs measured tables) | libcamera upstream; tuning below |
| 3A / colour | mean-luminance AGC, grey-world AWB, mild guessed CCM (table below) | colours plausible, not calibrated; no autofocus (no VCM driver), so focus is fixed | calibration kit ("Calibration plan" below), kernel VCM driver |
| Still stream | `full` attempt: the whole debayered frame (3996x2256) goes to the `still` appsink; the preview is a scaled copy | photos have every pixel the ISP gives, not the 1920 px preview | done (0.2.x) |
| Pixel format | 8-bit RGB (BGRx etc.) from the soft ISP; YUV only from webcams | no chroma loss on the FP4; 8 bit per channel is all the soft ISP outputs | libcamera |
| Turn / zoom / crop | **before the encode**, in the capture worker (`PhotoProcessing::process`): exact 90-degree pixel moves and crops, no resampling | before: the photo was saved, decoded, turned / cropped and saved again, a second JPEG generation on **every** back-camera photo (the sensor is mounted at 270 degrees, so every photo is turned) | done |
| JPEG | one encode at quality 95 (was 92), Qt / libjpeg, 4:4:4 chroma (Qt does not subsample at 90 and above), optimised Huffman tables | finer quantisation (tables at 10 % instead of 16 %); files larger | done |
| EXIF | none (Qt writes no EXIF; orientation is in the pixels) | none for the picture | later |

What changing the libcamera tuning could still give, and why it is not done blind: a measured CCM
(more accurate, not just more saturated colours), measured AWB gains, lens shading tables (darker,
tinted corners on the ultra-wide). All need the raw frames of the calibration plan below; values
copied from other sensors would trade one guess for another.

### Tuning the software ISP (Tessera's libcamera build)

`packaging/pmos/libcamera/` is pmaports' `temp/libcamera` package (99990.8.0, its two patches and
ten phone tuning files) plus, marked `Tessera:` in the APKBUILD:

* `0003-libcamera-camera_sensor_properties-Add-IMX576-and-IM.patch`: static properties for both
  sensors: 0.8 µm pixels, no test patterns, sensor delays exposure 2 / gain 2 / blanking 3 frames
  (the drivers write exposure, gain and frame length in one grouped hold, as the IMX477 / IMX519 do).
* `0004-ipa-libipa-camera_sensor_helper-Add-IMX576-and-IMX58.patch`: camera sensor helpers:
  analogue gain = 1024 / (1024 - code) (the drivers' code range 0..978 is exactly that curve's
  x1..x22.26), black level 64 at 10 bits. With a helper the IPA uses libipa's mean-luminance AGC,
  which computes the exposure it needs and converges in a few frames, instead of the 10%-per-frame
  fallback. Both patches are written for upstream libcamera (they need the sender's
  `Signed-off-by:`); an earlier upstream attempt for the IMX582 (patchwork series 6099, August 2026)
  stalled in review and is not merged in 0.9.
* `imx582.yaml`, `imx576.yaml`: tuning files, installed by `libcamera-ipa` to
  `/usr/share/libcamera/ipa/softisp/`, where pmaports puts its phone tuning files. Inside the
  libcamera package no other package can own the same path; a separate package would fail to
  install the day pmaports ships an `imx582.yaml` of its own, and `/etc/libcamera/ipa/softisp/` is
  kept for local overrides. `pkgrel` is pmaports' + 100 so this build wins in the local repo;
  `build-local.sh` builds it (only when that version is not built yet: bump `pkgrel` after a
  change) and warns when pmaports' libcamera version moves on. The aarch64 build was checked
  (`pmbootstrap build --arch aarch64 libcamera`: the IPA and `libcamera.so` contain both helpers and
  properties entries, `libcamera-ipa` the two files). ctest `packaging.libcamera_tuning` parses both
  files with the rules libcamera 0.8 applies and checks the patches and checksums.

Lookup order for tuning files in libcamera 0.8 (`ipa_proxy.cpp`), first hit wins:
`LIBCAMERA_SOFTISP_TUNING_FILE=<file>`, `$LIBCAMERA_IPA_CONFIG_PATH/softisp/<sensor>.yaml`,
`/etc/libcamera/ipa/softisp/<sensor>.yaml`, `/usr/share/libcamera/ipa/softisp/<sensor>.yaml`, then
the same for `uncalibrated.yaml`. (`LIBCAMERA_SIMPLE_TUNING_FILE` and `.../ipa/simple/` are the
names from libcamera 0.7 and earlier and do nothing on 0.8.)

What is in the tuning files, and how sure each value is:

| Value | Setting | Source | Confidence |
|---|---|---|---|
| Black level | `blackLevel: 4096` (64 at 10 bits; the soft ISP uses 16 at 8 bits) | Sony pedestal; the drivers leave it at the default; same as the upstream attempt | high; measure (A below) |
| Gain model | helper, 1024 / (1024 - code) | drivers' 0..978 range = Sony curve to x22.26, same as IMX477 | high for the shape; measure (B) |
| AWB | grey world (unchanged), `colourGains` at 2800 / 4000 / 5000 / 6500 K | mean of four *measured* Sony modules in libcamera's Raspberry Pi tuning files (imx708, imx708_wide, imx519, imx378), **not these sensors** | start values only (about 15%): they set the first frames (libcamera starts at 5000 K: red 2.12, blue 1.69 instead of 1.0, 1.0) and manual colour temperatures; grey world takes over from the first statistics |
| CCM | 2850 K and 5800 K, diagonal about 1.25-1.4 | half way between identity and the mean of the same four measured matrices; rows sum to 1, so greys stay grey | **guessed, deliberately mild**: more saturation than none, small hue errors possible; replace with a measured one (D). Free on the GPU path; on the CPU fallback a CCM picks a slower debayer loop |
| AGC | mean-luminance, `relativeLuminanceTarget: 0.16` (libipa's default) | libcamera default, written out to be tunable | fine; it starts from the driver's default exposure (0x648 lines) at x1 |
| Lens shading | none | | not needed for colour first (E) |

Still guessed or broken elsewhere: the drivers' line/frame timing (`hblank`, `vblank`, pixel rate are
marked FIXME in both drivers, and the frame length the driver writes overrides the mode table's),
so libcamera's exposure *times* and frame-duration limits are off by a constant factor (the AGC loop
still converges; only reported times are wrong); the 0.8 AGC does not stretch the frame for long
exposures, so low light is limited to about one frame time and up to x22 gain. Main and ultra-wide
share `imx582.yaml` (libcamera picks the file by sensor model only).

**Check on the phone** (Camera app closed). Package and files:

```sh
apk info -v | grep -E '^libcamera(-ipa)?-[0-9]'      # libcamera-99990.8.0-r101, libcamera-ipa-99990.8.0-r101
ls /usr/share/libcamera/ipa/softisp/imx576.yaml /usr/share/libcamera/ipa/softisp/imx582.yaml
LIBCAMERA_LOG_LEVELS='*:INFO' cam -c1 --capture=40 --metadata 2>&1 \
  | grep -E 'tuning file|sensor helper|static properties|colourGains|offsets|ColourGains|AnalogueGain|ExposureTime|SensorBlackLevels' | head -60
```

Expected: `INFO IPAProxy ipa_proxy.cpp:184 Using tuning file /usr/share/libcamera/ipa/softisp/imx582.yaml`
(and `imx576.yaml` for the front camera, `cam -c<n>` per `cam -l`); **no** `Failed to create camera
sensor helper`, `No static properties available`, `Failed to parse 'colourGains'` or `'offsets'`
lines; per frame `SensorBlackLevels = [ 4096, 4096, 4096, 4096 ]`; `ColourGains` starting near
`[ 2.12, 1.69 ]` (not `[ 1.0, 1.0 ]`) and then following the scene; `AnalogueGain` / `ExposureTime`
settling within about 10 frames instead of creeping for dozens, and the app's viewfinder starting
neither green nor dark. Before this build the same
command printed the `Failed to create camera sensor helper` / `falling back to 'uncalibrated.yaml'` /
`colourGains` lines from the bug report.

**Calibration plan** (agent C's kit; details and file formats in the kit). All with `cam` and the
Camera app closed, per camera; raw frames with `--stream role=raw --file=/tmp/x-#.raw` (note the
format and stride `cam` prints, e.g. `SRGGB10_CSI2P`), manual settings with `--script s.yaml`
(`frames: [ { 0: { AeEnable: false, ExposureTime: 10000, AnalogueGain: 1.0 } } ]`), `--metadata`
for what the IPA did:

* **A. Black level**: lens fully covered (tape and a dark box), 10 ms, gain 1 and gain 8, 10 raw
  frames each. Expect 64 ± 1 DN per Bayer channel; otherwise `blackLevel` = mean × 64.
* **B. Gain curve**: an evenly lit grey target, fixed exposure, `AnalogueGain` 1, 2, 4, 8, 16:
  (mean - 64) must scale with the gain within 5%.
* **C. White points** (`colourGains`): an 18% grey card (not paper: optical brighteners) filling the
  middle third under shade/overcast (about 6500 K), direct sun (5000-5500 K), a neutral LED or
  fluorescent (about 4000 K) and a warm bulb (2700-3000 K), with the colour temperature written
  down (a cheap CCT meter or the bulb's rating). From the black-subtracted centre: gains =
  (G/R, G/B) per temperature.
* **D. Colour matrix**: a 24-patch colour chart filling about a third of the frame, evenly lit,
  light source out of frame, at least about 2800 K and 6500 K (better also 4000 K), raw frames
  not clipping. Converted to DNG on the laptop as `<name>_<ct>k_<lux>l.dng` (this `cam` has no DNG
  writer) and fed to libcamera's `utils/tuning` (libtuning's CCM module; its `ccms` output is the
  format the soft ISP reads). Main and ultra-wide separately: if they differ much, the ultra-wide
  needs its own file through `LIBCAMERA_SOFTISP_TUNING_FILE` until libcamera can tell them apart.
* **E. Lens shading** (later): a flat white diffuser over the lens at two colour temperatures,
  for the soft ISP's `Lsc`.

Measured values replace the guessed ones in `packaging/pmos/libcamera/*.yaml` (then bump `pkgrel`
and regenerate the APKBUILD's `sha512sums`; ctest `packaging.libcamera_tuning` checks both).
Sources for this part: libcamera v0.8.0 (`src/ipa/softisp/`, `src/ipa/libipa/{agc,agc_msv,agc_mean_luminance,awb,awb_grey,ccm,camera_sensor_helper}.cpp`,
`src/libcamera/ipa_proxy.cpp`, `src/libcamera/sensor/camera_sensor_properties.cpp`,
`src/ipa/rpi/vc4/data/*.json`); the drivers `drivers/media/i2c/imx582.c` / `imx576.c` at
https://github.com/sm6350-mainline/linux/tree/v7.3.0-sm6350; the earlier upstream attempt
https://patchwork.libcamera.org/patch/27539/ , /27540/ , /27541/ ; the IMX576 driver review
(datasheet not public) https://lkml.rescloud.iu.edu/2606.2/08695.html ; no published IMX582 /
IMX576 colour data was found.

### Camera check (on the phone)

`tools/fp4-camera-check.sh`, installed as `/usr/share/tessera/camera/fp4-camera-check.sh`. Run it
as the session user (ssh or the terminal app) with the Camera app closed:

```sh
sh /usr/share/tessera/camera/fp4-camera-check.sh        # report + pictures in ~/tessera-camera-check
```

It goes up the stack and prints PASS / FAIL per step: (1) kernel: camera modules, sensors bound
to their drivers, media device, `dmesg` lines; (2) access: camera nodes, `/dev/udmabuf`, render
node; (3) libcamera: `cam -l`, then formats, properties and a few captured frames per camera;
(4) GStreamer: `libcamerasrc`, the device list with caps and properties (what the app reads),
one JPEG per camera (`gst-cam1.jpg` ...: look at them); (5) the app's own `tessera.camera` log
lines. The first FAIL names the layer: no sensor bound or `cam -l` empty is the kernel (nothing
an app can do); frames from `cam` but none from `gst-launch` is the GStreamer plugin; both fine
but no picture in the app is this app, and step 5 has the attempt that failed and its error.

In the app's log, `sources: ...` lines list each camera with side, rotation and largest frame;
`attempt libcamera '<id>' full 3996x2256 (1/n)` is the first try; `streaming: ... , 1920x1084`
means it runs; `photo: 3996x2256 frame (full-size sink)` follows a shot. If `full` is too slow
on the phone (the CPU software ISP at 9 MP), `TESSERA_CAMERA_FULL=0` goes back to the cropped
sizes, and `TESSERA_CAMERA_MAX_SIZE` sets the preview size.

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
src/photoprocessing.*   PhotoProcessing: turn / zoom / frame-shape crop and the one JPEG encode
qml/Main.qml            AppWindow + CameraScreen
qml/CameraScreen.qml    all state and UI: frame, gestures, top bar, zoom pill, shutter row
src/camerasources.*     CameraSources: probe, backend choice, raw-node filter, formats, rotation
src/pipelinecamera.*    PipelineCamera (own GStreamer pipeline) and PipelineCameraProbe
src/gstruntime.*        GStreamer loaded at run time, device listing
tools/fp4-camera-check.sh  camera check for the phone (kernel, access, libcamera, GStreamer, app log)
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
* `app.camera.tst_photoprocessing` (C++): crop rectangles (FP4 frame turned upright: keep, 4:3,
  1:1, 2x zoom, landscape to 16:9), turning moves the corners clockwise without resampling, the
  JPEG quality order (95 closer to the source than 92 than 75), one encode beats encode + re-encode.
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
  only while active, photo saved, a sensor-like source streams whole with a scaled preview and a
  full-size photo (`test-sensor`; turned, zoomed and squared before its encode: finished at
  `photoSaved`), a 1:1 shutter photo on the screen comes out square, recording saved (with `audiotestsrc`), a broken microphone falls
  back to video-only with a notice, the whole screen on the pipeline, suspended releases it; the
  attempt ladder on fake sources: a source that only streams 2592x1944 ends on `any` scaled to
  640x480 (4:3 kept), a caps-less source fails every head with "not-negotiated" in the detail, is
  reported once and starts over on retry / re-activation, candidates fall through to the next
  source, a busy camera is waited for on the same attempt, and the screen shows the error, its
  detail and a working Retry.
* `app.camera.tst_camerastartup` (C++): the settle detector on synthetic sequences (dark to normal,
  green to neutral, never while dark or flickering) and on real frames; arranging attempts and the
  adaptive timeout; failures counted per camera and forgiven; a ladder that skips the rungs that
  failed in two earlier starts; the `phase` lines in order with five `fps` ticks; the seed saved
  when the picture settles and set on the next start, held and released (`test-3a`); the snapshot
  cover shown from the start, kept while the picture is dark, saved and reloaded, released on
  settling and by the timeout; the three preview paths (the `gpu` one streams 4000-style whole frames,
  stills work, recordings use the scaled head). `tst_pipeline` also checks the fade of the cover in
  `PipelineViewfinder`.
* `app.camera.tst_camerasources` (C++): raw-node classification (camss, ISP sizes, libcamera ids),
  front / back hints, the main back camera and the front one out of the FP4's three, the largest
  frame in device caps (size ranges), the `full` rung and its preview size, forced `none`, rotation override, libcamera rotation as a counter-clockwise
  correction (an FP4-mounted front sensor's photo comes out upright), custom-focus flag, photo rotation, the
  ladder order, busy-error classification, sizes in device caps, forced test candidates.
* `app.camera.qml_types`: no Qt types that redeclare Item members (Qt 6.12 load warnings).
* `app.camera.shot`: smoke screenshot with the mock camera; `app.camera.real_backend`: the real
  QtMultimedia viewfinder loads without QML warnings and degrades to "No camera available".

## TODO / known gaps

* Device check: whether the `full` attempt streams on the FP4 and at what frame rate (GPU or CPU
  software ISP) is only known from a device log (`tessera.camera` lines, the check script). The
  listed sizes and `fit` do give a cropped field of view through the software ISP (read from
  libcamera's debayer code), which is why `full` comes first.
* The ultra-wide camera has no UI (a 0.5 preset on the zoom capsule would be the place);
  `TESSERA_CAMERA_BACK=i2c-bus@1` selects it.
* Real backends are untested on hardware (no camera here): flash, torch, zoom range, custom focus
  point and the mirrored front preview need a pass on the FP4. The sensor rotation follows the
  device tree (front imx576 `rotation = <90>`, back imx582 `<270>`, both counter-clockwise
  corrections) when the device reports it; front / back comes from libcamera's `Location`
  (device tree `orientation`); `TESSERA_CAMERA_ROTATION` overrides the rotation.
* The pipeline backend has no flash, focus, exposure or hardware zoom controls yet (libcamerasrc
  controls), and no video zoom.
* No exposure slider, no video flash toggle UI beyond torch, no photo library of burst/live shots.
* `All Photos` in the review stays hidden until the shell can launch Photos with a file; see
  `docs/core-requests/kit-camera.md` (requests 2, 10, 11).
* The frozen frame is dimmed, not blurred (no blur on the software renderer; a GL blur is a TODO).
* Captures are not geotagged; Qt cannot write EXIF, so rewritten photos lose their tags (core request 9).

## Capture pipeline and lifecycle

### Start-up (where the time goes, what is remembered)

Every start writes `phase ...` lines to `camera.log` (`~/.local/state/tessera/camera.log`), each
with the milliseconds since the process started and, per attempt, since the attempt began:
`app-start` (the app asks for the camera), `probe-begin` / `gst-devices-begin` / `gst-devices-done`
(the GStreamer device monitor, which opens every camera; its own milliseconds) / `probe-done`,
`ladder`, then per attempt `attempt-begin`, `attempt-linked`, `attempt-playing` (the source is
started), `first-buffer` (first sample pulled), `first-frame` (delivered to the video sink),
`first-presented` (first scene graph frame after it; approximate), `stable` (brightness and colour
stopped changing), `cover-released`, `seed-applied` / `seed-released` / `seed-saved`, `fps` once a
second for 5 s and `fps-5s` (frames per second and process CPU ms per pulled frame, all threads, so
the software ISP is included). `PipelineCamera.phases` holds the same lines. A failed rung logs
`attempt-failed` with how long it took.

Remembered per camera (`memoryKey` "back" / "front", group `state/` in `camera.conf`; test sources
only when `memoryFile` is set):

* **Attempts.** A rung that failed (not busy) in a start in which a later rung then worked is noted;
  after two such starts it moves to the end of the ladder, until it works again or 14 days pass.
  One failure is not enough, so a slow first start cannot demote the `full` rung for good. The
  attempt that worked and its first-frame time are kept for the adaptive timeout above.
* **3A seed.** When the picture has settled (and when the stream stops) the source's exposure time,
  analogue gain and colour gains are read (libcamerasrc exposes the libcamera controls and the
  latest frame's metadata as properties: `exposure-time`, `analogue-gain`, `colour-gains`) and saved
  per camera. The next start sets them before the pipeline plays, with `exposure-time-mode`,
  `analogue-gain-mode` manual and `awb-enable` off, holds them for `seedFrames` (4) frames and then
  switches the automatic controls back on, so libcamera's AGC continues from the exposure and gain
  of the frame it measures instead of from the sensor default (which is why the picture started
  dark) and AWB's smoothed gains have already moved to the scene.
* **Snapshot cover.** On stop (settled only) a 480 px JPEG of the last frame is saved in
  `~/.cache/tessera/camera/snapshot-<camera>.jpg`. From the moment the camera is switched on until
  the picture settles (`framesettle.h`: three consecutive frames within 6 % brightness and 5 %
  r/g, b/g of each other after at least four, and not dark; or `settleTimeout` 800 ms after the
  first frame, whichever comes first) `coverVisible` is true: the viewfinder draws black with the
  snapshot at 55 % over the live preview, in the same transform, and fades it out with a spring.
  The shutter is never blocked by the cover.

Where it was measured on the host (4000x2256 BGRx test sensor at 30 fps, `test-sensor-large`,
`TESSERA_CAMERA_BENCH=1 build/tests/tessera_app_camera_tst_camerastartup bench_previewPaths`;
process CPU per frame, the pattern generator alone is about 7 ms of it):
`cpu` 17.7 ms, `cpu-fast` 11.7 ms, `gpu` 7.8 ms. The `gpu` figure leaves out the texture upload
(36 MB per frame) that a real scene graph adds, and it holds more camera buffers at once (the sink,
the pending frame, the still sink), which can starve libcamera's small pool; compare the
`fps-5s` line of each on the phone before making it the default.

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
