// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDate>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include "icalendar.h"

// Calendar storage for the QML side. One .ics file per calendar in
// $XDG_DATA_HOME/tessera/calendar (calendar id = file base name). After every change the next
// 14 days are exported to upcoming.json in the same directory (format: see the README).
//
// TESSERA_MOCK=1: deterministic in-memory data, frozen clock (Monday 2026-11-30 09:41), no disk.
class CalendarStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString dataDir READ dataDir WRITE setDataDir NOTIFY dataDirChanged)
    Q_PROPERTY(bool persist READ persist WRITE setPersist NOTIFY persistChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(QVariantList calendars READ calendars NOTIFY calendarsChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(QDateTime now READ now NOTIFY nowChanged)
    Q_PROPERTY(QString upcomingPath READ upcomingPath NOTIFY dataDirChanged)

public:
    explicit CalendarStore(QObject *parent = nullptr);

    QString dataDir() const { return m_dir; }
    void setDataDir(const QString &dir);
    bool persist() const { return m_persist; }
    void setPersist(bool on);
    bool mock() const { return m_mock; }
    QVariantList calendars() const;
    int revision() const { return m_revision; }
    QDateTime now() const { return m_now; }
    QString upcomingPath() const;

    // Reads the directory (or seeds the mock data) and notifies.
    Q_INVOKABLE void load();
    // Fixes the clock (tests, screenshots); an invalid value returns to the real clock.
    Q_INVOKABLE void setNow(const QDateTime &dt);

    // One list per day of [first, first + days): occurrences overlapping that day, all-day first.
    Q_INVOKABLE QVariantList occurrencesFor(const QDate &first, int days) const;
    // Flat list in [from, to), sorted by start; recurring events expanded.
    Q_INVOKABLE QVariantList occurrencesBetween(const QDateTime &from, const QDateTime &to) const;

    Q_INVOKABLE QVariantMap eventData(const QString &uid) const;
    // title, location, notes, allDay, start, end (exclusive for all-day), calendarId, rrule, alert,
    // alert2 (second alert, -1 = none), [uid]
    Q_INVOKABLE QString saveEvent(const QVariantMap &data);
    Q_INVOKABLE bool deleteEvent(const QString &uid);
    Q_INVOKABLE bool deleteOccurrence(const QString &uid, const QDate &date);
    Q_INVOKABLE bool deleteFrom(const QString &uid, const QDate &date);     // this and all later

    Q_INVOKABLE void setCalendarVisible(const QString &id, bool visible);
    Q_INVOKABLE QString addCalendar(const QString &name, const QString &color);
    Q_INVOKABLE QVariantMap calendarData(const QString &id) const;

    // Writes upcoming.json now (also done after each change).
    Q_INVOKABLE bool exportUpcoming();

    // Plain-language labels used by the UI and tests.
    Q_INVOKABLE static QString repeatKey(const QString &rrule);              // "none"|"daily"|"weekly"|"biweekly"|"monthly"|"yearly"|"custom"
    // `until` ("yyyy-MM-dd", empty = never) ends the series on that day ("End Repeat");
    // repeatKey ignores UNTIL. Dates travel as ISO strings: no time-zone shift through JS Date.
    Q_INVOKABLE static QString rruleForKey(const QString &key, const QString &current = QString(),
                                           const QString &until = QString());
    Q_INVOKABLE static QString repeatUntil(const QString &rrule);            // "yyyy-MM-dd" or ""

Q_SIGNALS:
    void dataDirChanged();
    void persistChanged();
    void calendarsChanged();
    void revisionChanged();
    void nowChanged();

private:
    ical::Calendar *calendarFor(const QString &uid, int *index = nullptr);
    const ical::Calendar *calendarById(const QString &id) const;
    QVariantMap occurrenceMap(const ical::Calendar &cal, const ical::CalEvent &ev, const ical::Occurrence &o) const;
    void changed(const QStringList &dirtyCalendars);
    void saveCalendar(const ical::Calendar &cal);
    void seedMock();
    void ensureDefaults();
    void rewatch();
    void tickClock();

    QString m_dir;
    bool m_persist = true;
    bool m_mock = false;
    QList<ical::Calendar> m_cals;
    int m_revision = 0;
    QDateTime m_now;
    bool m_fixedNow = false;
    QFileSystemWatcher m_watcher;
    QTimer m_reload;
    QTimer m_clock;
    qint64 m_lastSelfWrite = 0;
};
