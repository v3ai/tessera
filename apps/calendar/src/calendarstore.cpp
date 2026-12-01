// SPDX-License-Identifier: GPL-3.0-or-later
#include "calendarstore.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

namespace {

QString defaultDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera/calendar");
}

QString slug(const QString &name)
{
    QString s;
    for (const QChar c : name.toLower())
        s += c.isLetterOrNumber() ? c : QChar(QLatin1Char('-'));
    s = s.simplified();
    while (s.contains(QStringLiteral("--")))
        s.replace(QStringLiteral("--"), QStringLiteral("-"));
    return s.isEmpty() ? QStringLiteral("calendar") : s;
}

QVariantMap calMap(const ical::Calendar &c)
{
    return {{QStringLiteral("id"), c.id}, {QStringLiteral("name"), c.name},
            {QStringLiteral("color"), c.color}, {QStringLiteral("visible"), c.visible}};
}

const char *kBlue = "#2F7BF6";
const char *kOrange = "#FF9300";
const char *kGreen = "#30C25A";

} // namespace

CalendarStore::CalendarStore(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariableIntValue("TESSERA_MOCK") != 0;
    m_persist = !m_mock;
    m_dir = defaultDir();
    m_now = QDateTime::currentDateTime();
    if (m_mock) {
        m_now = QDateTime(QDate(2026, 11, 30), QTime(9, 41));
        m_fixedNow = true;
    }
    m_reload.setSingleShot(true);
    m_reload.setInterval(300);
    connect(&m_reload, &QTimer::timeout, this, &CalendarStore::load);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        if (QDateTime::currentMSecsSinceEpoch() - m_lastSelfWrite > 800)
            m_reload.start();
        rewatch();
    });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        if (QDateTime::currentMSecsSinceEpoch() - m_lastSelfWrite > 800)
            m_reload.start();
        rewatch();
    });
    m_clock.setInterval(30 * 1000);
    connect(&m_clock, &QTimer::timeout, this, &CalendarStore::tickClock);
    if (!m_mock)
        m_clock.start();
    load();
}

void CalendarStore::tickClock()
{
    if (m_fixedNow)
        return;
    const QDateTime n = QDateTime::currentDateTime();
    if (n.time().minute() != m_now.time().minute() || n.date() != m_now.date()) {
        m_now = n;
        Q_EMIT nowChanged();
    }
}

void CalendarStore::setNow(const QDateTime &dt)
{
    m_fixedNow = dt.isValid();
    m_now = dt.isValid() ? dt : QDateTime::currentDateTime();
    Q_EMIT nowChanged();
}

void CalendarStore::setDataDir(const QString &dir)
{
    if (dir == m_dir)
        return;
    m_dir = dir;
    Q_EMIT dataDirChanged();
    load();
}

void CalendarStore::setPersist(bool on)
{
    if (on == m_persist)
        return;
    m_persist = on;
    Q_EMIT persistChanged();
    load();
}

QString CalendarStore::upcomingPath() const
{
    return m_dir + QStringLiteral("/upcoming.json");
}

QVariantList CalendarStore::calendars() const
{
    QVariantList l;
    for (const ical::Calendar &c : m_cals)
        l << calMap(c);
    return l;
}

QVariantMap CalendarStore::calendarData(const QString &id) const
{
    const ical::Calendar *c = calendarById(id);
    return c ? calMap(*c) : QVariantMap();
}

const ical::Calendar *CalendarStore::calendarById(const QString &id) const
{
    for (const ical::Calendar &c : m_cals)
        if (c.id == id)
            return &c;
    return nullptr;
}

ical::Calendar *CalendarStore::calendarFor(const QString &uid, int *index)
{
    for (ical::Calendar &c : m_cals)
        for (int i = 0; i < c.events.size(); ++i)
            if (c.events.at(i).uid == uid) {
                if (index)
                    *index = i;
                return &c;
            }
    return nullptr;
}

void CalendarStore::rewatch()
{
    if (!m_persist || m_mock)
        return;
    const QStringList have = m_watcher.directories() + m_watcher.files();
    if (!have.isEmpty())
        m_watcher.removePaths(have);
    if (QDir(m_dir).exists()) {
        m_watcher.addPath(m_dir);
        const QStringList files = QDir(m_dir).entryList({QStringLiteral("*.ics")}, QDir::Files);
        for (const QString &f : files)
            m_watcher.addPath(m_dir + QLatin1Char('/') + f);
    }
}

void CalendarStore::load()
{
    m_cals.clear();
    if (m_mock && !m_persist) {
        seedMock();
    } else if (m_persist) {
        const QDir d(m_dir);
        const QStringList files = d.entryList({QStringLiteral("*.ics")}, QDir::Files, QDir::Name);
        for (const QString &f : files) {
            QFile file(d.filePath(f));
            if (!file.open(QIODevice::ReadOnly))
                continue;
            ical::Calendar c = ical::parse(file.readAll());
            c.id = QFileInfo(f).completeBaseName();
            if (c.name.isEmpty())
                c.name = c.id;
            if (c.color.isEmpty())
                c.color = QLatin1String(kBlue);
            m_cals << c;
        }
        if (m_cals.isEmpty())
            ensureDefaults();
        rewatch();
    }
    ++m_revision;
    Q_EMIT calendarsChanged();
    Q_EMIT revisionChanged();
}

void CalendarStore::ensureDefaults()
{
    ical::Calendar a;
    a.id = QStringLiteral("personal");
    a.name = QStringLiteral("Personal");
    a.color = QLatin1String(kBlue);
    ical::Calendar b;
    b.id = QStringLiteral("work");
    b.name = QStringLiteral("Work");
    b.color = QLatin1String(kOrange);
    m_cals << a << b;
    saveCalendar(a);
    saveCalendar(b);
}

void CalendarStore::saveCalendar(const ical::Calendar &cal)
{
    if (!m_persist)
        return;
    QDir().mkpath(m_dir);
    QSaveFile f(m_dir + QLatin1Char('/') + cal.id + QStringLiteral(".ics"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(ical::write(cal));
    m_lastSelfWrite = QDateTime::currentMSecsSinceEpoch();
    f.commit();
}

void CalendarStore::changed(const QStringList &dirty)
{
    for (const QString &id : dirty)
        if (const ical::Calendar *c = calendarById(id))
            saveCalendar(*c);
    ++m_revision;
    Q_EMIT revisionChanged();
    exportUpcoming();
    rewatch();
}

// ---------------------------------------------------------------- queries

QVariantMap CalendarStore::occurrenceMap(const ical::Calendar &cal, const ical::CalEvent &ev, const ical::Occurrence &o) const
{
    QVariantMap m;
    m[QStringLiteral("key")] = ev.uid + QLatin1Char('@') + o.start.toString(Qt::ISODate);
    m[QStringLiteral("uid")] = ev.uid;
    m[QStringLiteral("calendarId")] = cal.id;
    m[QStringLiteral("calendarName")] = cal.name;
    m[QStringLiteral("color")] = cal.color;
    m[QStringLiteral("title")] = ev.summary;
    m[QStringLiteral("location")] = ev.location;
    m[QStringLiteral("allDay")] = ev.allDay;
    m[QStringLiteral("start")] = o.start;
    m[QStringLiteral("end")] = o.end;
    m[QStringLiteral("recurring")] = ev.rule.isRecurring();
    return m;
}

QVariantList CalendarStore::occurrencesFor(const QDate &first, int days) const
{
    QVariantList out;
    if (!first.isValid() || days <= 0)
        return out;
    QList<QList<QVariantMap>> perDay(days);
    const QDateTime from(first, QTime(0, 0));
    const QDateTime to(first.addDays(days), QTime(0, 0));
    for (const ical::Calendar &c : m_cals) {
        if (!c.visible)
            continue;
        for (const ical::CalEvent &ev : c.events) {
            for (const ical::Occurrence &o : ical::expand(ev, from, to)) {
                const QVariantMap m = occurrenceMap(c, ev, o);
                const QDate d0 = qMax(o.start.date(), first);
                // last day touched: an end at exactly 00:00 belongs to the day before
                QDate d1 = o.end > o.start ? o.end.addSecs(-1).date() : o.start.date();
                d1 = qMin(d1, first.addDays(days - 1));
                for (QDate d = d0; d <= d1; d = d.addDays(1))
                    perDay[int(first.daysTo(d))] << m;
            }
        }
    }
    for (QList<QVariantMap> &l : perDay) {
        std::stable_sort(l.begin(), l.end(), [](const QVariantMap &a, const QVariantMap &b) {
            const bool aa = a.value(QStringLiteral("allDay")).toBool(), ba = b.value(QStringLiteral("allDay")).toBool();
            if (aa != ba)
                return aa;
            const QDateTime as = a.value(QStringLiteral("start")).toDateTime(), bs = b.value(QStringLiteral("start")).toDateTime();
            if (as != bs)
                return as < bs;
            return a.value(QStringLiteral("title")).toString() < b.value(QStringLiteral("title")).toString();
        });
        QVariantList v;
        for (const QVariantMap &m : std::as_const(l))
            v << m;
        out << QVariant(v);
    }
    return out;
}

QVariantList CalendarStore::occurrencesBetween(const QDateTime &from, const QDateTime &to) const
{
    QList<QVariantMap> all;
    for (const ical::Calendar &c : m_cals) {
        if (!c.visible)
            continue;
        for (const ical::CalEvent &ev : c.events)
            for (const ical::Occurrence &o : ical::expand(ev, from, to))
                all << occurrenceMap(c, ev, o);
    }
    std::stable_sort(all.begin(), all.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a.value(QStringLiteral("start")).toDateTime() < b.value(QStringLiteral("start")).toDateTime();
    });
    QVariantList out;
    for (const QVariantMap &m : std::as_const(all))
        out << m;
    return out;
}

QVariantMap CalendarStore::eventData(const QString &uid) const
{
    for (const ical::Calendar &c : m_cals)
        for (const ical::CalEvent &ev : c.events)
            if (ev.uid == uid) {
                QVariantMap m;
                m[QStringLiteral("uid")] = ev.uid;
                m[QStringLiteral("calendarId")] = c.id;
                m[QStringLiteral("title")] = ev.summary;
                m[QStringLiteral("location")] = ev.location;
                m[QStringLiteral("notes")] = ev.description;
                m[QStringLiteral("allDay")] = ev.allDay;
                m[QStringLiteral("start")] = ev.start;
                m[QStringLiteral("end")] = ev.end;
                m[QStringLiteral("rrule")] = ev.rule.toString();
                m[QStringLiteral("alert")] = ev.alertMinutes;
                m[QStringLiteral("alert2")] = ev.alert2Minutes;
                return m;
            }
    return {};
}

// ---------------------------------------------------------------- edits

QString CalendarStore::saveEvent(const QVariantMap &d)
{
    const QString calId = d.value(QStringLiteral("calendarId")).toString();
    ical::Calendar *target = nullptr;
    for (ical::Calendar &c : m_cals)
        if (c.id == calId)
            target = &c;
    if (!target && !m_cals.isEmpty())
        target = &m_cals.first();
    if (!target)
        return {};

    QString uid = d.value(QStringLiteral("uid")).toString();
    ical::CalEvent ev;
    QStringList dirty{target->id};
    if (!uid.isEmpty()) {
        int idx = -1;
        ical::Calendar *old = calendarFor(uid, &idx);
        if (old) {
            ev = old->events.at(idx);
            old->events.removeAt(idx);
            if (old != target)
                dirty << old->id;
        }
    }
    if (uid.isEmpty())
        uid = QUuid::createUuid().toString(QUuid::WithoutBraces) + QStringLiteral("@tessera");
    ev.uid = uid;
    ev.summary = d.value(QStringLiteral("title")).toString().trimmed();
    ev.location = d.value(QStringLiteral("location")).toString().trimmed();
    ev.description = d.value(QStringLiteral("notes")).toString();
    ev.allDay = d.value(QStringLiteral("allDay")).toBool();
    ev.start = d.value(QStringLiteral("start")).toDateTime();
    ev.end = d.value(QStringLiteral("end")).toDateTime();
    if (!ev.start.isValid())
        ev.start = QDateTime(m_now.date(), QTime(m_now.time().hour() + 1, 0));
    if (ev.allDay) {
        ev.start = QDateTime(ev.start.date(), QTime(0, 0));
        ev.end = QDateTime(ev.end.date(), QTime(0, 0));
        if (ev.end <= ev.start)
            ev.end = ev.start.addDays(1);
    } else if (!ev.end.isValid() || ev.end < ev.start) {
        ev.end = ev.start.addSecs(3600);
    }
    ev.rule = ical::Rule::parse(d.value(QStringLiteral("rrule")).toString());
    // changing the start moves the exceptions with the series: keep only those still matching
    ev.alertMinutes = d.contains(QStringLiteral("alert")) ? d.value(QStringLiteral("alert")).toInt() : -1;
    ev.alert2Minutes = ev.alertMinutes >= 0 && d.contains(QStringLiteral("alert2"))
                           ? d.value(QStringLiteral("alert2")).toInt() : -1;
    ev.stamp = QDateTime::currentDateTimeUtc();
    target->events << ev;
    changed(dirty);
    return uid;
}

bool CalendarStore::deleteEvent(const QString &uid)
{
    int idx = -1;
    ical::Calendar *c = calendarFor(uid, &idx);
    if (!c)
        return false;
    const QString id = c->id;
    c->events.removeAt(idx);
    changed({id});
    return true;
}

bool CalendarStore::deleteOccurrence(const QString &uid, const QDate &date)
{
    int idx = -1;
    ical::Calendar *c = calendarFor(uid, &idx);
    if (!c)
        return false;
    ical::CalEvent &ev = c->events[idx];
    if (!ev.rule.isRecurring())
        return deleteEvent(uid);
    if (!ev.exdates.contains(date))
        ev.exdates << date;
    changed({c->id});
    return true;
}

bool CalendarStore::deleteFrom(const QString &uid, const QDate &date)
{
    int idx = -1;
    ical::Calendar *c = calendarFor(uid, &idx);
    if (!c)
        return false;
    ical::CalEvent &ev = c->events[idx];
    if (!ev.rule.isRecurring() || date <= ev.start.date())
        return deleteEvent(uid);
    ev.rule.until = date.addDays(-1);
    ev.rule.count = 0;
    changed({c->id});
    return true;
}

void CalendarStore::setCalendarVisible(const QString &id, bool visible)
{
    for (ical::Calendar &c : m_cals)
        if (c.id == id && c.visible != visible) {
            c.visible = visible;
            saveCalendar(c);
            ++m_revision;
            Q_EMIT calendarsChanged();
            Q_EMIT revisionChanged();
            exportUpcoming();
            return;
        }
}

QString CalendarStore::addCalendar(const QString &name, const QString &color)
{
    ical::Calendar c;
    c.name = name.trimmed().isEmpty() ? QStringLiteral("Calendar") : name.trimmed();
    QString base = slug(c.name), id = base;
    for (int n = 2; calendarById(id); ++n)
        id = base + QLatin1Char('-') + QString::number(n);
    c.id = id;
    c.color = color.isEmpty() ? QLatin1String(kGreen) : color;
    m_cals << c;
    saveCalendar(c);
    ++m_revision;
    Q_EMIT calendarsChanged();
    Q_EMIT revisionChanged();
    return id;
}

// ---------------------------------------------------------------- export

bool CalendarStore::exportUpcoming()
{
    if (!m_persist)
        return false;
    const QDateTime from = m_now;
    const QDateTime to = from.addDays(14);
    // include events that already started today and are still running
    QJsonArray arr;
    int n = 0;
    for (const QVariant &v : occurrencesBetween(from.addSecs(-0), to)) {
        const QVariantMap m = v.toMap();
        QJsonObject o;
        o[QStringLiteral("uid")] = m.value(QStringLiteral("uid")).toString();
        o[QStringLiteral("title")] = m.value(QStringLiteral("title")).toString();
        o[QStringLiteral("location")] = m.value(QStringLiteral("location")).toString();
        o[QStringLiteral("calendar")] = m.value(QStringLiteral("calendarName")).toString();
        o[QStringLiteral("color")] = m.value(QStringLiteral("color")).toString();
        o[QStringLiteral("allDay")] = m.value(QStringLiteral("allDay")).toBool();
        o[QStringLiteral("start")] = m.value(QStringLiteral("start")).toDateTime().toString(Qt::ISODate);
        o[QStringLiteral("end")] = m.value(QStringLiteral("end")).toDateTime().toString(Qt::ISODate);
        arr << o;
        if (++n >= 50)
            break;
    }
    QJsonObject root;
    root[QStringLiteral("version")] = 1;
    root[QStringLiteral("generated")] = m_now.toString(Qt::ISODate);
    root[QStringLiteral("events")] = arr;
    QDir().mkpath(m_dir);
    QSaveFile f(upcomingPath());
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    m_lastSelfWrite = QDateTime::currentMSecsSinceEpoch();
    return f.commit();
}

// ---------------------------------------------------------------- repeat helpers

QString CalendarStore::repeatKey(const QString &rrule)
{
    if (rrule.isEmpty())
        return QStringLiteral("none");
    const ical::Rule r = ical::Rule::parse(rrule);
    const bool plain = r.count == 0 && r.byDay.isEmpty() && r.byMonthDay.isEmpty();
    if (plain && r.interval == 1) {
        switch (r.freq) {
        case ical::Rule::Daily: return QStringLiteral("daily");
        case ical::Rule::Weekly: return QStringLiteral("weekly");
        case ical::Rule::Monthly: return QStringLiteral("monthly");
        case ical::Rule::Yearly: return QStringLiteral("yearly");
        default: break;
        }
    }
    if (plain && r.interval == 2 && r.freq == ical::Rule::Weekly)
        return QStringLiteral("biweekly");
    return QStringLiteral("custom");
}

QString CalendarStore::rruleForKey(const QString &key, const QString &current, const QString &untilIso)
{
    const QDate until = QDate::fromString(untilIso, Qt::ISODate);
    QString base;
    if (key == QLatin1String("daily")) base = QStringLiteral("FREQ=DAILY");
    else if (key == QLatin1String("weekly")) base = QStringLiteral("FREQ=WEEKLY");
    else if (key == QLatin1String("biweekly")) base = QStringLiteral("FREQ=WEEKLY;INTERVAL=2");
    else if (key == QLatin1String("monthly")) base = QStringLiteral("FREQ=MONTHLY");
    else if (key == QLatin1String("yearly")) base = QStringLiteral("FREQ=YEARLY");
    else if (key == QLatin1String("custom")) base = current;
    if (base.isEmpty())
        return {};
    ical::Rule r = ical::Rule::parse(base);
    if (key != QLatin1String("custom") || until.isValid()) {
        r.until = until;
        if (until.isValid())
            r.count = 0;
    }
    return r.toString();
}

QString CalendarStore::repeatUntil(const QString &rrule)
{
    const QDate d = rrule.isEmpty() ? QDate() : ical::Rule::parse(rrule).until;
    return d.isValid() ? d.toString(Qt::ISODate) : QString();
}

// ---------------------------------------------------------------- mock data

void CalendarStore::seedMock()
{
    ical::Calendar personal;
    personal.id = QStringLiteral("personal");
    personal.name = QStringLiteral("Personal");
    personal.color = QLatin1String(kBlue);
    ical::Calendar work;
    work.id = QStringLiteral("work");
    work.name = QStringLiteral("Work");
    work.color = QLatin1String(kOrange);
    ical::Calendar family;
    family.id = QStringLiteral("family");
    family.name = QStringLiteral("Family");
    family.color = QLatin1String(kGreen);

    const QDate today(2026, 11, 30);
    int n = 0;
    auto add = [&](ical::Calendar &cal, const QString &title, const QString &where, int dayOff, const char *at, int mins,
                   const QString &rrule = QString(), int alert = -1) {
        ical::CalEvent e;
        e.uid = QStringLiteral("mock-%1@tessera").arg(++n);
        e.summary = title;
        e.location = where;
        e.start = QDateTime(today.addDays(dayOff), QTime::fromString(QLatin1String(at), QStringLiteral("HH:mm")));
        e.end = e.start.addSecs(mins * 60);
        e.rule = ical::Rule::parse(rrule);
        e.alertMinutes = alert;
        cal.events << e;
    };
    auto addAllDay = [&](ical::Calendar &cal, const QString &title, int dayOff, int span, const QString &rrule = QString()) {
        ical::CalEvent e;
        e.uid = QStringLiteral("mock-%1@tessera").arg(++n);
        e.summary = title;
        e.allDay = true;
        e.start = QDateTime(today.addDays(dayOff), QTime(0, 0));
        e.end = e.start.addDays(span);
        e.rule = ical::Rule::parse(rrule);
        cal.events << e;
    };

    // Today (Mon 30 Nov): a realistic day
    add(work, QStringLiteral("Stand-up"), QStringLiteral("Room 4"), 0, "09:30", 15, QStringLiteral("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR"), 5);
    add(work, QStringLiteral("Design review"), QStringLiteral("Studio"), 0, "10:30", 60, QString(), 15);
    add(personal, QStringLiteral("Lunch with Mara"), QStringLiteral("Corner Kitchen"), 0, "12:30", 75, QString(), 30);
    add(work, QStringLiteral("Release planning"), QStringLiteral("Video call"), 0, "14:00", 90);
    add(family, QStringLiteral("Piano lesson"), QStringLiteral("Music school"), 0, "16:45", 45, QStringLiteral("FREQ=WEEKLY"));
    add(personal, QStringLiteral("Climbing"), QStringLiteral("North Wall"), 0, "19:00", 120, QStringLiteral("FREQ=WEEKLY;BYDAY=MO,TH"), 60);
    addAllDay(family, QStringLiteral("Grandma visiting"), 0, 3);
    // Around it
    add(personal, QStringLiteral("Dentist"), QStringLiteral("Dr. Okafor"), 1, "08:15", 45, QString(), 60);
    add(work, QStringLiteral("1:1 with Priya"), QString(), 1, "11:00", 30);
    add(personal, QStringLiteral("Book club"), QStringLiteral("Library cafe"), 2, "18:30", 120);
    add(work, QStringLiteral("Quarterly demo"), QStringLiteral("Main hall"), 3, "15:00", 60, QString(), 60);
    add(family, QStringLiteral("Soccer practice"), QStringLiteral("Field 3"), 3, "17:00", 90);
    add(personal, QStringLiteral("Dinner at Luca's"), QStringLiteral("Via Lume 12"), 4, "19:30", 150, QString(), 120);
    addAllDay(work, QStringLiteral("Team offsite"), 5, 2);
    add(family, QStringLiteral("Farmers market"), QString(), 5, "09:00", 120);
    add(personal, QStringLiteral("Yoga"), QStringLiteral("Studio Calm"), 1, "18:30", 60, QStringLiteral("FREQ=WEEKLY;BYDAY=TU,TH"));
    add(personal, QStringLiteral("Pay rent"), QString(), 1, "09:00", 15, QStringLiteral("FREQ=MONTHLY"));
    addAllDay(family, QStringLiteral("Anna's birthday"), 9, 1, QStringLiteral("FREQ=YEARLY"));
    add(work, QStringLiteral("Sprint retro"), QStringLiteral("Room 2"), 11, "13:00", 60, QStringLiteral("FREQ=WEEKLY;INTERVAL=2"));
    add(personal, QStringLiteral("Flight to Lisbon"), QStringLiteral("Airport T2"), 19, "06:40", 175, QString(), 180);
    addAllDay(personal, QStringLiteral("Winter holiday"), 24, 7);
    add(family, QStringLiteral("Holiday dinner"), QStringLiteral("Home"), 25, "18:00", 180);
    add(work, QStringLiteral("Planning day"), QStringLiteral("Studio"), -7, "10:00", 240);
    add(personal, QStringLiteral("Concert"), QStringLiteral("Hall North"), -3, "20:00", 150);
    add(personal, QStringLiteral("Hiking"), QStringLiteral("Ridge trail"), -12, "08:00", 360);
    add(work, QStringLiteral("Kickoff"), QString(), -20, "11:00", 60);
    add(family, QStringLiteral("Parents' evening"), QStringLiteral("School"), -25, "18:00", 90);
    add(personal, QStringLiteral("Marathon"), QStringLiteral("City centre"), -50, "09:00", 240);
    add(personal, QStringLiteral("Spring trip"), QString(), 120, "09:00", 60);
    m_cals << personal << work << family;
}
