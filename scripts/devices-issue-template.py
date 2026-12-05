#!/usr/bin/env python3
"""Generate .github/ISSUE_TEMPLATE/device-report.yml from packaging/devices/devices.yaml.

    python3 scripts/devices-issue-template.py [--check]

The template is the form testers use to report how Vera behaves on their phone: a dropdown of every
device of the census (so a report names the phone the same way devices.yaml and the `device:<id>`
labels do), the device report that Settings > About > Device copies, and what happened.
--check exits 1 when the file on disk differs from what this script writes (ctest
devices.issue_template_in_sync).
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import devices_lib  # noqa: E402

OUT = os.path.join(devices_lib.ROOT, ".github", "ISSUE_TEMPLATE", "device-report.yml")
OTHER = "Other / not in this list"


def q(s):
    """A YAML double-quoted scalar (JSON strings are valid YAML)."""
    return json.dumps(s, ensure_ascii=False)


def options(devs):
    out = []
    for d in sorted(devs, key=lambda d: (d["name"].lower(), d["id"])):
        if d["family"] == "F":      # not feasible: nobody can run Vera there
            continue
        out.append("%s (%s)" % (d["name"], d["id"]))
    return out + [OTHER]


def render(devs):
    lines = [
        "# Generated from packaging/devices/devices.yaml by scripts/devices-issue-template.py; do not edit by hand.",
        "name: Device report",
        "description: How Vera works on your phone (tester feedback, a bug that only happens on one phone)",
        "title: \"[device] \"",
        "labels: [\"device-report\"]",
        "body:",
        "  - type: dropdown",
        "    id: device",
        "    attributes:",
        "      label: Device",
        "      description: Settings > General > About > Device shows the profile id. Pick the phone you ran Vera on.",
        "      options:",
    ]
    lines += ["        - " + q(o) for o in options(devs)]
    lines += [
        "    validations:",
        "      required: true",
        "  - type: textarea",
        "    id: report",
        "    attributes:",
        "      label: Device report",
        "      description: In Settings > General > About > Device tap \"Copy Device Report\" and paste it here.",
        "      render: text",
        "    validations:",
        "      required: true",
        "  - type: dropdown",
        "    id: result",
        "    attributes:",
        "      label: Overall",
        "      options:",
        "        - \"Does not boot\"",
        "        - \"Boots, but not usable\"",
        "        - \"Usable, with problems\"",
        "        - \"Works well\"",
        "    validations:",
        "      required: true",
        "  - type: textarea",
        "    id: what",
        "    attributes:",
        "      label: What happened",
        "      description: What works, what does not (touch, Wi-Fi, calls, camera, sensors, ...), and what you expected.",
        "    validations:",
        "      required: true",
        "  - type: textarea",
        "    id: steps",
        "    attributes:",
        "      label: Steps to reproduce",
        "      description: Optional. A log from journalctl over SSH helps.",
        "",
    ]
    return "\n".join(lines)


def main():
    text = render(devices_lib.load()["devices"])
    if "--check" in sys.argv[1:]:
        try:
            with open(OUT, encoding="utf-8") as f:
                current = f.read()
        except OSError:
            current = None
        if current != text:
            print("%s is out of date: run scripts/devices-issue-template.py" % os.path.relpath(OUT, devices_lib.ROOT))
            return 1
        return 0
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(text)
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
