# To do

Open items, newest first within each section. Move an item to **Done** with the commit or
release that finished it; drop it from Done after the next release.

## Bugs

- [ ] **Web installer: FP4 install fails at "Write the system"** (0.7.5):
  `Bootloader replied with FAIL: Requested download size is more than max allowed` on
  `fastboot flash userdata`. The kernel step before it worked. Under investigation: the vendored
  fastboot.js (`site/vendor/fastboot.mjs`, android-fastboot 1.1.3) packs sparse chunks into a
  piece checking only the chunk's data against the space left, not the chunk's own 12-byte
  header or the closing skip chunk, so a piece can end up a few bytes over `max-download-size`.
- [ ] **No audio on the phone** (FP4, 0.7.5). Under investigation.
- [ ] **Images that do not build** (0.7.3 and 0.7.5): Pixel 3a XL (`google-bonito`: "Selected
  kernel (stable) is not valid", needs the right kernel in `packaging/pmos/images/`), Librem 5
  (`purism-librem5`: apk install fails with exit 5 in the rootfs; the work dir log is not kept,
  upload it), Poco F1 (`xiaomi-beryllium`, 0.7.3 log not looked at; 0.7.5 hit a pmaports 502).
- [ ] **Qt 6.12.1 JIT workaround**: JavaScript runs in the interpreter on Qt 6.12.1
  (`modules/core/src/qtquirks.h`). Report the miscompile upstream with a small reproducer, and
  remove the rule once postmarketOS ships a fixed Qt.

## Features and polish

- [ ] **Power-off slider closer to iOS** (`modules/power/qml/PowerSlider.qml`, `PowerSheet.qml`):
  look and feel of "slide to power off": knob, track, label shimmer, how the rest of the sheet
  fades as the knob moves, the commit. Compare side by side with the reference and list the
  differences first.
- [ ] **Home pager on the phone**: check the new catch / no-jump paging on the FP4 and read the
  `pagingspeed release hand-off` log line; the first-tick spring stall (left out of 0.7.4) only
  if it shows.

## Housekeeping

- [ ] Delete the `v0.7.4` tag (its package build failed on Qt 6.12.1; no 0.7.4 release exists).

## Done

- 0.7.5: home pager moves like one sheet; web installer offers every phone; Qt 6.12.1 JIT
  workaround; release repo deploy waits for its Pages artifact (`ef0b88d`).
