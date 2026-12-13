# Device census

`devices.yaml` is the single machine-readable list of target phones. Device
profiles, the image matrix, CI and `docs/DEVICES.md` are generated from it. Device
differences live in this data, never in `if (device == ...)` code.

## File format

PyYAML is installed on the authoring host but is not guaranteed in CI, and the
tooling is stdlib-only. So the file is **JSON-compatible YAML**: after the
leading `#` comment lines it is plain JSON, which is also valid YAML 1.2.
`scripts/devices_lib.py` strips the comment lines and uses `json`. Any YAML
tool can read the file; the stdlib scripts cannot read non-JSON YAML syntax,
so keep the JSON style when editing.

## Commands

    python3 scripts/devices-check.py     # validate against the schema
    python3 scripts/devices-table.py     # regenerate docs/DEVICES.md

## Schema (schema_version 1)

Top level: `{"schema_version": 1, "devices": [ ... ]}`. Every entry has exactly
these keys. Use `null` when unknown; never guess silently. Put the uncertainty
in `notes` and set `confidence`.

| key | type / values |
|---|---|
| id | lowercase slug, unique; pmOS codename when one exists |
| name, vendor | string |
| family | A pmOS own device package; B pmOS generic SoC image; C archived in pmOS; D Halium-only / no pmOS package; E mainline non-pmOS; F not feasible |
| soc, gpu | string or null |
| arch | aarch64, armv7, armhf, armv4t, x86_64 |
| gpu_driver | freedreno, panfrost, panthor/panfrost, etnaviv, lima, mali-blob, powervr-none, none, null |
| ram_mb | int (smallest variant) or null |
| panel | `{width_px, height_px, diagonal_in}`, each may be null |
| cutout | `{shape: none/notch/waterdrop/punchhole/pill/other/null, position: string or null}` |
| corner_radius_estimate | points, number or null (estimate; verify on hardware) |
| volume_keys_side | left, right, both, null |
| has_modem | bool or null |
| cameras_mainline | yes, partial, no, unknown |
| image | directory below `packaging/devices/` that builds Vera's image for the phone, or null. Only phones with an image are built (`scripts/devices-matrix.py --images`) and offered by the web installer. Vera images cover one phone for now; the others wait for their own kernel |
| kernel | directory below `packaging/kernel/` the image uses; null exactly when `image` is null |
| pmos | `{package, category: main/community/testing/archived/none, image, dt_compatible, notes}`; package is null iff category is none. This records where the phone's kernel and definitions can be found in postmarketOS's pmaports, for future ports (kernel sources, firmware, boot parameters, device-tree names). It decides nothing about what Vera builds. `package` is the pmaports device package; `image` is the pmaports device name, or null when pmaports has none usable (no package, archived, or no mainline dts). Family A: `image` is the package name without `device-`. Family B: `package` is the generic SoC package (`device-qcom-msm8916`, ...), `image` is its codename (`qcom-msm8916`), never an archived per-phone package. `dt_compatible` lists the device-tree `compatible` strings of the phone's mainline dts (most specific first); the runtime picks the profile from them on generic SoC images. Empty when unknown. For B it is mandatory whenever `image` is set and is verified against the dts in the SoC kernel tree (version in `notes`) |
| halium | `{available: bool/null, distros: [...]}`; distros only when available is true |
| tier_guess | full (modern GPU and 4 GB or more), lite (weak GPU or 1-3 GB), minimal (software rendering), unsupported |
| status | `planned` → `builds` (image produced; needs `image`) → `boots` → `usable` (tester checklist passed on the latest release) → `supported` (a named tester re-checks every release); `unsupported` keeps a phone out of the image matrix (docs/PORTING.md) |
| confidence | high, medium, low (low requires notes) |
| notes, sources | free text; list of URLs or file references |

Extra rules checked: family B must not use an archived package; family F must be tier unsupported; family A/B entries
without a pmOS package must be confidence low.

## Adding a device

1. Look it up in pmaports (`device/*/device-*/deviceinfo`: name, screen size,
   arch, dtb). Generic SoC images (`device-qcom-msm8916`, `-msm8953`,
   `-sm7150`, ...) list boards through dtb globs and firmware packages.
2. Append an entry (copy a similar one), keep the JSON style.
3. Fill what you verified; use null plus a note for the rest.
4. Run `scripts/devices-check.py` then `scripts/devices-table.py`; commit both
   the yaml and `docs/DEVICES.md`.
5. To give the phone an image, add its kernel and device directories and a
   `flash.json` entry (`docs/OS-BASE.md`, "Adding a phone"), then set `image` and
   `kernel` here.

## Provenance

The initial census was built on 2026-12-05 from the pmaports checkout of
2026-12-02 plus web research. pmOS categories reflect that checkout (many
older Snapdragon devices are now `archived`). Entries with `confidence: low`
need verification before an image is built.

## Device profiles

    python3 scripts/devices-profiles.py           # (re)generate modules/core/assets/devices/<id>.json
    python3 scripts/devices-profiles.py --check   # exit 1 if a rerun would change something (ctest)
    scripts/shots-matrix.sh [dir]                 # key screens on a representative profile set

One profile per family A/B device, estimated from `devices.yaml` (scale rule, cutout and volume-key
estimates are documented in the script header). Every generated profile has a `"generated"` list of
the fields the script owns. To hand-tune a value, edit it and delete its name from `generated`: reruns
keep it (logical size and output scale are re-derived from the effective scale). Fields unknown in
the census are omitted and filled at runtime from the auto-derived DRM/EDID profile. A profile with no
`generated` key (`fairphone-fp4.json`) is hand-written and never touched. `dt_compatible` from
`devices.yaml` becomes the profile's `compatible` list. Invariants (width 320..430 pt, cutout inside
the screen, ...) are checked by `packaging/devices/tests/profiles_test.py` (ctest `devices.profiles`).
