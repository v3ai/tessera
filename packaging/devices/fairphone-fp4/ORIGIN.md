# Where the Fairphone 4 definitions come from

pmaports is postmarketOS's package tree, <https://gitlab.postmarketos.org/postmarketOS/pmaports>,
here at commit `eaa75f6d24052f6422bbcb0db54e2b2fc8211716` (its packages are MIT licensed).

| Here | Origin | Licence |
|---|---|---|
| `device.conf` (boot image offsets, page size, device tree) | pmaports `device/community/device-fairphone-fp4/deviceinfo` | MIT |
| module list in `debian/*.initramfs-hook` | same directory, `modules-initfs` | MIT |
| `files/52-fairphone-fp4.conf` | same directory, unchanged | MIT |
| `files/81-vera-fairphone-fp4.rules` | same directory, `81-libssc-fairphone-fp4.rules`, and `main/postmarketos-base-ui` (accelerometer and proximity) | MIT |
| `files/51-qcom.conf` | pmaports `device/community/soc-qcom`, unchanged | BSD-3-Clause |
| `files/50-vera-device.conf`, `files/50-vera-gstreamer.conf` | same directory, `UPower.conf` and `gstreamer.conf` | BSD-3-Clause |
| which firmware file goes where (`debian/rules`) | pmaports `device/community/firmware-fairphone-fp4/APKBUILD` | MIT |
| firmware | <https://github.com/FairBlobs/FP4-firmware>, commit `222756885ff5eb24ee89684ef8cfe860a45a54ec`: the files of Fairphone's system updates | proprietary |
| sound setup (ALSA UCM) | <https://github.com/sm6350-mainline/alsa-ucm-conf>, commit `4618b054b80f32bd8f0deeaf93e37fbfde256251` | BSD-3-Clause |
| `pil-squasher` (build only) | <https://github.com/linux-msm/pil-squasher>, commit `3c9f8b8756ba6e4dbf9958570fd4c9aea7a70cf4` | BSD-3-Clause |

The kernel is in `packaging/kernel/qcom-sm6350/`. Its `config` is pmaports'
`device/community/linux-postmarketos-qcom-sm6350/config-postmarketos-qcom-sm6350.aarch64` (7.3.0),
unchanged; our changes are in `vera.config`.

## Known gaps

- No sound in phone calls: the device tree of this kernel has no voice link, so `q6voiced`
  (`qcom-phone-utils`) finds no `hw:0,4` to open.
- No microphones and no earpiece: the sound card has the speakers and USB audio only.
- No hardware video decoding: the device tree has no node for the video processor.
