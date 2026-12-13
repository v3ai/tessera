# Porting Vera to many phones

Vera targets ~70 Linux-capable phones (list and status: [DEVICES.md](DEVICES.md), source of truth
[`packaging/devices/devices.yaml`](../packaging/devices/devices.yaml)). This document is the rule
book for keeping that possible: how a phone is described, and how every change to the code reaches
every phone without anyone porting it again.

## The one rule

**One tree, one version, every phone.** There are no device branches, no per-device patches and no
`if (device == "...")` in code. A phone differs from another only in:

| Where | What | Example |
|---|---|---|
| Device profile (data) | panel, scale, corners, cutout, volume keys, overrides | `modules/core/assets/devices/<id>.json` |
| Capability probe (runtime) | GPU class, RAM, big cores, camera, modem, haptics, sensors | `DeviceCapabilities` |
| Tier (derived) | defaults for blur, translucency, motion, prewarming, voice | `full` / `lite` / `minimal` |
| Platform backend | how hardware is reached on that base | mainline (KMS, libcamera, ModemManager) vs. Halium (hwcomposer, droidmedia, ofono) |
| Image recipe (data) | kernel directory, device directory (firmware, boot settings) | `devices.yaml` `image` / `kernel` → `packaging/devices/<device>/`, `packaging/image/build-image.sh` |

Everything else — shell, apps, gestures, settings, services — is shared, so a fix or feature lands
once in `main` and every phone gets it in the next build.

## Device families

| Family | Base | What a new phone costs |
|---|---|---|
| A | mainline kernel, a postmarketOS device package exists | a profile + an entry in `devices.yaml`; an image needs a kernel and a device directory |
| B | mainline kernel, a postmarketOS generic SoC package exists (`qcom-msm8916`, `qcom-msm8953`, `qcom-sm7150`, ...) | same; one kernel serves many phones, the profile is picked at runtime from the device-tree `compatible` |
| C | port archived in postmarketOS | revive it first (kernel and device tree), then as A |
| D | Halium (Android vendor kernel: FuriLabs, Volla, Xperia, ...) | needs the Halium platform backend once; then as A |
| E | mainline Linux without a postmarketOS port | a kernel config and device tree first, then as A |
| F | not feasible (no Qt 6 capable CPU/RAM/GPU path) | not ported |

Vera's images are Ubuntu 26.04 with our own kernel (docs/OS-BASE.md) and cover one phone, the
Fairphone 4 (`image:` in `devices.yaml`). Every other phone waits for its own kernel directory
(`packaging/kernel/`) and device directory (`packaging/devices/`). The `pmos` data of each census
entry says where postmarketOS keeps that phone's kernel and definitions; copy what is needed, pin
the sources and note origin and licence in the phone's `ORIGIN.md`. Nothing is promised for the
other phones, and no date.

## How a change ripples

Every change is classified by what it can break; CI checks that class on every PR, so a change that
is green has been exercised for every phone class, not only the FP4.

| You change | It reaches | Guarded by (PR CI unless noted) |
|---|---|---|
| Shell / app QML, layout | all phones | profile matrix test (shell scene at every profile class: small 480x854 @1.5, 720x1440 @2, 1080x2340 @2.75, notch / waterdrop / punch-hole / none), screenshot matrix artifact |
| Rendering, blur, animation | per tier | tests run per tier; `minimal` runs with `QT_QUICK_BACKEND=software`, the path phones without a GPU driver take |
| A hardware service (camera, modem, audio, haptics, sensors) | phones with that hardware | backend interface + mock + "absent" backend; the UI must handle "absent" (tested); real backends are tested on phones |
| A device profile | that phone (or its SoC image) | `scripts/devices-check.py` schema + invariants test (logical width 320–430 pt, cutout inside the panel, ...) |
| `packaging/deb`, `packaging/image` | all images | package build in the `ubuntu:26.04` container on the native arm64 runner; image build on tags |
| `devices.yaml` | docs, CI matrix, images | `devices-check.py`; `DEVICES.md` regenerated |

Standing guards that stop single-device assumptions from creeping back in:

- **Device-literal lint** (`scripts/check-device-literals.sh`, part of `scripts/test.sh`): device,
  SoC and panel names/numbers may appear only in profiles, `devices.yaml`, tests and comments.
- **Profile schema check**: every profile and `devices.yaml` entry validates.
- **Tier defaults never override the user**: a tier only changes the default of a setting.
- **No hardware without an "absent" path**: every feature that needs hardware shows a clear "not
  available on this phone" state when the probe says it is missing.
- The existing JS ratchet and full test suite, unchanged.

Writing code: express what you need as a capability or a profile field, not as a phone. "Does this
phone have a front camera?" is `caps.frontCamera`; "the cutout is 26 pt high" is
`Session.device.cutout`; "the GPU is slow" is `DeviceCapabilities.tier` (apps: `KitDevice`). If no field fits, add one to the
profile schema (docs/DEVICE.md) with an auto-derived default, so existing profiles keep working.

Trying a change on other phones without owning them:

```sh
build/bin/tessera-shot --device pine64-pinephone ...      # any profile id or .json
scripts/run-nested.sh --device oneplus-enchilada          # interactive, nested
TESSERA_FAKE_CAPS=tier=minimal,modem=0 scripts/run-dev.sh # pretend to be a weak phone
```

## Releases and updates

```
tag vX.Y.Z on main
  └─ CI (native arm64, ubuntu:26.04): build packages once ── ctest on aarch64
       ├─ image matrix: one image per phone with an `image` in devices.yaml
       │    vera-X.Y.Z-<device>.img.zst + SHA256SUMS on the GitHub release
       └─ signed apt repository (suite resolute)
            └─ installed phones: `sudo apt update && sudo apt full-upgrade` (and later Settings > Software Update)
```

- Packages are device-independent (arm64 + all), so every phone runs the same build of Vera;
  only the image recipe differs. Most updates reach phones through the repository, not reflashing.
- Sources of kernels and third-party packages are pinned by checksum (`sources` files), so an
  image can be rebuilt later. docs/RELEASING.md has the details.

## Device status and testers

Each device in `devices.yaml` has a `status`: `planned` → `builds` (image produced) →
`boots` → `usable` (tester checklist passed on the latest release) → `supported` (a named tester
re-checks every release). Optional `maintainers` lists testers for that phone.

- Release gate: the FP4 plus at least one `usable` phone per tier must pass the device test plan
  (docs/device-testing). Other phones ship as "untested" builds; a regression report there becomes a
  GitHub issue labelled `device:<id>`, fixed in `main`, shipped to every phone.
- Issue template: the device is a dropdown generated from `devices.yaml`; Settings > About shows
  the profile id, tier and capability summary to paste.
- A device whose last `usable` report is older than two releases drops back to `boots`.

## Order of work

1. Census (`devices.yaml`), profile defaults + capabilities + tiers, device lint.
2. Image matrix (native arm64 CI) + signed apt repository.
3. Profiles for families A and B; screenshot matrix in CI; first multi-device pre-release.
4. Halium platform backend (family D) — Qt 6 on hwcomposer, ofono, droidmedia; Debian packaging.
5. Revive family C ports upstream as testers turn up.
