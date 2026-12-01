// SPDX-License-Identifier: GPL-3.0-or-later
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QtTest>

#include "calendarstore.h"
#include "icalendar.h"

using namespace ical;

namespace {
QDateTime dt(int y, int m, int d, int h = 0, int mi = 0) { return QDateTime(QDate(y, m, d), QTime(h, mi)); }

CalEvent makeEvent(const QDateTime &start, int mins, const QString &rrule = QString())
{
    CalEvent e;
    e.uid = QStringLiteral("t@x");
    e.summary = QStringLiteral("T");
    e.start = start;
    e.end = start.addSecs(mins * 60);
    e.rule = Rule::parse(rrule);
    return e;
}

QList<QDate> days(const CalEvent &e, const QDateTime &from, const QDateTime &to)
{
    QList<QDate> out;
    for (const Occurrence &o : expand(e, from, to))
        out << o.start.date();
    return out;
}
} // namespace

class TstICalendar : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        qputenv("TESSERA_MOCK", "1");
    }

    void parseBasic()
    {
        const QByteArray src =
            "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nX-WR-CALNAME:Work\r\nX-TESSERA-COLOR:#FF9300\r\n"
            "BEGIN:VEVENT\r\nUID:a1@x\r\nDTSTART:20261130T093000\r\nDTEND:20261130T103000\r\n"
            "SUMMARY:Design\\, review\\; v2\r\nLOCATION:Room 4\r\nDESCRIPTION:Line one\\nLine two\r\n"
            "BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\nX-CUSTOM;FOO=bar:keep me\r\n"
            "END:VEVENT\r\nEND:VCALENDAR\r\n";
        const Calendar c = parse(src);
        QCOMPARE(c.name, QStringLiteral("Work"));
        QCOMPARE(c.color, QStringLiteral("#FF9300"));
        QCOMPARE(c.events.size(), 1);
        const CalEvent &e = c.events.first();
        QCOMPARE(e.uid, QStringLiteral("a1@x"));
        QCOMPARE(e.summary, QStringLiteral("Design, review; v2"));
        QCOMPARE(e.description, QStringLiteral("Line one\nLine two"));
        QCOMPARE(e.location, QStringLiteral("Room 4"));
        QCOMPARE(e.start, dt(2026, 11, 30, 9, 30));
        QCOMPARE(e.end, dt(2026, 11, 30, 10, 30));
        QCOMPARE(e.alertMinutes, 15);
        QVERIFY(!e.allDay);
        QCOMPARE(e.extra, QStringList{QStringLiteral("X-CUSTOM;FOO=bar:keep me")});
    }

    void parseFoldedAndAllDayAndDuration()
    {
        const QByteArray src =
            "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:b@x\nDTSTART;VALUE=DATE:20261225\n"
            "SUMMARY:A very long title that was folded by another client and must be joined back\n"
            "  together without losing the space\nEND:VEVENT\n"
            "BEGIN:VEVENT\nUID:c@x\nDTSTART:20261201T080000\nDURATION:PT1H30M\nSUMMARY:Dur\nEND:VEVENT\n"
            "BEGIN:VEVENT\nSUMMARY:no uid is skipped\nDTSTART:20261201T080000\nEND:VEVENT\n"
            "BEGIN:VEVENT\nUID:d@x\nSUMMARY:no start is skipped\nEND:VEVENT\nEND:VCALENDAR\n";
        const Calendar c = parse(src);
        QCOMPARE(c.events.size(), 2);
        QVERIFY(c.events.at(0).allDay);
        QCOMPARE(c.events.at(0).end, dt(2026, 12, 26));
        QVERIFY(c.events.at(0).summary.endsWith(QStringLiteral("must be joined back together without losing the space")));
        QCOMPARE(c.events.at(1).end, dt(2026, 12, 1, 9, 30));
    }

    void parseUtcConvertsToLocal()
    {
        const Calendar c = parse("BEGIN:VEVENT\nUID:u@x\nDTSTART:20261130T120000Z\nDTEND:20261130T130000Z\nEND:VEVENT\n");
        QCOMPARE(c.events.size(), 1);
        const QDateTime utc(QDate(2026, 11, 30), QTime(12, 0), QTimeZone::UTC);
        QCOMPARE(c.events.first().start.toUTC(), utc);
    }

    void parseGarbageDoesNotCrash()
    {
        QCOMPARE(parse(QByteArray()).events.size(), 0);
        QCOMPARE(parse("not a calendar at all\n\n::::\n").events.size(), 0);
        QCOMPARE(parse("BEGIN:VEVENT\nUID:x\nDTSTART:garbage\nEND:VEVENT\n").events.size(), 0);
        QCOMPARE(parse("BEGIN:VEVENT\nUID:x\nDTSTART:20260101T000000\n").events.size(), 0);  // unterminated
    }

    void roundTrip()
    {
        Calendar c;
        c.name = QStringLiteral("Mixed, up; name");
        c.color = QStringLiteral("#30C25A");
        c.visible = false;
        CalEvent e = makeEvent(dt(2026, 11, 30, 9, 30), 90, QStringLiteral("FREQ=WEEKLY;BYDAY=MO,WE;COUNT=6"));
        e.uid = QStringLiteral("rt@x");
        e.summary = QStringLiteral("Café, 日本語; \"quoted\" \\ back");
        e.location = QStringLiteral("Somewhere");
        e.description = QStringLiteral("multi\nline\nnotes ") + QString(200, QLatin1Char('x'));
        e.alertMinutes = 1440;
        e.exdates << QDate(2026, 12, 2);
        e.extra << QStringLiteral("X-FOO:bar");
        CalEvent ad;
        ad.uid = QStringLiteral("ad@x");
        ad.summary = QStringLiteral("All day");
        ad.allDay = true;
        ad.start = dt(2026, 12, 24);
        ad.end = dt(2026, 12, 26);
        c.events << e << ad;

        const QByteArray bytes = write(c);
        QVERIFY(bytes.contains("\r\n"));
        for (const QByteArray &line : bytes.split('\n'))
            QVERIFY2(line.size() <= 77, line.constData());       // 75 + CRLF
        const Calendar r = parse(bytes);
        QCOMPARE(r.name, c.name);
        QCOMPARE(r.color, c.color);
        QCOMPARE(r.visible, false);
        QCOMPARE(r.events.size(), 2);
        const CalEvent &x = r.events.at(0);
        QCOMPARE(x.summary, e.summary);
        QCOMPARE(x.description, e.description);
        QCOMPARE(x.start, e.start);
        QCOMPARE(x.end, e.end);
        QCOMPARE(x.alertMinutes, 1440);
        QCOMPARE(x.exdates, e.exdates);
        QCOMPARE(x.extra, e.extra);
        QCOMPARE(x.rule.toString(), QStringLiteral("FREQ=WEEKLY;COUNT=6;BYDAY=MO,WE"));
        QVERIFY(r.events.at(1).allDay);
        QCOMPARE(r.events.at(1).end, dt(2026, 12, 26));
        QCOMPARE(write(r).size() > 0, true);
    }

    void triggers()
    {
        QCOMPARE(parseTrigger(QStringLiteral("-PT15M")), 15);
        QCOMPARE(parseTrigger(QStringLiteral("-PT1H")), 60);
        QCOMPARE(parseTrigger(QStringLiteral("-P1D")), 1440);
        QCOMPARE(parseTrigger(QStringLiteral("PT0S")), 0);
        QCOMPARE(parseTrigger(QStringLiteral("nonsense")), -1);
        QCOMPARE(formatTrigger(90), QStringLiteral("-PT90M"));
        QCOMPARE(formatTrigger(120), QStringLiteral("-PT2H"));
        QCOMPARE(formatTrigger(2880), QStringLiteral("-P2D"));
    }

    void singleEventRange()
    {
        const CalEvent e = makeEvent(dt(2026, 11, 30, 23, 0), 120);        // crosses midnight
        QCOMPARE(days(e, dt(2026, 11, 30), dt(2026, 12, 1)).size(), 1);
        QCOMPARE(days(e, dt(2026, 12, 1), dt(2026, 12, 2)).size(), 1);      // still running on the 1st
        QCOMPARE(days(e, dt(2026, 12, 1, 1), dt(2026, 12, 2)).size(), 0);
        QCOMPARE(days(e, dt(2026, 11, 1), dt(2026, 11, 30)).size(), 0);
    }

    void dailyRule()
    {
        CalEvent e = makeEvent(dt(2026, 11, 28, 8), 30, QStringLiteral("FREQ=DAILY;INTERVAL=2;COUNT=4"));
        const QList<QDate> d = days(e, dt(2026, 1, 1), dt(2027, 1, 1));
        QCOMPARE(d, (QList<QDate>{QDate(2026, 11, 28), QDate(2026, 11, 30), QDate(2026, 12, 2), QDate(2026, 12, 4)}));
        e.rule = Rule::parse(QStringLiteral("FREQ=DAILY;UNTIL=20261201"));
        QCOMPARE(days(e, dt(2026, 1, 1), dt(2027, 1, 1)).size(), 4);      // 28, 29, 30, 1
        e.rule = Rule::parse(QStringLiteral("FREQ=DAILY"));
        QCOMPARE(days(e, dt(2026, 12, 7), dt(2026, 12, 14)).size(), 7);
    }

    void weeklyRule()
    {
        CalEvent e = makeEvent(dt(2026, 11, 30, 9), 60, QStringLiteral("FREQ=WEEKLY"));      // Monday
        QCOMPARE(days(e, dt(2026, 12, 1), dt(2026, 12, 31)),
                 (QList<QDate>{QDate(2026, 12, 7), QDate(2026, 12, 14), QDate(2026, 12, 21), QDate(2026, 12, 28)}));
        e.rule = Rule::parse(QStringLiteral("FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=5"));
        QCOMPARE(days(e, dt(2026, 1, 1), dt(2027, 1, 1)),
                 (QList<QDate>{QDate(2026, 11, 30), QDate(2026, 12, 2), QDate(2026, 12, 4), QDate(2026, 12, 7), QDate(2026, 12, 9)}));
        e.rule = Rule::parse(QStringLiteral("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO"));
        QCOMPARE(days(e, dt(2026, 12, 1), dt(2027, 1, 10)), (QList<QDate>{QDate(2026, 12, 14), QDate(2026, 12, 28)}));
        // week with BYDAY earlier than the start weekday does not produce dates before DTSTART
        CalEvent w = makeEvent(dt(2026, 12, 2, 9), 60, QStringLiteral("FREQ=WEEKLY;BYDAY=MO,WE"));
        QCOMPARE(days(w, dt(2026, 11, 1), dt(2026, 12, 10)),
                 (QList<QDate>{QDate(2026, 12, 2), QDate(2026, 12, 7), QDate(2026, 12, 9)}));
    }

    void monthlyRule()
    {
        CalEvent e = makeEvent(dt(2026, 1, 31, 9), 60, QStringLiteral("FREQ=MONTHLY"));
        // months without a 31st are skipped
        QCOMPARE(days(e, dt(2026, 1, 1), dt(2026, 6, 1)),
                 (QList<QDate>{QDate(2026, 1, 31), QDate(2026, 3, 31), QDate(2026, 5, 31)}));
        e = makeEvent(dt(2026, 11, 2, 9), 60, QStringLiteral("FREQ=MONTHLY;BYDAY=2TU"));
        e.start = dt(2026, 11, 10, 9);
        e.end = e.start.addSecs(3600);
        QCOMPARE(days(e, dt(2026, 11, 1), dt(2027, 2, 1)),
                 (QList<QDate>{QDate(2026, 11, 10), QDate(2026, 12, 8), QDate(2027, 1, 12)}));
        e.rule = Rule::parse(QStringLiteral("FREQ=MONTHLY;BYDAY=-1FR"));
        e.start = dt(2026, 11, 27, 9);
        e.end = e.start.addSecs(3600);
        QCOMPARE(days(e, dt(2026, 11, 1), dt(2027, 1, 31)), (QList<QDate>{QDate(2026, 11, 27), QDate(2026, 12, 25), QDate(2027, 1, 29)}));
        e.rule = Rule::parse(QStringLiteral("FREQ=MONTHLY;BYMONTHDAY=1,-1"));
        e.start = dt(2026, 11, 1, 9);
        e.end = e.start.addSecs(3600);
        QCOMPARE(days(e, dt(2026, 11, 1), dt(2026, 12, 15)),
                 (QList<QDate>{QDate(2026, 11, 1), QDate(2026, 11, 30), QDate(2026, 12, 1)}));
    }

    void yearlyAndLeap()
    {
        const CalEvent e = makeEvent(dt(2024, 2, 29, 9), 60, QStringLiteral("FREQ=YEARLY"));
        QCOMPARE(days(e, dt(2024, 1, 1), dt(2029, 1, 1)), (QList<QDate>{QDate(2024, 2, 29), QDate(2028, 2, 29)}));
    }

    void exdateAndCountSemantics()
    {
        CalEvent e = makeEvent(dt(2026, 11, 30, 9), 30, QStringLiteral("FREQ=DAILY;COUNT=3"));
        e.exdates << QDate(2026, 12, 1);
        // the excluded date still consumes a COUNT slot
        QCOMPARE(days(e, dt(2026, 11, 1), dt(2027, 1, 1)), (QList<QDate>{QDate(2026, 11, 30), QDate(2026, 12, 2)}));
    }

    void multiDayAllDayRecurring()
    {
        CalEvent e;
        e.uid = QStringLiteral("m@x");
        e.allDay = true;
        e.start = dt(2026, 12, 24);
        e.end = dt(2026, 12, 27);
        e.rule = Rule::parse(QStringLiteral("FREQ=YEARLY"));
        const QList<Occurrence> o = expand(e, dt(2027, 12, 25), dt(2027, 12, 26));
        QCOMPARE(o.size(), 1);
        QCOMPARE(o.first().start, dt(2027, 12, 24));
        QCOMPARE(o.first().end, dt(2027, 12, 27));
    }

    // ---------------------------------------------------------------- store

    void storePersistsAndExports()
    {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        CalendarStore s;
        s.setDataDir(tmp.path());
        s.setPersist(true);
        s.setNow(dt(2026, 11, 30, 9, 41));
        QCOMPARE(s.calendars().size(), 2);                       // defaults created
        QVERIFY(QFile::exists(tmp.filePath(QStringLiteral("personal.ics"))));

        QVariantMap m;
        m[QStringLiteral("title")] = QStringLiteral("Dentist");
        m[QStringLiteral("calendarId")] = QStringLiteral("work");
        m[QStringLiteral("start")] = dt(2026, 12, 2, 8, 15);
        m[QStringLiteral("end")] = dt(2026, 12, 2, 9);
        m[QStringLiteral("rrule")] = QStringLiteral("FREQ=WEEKLY");
        m[QStringLiteral("alert")] = 30;
        const QString uid = s.saveEvent(m);
        QVERIFY(!uid.isEmpty());

        // a second store reads it back from disk
        CalendarStore s2;
        s2.setDataDir(tmp.path());
        s2.setPersist(true);
        const QVariantMap back = s2.eventData(uid);
        QCOMPARE(back.value(QStringLiteral("title")).toString(), QStringLiteral("Dentist"));
        QCOMPARE(back.value(QStringLiteral("calendarId")).toString(), QStringLiteral("work"));
        QCOMPARE(back.value(QStringLiteral("alert")).toInt(), 30);
        QCOMPARE(back.value(QStringLiteral("rrule")).toString(), QStringLiteral("FREQ=WEEKLY"));

        // occurrences per day
        const QVariantList week = s.occurrencesFor(QDate(2026, 12, 1), 14);
        QCOMPARE(week.size(), 14);
        QCOMPARE(week.at(1).toList().size(), 1);        // Wed 2
        QCOMPARE(week.at(0).toList().size(), 0);
        QCOMPARE(week.at(8).toList().size(), 1);        // Wed 9

        // upcoming.json
        QFile f(s.upcomingPath());
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
        QCOMPARE(o.value(QStringLiteral("version")).toInt(), 1);
        const QJsonArray ev = o.value(QStringLiteral("events")).toArray();
        QCOMPARE(ev.size(), 2);                          // Dec 2 and Dec 9 are inside 14 days
        QCOMPARE(ev.at(0).toObject().value(QStringLiteral("title")).toString(), QStringLiteral("Dentist"));
        QCOMPARE(ev.at(0).toObject().value(QStringLiteral("start")).toString(), QStringLiteral("2026-12-02T08:15:00"));
        QCOMPARE(ev.at(0).toObject().value(QStringLiteral("calendar")).toString(), QStringLiteral("Work"));

        // hiding the calendar removes its events from queries and the export
        s.setCalendarVisible(QStringLiteral("work"), false);
        QCOMPARE(s.occurrencesFor(QDate(2026, 12, 1), 14).at(1).toList().size(), 0);
        QFile f2(s.upcomingPath());
        QVERIFY(f2.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(f2.readAll()).object().value(QStringLiteral("events")).toArray().size(), 0);
    }

    void storeDeleteVariants()
    {
        QTemporaryDir tmp;
        CalendarStore s;
        s.setDataDir(tmp.path());
        s.setPersist(true);
        s.setNow(dt(2026, 11, 30, 9, 41));
        QVariantMap m;
        m[QStringLiteral("title")] = QStringLiteral("Daily");
        m[QStringLiteral("calendarId")] = QStringLiteral("personal");
        m[QStringLiteral("start")] = dt(2026, 12, 1, 8);
        m[QStringLiteral("end")] = dt(2026, 12, 1, 9);
        m[QStringLiteral("rrule")] = QStringLiteral("FREQ=DAILY");
        const QString uid = s.saveEvent(m);
        auto count = [&](int d) { return s.occurrencesFor(QDate(2026, 12, d), 1).at(0).toList().size(); };
        QCOMPARE(count(3), 1);
        QVERIFY(s.deleteOccurrence(uid, QDate(2026, 12, 3)));
        QCOMPARE(count(3), 0);
        QCOMPARE(count(4), 1);
        QVERIFY(s.deleteFrom(uid, QDate(2026, 12, 6)));
        QCOMPARE(count(5), 1);
        QCOMPARE(count(6), 0);
        QCOMPARE(count(20), 0);
        QVERIFY(s.deleteEvent(uid));
        QCOMPARE(count(5), 0);
        QVERIFY(s.eventData(uid).isEmpty());
        // survives a reload
        CalendarStore s2;
        s2.setDataDir(tmp.path());
        s2.setPersist(true);
        QVERIFY(s2.eventData(uid).isEmpty());
    }

    void storeMovesBetweenCalendarsAndKeepsExtras()
    {
        QTemporaryDir tmp;
        QFile f(tmp.filePath(QStringLiteral("imported.ics")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCALENDAR\r\nX-WR-CALNAME:Imported\r\nBEGIN:VEVENT\r\nUID:imp@x\r\nDTSTART:20261203T100000\r\n"
                "SUMMARY:Foreign\r\nX-KEEP:yes\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n");
        f.close();
        CalendarStore s;
        s.setDataDir(tmp.path());
        s.setPersist(true);
        QCOMPARE(s.calendars().size(), 1);
        QVariantMap d = s.eventData(QStringLiteral("imp@x"));
        QCOMPARE(d.value(QStringLiteral("title")).toString(), QStringLiteral("Foreign"));
        const QString other = s.addCalendar(QStringLiteral("Other"), QStringLiteral("#A64BDA"));
        d[QStringLiteral("calendarId")] = other;
        d[QStringLiteral("title")] = QStringLiteral("Renamed");
        QCOMPARE(s.saveEvent(d), QStringLiteral("imp@x"));
        QCOMPARE(s.eventData(QStringLiteral("imp@x")).value(QStringLiteral("calendarId")).toString(), other);
        QFile out(tmp.filePath(other + QStringLiteral(".ics")));
        QVERIFY(out.open(QIODevice::ReadOnly));
        QVERIFY(out.readAll().contains("X-KEEP:yes"));
    }

    void repeatKeys()
    {
        QCOMPARE(CalendarStore::repeatKey(QString()), QStringLiteral("none"));
        QCOMPARE(CalendarStore::repeatKey(QStringLiteral("FREQ=WEEKLY")), QStringLiteral("weekly"));
        QCOMPARE(CalendarStore::repeatKey(QStringLiteral("FREQ=WEEKLY;INTERVAL=2")), QStringLiteral("biweekly"));
        QCOMPARE(CalendarStore::repeatKey(QStringLiteral("FREQ=WEEKLY;BYDAY=MO,WE")), QStringLiteral("custom"));
        QCOMPARE(CalendarStore::rruleForKey(QStringLiteral("monthly")), QStringLiteral("FREQ=MONTHLY"));
        QCOMPARE(CalendarStore::rruleForKey(QStringLiteral("custom"), QStringLiteral("FREQ=DAILY;COUNT=3")), QStringLiteral("FREQ=DAILY;COUNT=3"));
    }

    void endRepeatUntil()
    {
        const QString r = CalendarStore::rruleForKey(QStringLiteral("weekly"), QString(), QStringLiteral("2027-01-31"));
        QCOMPARE(r, QStringLiteral("FREQ=WEEKLY;UNTIL=20270131"));
        // the key survives an end date, and the end date can be read back
        QCOMPARE(CalendarStore::repeatKey(r), QStringLiteral("weekly"));
        QCOMPARE(CalendarStore::repeatUntil(r), QStringLiteral("2027-01-31"));
        QVERIFY(CalendarStore::repeatUntil(QStringLiteral("FREQ=DAILY")).isEmpty());
        QCOMPARE(CalendarStore::rruleForKey(QStringLiteral("biweekly"), QString(), QStringLiteral("2027-02-01")),
                 QStringLiteral("FREQ=WEEKLY;INTERVAL=2;UNTIL=20270201"));
        // the series stops on that day (inclusive)
        const CalEvent e = makeEvent(dt(2026, 12, 7, 18, 0), 60, r);
        const QList<QDate> d = days(e, dt(2027, 1, 1), dt(2027, 3, 1));
        QCOMPARE(d.size(), 4);                           // 4, 11, 18, 25 Jan; 1 Feb is past the end
        QCOMPARE(d.last(), QDate(2027, 1, 25));
    }

    void secondAlertRoundTrip()
    {
        Calendar c;
        c.name = QStringLiteral("Alerts");
        CalEvent e = makeEvent(dt(2026, 12, 3, 10, 0), 30, QString());
        e.uid = QStringLiteral("two@x");
        e.summary = QStringLiteral("Two alerts");
        e.alertMinutes = 60;
        e.alert2Minutes = 5;
        c.events << e;
        const QByteArray bytes = write(c);
        QCOMPARE(bytes.count("BEGIN:VALARM"), 2);
        const Calendar r = parse(bytes);
        QCOMPARE(r.events.at(0).alertMinutes, 60);
        QCOMPARE(r.events.at(0).alert2Minutes, 5);
        // a single alarm leaves the second one empty
        e.alert2Minutes = -1;
        c.events[0] = e;
        QCOMPARE(parse(write(c)).events.at(0).alert2Minutes, -1);
    }

    void mockSeedIsDeterministic()
    {
        CalendarStore s;                  // TESSERA_MOCK=1 from initTestCase
        QVERIFY(s.mock());
        QCOMPARE(s.now(), dt(2026, 11, 30, 9, 41));
        QCOMPARE(s.calendars().size(), 3);
        const QVariantList today = s.occurrencesFor(QDate(2026, 11, 30), 1).at(0).toList();
        QVERIFY(today.size() >= 6);
        QVERIFY(today.first().toMap().value(QStringLiteral("allDay")).toBool());      // all-day first
    }
};

QTEST_GUILESS_MAIN(TstICalendar)
#include "tst_icalendar.moc"
