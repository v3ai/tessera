# Device census

`devices.yaml` is the single machine-readable list of target phones. Device
profiles, image builds, CI and `docs/DEVICES.md` are generated from it. Device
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
| pmos | `{package, category: main/community/testing/archived/none, notes}`; package is null iff category is none |
| halium | `{available: bool/null, distros: [...]}`; distros only when available is true |
| tier_guess | full (modern GPU and 4 GB or more), lite (weak GPU or 1-3 GB), minimal (software rendering), unsupported |
| status | `planned` for now |
| confidence | high, medium, low (low requires notes) |
| notes, sources | free text; list of URLs or file references |

Extra rules checked: family F must be tier unsupported; family A/B entries
without a pmOS package must be confidence low.

## Adding a device

1. Look it up in pmaports (`device/*/device-*/deviceinfo`: name, screen size,
   arch, dtb). Generic SoC images (`device-qcom-msm8916`, `-msm8953`,
   `-sm7150`, ...) list boards through dtb globs and firmware packages.
2. Append an entry (copy a similar one), keep the JSON style.
3. Fill what you verified; use null plus a note for the rest.
4. Run `scripts/devices-check.py` then `scripts/devices-table.py`; commit both
   the yaml and `docs/DEVICES.md`.

## Provenance

The initial census was built on 2026-12-05 from the pmaports checkout of
2026-12-02 plus web research. pmOS categories reflect that checkout (many
older Snapdragon devices are now `archived`). Entries with `confidence: low`
need verification before an image is built.
