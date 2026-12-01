// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QJsonValue>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Time source and world-clock data for the QML side. With TESSERA_MOCK=1 (or screenshot
// mode) the time is frozen at a fixed instant and the local zone is Europe/Berlin, so
// screenshots and tests are deterministic and nothing is written to disk.
class ClockCore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(qint64 now READ now NOTIFY tick)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(QString localZone READ localZone CONSTANT)
    Q_PROPERTY(bool use24h READ use24h CONSTANT)

public:
    explicit ClockCore(QObject *parent = nullptr);

    qint64 now() const;
    bool mock() const { return m_mock; }
    QString localZone() const { return m_localZone; }
    bool use24h() const { return m_use24h; }

    // 2026-03-14 20:41:12 UTC (a Saturday): Tokyo and Sydney are already on Sunday.
    static constexpr qint64 kMockNow = 1773520872000LL;

    Q_INVOKABLE QVariantList cities() const;
    Q_INVOKABLE QVariantMap zoneInfo(const QString &zone, qint64 ms) const;
    Q_INVOKABLE qint64 nextFire(int hour, int minute, const QVariantList &days, qint64 fromMs) const;
    Q_INVOKABLE QString repeatLabel(const QVariantList &days) const;

    // Chosen world-clock cities: [{name, zone, country}]. Persisted in AppDataLocation/clock.json
    // (kept in memory in mock mode, seeded with a few cities).
    Q_INVOKABLE QVariantList loadCities();
    Q_INVOKABLE void saveCities(const QVariantList &cities);

    // Stopwatch state (see ClockLogic::normalizeStopwatch), stored next to the cities so a run
    // survives closing the app. Memory only in mock mode. `{}` clears it.
    Q_INVOKABLE QVariantMap loadStopwatch() const;
    Q_INVOKABLE void saveStopwatch(const QVariantMap &state);

signals:
    void tick();

private:
    bool m_mock = false;
    bool m_use24h = true;
    QString m_localZone;
    QVariantList m_mockCities;
    QVariantMap m_mockStopwatch;
    void writeKey(const QString &key, const QJsonValue &value);
    QTimer m_timer;
};
