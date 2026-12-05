// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// CPU cluster layout from cpufreq (Qt Core only: also compiled into tessera-faced, which pins its
// inference threads to the big cores). One cpufreq policy per cluster; a cluster is "big" when its
// cpuinfo_max_freq is above that of the slowest cluster. Phones with a single cluster (or no cpufreq)
// have no big cores: callers then leave scheduling alone.

#include <QList>
#include <QString>

struct CpuCluster
{
    QList<int> cpus;
    qint64 maxKHz = 0;
};

namespace CpuTopology {
// "0-5", "6-7", "0,2-3" -> CPU numbers (sorted, unique).
QList<int> parseCpuList(const QString &text);
QString cpuListString(const QList<int> &cpus);
// One entry per <cpufreqDir>/policy*: related_cpus (or affected_cpus) and cpuinfo_max_freq.
QList<CpuCluster> probe(const QString &cpufreqDir = QStringLiteral("/sys/devices/system/cpu/cpufreq"));
// CPUs of every cluster faster than the slowest one; empty with fewer than two speeds.
QList<int> bigCores(const QList<CpuCluster> &clusters);
} // namespace CpuTopology
