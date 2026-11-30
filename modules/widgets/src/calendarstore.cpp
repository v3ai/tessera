// SPDX-License-Identifier: GPL-3.0-or-later
#include "calendarstore.h"

#include "registry.h"
#include "session.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QRegularExpression>
#include <QTimeZone>
#include <algorithm>

namespace Widgets {

static QString unescapeText(const QString &s)
{
    QString out;
    for (int i = 0; i < s.size(); ++i) {
        if (s[i] == u'\\' && i + 1 < s.size()) {
            const QChar n = s[++i];
            out += (n == u'n' || n == u'N') ? QChar(u'\n') : n;
        } else {
            out += s[i];
        }
    }
    return out;
}

static QDateTime parseIcsDate(const QString &value, const QString &tzid, bool *allDay)
{
    if (allDay)
        *allDay = false;
    const QString v = value.trimmed();
    if (v.size() == 8) {
        if (allDay)
            *allDay = true;
        return QDateTime(QDate::fromString(v, QStringLiteral("yyyyMMdd")), QTime(0, 0));
    }
    const bool utc = v.endsWith(u'Z');
    const QDateTime dt = QDateTime::fromString(utc ? v.left(v.size() - 1) : v, QStringLiteral("yyyyMMdd'T'HHmmss"));
    if (!dt.isValid())
        return {};
    if (utc)
        return QDateTime(dt.date(), dt.time(), QTimeZone::UTC).toLocalTime();
    if (!tzid.isEmpty()) {
        const QTimeZone tz(tzid.toUtf8());
        if (tz.isValid())
            return QDateTime(dt.date(), dt.time(), tz).toLocalTime();
    }
    return QDateTime(dt.date(), dt.time()); // floating = local
}

static qint64 parseDurationSecs(const QString &d)
{
    static const QRegularExpression re(QStringLiteral("^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$"));
    const auto m = re.match(d.trimmed());
    if (!m.hasMatch())
        return 0;
    const qint64 s = m.captured(2).toLongLong() * 7 * 86400 + m.captured(3).toLongLong() * 86400 + m.captured(4).toLongLong() * 3600
        + m.captured(5).toLongLong() * 60 + m.captured(6).toLongLong();
    return m.captured(1) == QLatin1String("-") ? -s : s;
}

static int dayFromIcs(const QString &d)
{
    static const QStringList names{QStringLiteral("MO"), QStringLiteral("TU"), QStringLiteral("WE"), QStringLiteral("TH"),
                                   QStringLiteral("FR"), QStringLiteral("SA"), QStringLiteral("SU")};
    const int i = int(names.indexOf(d.right(2).toUpper()));
    return i < 0 ? 0 : i + 1;
}

QList<CalEvent> parseIcs(const QByteArray &data, const QString &calendarName)
{
    // Unfold continuation lines.
    QString text = QString::fromUtf8(data);
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QRegularExpression(QStringLiteral("\n[ \t]")), QString());
    QList<CalEvent> out;
    bool inEvent = false;
    CalEvent ev;
    QString durationText;
    bool haveEnd = false;
    const QStringList lines = text.split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(QLatin1String("BEGIN:VEVENT"))) {
            inEvent = true;
            ev = CalEvent();
            ev.calendar = calendarName;
            durationText.clear();
            haveEnd = false;
            continue;
        }
        if (line.startsWith(QLatin1String("END:VEVENT"))) {
            if (inEvent && ev.start.isValid()) {
                if (!haveEnd) {
                    if (!durationText.isEmpty())
                        ev.end = ev.start.addSecs(parseDurationSecs(durationText));
                    else
                        ev.end = ev.allDay ? ev.start.addDays(1) : ev.start;
                }
                out.append(ev);
            }
            inEvent = false;
            continue;
        }
        if (!inEvent)
            continue;
        const int colon = int(line.indexOf(u':'));
        if (colon < 0)
            continue;
        const QStringList head = line.left(colon).split(u';');
        const QString name = head.value(0).toUpper();
        const QString value = line.mid(colon + 1);
        QString tzid;
        for (int i = 1; i < head.size(); ++i)
            if (head[i].startsWith(QLatin1String("TZID="), Qt::CaseInsensitive))
                tzid = head[i].mid(5);
        if (name == QLatin1String("SUMMARY")) {
            ev.title = unescapeText(value);
        } else if (name == QLatin1String("LOCATION")) {
            ev.location = unescapeText(value);
        } else if (name == QLatin1String("DTSTART")) {
            ev.start = parseIcsDate(value, tzid, &ev.allDay);
        } else if (name == QLatin1String("DTEND")) {
            bool ad = false;
            ev.end = parseIcsDate(value, tzid, &ad);
            haveEnd = ev.end.isValid();
        } else if (name == QLatin1String("DURATION")) {
            durationText = value;
        } else if (name == QLatin1String("EXDATE")) {
            const QStringList parts = value.split(u',');
            for (const QString &p : parts)
                ev.exdates.append(parseIcsDate(p, tzid, nullptr).date());
        } else if (name == QLatin1String("RRULE")) {
            const QStringList rules = value.split(u';');
            for (const QString &part : rules) {
                const int eq = int(part.indexOf(u'='));
                const QString k = part.left(eq).toUpper(), v = part.mid(eq + 1);
                if (k == QLatin1String("FREQ")) {
                    ev.freq = v.toUpper();
                } else if (k == QLatin1String("INTERVAL")) {
                    ev.interval = qMax(1, v.toInt());
                } else if (k == QLatin1String("COUNT")) {
                    ev.count = v.toInt();
                } else if (k == QLatin1String("UNTIL")) {
                    ev.until = parseIcsDate(v, tzid, nullptr);
                } else if (k == QLatin1String("BYDAY")) {
                    const QStringList days = v.split(u',');
                    for (const QString &d : days)
                        ev.byDay.append(dayFromIcs(d));
                }
            }
        }
    }
    return out;
}

static bool occursOn(const CalEvent &ev, const QDate &d)
{
    const QDate s = ev.start.date();
    if (d < s)
        return false;
    if (ev.freq == QLatin1String("DAILY"))
        return s.daysTo(d) % ev.interval == 0;
    if (ev.freq == QLatin1String("WEEKLY")) {
        const QDate ws = s.addDays(-(s.dayOfWeek() - 1));
        const QDate wd = d.addDays(-(d.dayOfWeek() - 1));
        if ((ws.daysTo(wd) / 7) % ev.interval != 0)
            return false;
        return ev.byDay.isEmpty() ? d.dayOfWeek() == s.dayOfWeek() : ev.byDay.contains(d.dayOfWeek());
    }
    if (ev.freq == QLatin1String("MONTHLY")) {
        const int months = (d.year() - s.year()) * 12 + d.month() - s.month();
        return months % ev.interval == 0 && d.day() == s.day();
    }
    if (ev.freq == QLatin1String("YEARLY"))
        return (d.year() - s.year()) % ev.interval == 0 && d.month() == s.month() && d.day() == s.day();
    return false;
}

QList<CalEvent> expand(const CalEvent &ev, const QDateTime &from, const QDateTime &to)
{
    QList<CalEvent> out;
    if (!ev.start.isValid())
        return out;
    const qint64 len = ev.start.secsTo(ev.end);
    auto overlaps = [&](const QDateTime &s) { return (s.addSecs(len) > from && s < to) || (len == 0 && s >= from && s < to); };
    if (ev.freq.isEmpty()) {
        if (overlaps(ev.start))
            out.append(ev);
        return out;
    }
    int n = 0;
    const QDate first = ev.start.date();
    for (QDate d = first; d <= to.date() && first.daysTo(d) < 366 * 30; d = d.addDays(1)) {
        if (!occursOn(ev, d))
            continue;
        if (ev.count > 0 && ++n > ev.count)
            break;
        const QDateTime s(d, ev.start.time());
        if (ev.until.isValid() && s > ev.until)
            break;
        if (ev.exdates.contains(d))
            continue;
        if (overlaps(s)) {
            CalEvent o = ev;
            o.start = s;
            o.end = s.addSecs(len);
            o.freq.clear();
            out.append(o);
        }
    }
    return out;
}

} // namespace Widgets

using Widgets::CalEvent;

CalendarStore *CalendarStore::instance()
{
    static CalendarStore *s = new CalendarStore;
    return s;
}

CalendarStore *CalendarStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

CalendarStore::CalendarStore(QObject *parent)
    : QObject(parent)
{
    Registry::instance()->registerObject(QStringLiteral("CalendarStore"), this);
    const bool mock = Session::instance()->mock();
    m_provider = mock ? QStringLiteral("mock") : QStringLiteral("ics");
    if (!mock) {
        m_sources << Session::instance()->dataDir() + QStringLiteral("/calendars");
        const QString env = qEnvironmentVariable("TESSERA_ICS");
        if (!env.isEmpty())
            m_sources << env.split(u':', Qt::SkipEmptyParts);
    }
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &CalendarStore::reload);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &CalendarStore::reload);
    m_reloadTimer.setInterval(10 * 60 * 1000);
    connect(&m_reloadTimer, &QTimer::timeout, this, &CalendarStore::reload);
    reload();
}

void CalendarStore::setProvider(const QString &p)
{
    if (p == m_provider || (p != QLatin1String("mock") && p != QLatin1String("ics")))
        return;
    m_provider = p;
    Q_EMIT providerChanged();
    reload();
}

void CalendarStore::setSources(const QStringList &s)
{
    if (s == m_sources)
        return;
    m_sources = s;
    Q_EMIT sourcesChanged();
    reload();
}

void CalendarStore::bump()
{
    ++m_revision;
    Q_EMIT revisionChanged();
}

void CalendarStore::reload()
{
    m_events.clear();
    if (m_provider == QLatin1String("mock")) {
        m_reloadTimer.stop();
        loadMock();
    } else {
        loadFiles();
        m_reloadTimer.start();
    }
    bump();
}

void CalendarStore::clear()
{
    m_events.clear();
    bump();
}

void CalendarStore::loadMock()
{
    const QString fake = Session::instance()->fakeTime();
    const QDate base = fake.isEmpty() ? QDate::currentDate() : QDateTime::fromString(fake, Qt::ISODate).date();
    auto add = [&](int day, int h, int m, int mins, const char *title, const char *loc, const char *cal, const char *color,
                   bool allDay = false) {
        CalEvent e;
        e.title = QString::fromUtf8(title);
        e.location = QString::fromUtf8(loc);
        e.calendar = QString::fromUtf8(cal);
        e.color = QString::fromUtf8(color);
        e.allDay = allDay;
        e.start = QDateTime(base.addDays(day), allDay ? QTime(0, 0) : QTime(h, m));
        e.end = allDay ? e.start.addDays(1) : e.start.addSecs(mins * 60);
        m_events.append(e);
    };
    add(0, 9, 0, 30, "Team standup", "Room 2", "Work", "blue");
    add(0, 12, 30, 60, "Lunch with Maya", "Cafe Lumen", "Personal", "green");
    add(0, 15, 0, 60, "Design review", "Studio", "Work", "blue");
    add(0, 18, 30, 90, "Climbing", "The Boulder Hall", "Personal", "orange");
    add(1, 0, 0, 0, "Priya's birthday", "", "Birthdays", "pink", true);
    add(1, 10, 0, 45, "Dentist", "Clinic on Main", "Personal", "green");
    add(1, 14, 0, 60, "Sprint planning", "Room 2", "Work", "blue");
    add(2, 11, 0, 30, "Call the landlord", "", "Personal", "green");
    add(3, 19, 0, 120, "Concert", "Harbour Hall", "Personal", "purple");
    add(5, 9, 30, 60, "Quarterly review", "Room 1", "Work", "blue");
}

void CalendarStore::loadFiles()
{
    QStringList watchDirs, watchFiles;
    for (const QString &src : std::as_const(m_sources)) {
        const QFileInfo fi(src);
        QStringList files;
        if (fi.isDir()) {
            watchDirs << src;
            const auto entries = QDir(src).entryInfoList({QStringLiteral("*.ics")}, QDir::Files | QDir::Readable);
            for (const auto &e : entries)
                files << e.absoluteFilePath();
        } else if (fi.isFile()) {
            files << src;
        }
        for (const QString &f : std::as_const(files)) {
            QFile file(f);
            if (!file.open(QIODevice::ReadOnly))
                continue;
            watchFiles << f;
            m_events += Widgets::parseIcs(file.readAll(), QFileInfo(f).completeBaseName());
        }
    }
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    // Directories that do not exist yet cannot be watched; the timer picks them up.
    if (!watchDirs.isEmpty())
        m_watcher.addPaths(watchDirs);
    if (!watchFiles.isEmpty())
        m_watcher.addPaths(watchFiles);
}

int CalendarStore::loadIcs(const QString &text, const QString &calendarName)
{
    const auto evs = Widgets::parseIcs(text.toUtf8(), calendarName);
    m_events += evs;
    bump();
    return int(evs.size());
}

void CalendarStore::addEvent(const QVariantMap &m)
{
    CalEvent e;
    e.title = m.value(QStringLiteral("title")).toString();
    e.location = m.value(QStringLiteral("location")).toString();
    e.color = m.value(QStringLiteral("color")).toString();
    e.calendar = m.value(QStringLiteral("calendar")).toString();
    e.allDay = m.value(QStringLiteral("allDay")).toBool();
    e.start = m.value(QStringLiteral("start")).toDateTime();
    e.end = m.value(QStringLiteral("end")).toDateTime();
    if (!e.start.isValid())
        return;
    if (!e.end.isValid())
        e.end = e.start;
    m_events.append(e);
    bump();
}

QVariantList CalendarStore::eventsBetween(const QDateTime &from, const QDateTime &to) const
{
    QList<CalEvent> all;
    for (const CalEvent &e : m_events)
        all += Widgets::expand(e, from, to);
    std::stable_sort(all.begin(), all.end(), [](const CalEvent &a, const CalEvent &b) {
        if (a.start.date() == b.start.date() && a.allDay != b.allDay)
            return a.allDay;
        return a.start < b.start;
    });
    QVariantList out;
    for (const CalEvent &e : std::as_const(all)) {
        out.append(QVariantMap{{QStringLiteral("title"), e.title}, {QStringLiteral("location"), e.location},
                               {QStringLiteral("calendar"), e.calendar}, {QStringLiteral("color"), e.color},
                               {QStringLiteral("start"), e.start}, {QStringLiteral("end"), e.end},
                               {QStringLiteral("allDay"), e.allDay}});
    }
    return out;
}
