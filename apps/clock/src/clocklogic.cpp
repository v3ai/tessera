// SPDX-License-Identifier: GPL-3.0-or-later
#include "clocklogic.h"

#include <QDate>
#include <QDateTime>
#include <QTimeZone>
#include <QtMath>
#include <algorithm>

namespace ClockLogic {

static const City kCities[] = {
    {"Abu Dhabi", "Asia/Dubai", "United Arab Emirates"},
    {"Accra", "Africa/Accra", "Ghana"},
    {"Addis Ababa", "Africa/Addis_Ababa", "Ethiopia"},
    {"Algiers", "Africa/Algiers", "Algeria"},
    {"Amsterdam", "Europe/Amsterdam", "Netherlands"},
    {"Anchorage", "America/Anchorage", "United States"},
    {"Athens", "Europe/Athens", "Greece"},
    {"Auckland", "Pacific/Auckland", "New Zealand"},
    {"Bangkok", "Asia/Bangkok", "Thailand"},
    {"Barcelona", "Europe/Madrid", "Spain"},
    {"Beijing", "Asia/Shanghai", "China"},
    {"Berlin", "Europe/Berlin", "Germany"},
    {"Bogota", "America/Bogota", "Colombia"},
    {"Brussels", "Europe/Brussels", "Belgium"},
    {"Buenos Aires", "America/Argentina/Buenos_Aires", "Argentina"},
    {"Cairo", "Africa/Cairo", "Egypt"},
    {"Cape Town", "Africa/Johannesburg", "South Africa"},
    {"Caracas", "America/Caracas", "Venezuela"},
    {"Casablanca", "Africa/Casablanca", "Morocco"},
    {"Chicago", "America/Chicago", "United States"},
    {"Copenhagen", "Europe/Copenhagen", "Denmark"},
    {"Dallas", "America/Chicago", "United States"},
    {"Delhi", "Asia/Kolkata", "India"},
    {"Denver", "America/Denver", "United States"},
    {"Dhaka", "Asia/Dhaka", "Bangladesh"},
    {"Dubai", "Asia/Dubai", "United Arab Emirates"},
    {"Dublin", "Europe/Dublin", "Ireland"},
    {"Edinburgh", "Europe/London", "United Kingdom"},
    {"Helsinki", "Europe/Helsinki", "Finland"},
    {"Ho Chi Minh City", "Asia/Ho_Chi_Minh", "Vietnam"},
    {"Hong Kong", "Asia/Hong_Kong", "China"},
    {"Honolulu", "Pacific/Honolulu", "United States"},
    {"Istanbul", "Europe/Istanbul", "Turkey"},
    {"Jakarta", "Asia/Jakarta", "Indonesia"},
    {"Jerusalem", "Asia/Jerusalem", "Israel"},
    {"Johannesburg", "Africa/Johannesburg", "South Africa"},
    {"Kabul", "Asia/Kabul", "Afghanistan"},
    {"Karachi", "Asia/Karachi", "Pakistan"},
    {"Kathmandu", "Asia/Kathmandu", "Nepal"},
    {"Kolkata", "Asia/Kolkata", "India"},
    {"Kyiv", "Europe/Kyiv", "Ukraine"},
    {"Lagos", "Africa/Lagos", "Nigeria"},
    {"Lima", "America/Lima", "Peru"},
    {"Lisbon", "Europe/Lisbon", "Portugal"},
    {"London", "Europe/London", "United Kingdom"},
    {"Los Angeles", "America/Los_Angeles", "United States"},
    {"Madrid", "Europe/Madrid", "Spain"},
    {"Manila", "Asia/Manila", "Philippines"},
    {"Mexico City", "America/Mexico_City", "Mexico"},
    {"Miami", "America/New_York", "United States"},
    {"Montreal", "America/Toronto", "Canada"},
    {"Moscow", "Europe/Moscow", "Russia"},
    {"Mumbai", "Asia/Kolkata", "India"},
    {"Nairobi", "Africa/Nairobi", "Kenya"},
    {"New York", "America/New_York", "United States"},
    {"Oslo", "Europe/Oslo", "Norway"},
    {"Paris", "Europe/Paris", "France"},
    {"Perth", "Australia/Perth", "Australia"},
    {"Prague", "Europe/Prague", "Czechia"},
    {"Reykjavik", "Atlantic/Reykjavik", "Iceland"},
    {"Riyadh", "Asia/Riyadh", "Saudi Arabia"},
    {"Rome", "Europe/Rome", "Italy"},
    {"San Francisco", "America/Los_Angeles", "United States"},
    {"Santiago", "America/Santiago", "Chile"},
    {"Sao Paulo", "America/Sao_Paulo", "Brazil"},
    {"Seoul", "Asia/Seoul", "South Korea"},
    {"Shanghai", "Asia/Shanghai", "China"},
    {"Singapore", "Asia/Singapore", "Singapore"},
    {"Stockholm", "Europe/Stockholm", "Sweden"},
    {"Sydney", "Australia/Sydney", "Australia"},
    {"Taipei", "Asia/Taipei", "Taiwan"},
    {"Tehran", "Asia/Tehran", "Iran"},
    {"Tokyo", "Asia/Tokyo", "Japan"},
    {"Toronto", "America/Toronto", "Canada"},
    {"Vancouver", "America/Vancouver", "Canada"},
    {"Vienna", "Europe/Vienna", "Austria"},
    {"Warsaw", "Europe/Warsaw", "Poland"},
    {"Wellington", "Pacific/Auckland", "New Zealand"},
    {"Zurich", "Europe/Zurich", "Switzerland"},
};

const City *cityTable(int *count)
{
    if (count)
        *count = int(sizeof(kCities) / sizeof(kCities[0]));
    return kCities;
}

QVariantList cities()
{
    QVariantList out;
    for (const City &c : kCities)
        out.append(QVariantMap{{"name", QString::fromLatin1(c.name)},
                               {"zone", QString::fromLatin1(c.zone)},
                               {"country", QString::fromLatin1(c.country)}});
    return out;
}

static QTimeZone zoneOf(const QString &id)
{
    if (id.isEmpty())
        return QTimeZone::systemTimeZone();
    return QTimeZone(id.toUtf8());
}

QVariantMap zoneInfo(const QString &zone, qint64 ms, const QString &localZone)
{
    const QTimeZone tz = zoneOf(zone);
    const QTimeZone local = zoneOf(localZone);
    if (!tz.isValid())
        return {{"valid", false}};
    const QDateTime utc = QDateTime::fromMSecsSinceEpoch(ms, QTimeZone::UTC);
    const QDateTime t = utc.toTimeZone(tz);
    const QDateTime l = utc.toTimeZone(local);
    const int off = tz.offsetFromUtc(utc);
    const int locOff = local.offsetFromUtc(utc);
    return {
        {"valid", true},
        {"hour", t.time().hour()},
        {"minute", t.time().minute()},
        {"second", t.time().second()},
        {"msec", t.time().msec()},
        {"offsetMinutes", off / 60},
        {"deltaMinutes", (off - locOff) / 60},
        {"dayOffset", int(l.date().daysTo(t.date()))},
        {"abbreviation", tz.abbreviation(utc)},
    };
}

qint64 nextFire(int hour, int minute, const QVariantList &days, qint64 fromMs, const QString &zone)
{
    const QTimeZone tz = zoneOf(zone);
    const QDateTime from = QDateTime::fromMSecsSinceEpoch(fromMs, tz);
    QList<int> wanted;
    for (const QVariant &d : days)
        wanted.append(d.toInt());
    for (int add = 0; add < 9; ++add) {
        const QDate date = from.date().addDays(add);
        if (!wanted.isEmpty() && !wanted.contains(date.dayOfWeek()))
            continue;
        QDateTime cand(date, QTime(hour, minute), tz);
        if (!cand.isValid()) // skipped hour at a DST jump: take the next hour
            cand = QDateTime(date, QTime((hour + 1) % 24, minute), tz);
        if (cand.isValid() && cand.toMSecsSinceEpoch() > fromMs)
            return cand.toMSecsSinceEpoch();
    }
    return 0;
}

QString repeatLabel(const QVariantList &days)
{
    QList<int> d;
    for (const QVariant &v : days)
        if (!d.contains(v.toInt()))
            d.append(v.toInt());
    std::sort(d.begin(), d.end());
    if (d.isEmpty())
        return QStringLiteral("Once");
    if (d.size() == 7)
        return QStringLiteral("Every day");
    if (d == QList<int>{1, 2, 3, 4, 5})
        return QStringLiteral("Weekdays");
    if (d == QList<int>{6, 7})
        return QStringLiteral("Weekends");
    static const char *names[] = {"", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"};
    QStringList parts;
    for (int x : d)
        if (x >= 1 && x <= 7)
            parts << QLatin1String(names[x]);
    return parts.join(QStringLiteral(", "));
}

QString unitBaseName(const QString &id, const QString &kind)
{
    QString safe;
    for (const QChar c : id)
        safe += (c.isLetterOrNumber() ? c : QChar('-'));
    return QStringLiteral("tessera-clock-") + kind + QLatin1Char('-') + safe;
}

static QString calendarLine(qint64 ms, const QString &zone)
{
    const QDateTime t = QDateTime::fromMSecsSinceEpoch(ms, zoneOf(zone));
    QString cal = t.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    if (!zone.isEmpty())
        cal += QLatin1Char(' ') + zone;
    return cal;
}

QByteArray timerUnit(const QString &id, qint64 fireMs, const QString &zone, const QString &kind, int hour, int minute,
                     const QVariantList &days, const QList<qint64> &extraMs)
{
    // Every wake-up is its own OnCalendar line, so the schedule never depends on the app
    // having started successfully the time before: a repeating alarm keeps its weekdays,
    // a one-time alarm and each snooze are absolute dates.
    QStringList lines;
    static const char *names[] = {"", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"};
    QStringList dn;
    QList<int> d;
    for (const QVariant &v : days)
        if (v.toInt() >= 1 && v.toInt() <= 7 && !d.contains(v.toInt()))
            d.append(v.toInt());
    std::sort(d.begin(), d.end());
    for (int x : d)
        dn << QLatin1String(names[x]);
    if (!dn.isEmpty() && hour >= 0 && minute >= 0) {
        QString l = dn.join(QLatin1Char(',')) + QStringLiteral(" *-*-* %1:%2:00")
                        .arg(hour, 2, 10, QLatin1Char('0')).arg(minute, 2, 10, QLatin1Char('0'));
        if (!zone.isEmpty())
            l += QLatin1Char(' ') + zone;
        lines << l;
    } else if (fireMs > 0) {
        lines << calendarLine(fireMs, zone);
    }
    for (qint64 e : extraMs)
        if (e > 0)
            lines << calendarLine(e, zone);
    QString out = QStringLiteral("[Unit]\nDescription=Tessera Clock %1 %2\n\n[Timer]\n").arg(kind, id);
    for (const QString &l : std::as_const(lines))
        out += QStringLiteral("OnCalendar=") + l + QLatin1Char('\n');
    out += QStringLiteral("AccuracySec=1s\nRemainAfterElapse=no\nUnit=%1.service\n\n[Install]\nWantedBy=timers.target\n")
               .arg(unitBaseName(id, kind));
    return out.toUtf8();
}

QByteArray serviceUnit(const QString &id, const QString &exe, const QString &kind)
{
    // A user unit does not inherit the compositor's environment. The wrapper finds the session
    // runtime dir and the Wayland socket by itself, so the window can open on a locked screen.
    // `$$` and `%%` are systemd's escapes for a literal `$` and `%`.
    QString e = exe;
    e.replace(QLatin1Char('%'), QStringLiteral("%%")).replace(QLatin1Char('$'), QStringLiteral("$$"));
    const QString script =
        QStringLiteral("XDG_RUNTIME_DIR=\"$${XDG_RUNTIME_DIR:-/run/user/$$(id -u)}\"; export XDG_RUNTIME_DIR; "
                       "if [ -z \"$$WAYLAND_DISPLAY\" ]; then for s in \"$$XDG_RUNTIME_DIR\"/wayland-*; do "
                       "case \"$$s\" in *.lock) ;; *) [ -S \"$$s\" ] && WAYLAND_DISPLAY=$${s##*/} && break;; esac; done; fi; "
                       "export WAYLAND_DISPLAY QT_QPA_PLATFORM=wayland; "
                       "exec \"%1\" --%2=%3")
            .arg(e, kind, id);
    return QStringLiteral("[Unit]\nDescription=Tessera Clock %1 %2\n\n"
                          "[Service]\nType=exec\nExecStart=/bin/sh -c '%3'\n")
        .arg(kind, id, script)
        .toUtf8();
}

QVariantMap normalizeStopwatch(const QVariantMap &state, qint64 nowMs)
{
    const bool running = state.value(QStringLiteral("running")).toBool();
    qint64 startedAt = state.value(QStringLiteral("startedAt")).toLongLong();
    if (running && (startedAt <= 0 || startedAt > nowMs))
        startedAt = nowMs;
    const qint64 accumulated = qMax<qint64>(0, state.value(QStringLiteral("accumulated")).toLongLong());
    QVariantList laps;
    qint64 lastTotal = 0;
    for (const QVariant &v : state.value(QStringLiteral("laps")).toList()) {
        const QVariantMap m = v.toMap();
        const qint64 total = m.value(QStringLiteral("total")).toLongLong();
        if (total < lastTotal)
            break;                                  // out of order: keep what is consistent
        laps.append(QVariantMap{{QStringLiteral("lap"), double(total - lastTotal)}, {QStringLiteral("total"), double(total)}});
        lastTotal = total;
    }
    return {{QStringLiteral("running"), running},
            {QStringLiteral("startedAt"), double(running ? startedAt : 0)},
            {QStringLiteral("accumulated"), double(accumulated)},
            {QStringLiteral("laps"), laps},
            {QStringLiteral("lastLapTotal"), double(lastTotal)}};
}

qint64 stopwatchElapsed(const QVariantMap &state, qint64 nowMs)
{
    const QVariantMap s = normalizeStopwatch(state, nowMs);
    qint64 e = s.value(QStringLiteral("accumulated")).toLongLong();
    if (s.value(QStringLiteral("running")).toBool())
        e += nowMs - s.value(QStringLiteral("startedAt")).toLongLong();
    return e;
}

QByteArray alarmToneWav()
{
    constexpr int rate = 22050;
    // Two-tone chirp, four pulses, then a gap: ~3.2 s, loops while ringing.
    QByteArray pcm;
    auto tone = [&](double freq, double secs) {
        const int n = int(rate * secs);
        for (int i = 0; i < n; ++i) {
            const double env = qMin(1.0, qMin(i / 300.0, (n - i) / 600.0));
            const double s = 0.5 * env * (qSin(2 * M_PI * freq * i / rate) + 0.3 * qSin(4 * M_PI * freq * i / rate));
            const qint16 v = qint16(s * 20000);
            pcm.append(char(v & 0xff));
            pcm.append(char((v >> 8) & 0xff));
        }
    };
    auto gap = [&](double secs) { pcm.append(QByteArray(int(rate * secs) * 2, '\0')); };
    for (int i = 0; i < 4; ++i) {
        tone(988, 0.12);
        gap(0.05);
        tone(1318, 0.18);
        gap(0.12);
    }
    gap(1.0);
    QByteArray wav;
    auto le32 = [&](quint32 v) { for (int i = 0; i < 4; ++i) wav.append(char((v >> (8 * i)) & 0xff)); };
    auto le16 = [&](quint16 v) { for (int i = 0; i < 2; ++i) wav.append(char((v >> (8 * i)) & 0xff)); };
    wav.append("RIFF");
    le32(36 + pcm.size());
    wav.append("WAVEfmt ");
    le32(16);
    le16(1);
    le16(1);
    le32(rate);
    le32(rate * 2);
    le16(2);
    le16(16);
    wav.append("data");
    le32(pcm.size());
    wav.append(pcm);
    return wav;
}

} // namespace ClockLogic
