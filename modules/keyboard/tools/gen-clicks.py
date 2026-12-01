#!/usr/bin/env python3
# Generate the keyboard's three key clicks (original work): short damped noise bursts
# through a resonant filter, 48 kHz mono 16-bit WAV, under 30 ms each.
#
#   modules/keyboard/tools/gen-clicks.py modules/keyboard/assets/sounds
import math
import random
import struct
import sys
import wave

RATE = 48000


def click(path, freq, ms, decay, gain, seed):
    rnd = random.Random(seed)
    n = int(RATE * ms / 1000)
    # Two-pole resonator excited by a short noise burst.
    r = math.exp(-math.pi * 900 / RATE)
    c = 2 * r * math.cos(2 * math.pi * freq / RATE)
    y1 = y2 = 0.0
    out = []
    for i in range(n):
        t = i / RATE
        exc = rnd.uniform(-1, 1) * math.exp(-t * 2400) if i < RATE * 0.004 else 0.0
        y = exc + c * y1 - r * r * y2
        y2, y1 = y1, y
        env = math.exp(-t * decay)
        # 1 ms fade-out so the end never clicks on its own.
        tail = min(1.0, (n - i) / (RATE * 0.001))
        out.append(y * env * tail)
    peak = max(abs(v) for v in out) or 1.0
    frames = b"".join(struct.pack("<h", int(v / peak * gain * 32767)) for v in out)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames)


def main(outdir):
    click(f"{outdir}/letter.wav", 2400, 24, 260, 0.55, 1)
    click(f"{outdir}/delete.wav", 1500, 26, 220, 0.55, 2)
    click(f"{outdir}/modifier.wav", 1900, 26, 240, 0.50, 3)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: gen-clicks.py OUTDIR")
    main(sys.argv[1])
