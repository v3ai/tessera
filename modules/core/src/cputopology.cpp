// SPDX-License-Identifier: GPL-3.0-or-later
#include "cputopology.h"

#include <QDir>
#include <QFile>

#include <algorithm>

namespace CpuTopology {

QList<int> parseCpuList(const QString &text)
{
    QList<int> out;
    const QStringList parts = text.trimmed().split(QLatin1Char(','), Qt::SkipEmptyParts);
    for (const QString &part : parts) {
        const QStringList range = part.trimmed().split(QLatin1Char('-'));
        bool ok1 = false, ok2 = true;
        const int a = range.value(0).toInt(&ok1);
        const int b = range.size() > 1 ? range.value(1).toInt(&ok2) : a;
        if (!ok1 || !ok2 || a < 0 || b < a || b - a > 4096)
            continue;
        for (int i = a; i <= b; ++i)
            out << i;
    }
    std::sort(out.begin(), out.end());
    out.erase(std::unique(out.begin(), out.end()), out.end());
    return out;
}

QString cpuListString(const QList<int> &cpus)
{
    QStringList parts;
    for (qsizetype i = 0; i < cpus.size();) {
        qsizetype j = i;
        while (j + 1 < cpus.size() && cpus[j + 1] == cpus[j] + 1)
            ++j;
        parts << (i == j ? QString::number(cpus[i]) : QStringLiteral("%1-%2").arg(cpus[i]).arg(cpus[j]));
        i = j + 1;
    }
    return parts.join(QLatin1Char(','));
}

static QString readTrimmed(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromLatin1(f.readAll()).trimmed() : QString();
}

QList<CpuCluster> probe(const QString &cpufreqDir)
{
    QList<CpuCluster> out;
    const QDir dir(cpufreqDir);
    const QStringList policies = dir.entryList({QStringLiteral("policy*")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &p : policies) {
        CpuCluster c;
        QString cpus = readTrimmed(dir.filePath(p + QStringLiteral("/related_cpus")));
        if (cpus.isEmpty())
            cpus = readTrimmed(dir.filePath(p + QStringLiteral("/affected_cpus")));
        // related_cpus is space separated ("6 7"); our parser takes commas and ranges.
        c.cpus = parseCpuList(cpus.replace(QLatin1Char(' '), QLatin1Char(',')));
        c.maxKHz = readTrimmed(dir.filePath(p + QStringLiteral("/cpuinfo_max_freq"))).toLongLong();
        if (!c.cpus.isEmpty())
            out << c;
    }
    std::sort(out.begin(), out.end(), [](const CpuCluster &a, const CpuCluster &b) { return a.cpus.first() < b.cpus.first(); });
    return out;
}

QList<int> bigCores(const QList<CpuCluster> &clusters)
{
    qint64 slowest = 0;
    bool twoSpeeds = false;
    for (const CpuCluster &c : clusters) {
        if (c.maxKHz <= 0)
            continue;
        if (slowest > 0 && c.maxKHz != slowest)
            twoSpeeds = true;
        if (slowest == 0 || c.maxKHz < slowest)
            slowest = c.maxKHz;
    }
    QList<int> out;
    if (!twoSpeeds)
        return out;
    for (const CpuCluster &c : clusters)
        if (c.maxKHz > slowest)
            out << c.cpus;
    std::sort(out.begin(), out.end());
    return out;
}

} // namespace CpuTopology
