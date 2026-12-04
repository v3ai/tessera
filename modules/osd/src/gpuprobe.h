// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

// Reads the GPU's clock and load from sysfs / procfs, whatever the kernel offers. `root` is "/" on a
// device; tests point it at a fake tree. Every field is -1 when nothing readable was found (mock mode,
// the host, a driver without the files).
//
//   clock  devfreq cur_freq (Hz) of the GPU: /sys/class/devfreq/<x>gpu*, <x>kgsl*, or
//          /sys/class/drm/card*/device/devfreq/*; downstream kgsl: /sys/class/kgsl/kgsl-3d0/clock_mhz
//   load   1. kgsl: gpu_busy_percentage
//          2. devfreq "gpu_load" or "load" (a leading integer)
//          3. msm DRM fdinfo of this process: drm-engine-gfx busy nanoseconds between two reads over
//             the wall time between them (/proc/self/fdinfo/*; the mainline freedreno path). Needs two
//             reads, so the first is -1. It counts the shell's own GPU work, which is the point.
class GpuProbe
{
public:
    struct Reading { int loadPercent = -1; int clockMHz = -1; };

    explicit GpuProbe(const QString &root = QStringLiteral("/")) : m_root(root) {}
    Reading read(qint64 nowNs);

private:
    int clockMHz() const;
    int sysfsLoad() const;
    qint64 fdinfoBusyNs(bool *found) const;

    QString m_root;
    qint64 m_lastBusyNs = -1;
    qint64 m_lastNowNs = 0;
};
