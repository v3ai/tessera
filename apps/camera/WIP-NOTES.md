# FP4 camera support: work in progress (paused 2026-12-03)

Branch `camera/fp4-support`, based on main 384b39d. Delete this file when the work is handed in.

## Finding that changed the plan

No kernel or libcamera package of our own is needed. The stock postmarketOS packages the image
is built from already carry the whole camera stack:

* Kernel: `device-fairphone-fp4` -> `linux-postmarketos-qcom-sm6350` 7.3.0-r0, built from
  https://github.com/sm6350-mainline/linux tag `v7.3.0-sm6350` (the tree of the author of the
  upstream CAMSS SM6350 series). Config: `VIDEO_QCOM_CAMSS=m`, `VIDEO_IMX582=m`, `VIDEO_IMX576=m`,
  `I2C_QCOM_CCI=y`, `SM_CAMCC_6350=y`, `UDMABUF=y`. `sm7225-fairphone-fp4.dts` has main imx582
  (cci0 bus 0, csiphy2, rotation 270), ultra-wide imx582 (cci0 bus 1, csiphy0), front imx576
  (cci1, csiphy3, rotation 90). One mode per sensor: 4000x2256 / 2880x2156, 10-bit Bayer.
  Checked in the built apk (modules, dtb) from the pmbootstrap package cache.
* libcamera: pmaports `temp/libcamera`, 0.8.0 (`pkgver` 99990.8.0-r1) + 2 software-ISP patches;
  simple pipeline handler knows `qcom-camss`; software ISP on GPU (EGL) else CPU. No sensor
  helper / properties / tuning file for imx582 / imx576 (works untuned, `uncalibrated.yaml`).
* Phone evidence (commit history): face enrolment showed the front camera picture; the app
  reached libcamera stream errors in 0.2.1. So the kernel side runs on the phone.
* Other sources: https://lwn.net/Articles/1043258/ ,
  https://patchew.org/linux/20260213-sm6350-camss-v3-0-30a845b0b7cc@fairphone.com ,
  https://social.kernel.org/notice/AzZuJ4jgvWjoRMI568 , FOSDEM 2026 slides (URL in README.md).

## Done (committed: cade66a camera, c4dce68 packaging)

* `src/pipelinecamera.*`: new first attempt `full` (whole sensor frame, scaled preview, full-size
  photos from a second appsink); the software ISP crops instead of scaling, so the old first
  attempts showed about half the field of view. `TESSERA_CAMERA_FULL=0` turns it off.
* `src/gstruntime.*`: reads `api.libcamera.Location / Rotation / Model` (libcamera's own
  GStreamer devices; only PipeWire's lower-case names were read), `largestSizeInCaps()`.
* `src/camerasources.*`: `choose()` picks the main back camera (first by name) and the located
  front one out of three; `TESSERA_CAMERA_BACK` / `TESSERA_CAMERA_FRONT` override.
* `tools/fp4-camera-check.sh` (installed to `/usr/share/tessera/camera/`): phone-side check.
* `packaging/pmos/tests/fp4_camera_kernel_test.sh`: checks a kernel apk (+ libcamera apks) for
  the stack; passes on 7.3.0-r0 / 99990.8.0-r1. `tessera-app-camera` now depends on
  `libcamera-tools` and `gstreamer-tools` and takes `usr/share/tessera/camera`.
* READMEs (apps/camera, packaging/pmos) rewritten for the above.
* Host: `scripts/build.sh` no new warnings; `scripts/test.sh` 233/236 (the 3 known host-only
  failures; 4 others failed once while the aarch64 build loaded the machine and pass alone).

## Not finished / not verified

* aarch64 package build (with the emulated ctest) was started and left running when paused:
  `sh /tmp/camwork/scripts/pmbuild.sh /tmp/camwork/wt c4dce68`, log `/tmp/camwork/pmbuild.log`
  (last line `exit N`, `pmbuild done` on success). Private setup:
  `pmbootstrap --config ~/.config/pmbootstrap_camera.cfg --work ~/.local/var/pmbootstrap-camera`
  with its own pmaports copy (`aports =` in that cfg; without it pmbootstrap 3.11 used the
  default work dir's pmaports). Result unknown: new tests `test_fullSensorPreviewAndPhoto`
  (tst_pipeline) and the `gstreamer-tools` / `libcamera-tools` package names are what could fail.
* Nothing has run on the phone: whether `full` streams, its frame rate (GPU vs CPU software
  ISP at 9 MP), photo size, front/back mapping and rotation need the check script and the
  `tessera.camera` log from the device.
* Recording on a `full` attempt is untested (no test; it records the scaled preview stream).
* No UI for the ultra-wide camera. No autofocus / flash / exposure controls (stack has none).

## Next steps

1. Read `/tmp/camwork/pmbuild.log`; if it failed, fix and rerun the script (commit first: it
   packages a git revision). If /tmp was cleaned, recreate the script from
   `packaging/pmos/build-local.sh` with the `--config/--work` above.
2. Run `fp4_camera_kernel_test.sh` on the apks in `~/.local/var/pmbootstrap-camera/cache_apk_aarch64`.
3. Optional: add a recording test on `test-sensor`.
4. Remove this file, rebase on main, hand in. Phone: `sh /usr/share/tessera/camera/fp4-camera-check.sh`.
