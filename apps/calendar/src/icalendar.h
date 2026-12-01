// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QDate>
#include <QDateTime>
#include <QList>
#include <QString>
#include <QStringList>

// Minimal iCalendar (RFC 5545) model, parser, writer and recurrence expander.
//
// Scope: VCALENDAR with VEVENT (SUMMARY, LOCATION, DESCRIPTION, DTSTART, DTEND, DURATION,
// RRULE, EXDATE, UID, VALARM/TRIGGER). Times are handled as local wall-clock time: a trailing
// "Z" is converted to local time on read, TZID parameters are accepted and treated as local.
// Everything else is preserved verbatim in CalEvent::extra and written back unchanged.
namespace ical {

struct Rule
{
    enum Freq { None, Daily, Weekly, Monthly, Yearly };
    Freq freq = None;
    int interval = 1;
    int count = 0;              // 0 = unlimited
    QDate until;                // invalid = unlimited (inclusive)
    QList<int> byDay;           // Qt::DayOfWeek 1..7 (Monday = 1)
    QList<int> byDayOrdinal;    // parallel to byDay: 0 = every, 1..5, -1 = last (monthly)
    QList<int> byMonthDay;      // 1..31, negative counts from the end of the month

    bool isRecurring() const { return freq != None; }
    static Rule parse(const QString &value);    // "FREQ=WEEKLY;BYDAY=MO,WE"
    QString toString() const;
};

struct CalEvent
{
    QString uid;
    QString summary;
    QString location;
    QString description;
    bool allDay = false;
    QDateTime start;            // local; for all-day events the date at 00:00
    QDateTime end;              // local; all-day: exclusive end date at 00:00 (as in DTEND;VALUE=DATE)
    Rule rule;
    QList<QDate> exdates;       // excluded occurrence dates
    int alertMinutes = -1;      // minutes before start; -1 = none
    int alert2Minutes = -1;     // second alert (a second VALARM); -1 = none
    QStringList extra;          // unparsed property lines (unfolded), preserved on write
    QDateTime stamp;            // DTSTAMP / LAST-MODIFIED, UTC

    qint64 durationSecs() const { return start.secsTo(end); }
};

struct Calendar
{
    QString id;                 // file base name
    QString name;
    QString color;              // "#RRGGBB"
    bool visible = true;
    QList<CalEvent> events;
};

struct Occurrence
{
    QDateTime start;
    QDateTime end;
};

// Parsing never throws; bad blocks are skipped.
Calendar parse(const QByteArray &data);
// CRLF line endings, lines folded at 75 octets.
QByteArray write(const Calendar &cal);

QString escapeText(const QString &s);
QString unescapeText(const QString &s);
QStringList unfold(const QByteArray &data);
QString fold(const QString &line);

// All occurrences that overlap [from, to) (zero-length events count when start is inside).
// Exceptions (EXDATE) are removed. Results are sorted by start.
QList<Occurrence> expand(const CalEvent &ev, const QDateTime &from, const QDateTime &to);

int parseTrigger(const QString &value);           // "-PT15M" -> 15, unparsable -> -1
QString formatTrigger(int minutesBefore);

} // namespace ical
