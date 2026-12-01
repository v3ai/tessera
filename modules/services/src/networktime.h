// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDateTime>
#include <QElapsedTimer>
#include <QObject>
#include <QSet>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QQmlEngine;
class QJSEngine;
class QDBusServiceWatcher;

// Cellular network time (device bug P2): on the FP4 the RTC reads 1970 and there may be no data
// connection at boot, so NTP cannot help. Like other phones, Tessera takes the time the mobile
// network announces (ModemManager org.freedesktop.ModemManager1.Modem.Time: GetNetworkTime and the
// NetworkTimeChanged signal) and, when timedated reports NTPSynchronized false, sets the system
// clock through org.freedesktop.timedate1 SetTime.
//
//  - never while NTP is synchronized ("ntp"), never for less than kMinOffsetMs ("inSync")
//  - timedated refuses SetTime while automatic sync is on (AutomaticTimeSyncEnabled): NTP is then
//    switched off, the time set, and NTP switched back on, so timesyncd still corrects it later
//  - needs polkit: org.freedesktop.timedate1.set-time and .set-ntp for the active local session
//    (packaging rule, see README "Network time"); a refusal is logged once ("denied")
//  - backend "mock" (TESSERA_MOCK): nothing touches the system; simulateNetworkTime() runs the
//    decision and reports what would have happened
//
// Created by Telephony outside mock mode. Registered in Registry as "NetworkTime".
class NetworkTime : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)                    // "mock" | "modem" | "none"
    Q_PROPERTY(QDateTime networkTime READ networkTime NOTIFY changed)    // last time the network announced
    // "" (nothing yet) | "set" | "inSync" | "ntp" | "denied" | "error" | "invalid"
    Q_PROPERTY(QString lastResult READ lastResult NOTIFY changed)
    Q_PROPERTY(double lastOffsetSeconds READ lastOffsetSeconds NOTIFY changed) // network - system clock

public:
    static constexpr qint64 kMinOffsetMs = 10000;

    static NetworkTime *instance();
    static NetworkTime *create(QQmlEngine *, QJSEngine *);
    // Real backend on `system` (tests: a private bus with fake ModemManager and timedated).
    explicit NetworkTime(const QDBusConnection &system, QObject *parent = nullptr);

    QString backend() const { return m_backend; }
    QDateTime networkTime() const { return m_networkTime; }
    QString lastResult() const { return m_lastResult; }
    double lastOffsetSeconds() const { return m_lastOffsetMs / 1000.0; }

    // ModemManager's time string ("2026-12-01T10:23:45+01:00", sometimes without seconds or zone).
    static QDateTime parse(const QString &s);
    // "set" | "inSync" | "ntp" for a network time `offsetMs` away from the system clock.
    static QString decide(bool ntpSynchronized, qint64 offsetMs);

    // Mock: as if the network announced `iso`; ntpSynchronized as timedated would report it.
    Q_INVOKABLE QString simulateNetworkTime(const QString &iso, bool ntpSynchronized = false);
    // Ask the modems again (also done when ModemManager or a Time interface appears).
    Q_INVOKABLE void refresh();

Q_SIGNALS:
    void changed();
    // The system clock was set to (about) this time.
    void timeSet(const QDateTime &utc);

private Q_SLOTS:
    void onNetworkTimeChanged(const QDBusMessage &msg);
    void onInterfacesAdded(const QDBusMessage &msg);

private:
    void start();
    void queryModem(const QString &path);
    void apply(const QDateTime &net);
    void setTime(bool ntpWasOn);
    void finish(const QString &result);
    void callTimedate(const QString &method, const QVariantList &args,
                      std::function<void(const QDBusMessage &)> done);

    QString m_backend;
    QDBusConnection m_bus = QDBusConnection(QString());
    QDBusServiceWatcher *m_watcher = nullptr;
    QSet<QString> m_modems;
    QDateTime m_networkTime;
    QElapsedTimer m_receivedAt;
    QString m_lastResult;
    qint64 m_lastOffsetMs = 0;
    bool m_busy = false;
    bool m_deniedLogged = false;
};
