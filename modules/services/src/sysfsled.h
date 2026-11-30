// SPDX-License-Identifier: GPL-3.0-or-later
// Helpers for sysfs class devices (/sys/class/backlight/*, /sys/class/leds/*):
// discovery, reading and writing the `brightness` attribute. Writes go through
// systemd-logind's Session.SetBrightness first (works for an unprivileged
// user) and fall back to writing the file directly.
#pragma once

#include <QString>

namespace SysfsLed {

struct Device {
    QString subsystem; // "backlight" or "leds"
    QString name;
    QString dir;
    int max = 0;
    bool valid() const { return max > 0; }
};

// Best backlight (largest range wins; "firmware" type last), or an invalid Device.
Device findBacklight();
// First LED whose name contains "flash" or "torch" (case-insensitive).
Device findTorch();

int readBrightness(const Device &d);
// Asynchronous; falls back to a direct write when logind refuses.
void writeBrightness(const Device &d, int value);

} // namespace SysfsLed
