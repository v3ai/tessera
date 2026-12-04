// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>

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
// Reads small files and /proc, so it blocks: PerfStats runs it on a worker thread, never the GUI thread.
// The directories and the DRM fds are looked up once and cached (the fd table is only resolved again when
// its size changes), so a sample is a handful of small reads: on the FP4 the shell holds ~80 fds of which 4
// are DRM, and reading every fdinfo made the kernel walk every GEM object of the client, ~15 ms.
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

    const QStringList &devfreqDirs() const;
    const QStringList &drmFdinfoPaths() const;

    QString m_root;
    mutable QStringList m_devfreq;          // cached lookup; retried a few times while empty
    mutable int m_devfreqTries = 0;
    mutable QStringList m_drmFdinfo;        // fdinfo files of this process's DRM fds
    mutable int m_fdCount = -1;             // entries in /proc/self/fd when m_drmFdinfo was built
    qint64 m_lastBusyNs = -1;
    qint64 m_lastNowNs = 0;
};
