// SPDX-License-Identifier: GPL-3.0-or-later
#include "launch.h"

#include <utility>

QString LaunchRecord::line() const
{
    const auto f = [](qint64 v) { return v < 0 ? QStringLiteral("n/a") : QString::number(v); };
    return QStringLiteral("launch app=%1 splash=%2 firstBuffer=%3 shown=%4 settled=%5%6")
        .arg(app, f(splashMs), f(firstBufferMs), f(shownMs), f(settledMs), warm ? QStringLiteral(" warm=1") : QString());
}

void LaunchTimeline::tap(const QString &app, qint64 ns, bool warm)
{
    if (app.isEmpty())
        return;
    for (int i = 0; i < m_open.size(); ++i)         // a second tap restarts the same app's timeline
        if (m_open[i].rec.app == app)
            m_open.removeAt(i--);
    Open o;
    o.rec.app = app;
    o.rec.warm = warm;
    o.tapNs = ns;
    m_open << o;
    if (warm)
        mapped(app, ns);
}

void LaunchTimeline::mapped(const QString &app, qint64 ns)
{
    for (Open &o : m_open) {
        if (o.rec.app != app || o.mappedNs >= 0)
            continue;
        o.mappedNs = o.lastCommitNs = ns;
        o.rec.firstBufferMs = (ns - o.tapNs) / 1'000'000;
    }
}

void LaunchTimeline::commit(const QString &app, qint64 ns)
{
    for (Open &o : m_open)
        if (o.rec.app == app && o.mappedNs >= 0 && ns > o.lastCommitNs)
            o.lastCommitNs = ns;
}

void LaunchTimeline::swapped(qint64 ns)
{
    for (Open &o : m_open) {
        if (o.rec.splashMs < 0 && ns > o.tapNs)
            o.rec.splashMs = (ns - o.tapNs) / 1'000'000;
        if (o.rec.shownMs < 0 && o.mappedNs >= 0 && ns > o.mappedNs)
            o.rec.shownMs = (ns - o.tapNs) / 1'000'000;
    }
}

void LaunchTimeline::tick(qint64 ns)
{
    for (int i = 0; i < m_open.size(); ++i) {
        Open &o = m_open[i];
        const bool settled = o.mappedNs >= 0 && o.rec.shownMs >= 0 && ns - o.lastCommitNs >= m_settleNs;
        const bool timedOut = ns - o.tapNs >= m_timeoutNs;
        if (!settled && !timedOut)
            continue;
        if (o.mappedNs >= 0)
            o.rec.settledMs = (o.lastCommitNs - o.tapNs) / 1'000'000;
        m_done << o.rec;
        m_open.removeAt(i--);
    }
}

QVector<LaunchRecord> LaunchTimeline::takeFinished()
{
    return std::exchange(m_done, {});
}
