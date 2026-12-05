// SPDX-License-Identifier: GPL-3.0-or-later
#include "gpuprobe.h"

#include <QDir>
#include <QFile>
#include <QSet>
#include <QStringList>

namespace {

QString slurp(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.read(4096)).trimmed();
}

// "45", "45@650", "45%" -> 45; -1 when it does not start with a number.
qint64 leadingInt(const QString &s)
{
    int n = 0;
    while (n < s.size() && s[n].isDigit())
        ++n;
    bool ok = false;
    const qint64 v = s.left(n).toLongLong(&ok);
    return ok ? v : -1;
}

// Directories that are the GPU's devfreq device.
QStringList lookupGpuDevfreqDirs(const QString &root)
{
    QStringList out;
    const QDir classDir(root + QStringLiteral("/sys/class/devfreq"));
    for (const QString &n : classDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot))
        if (n.contains(QLatin1String("gpu"), Qt::CaseInsensitive) || n.contains(QLatin1String("kgsl"), Qt::CaseInsensitive))
            out << classDir.filePath(n);
    const QDir drm(root + QStringLiteral("/sys/class/drm"));
    for (const QString &card : drm.entryList({QStringLiteral("card?")}, QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QDir df(drm.filePath(card) + QStringLiteral("/device/devfreq"));
        for (const QString &n : df.entryList(QDir::Dirs | QDir::NoDotAndDotDot))
            out << df.filePath(n);
    }
    return out;
}

} // namespace

const QStringList &GpuProbe::devfreqDirs() const
{
    // The files do not come and go while the shell runs; a missing GPU is looked for a few more times only.
    if (m_devfreq.isEmpty() && m_devfreqTries < 5) {
        ++m_devfreqTries;
        m_devfreq = lookupGpuDevfreqDirs(m_root);
    }
    return m_devfreq;
}

// fdinfo files of the DRM fds (/dev/dri/*) of this process. The fd table is listed on every call (one
// directory read) but only resolved with readlink when its size changed. A tree without an fd directory
// (tests, odd kernels) falls back to every fdinfo file.
const QStringList &GpuProbe::drmFdinfoPaths() const
{
    const QDir fdDir(m_root + QStringLiteral("/proc/self/fd"));
    const QStringList fds = fdDir.entryList(QDir::AllEntries | QDir::System | QDir::NoDotAndDotDot);
    const QString infoDir = m_root + QStringLiteral("/proc/self/fdinfo/");
    if (!fds.isEmpty() && fds.size() == m_fdCount)
        return m_drmFdinfo;
    m_drmFdinfo.clear();
    if (fds.isEmpty()) {
        m_fdCount = -1;                     // no fd table to key the cache on: list again next time
        for (const QString &n : QDir(infoDir).entryList(QDir::Files))
            m_drmFdinfo << infoDir + n;
        return m_drmFdinfo;
    }
    m_fdCount = fds.size();
    for (const QString &n : fds)
        if (QFile::symLinkTarget(fdDir.filePath(n)).startsWith(QLatin1String("/dev/dri/")))
            m_drmFdinfo << infoDir + n;
    return m_drmFdinfo;
}

int GpuProbe::clockMHz() const
{
    const qint64 kgsl = leadingInt(slurp(m_root + QStringLiteral("/sys/class/kgsl/kgsl-3d0/clock_mhz")));
    if (kgsl > 0)
        return int(kgsl);
    for (const QString &d : devfreqDirs()) {
        const qint64 hz = leadingInt(slurp(d + QStringLiteral("/cur_freq")));
        if (hz > 0)
            return int(hz / 1000000);
    }
    return -1;
}

int GpuProbe::sysfsLoad() const
{
    qint64 v = leadingInt(slurp(m_root + QStringLiteral("/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage")));
    if (v >= 0)
        return int(qBound<qint64>(0, v, qint64(100)));
    for (const QString &d : devfreqDirs())
        for (const char *f : {"/gpu_load", "/load"}) {
            v = leadingInt(slurp(d + QLatin1String(f)));
            if (v >= 0)
                return int(qBound<qint64>(0, v, qint64(100)));
        }
    return -1;
}

// Sum of the drm-engine-* busy times (msm: drm-engine-gpu) over the distinct msm DRM clients this
// process holds open.
qint64 GpuProbe::fdinfoBusyNs(bool *found) const
{
    *found = false;
    qint64 total = 0;
    QSet<QString> clients;
    for (const QString &path : drmFdinfoPaths()) {
        const QString text = slurp(path);
        if (!text.contains(QLatin1String("drm-driver:\tmsm")))
            continue;
        QString client;
        qint64 busy = -1;
        for (const QString &line : text.split(QLatin1Char('\n'))) {
            if (line.startsWith(QLatin1String("drm-client-id:")))
                client = line.mid(14).trimmed();
            else if (line.startsWith(QLatin1String("drm-engine-"))
                     && !line.startsWith(QLatin1String("drm-engine-capacity-"))) {
                // Mainline msm reports "drm-engine-gpu"; other drivers name theirs ("gfx", ...).
                const qsizetype colon = line.indexOf(QLatin1Char(':'));
                const qint64 ns = colon > 0 ? leadingInt(line.mid(colon + 1).trimmed()) : -1;
                if (ns >= 0)
                    busy = (busy < 0 ? 0 : busy) + ns;
            }
        }
        if (busy < 0 || (!client.isEmpty() && clients.contains(client)))
            continue;
        clients.insert(client);
        total += busy;
        *found = true;
    }
    return total;
}

GpuProbe::Reading GpuProbe::read(qint64 nowNs)
{
    Reading r;
    r.clockMHz = clockMHz();
    r.loadPercent = sysfsLoad();
    if (r.loadPercent < 0) {
        bool found = false;
        const qint64 busy = fdinfoBusyNs(&found);
        if (found) {
            if (m_lastBusyNs >= 0 && nowNs > m_lastNowNs && busy >= m_lastBusyNs)
                r.loadPercent = qBound(0, int((busy - m_lastBusyNs) * 100.0 / (nowNs - m_lastNowNs) + 0.5), 100);
            m_lastBusyNs = busy;
            m_lastNowNs = nowNs;
        } else {
            m_lastBusyNs = -1;
        }
    }
    return r;
}
