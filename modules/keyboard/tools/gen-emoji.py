#!/usr/bin/env python3
# Generate modules/keyboard/assets/emoji.json from the Unicode emoji-test.txt data file.
#
#   modules/keyboard/tools/gen-emoji.py path/to/emoji-test.txt > modules/keyboard/assets/emoji.json
#
# Keeps fully-qualified entries in Unicode's group order, folds "Smileys & Emotion" and
# "People & Body" into one section, drops the "Component" group and the skin-tone variants
# (they are offered by long-press instead: "tones" lists the emoji that have them).
# Only character data goes in; glyphs come from a freely licensed colour emoji font
# installed on the system (Noto Color Emoji).
import json
import sys

SECTIONS = [
    ("smileys", "Smileys & People", ["Smileys & Emotion", "People & Body"]),
    ("nature", "Animals & Nature", ["Animals & Nature"]),
    ("food", "Food & Drink", ["Food & Drink"]),
    ("activity", "Activity", ["Activities"]),
    ("travel", "Travel & Places", ["Travel & Places"]),
    ("objects", "Objects", ["Objects"]),
    ("symbols", "Symbols", ["Symbols"]),
    ("flags", "Flags", ["Flags"]),
]
TONES = {0x1F3FB, 0x1F3FC, 0x1F3FD, 0x1F3FE, 0x1F3FF}


def main(path):
    by_group = {}
    order = []
    toned_bases = set()
    group = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("# group:"):
                group = line.split(":", 1)[1].strip()
                continue
            if not line or line.startswith("#") or ";" not in line:
                continue
            cps, rest = line.split(";", 1)
            status = rest.split("#", 1)[0].strip()
            if status != "fully-qualified" or group == "Component":
                continue
            seq = [int(c, 16) for c in cps.split()]
            if any(c in TONES for c in seq):
                base = [c for c in seq if c not in TONES]
                toned_bases.add("".join(map(chr, base)))
                # Bases written with a variation selector lose it when toned.
                if len(base) >= 1:
                    toned_bases.add("".join(map(chr, base[:1] + [0xFE0F] + base[1:])))
                continue
            by_group.setdefault(group, []).append("".join(map(chr, seq)))
            if group not in order:
                order.append(group)

    sections = []
    all_emoji = set()
    for sid, name, groups in SECTIONS:
        items = []
        for g in groups:
            items.extend(by_group.get(g, []))
        all_emoji.update(items)
        sections.append({"id": sid, "name": name, "emoji": items})
    tones = sorted(e for e in toned_bases if e in all_emoji)
    json.dump({"source": "Unicode emoji-test.txt", "sections": sections, "tones": tones},
              sys.stdout, ensure_ascii=False, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: gen-emoji.py emoji-test.txt > emoji.json")
    main(sys.argv[1])
