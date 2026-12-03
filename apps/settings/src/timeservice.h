// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

// The system clock and time zone. Real: systemd-timedated (org.freedesktop.timedate1) on the system
// bus. Mock: an in-memory clock that records every call (tests assert on `calls`).
class TimeBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    virtual QString timezone() const = 0;
    virtual bool ntp() const = 0;
    virtual QDateTime now() const = 0;
    virtual void setTime(const QDateTime &t) = 0;          // absolute wall-clock time
    virtual void setTimezone(const QString &ianaId) = 0;
    virtual void setNtp(bool on) = 0;
Q_SIGNALS:
    void changed();
    void failed(const QString &what);
};

std::unique_ptr<TimeBackend> makeMockTimeBackend();
std::unique_ptr<TimeBackend> makeTimedatedBackend();

// "Europe/Lisbon" -> "Lisbon"; "America/Argentina/Buenos_Aires" -> "Buenos Aires".
QString zoneCity(const QString &ianaId);
// "Europe/Lisbon" -> "Europe"; "America/Argentina/Buenos_Aires" -> "America, Argentina".
QString zoneRegion(const QString &ianaId);
// "GMT+1", "GMT-3:30", "GMT" for the offset `ianaId` has at `at`.
QString zoneOffsetText(const QString &ianaId, const QDateTime &at);

} // namespace settingsapp

class TimeService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString timezone READ timezone NOTIFY changed)
    Q_PROPERTY(QString timezoneCity READ timezoneCity NOTIFY changed)
    Q_PROPERTY(bool ntp READ ntp NOTIFY changed)
    Q_PROPERTY(QDateTime now READ now NOTIFY nowChanged)
    // The wall clock in `timezone` (not the process zone): {year, month (1..12), day, hour, minute, second}.
    Q_PROPERTY(QVariantMap clock READ clock NOTIFY nowChanged)
    Q_PROPERTY(QStringList calls READ calls NOTIFY changed)
    // How the clock was last set from the network, from tessera-time-sync's state file
    // ($TESSERA_TIME_STATE, default /run/tessera-time/state): "ntp" | "https" | "" (not yet).
    Q_PROPERTY(QString syncSource READ syncSource NOTIFY syncChanged)
    Q_PROPERTY(QDateTime lastSync READ lastSync NOTIFY syncChanged)
    // Time zone the network lookup last found (may differ from `timezone` after a manual change).
    Q_PROPERTY(QString networkZone READ networkZone NOTIFY syncChanged)

public:
    explicit TimeService(QObject *parent = nullptr);
    explicit TimeService(std::unique_ptr<settingsapp::TimeBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    QString timezone() const { return m_b->timezone(); }
    QString timezoneCity() const { return settingsapp::zoneCity(m_b->timezone()); }
    bool ntp() const { return m_b->ntp(); }
    QDateTime now() const;
    QVariantMap clock() const;
    QStringList calls() const { return m_calls; }
    QString syncSource() const { return m_syncSource; }
    QDateTime lastSync() const { return m_lastSync; }
    QString networkZone() const { return m_networkZone; }
    // Re-read the state file (every second in the real app; tests point it at a temp file).
    Q_INVOKABLE void setSyncStatePath(const QString &path);
    Q_INVOKABLE void reloadSync();

    Q_INVOKABLE void setTime(const QDateTime &t);
    // Keeps the time of day and changes the date (the calendar of the inline picker).
    Q_INVOKABLE void setDate(int year, int month, int day);
    // Keeps the date and changes the time of day (the wheels of the inline picker).
    Q_INVOKABLE void setTimeOfDay(int hour, int minute);
    Q_INVOKABLE void setTimezone(const QString &ianaId);
    Q_INVOKABLE void setNtp(bool on);
    // Every known zone whose city, region or id contains `query` (case-insensitive), sorted by city:
    // [{id, city, region, offset}]. Empty query: all zones.
    Q_INVOKABLE QVariantList zones(const QString &query) const;

Q_SIGNALS:
    void changed();
    void nowChanged();
    void syncChanged();
    void failed(const QString &what);

private:
    void init();
    std::unique_ptr<settingsapp::TimeBackend> m_b;
    QStringList m_calls;
    QTimer m_tick;
    QString m_syncPath;
    QString m_syncSource;
    QDateTime m_lastSync;
    QString m_networkZone;
};
