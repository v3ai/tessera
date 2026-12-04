// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>

class QSocketNotifier;

// UnixSignals — SIGTERM / SIGINT / SIGHUP as Qt signals, through a self-pipe: the handler only
// write()s the signal number, a QSocketNotifier reads it on the GUI thread. systemd stops the
// session with SIGTERM (poweroff, reboot, logout): quitting the event loop lets aboutToQuit run
// (settings, notifications and snapshots flush) instead of dying with deferred writes pending.
class UnixSignals : public QObject
{
    Q_OBJECT
public:
    // Installs handlers for `sigs` (the object is created once per process).
    static UnixSignals *install(const QList<int> &sigs);
    // The usual: SIGTERM, SIGINT and SIGHUP end the application normally (QCoreApplication::quit).
    static UnixSignals *quitOnTermination();

Q_SIGNALS:
    void received(int signal);

private:
    explicit UnixSignals(QObject *parent = nullptr);
    void onReadable();

    QSocketNotifier *m_notifier = nullptr;
};
