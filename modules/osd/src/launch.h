// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QVector>
#include <QtGlobal>

// Timeline of app launches, from stamps fed by the caller (ns on one clock).
//   tap          the launch was requested (ShellState.launchSerial)
//   splash       first frame presented after the tap (the splash card zooms from there)
//   firstBuffer  the app's first buffer was committed (a mock or already running window: at the tap)
//   shown        first frame presented after that buffer
//   settled      the app's last buffer commit before it was quiet for `settleNs`
struct LaunchRecord
{
    QString app;
    bool warm = false;                          // a window of the app existed already
    qint64 splashMs = -1, firstBufferMs = -1, shownMs = -1, settledMs = -1;   // since the tap, -1 = never
    QString line() const;                       // "launch app=.. splash=.. firstBuffer=.. shown=.. settled=.."
};

class LaunchTimeline
{
public:
    explicit LaunchTimeline(qint64 settleNs = 500'000'000, qint64 timeoutNs = 10'000'000'000)
        : m_settleNs(settleNs), m_timeoutNs(timeoutNs) {}

    void tap(const QString &app, qint64 ns, bool warm);
    void mapped(const QString &app, qint64 ns);     // first buffer of a window of `app`
    void commit(const QString &app, qint64 ns);     // any later buffer
    void swapped(qint64 ns);                        // every presented frame
    void tick(qint64 ns);                           // finish what has settled or timed out
    bool active() const { return !m_open.isEmpty(); }
    bool isOpen(const QString &app) const { for (const Open &o : m_open) if (o.rec.app == app) return true; return false; }
    QVector<LaunchRecord> takeFinished();

private:
    struct Open
    {
        LaunchRecord rec;
        qint64 tapNs = 0, mappedNs = -1, lastCommitNs = -1;
    };
    QVector<Open> m_open;
    QVector<LaunchRecord> m_done;
    qint64 m_settleNs, m_timeoutNs;
};
