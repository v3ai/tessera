// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QFileSystemWatcher>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

namespace Widgets {

struct CalEvent {
    QString title;
    QString location;
    QString calendar;
    QString color;
    QDateTime start;
    QDateTime end;
    bool allDay = false;
    // recurrence (empty freq = single event)
    QString freq;
    int interval = 1;
    int count = 0;
    QDateTime until;
    QList<int> byDay; // Qt::DayOfWeek values
    QList<QDate> exdates;
};

// Parses the VEVENTs of an iCalendar text. Unknown properties are ignored.
QList<CalEvent> parseIcs(const QByteArray &data, const QString &calendarName);
// Occurrences of `ev` that overlap [from, to).
QList<CalEvent> expand(const CalEvent &ev, const QDateTime &from, const QDateTime &to);

} // namespace Widgets

// Event source for the calendar widget. Providers: "mock" (generated around
// the session date, default in TESSERA_MOCK) and "ics" (reads .ics files from
// `sources`: files or directories; default ~/.local/share/tessera/calendars
// and $TESSERA_ICS). Read only; never touches the network.
class CalendarStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString provider READ provider WRITE setProvider NOTIFY providerChanged)
    Q_PROPERTY(QStringList sources READ sources WRITE setSources NOTIFY sourcesChanged)
    // Bumped whenever the event set changes; bind to it to re-query.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(int eventCount READ eventCount NOTIFY revisionChanged)

public:
    static CalendarStore *instance();
    static CalendarStore *create(QQmlEngine *, QJSEngine *);

    QString provider() const { return m_provider; }
    void setProvider(const QString &p);
    QStringList sources() const { return m_sources; }
    void setSources(const QStringList &s);
    int revision() const { return m_revision; }
    int eventCount() const { return int(m_events.size()); }

    // Events overlapping [from, to), sorted by start (all-day first on a day):
    // [{title, location, calendar, color, start, end, allDay}]
    Q_INVOKABLE QVariantList eventsBetween(const QDateTime &from, const QDateTime &to) const;
    // Re-read the provider's data.
    Q_INVOKABLE void reload();
    // Parse iCalendar text into the store (provider "ics"); returns events found.
    Q_INVOKABLE int loadIcs(const QString &text, const QString &calendarName = QString());
    Q_INVOKABLE void clear();
    // {title, start, end, location, allDay, color}: used by tests and tools.
    Q_INVOKABLE void addEvent(const QVariantMap &event);

Q_SIGNALS:
    void providerChanged();
    void sourcesChanged();
    void revisionChanged();

private:
    explicit CalendarStore(QObject *parent = nullptr);
    void loadMock();
    void loadFiles();
    void bump();

    QString m_provider;
    QStringList m_sources;
    QList<Widgets::CalEvent> m_events;
    int m_revision = 0;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadTimer;
};
