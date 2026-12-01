// SPDX-License-Identifier: GPL-3.0-or-later
#include "icalendar.h"

#include <QRegularExpression>
#include <QTimeZone>
#include <algorithm>

namespace ical {

namespace {

const char *kDayNames[] = {"", "MO", "TU", "WE", "TH", "FR", "SA", "SU"};

int dayFromName(const QString &s)
{
    for (int i = 1; i <= 7; ++i)
        if (s.compare(QLatin1String(kDayNames[i]), Qt::CaseInsensitive) == 0)
            return i;
    return 0;
}

QDate parseDate(const QString &s)
{
    return QDate::fromString(s.left(8), QStringLiteral("yyyyMMdd"));
}

// value: 20261130, 20261130T093000, 20261130T093000Z
bool parseDateTime(const QString &value, bool &isDate, QDateTime &out)
{
    const QString v = value.trimmed();
    isDate = false;
    if (v.size() == 8) {
        const QDate d = parseDate(v);
        isDate = true;
        out = d.isValid() ? QDateTime(d, QTime(0, 0)) : QDateTime();
        return d.isValid();
    }
    if (v.size() >= 15 && v.at(8) == QLatin1Char('T')) {
        const QDate d = parseDate(v);
        const QTime t = QTime::fromString(v.mid(9, 6), QStringLiteral("HHmmss"));
        if (!d.isValid() || !t.isValid())
            return false;
        if (v.endsWith(QLatin1Char('Z')))
            out = QDateTime(d, t, QTimeZone::UTC).toLocalTime();
        else
            out = QDateTime(d, t);
        return true;
    }
    return false;
}

QString fmtDate(const QDate &d) { return d.toString(QStringLiteral("yyyyMMdd")); }
QString fmtDateTime(const QDateTime &dt) { return dt.toString(QStringLiteral("yyyyMMdd'T'HHmmss")); }

struct Line
{
    QString name;
    QString params;
    QString value;
    QString raw;
};

Line splitLine(const QString &raw)
{
    Line l;
    l.raw = raw;
    bool quoted = false;
    int colon = -1;
    for (int i = 0; i < raw.size(); ++i) {
        const QChar c = raw.at(i);
        if (c == QLatin1Char('"'))
            quoted = !quoted;
        else if (c == QLatin1Char(':') && !quoted) {
            colon = i;
            break;
        }
    }
    if (colon < 0)
        return l;
    const QString head = raw.left(colon);
    l.value = raw.mid(colon + 1);
    const int semi = head.indexOf(QLatin1Char(';'));
    l.name = (semi < 0 ? head : head.left(semi)).toUpper();
    l.params = semi < 0 ? QString() : head.mid(semi + 1).toUpper();
    return l;
}

int daysIn(int y, int m) { return QDate(y, m, 1).daysInMonth(); }

// nth weekday (1..5 or -1 = last) of a month; invalid when it does not exist.
QDate nthWeekday(int y, int m, int dow, int n)
{
    if (n > 0) {
        QDate d(y, m, 1);
        const int shift = (dow - d.dayOfWeek() + 7) % 7;
        d = d.addDays(shift + (n - 1) * 7);
        return d.month() == m ? d : QDate();
    }
    QDate d(y, m, daysIn(y, m));
    const int shift = (d.dayOfWeek() - dow + 7) % 7;
    d = d.addDays(-shift - (-n - 1) * 7);
    return d.month() == m ? d : QDate();
}

} // namespace

// ---------------------------------------------------------------- Rule

Rule Rule::parse(const QString &value)
{
    Rule r;
    const QStringList parts = value.split(QLatin1Char(';'), Qt::SkipEmptyParts);
    for (const QString &p : parts) {
        const int eq = p.indexOf(QLatin1Char('='));
        if (eq < 0)
            continue;
        const QString k = p.left(eq).toUpper();
        const QString v = p.mid(eq + 1);
        if (k == QLatin1String("FREQ")) {
            const QString f = v.toUpper();
            r.freq = f == QLatin1String("DAILY")     ? Daily
                     : f == QLatin1String("WEEKLY")  ? Weekly
                     : f == QLatin1String("MONTHLY") ? Monthly
                     : f == QLatin1String("YEARLY")  ? Yearly
                                                     : None;
        } else if (k == QLatin1String("INTERVAL")) {
            r.interval = qMax(1, v.toInt());
        } else if (k == QLatin1String("COUNT")) {
            r.count = qMax(0, v.toInt());
        } else if (k == QLatin1String("UNTIL")) {
            r.until = parseDate(v);
            if (v.endsWith(QLatin1Char('Z'))) {
                bool isDate;
                QDateTime dt;
                if (parseDateTime(v, isDate, dt))
                    r.until = dt.date();
            }
        } else if (k == QLatin1String("BYDAY")) {
            for (const QString &tok : v.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
                static const QRegularExpression re(QStringLiteral("^([+-]?\\d{1,2})?([A-Za-z]{2})$"));
                const auto m = re.match(tok.trimmed());
                if (!m.hasMatch())
                    continue;
                const int dow = dayFromName(m.captured(2));
                if (!dow)
                    continue;
                r.byDay << dow;
                r.byDayOrdinal << (m.captured(1).isEmpty() ? 0 : m.captured(1).toInt());
            }
        } else if (k == QLatin1String("BYMONTHDAY")) {
            for (const QString &tok : v.split(QLatin1Char(','), Qt::SkipEmptyParts))
                r.byMonthDay << tok.toInt();
        }
    }
    return r;
}

QString Rule::toString() const
{
    if (freq == None)
        return {};
    static const char *names[] = {"", "DAILY", "WEEKLY", "MONTHLY", "YEARLY"};
    QString s = QStringLiteral("FREQ=") + QLatin1String(names[freq]);
    if (interval > 1)
        s += QStringLiteral(";INTERVAL=%1").arg(interval);
    if (count > 0)
        s += QStringLiteral(";COUNT=%1").arg(count);
    if (until.isValid())
        s += QStringLiteral(";UNTIL=") + fmtDate(until);
    if (!byDay.isEmpty()) {
        QStringList d;
        for (int i = 0; i < byDay.size(); ++i) {
            const int ord = i < byDayOrdinal.size() ? byDayOrdinal.at(i) : 0;
            d << (ord ? QString::number(ord) : QString()) + QLatin1String(kDayNames[byDay.at(i)]);
        }
        s += QStringLiteral(";BYDAY=") + d.join(QLatin1Char(','));
    }
    if (!byMonthDay.isEmpty()) {
        QStringList d;
        for (int v : byMonthDay)
            d << QString::number(v);
        s += QStringLiteral(";BYMONTHDAY=") + d.join(QLatin1Char(','));
    }
    return s;
}

// ---------------------------------------------------------------- text helpers

QString escapeText(const QString &s)
{
    QString o;
    o.reserve(s.size() + 8);
    for (const QChar c : s) {
        if (c == QLatin1Char('\\'))
            o += QLatin1String("\\\\");
        else if (c == QLatin1Char(';'))
            o += QLatin1String("\\;");
        else if (c == QLatin1Char(','))
            o += QLatin1String("\\,");
        else if (c == QLatin1Char('\n'))
            o += QLatin1String("\\n");
        else if (c == QLatin1Char('\r'))
            continue;
        else
            o += c;
    }
    return o;
}

QString unescapeText(const QString &s)
{
    QString o;
    o.reserve(s.size());
    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (c == QLatin1Char('\\') && i + 1 < s.size()) {
            const QChar n = s.at(++i);
            o += (n == QLatin1Char('n') || n == QLatin1Char('N')) ? QChar(QLatin1Char('\n')) : n;
        } else {
            o += c;
        }
    }
    return o;
}

QStringList unfold(const QByteArray &data)
{
    const QString text = QString::fromUtf8(data);
    QStringList out;
    const QStringList raw = text.split(QLatin1Char('\n'));
    for (QString line : raw) {
        if (line.endsWith(QLatin1Char('\r')))
            line.chop(1);
        if (!line.isEmpty() && (line.at(0) == QLatin1Char(' ') || line.at(0) == QLatin1Char('\t'))) {
            if (!out.isEmpty())
                out.last() += line.mid(1);
            continue;
        }
        if (!line.isEmpty())
            out << line;
    }
    return out;
}

QString fold(const QString &line)
{
    // Fold at 75 octets without splitting a UTF-8 sequence.
    QString out;
    QByteArray cur;
    int limit = 75;
    const QList<uint> cps = line.toUcs4();
    for (uint cp : cps) {
        const QByteArray u = QString::fromUcs4(reinterpret_cast<const char32_t *>(&cp), 1).toUtf8();
        if (cur.size() + u.size() > limit) {
            out += QString::fromUtf8(cur) + QStringLiteral("\r\n ");
            cur.clear();
            limit = 74;
        }
        cur += u;
    }
    out += QString::fromUtf8(cur);
    return out;
}

// ---------------------------------------------------------------- triggers

int parseTrigger(const QString &value)
{
    static const QRegularExpression re(
        QStringLiteral("^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$"));
    const auto m = re.match(value.trimmed().toUpper());
    if (!m.hasMatch())
        return -1;
    const qint64 secs = m.captured(2).toLongLong() * 7 * 86400 + m.captured(3).toLongLong() * 86400
        + m.captured(4).toLongLong() * 3600 + m.captured(5).toLongLong() * 60 + m.captured(6).toLongLong();
    if (m.captured(1) == QLatin1String("+") && secs > 0)
        return -1;      // after start: not representable
    return int(secs / 60);
}

QString formatTrigger(int minutes)
{
    if (minutes <= 0)
        return QStringLiteral("PT0S");
    if (minutes % 1440 == 0)
        return QStringLiteral("-P%1D").arg(minutes / 1440);
    if (minutes % 60 == 0)
        return QStringLiteral("-PT%1H").arg(minutes / 60);
    return QStringLiteral("-PT%1M").arg(minutes);
}

// ---------------------------------------------------------------- parse

namespace {

CalEvent parseEvent(const QList<Line> &lines, bool &ok)
{
    CalEvent ev;
    ok = false;
    bool haveStart = false;
    bool startIsDate = false, endIsDate = false;
    bool haveEnd = false;
    QString durationValue;
    int alarmDepth = 0;
    for (const Line &l : lines) {
        if (l.name == QLatin1String("BEGIN") && l.value.toUpper() == QLatin1String("VALARM")) {
            ++alarmDepth;
            continue;
        }
        if (l.name == QLatin1String("END") && l.value.toUpper() == QLatin1String("VALARM")) {
            --alarmDepth;
            continue;
        }
        if (alarmDepth > 0) {
            if (l.name == QLatin1String("TRIGGER") && !l.params.contains(QLatin1String("RELATED=END"))) {
                if (ev.alertMinutes < 0)
                    ev.alertMinutes = parseTrigger(l.value);
                else if (ev.alert2Minutes < 0)
                    ev.alert2Minutes = parseTrigger(l.value);
            }
            continue;
        }
        if (l.name == QLatin1String("UID"))
            ev.uid = l.value.trimmed();
        else if (l.name == QLatin1String("SUMMARY"))
            ev.summary = unescapeText(l.value);
        else if (l.name == QLatin1String("LOCATION"))
            ev.location = unescapeText(l.value);
        else if (l.name == QLatin1String("DESCRIPTION"))
            ev.description = unescapeText(l.value);
        else if (l.name == QLatin1String("DTSTART"))
            haveStart = parseDateTime(l.value, startIsDate, ev.start);
        else if (l.name == QLatin1String("DTEND"))
            haveEnd = parseDateTime(l.value, endIsDate, ev.end);
        else if (l.name == QLatin1String("DURATION"))
            durationValue = l.value;
        else if (l.name == QLatin1String("RRULE"))
            ev.rule = Rule::parse(l.value);
        else if (l.name == QLatin1String("EXDATE")) {
            for (const QString &tok : l.value.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
                bool isDate;
                QDateTime dt;
                if (parseDateTime(tok, isDate, dt))
                    ev.exdates << dt.date();
            }
        } else if (l.name == QLatin1String("DTSTAMP") || l.name == QLatin1String("LAST-MODIFIED")) {
            bool isDate;
            QDateTime dt;
            if (parseDateTime(l.value, isDate, dt))
                ev.stamp = dt.toUTC();
        } else if (l.name == QLatin1String("BEGIN") || l.name == QLatin1String("END")) {
            // boundaries of unknown nested components: ignored
        } else if (!l.name.isEmpty()) {
            ev.extra << l.raw;
        }
    }
    if (!haveStart || ev.uid.isEmpty())
        return ev;
    ev.allDay = startIsDate;
    if (haveEnd && ev.end > ev.start) {
        // keep DTEND
    } else if (!durationValue.isEmpty()) {
        const int mins = qMax(0, parseTrigger(durationValue));
        ev.end = ev.allDay ? ev.start.addDays(qMax(1, (mins + 1439) / 1440)) : ev.start.addSecs(qint64(mins) * 60);
    } else if (ev.allDay) {
        ev.end = ev.start.addDays(1);
    } else {
        ev.end = ev.start;
    }
    if (ev.allDay && ev.end <= ev.start)
        ev.end = ev.start.addDays(1);
    ok = true;
    return ev;
}

} // namespace

Calendar parse(const QByteArray &data)
{
    Calendar cal;
    const QStringList lines = unfold(data);
    bool inEvent = false;
    int nested = 0;
    QList<Line> body;
    for (const QString &raw : lines) {
        const Line l = splitLine(raw);
        if (!inEvent && l.name == QLatin1String("BEGIN") && l.value.toUpper() == QLatin1String("VEVENT")) {
            inEvent = true;
            nested = 0;
            body.clear();
            continue;
        }
        if (inEvent) {
            if (l.name == QLatin1String("END") && l.value.toUpper() == QLatin1String("VEVENT") && nested == 0) {
                inEvent = false;
                bool ok;
                const CalEvent ev = parseEvent(body, ok);
                if (ok)
                    cal.events << ev;
                continue;
            }
            if (l.name == QLatin1String("BEGIN"))
                ++nested;
            else if (l.name == QLatin1String("END"))
                --nested;
            body << l;
            continue;
        }
        if (l.name == QLatin1String("X-WR-CALNAME"))
            cal.name = unescapeText(l.value);
        else if (l.name == QLatin1String("X-TESSERA-COLOR"))
            cal.color = l.value.trimmed();
        else if (l.name == QLatin1String("X-TESSERA-HIDDEN"))
            cal.visible = l.value.trimmed() != QLatin1String("1");
    }
    return cal;
}

QByteArray write(const Calendar &cal)
{
    QStringList out;
    out << QStringLiteral("BEGIN:VCALENDAR") << QStringLiteral("VERSION:2.0")
        << QStringLiteral("PRODID:-//Tessera//Calendar 1.0//EN") << QStringLiteral("CALSCALE:GREGORIAN");
    out << fold(QStringLiteral("X-WR-CALNAME:") + escapeText(cal.name));
    if (!cal.color.isEmpty())
        out << QStringLiteral("X-TESSERA-COLOR:") + cal.color;
    if (!cal.visible)
        out << QStringLiteral("X-TESSERA-HIDDEN:1");
    for (const CalEvent &ev : cal.events) {
        out << QStringLiteral("BEGIN:VEVENT");
        out << QStringLiteral("UID:") + ev.uid;
        const QDateTime stamp = ev.stamp.isValid() ? ev.stamp : QDateTime::currentDateTimeUtc();
        out << QStringLiteral("DTSTAMP:") + fmtDateTime(stamp) + QLatin1Char('Z');
        if (ev.allDay) {
            out << QStringLiteral("DTSTART;VALUE=DATE:") + fmtDate(ev.start.date());
            out << QStringLiteral("DTEND;VALUE=DATE:") + fmtDate(ev.end.date());
        } else {
            out << QStringLiteral("DTSTART:") + fmtDateTime(ev.start);
            out << QStringLiteral("DTEND:") + fmtDateTime(ev.end);
        }
        out << fold(QStringLiteral("SUMMARY:") + escapeText(ev.summary));
        if (!ev.location.isEmpty())
            out << fold(QStringLiteral("LOCATION:") + escapeText(ev.location));
        if (!ev.description.isEmpty())
            out << fold(QStringLiteral("DESCRIPTION:") + escapeText(ev.description));
        if (ev.rule.isRecurring())
            out << QStringLiteral("RRULE:") + ev.rule.toString();
        for (const QDate &d : ev.exdates)
            out << (ev.allDay ? QStringLiteral("EXDATE;VALUE=DATE:") + fmtDate(d)
                              : QStringLiteral("EXDATE:") + fmtDateTime(QDateTime(d, ev.start.time())));
        for (const QString &x : ev.extra)
            out << fold(x);
        for (const int minutes : {ev.alertMinutes, ev.alert2Minutes}) {
            if (minutes < 0)
                continue;
            out << QStringLiteral("BEGIN:VALARM") << QStringLiteral("ACTION:DISPLAY")
                << fold(QStringLiteral("DESCRIPTION:") + escapeText(ev.summary.isEmpty() ? QStringLiteral("Event") : ev.summary))
                << QStringLiteral("TRIGGER:") + formatTrigger(minutes) << QStringLiteral("END:VALARM");
        }
        out << QStringLiteral("END:VEVENT");
    }
    out << QStringLiteral("END:VCALENDAR");
    return (out.join(QStringLiteral("\r\n")) + QStringLiteral("\r\n")).toUtf8();
}

// ---------------------------------------------------------------- expansion

namespace {

// Candidate start dates of the series in order, starting at the first occurrence.
// `visit` returns false to stop.
template<typename F>
void walkDates(const CalEvent &ev, const QDate &stopAfter, F visit)
{
    const Rule &r = ev.rule;
    const QDate s = ev.start.date();
    const int step = qMax(1, r.interval);
    int guard = 0;
    switch (r.freq) {
    case Rule::None:
        visit(s);
        return;
    case Rule::Daily:
        for (qint64 k = 0;; ++k) {
            const QDate d = s.addDays(k * step);
            if (d > stopAfter || ++guard > 400000 || !visit(d))
                return;
        }
    case Rule::Weekly: {
        QList<int> days = r.byDay;
        if (days.isEmpty())
            days << s.dayOfWeek();
        std::sort(days.begin(), days.end());
        const QDate weekStart = s.addDays(-(s.dayOfWeek() - 1));
        for (qint64 k = 0;; ++k) {
            const QDate base = weekStart.addDays(k * 7 * step);
            if (base > stopAfter || ++guard > 100000)
                return;
            for (int dow : std::as_const(days)) {
                const QDate d = base.addDays(dow - 1);
                if (d < s)
                    continue;
                if (d > stopAfter || !visit(d))
                    return;
            }
        }
    }
    case Rule::Monthly:
        for (qint64 k = 0;; ++k) {
            const qint64 idx = qint64(s.year()) * 12 + (s.month() - 1) + k * step;
            const int y = int(idx / 12), m = int(idx % 12) + 1;
            if (QDate(y, m, 1) > stopAfter || ++guard > 100000)
                return;
            QList<QDate> cand;
            if (!r.byDay.isEmpty()) {
                for (int i = 0; i < r.byDay.size(); ++i) {
                    const int ord = i < r.byDayOrdinal.size() ? r.byDayOrdinal.at(i) : 0;
                    if (ord) {
                        const QDate d = nthWeekday(y, m, r.byDay.at(i), ord);
                        if (d.isValid())
                            cand << d;
                    } else {
                        for (int n = 1; n <= 5; ++n) {
                            const QDate d = nthWeekday(y, m, r.byDay.at(i), n);
                            if (d.isValid())
                                cand << d;
                        }
                    }
                }
            } else if (!r.byMonthDay.isEmpty()) {
                for (int md : r.byMonthDay) {
                    const int day = md > 0 ? md : daysIn(y, m) + md + 1;
                    if (day >= 1 && day <= daysIn(y, m))
                        cand << QDate(y, m, day);
                }
            } else if (s.day() <= daysIn(y, m)) {
                cand << QDate(y, m, s.day());   // months without that day are skipped (RFC 5545)
            }
            std::sort(cand.begin(), cand.end());
            for (const QDate &d : std::as_const(cand)) {
                if (d < s)
                    continue;
                if (d > stopAfter || !visit(d))
                    return;
            }
        }
    case Rule::Yearly:
        for (qint64 k = 0;; ++k) {
            const int y = s.year() + int(k * step);
            if (QDate(y, 1, 1) > stopAfter || ++guard > 10000)
                return;
            if (s.month() == 2 && s.day() == 29 && !QDate::isLeapYear(y))
                continue;
            if (!visit(QDate(y, s.month(), s.day())))
                return;
        }
    }
}

} // namespace

QList<Occurrence> expand(const CalEvent &ev, const QDateTime &from, const QDateTime &to)
{
    QList<Occurrence> out;
    if (!ev.start.isValid())
        return out;
    const qint64 dur = ev.durationSecs();
    const QTime tod = ev.start.time();
    const int dayDelta = ev.allDay ? int(ev.start.date().daysTo(ev.end.date())) : 0;
    auto make = [&](const QDate &d) {
        Occurrence o;
        o.start = QDateTime(d, tod);
        o.end = ev.allDay ? QDateTime(d.addDays(dayDelta), QTime(0, 0)) : o.start.addSecs(dur);
        return o;
    };
    auto overlaps = [&](const Occurrence &o) {
        if (o.end > o.start)
            return o.start < to && o.end > from;
        return o.start >= from && o.start < to;
    };
    if (!ev.rule.isRecurring()) {
        const Occurrence o = make(ev.start.date());
        if (overlaps(o))
            out << o;
        return out;
    }
    int produced = 0;
    walkDates(ev, to.date(), [&](const QDate &d) {
        if (ev.rule.until.isValid() && d > ev.rule.until)
            return false;
        ++produced;                                  // COUNT includes excluded dates
        if (ev.rule.count > 0 && produced > ev.rule.count)
            return false;
        if (ev.exdates.contains(d))
            return true;
        const Occurrence o = make(d);
        if (overlaps(o))
            out << o;
        return true;
    });
    std::sort(out.begin(), out.end(), [](const Occurrence &a, const Occurrence &b) { return a.start < b.start; });
    return out;
}

} // namespace ical
