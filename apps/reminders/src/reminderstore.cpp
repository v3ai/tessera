#include "reminderstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

namespace {
constexpr auto kIso = "yyyy-MM-ddTHH:mm:ss";

QString S(const char *k) { return QString::fromLatin1(k); }

QDateTime parseDue(const QVariantMap &r)
{
    const QString s = r.value(S("due")).toString();
    return s.isEmpty() ? QDateTime() : QDateTime::fromString(s, kIso);
}
}

ReminderStore::ReminderStore(Blank, QObject *parent) : QObject(parent)
{
    ensureDefaultList();
}

ReminderStore::ReminderStore(QObject *parent) : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1")
        || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    const QString dir = qEnvironmentVariable("TESSERA_REMINDERS_DIR");
    if (!dir.isEmpty())
        open(QDir(dir).filePath(S("reminders.json")));
    else if (m_mock)
        openMemory(true);
    else
        open(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
             + S("/tessera/reminders/reminders.json"));
}

QString ReminderStore::newId()
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

QDateTime ReminderStore::now() const
{
    if (m_now.isValid())
        return m_now;
    const QString env = qEnvironmentVariable("TESSERA_REMINDERS_NOW");
    if (!env.isEmpty()) {
        const QDateTime t = QDateTime::fromString(env, kIso);
        if (t.isValid())
            return t;
    }
    if (m_mock)
        return QDateTime(QDate::currentDate(), QTime(9, 30));
    return QDateTime::currentDateTime();
}

void ReminderStore::touch()
{
    ++m_revision;
    save();
    emit changed();
}

void ReminderStore::save()
{
    if (!m_persist || m_path.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonObject o;
    o[S("version")] = 1;
    o[S("lists")] = QJsonArray::fromVariantList(m_lists);
    o[S("reminders")] = QJsonArray::fromVariantList(m_reminders);
    f.write(QJsonDocument(o).toJson(QJsonDocument::Indented));
    f.commit();
}

void ReminderStore::ensureDefaultList()
{
    if (!m_lists.isEmpty())
        return;
    m_lists.append(QVariantMap{{S("id"), newId()}, {S("name"), tr("Reminders")},
                               {S("color"), S("blue")}, {S("icon"), S("list")}});
}

void ReminderStore::open(const QString &filePath)
{
    m_path = filePath;
    m_persist = true;
    m_lists.clear();
    m_reminders.clear();
    QFile f(filePath);
    if (f.exists()) {
        QJsonParseError err;
        const QByteArray data = f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
        f.close();
        const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject()) {
            QFile::remove(filePath + S(".corrupt"));
            QFile::rename(filePath, filePath + S(".corrupt"));
        } else {
            m_lists = doc.object().value(S("lists")).toArray().toVariantList();
            m_reminders = doc.object().value(S("reminders")).toArray().toVariantList();
        }
    }
    ensureDefaultList();
    ++m_revision;
    emit changed();
}

void ReminderStore::openMemory(bool doSeed)
{
    m_persist = false;
    m_path.clear();
    m_lists.clear();
    m_reminders.clear();
    if (doSeed)
        seed();
    ensureDefaultList();
    ++m_revision;
    emit changed();
}

void ReminderStore::resetSeed()
{
    if (!m_persist)
        openMemory(true);
}

int ReminderStore::listIndex(const QString &id) const
{
    for (int i = 0; i < m_lists.size(); ++i)
        if (m_lists.at(i).toMap().value(S("id")).toString() == id)
            return i;
    return -1;
}

int ReminderStore::reminderIndex(const QString &id) const
{
    for (int i = 0; i < m_reminders.size(); ++i)
        if (m_reminders.at(i).toMap().value(S("id")).toString() == id)
            return i;
    return -1;
}

QString ReminderStore::defaultListId() const
{
    return m_lists.isEmpty() ? QString() : m_lists.first().toMap().value(S("id")).toString();
}

QVariantMap ReminderStore::list(const QString &id) const
{
    const int i = listIndex(id);
    return i < 0 ? QVariantMap() : m_lists.at(i).toMap();
}

QString ReminderStore::addList(const QString &name, const QString &color, const QString &icon)
{
    const QString id = newId();
    m_lists.append(QVariantMap{{S("id"), id},
                               {S("name"), name.trimmed().isEmpty() ? tr("New List") : name.trimmed()},
                               {S("color"), color.isEmpty() ? S("blue") : color},
                               {S("icon"), icon.isEmpty() ? S("list") : icon}});
    touch();
    return id;
}

void ReminderStore::updateList(const QString &id, const QVariantMap &patch)
{
    const int i = listIndex(id);
    if (i < 0)
        return;
    QVariantMap l = m_lists.at(i).toMap();
    for (const char *k : {"name", "color", "icon"}) {
        if (!patch.contains(S(k)))
            continue;
        const QString v = patch.value(S(k)).toString().trimmed();
        if (!v.isEmpty())
            l[S(k)] = v;
    }
    m_lists[i] = l;
    touch();
}

void ReminderStore::removeList(const QString &id)
{
    const int i = listIndex(id);
    if (i < 0 || m_lists.size() <= 1)       // the last list cannot go
        return;
    m_lists.removeAt(i);
    for (int j = m_reminders.size() - 1; j >= 0; --j)
        if (m_reminders.at(j).toMap().value(S("listId")).toString() == id)
            m_reminders.removeAt(j);
    touch();
}

QString ReminderStore::add(const QString &listId, const QString &title, const QVariantMap &extra)
{
    const QString t = title.trimmed();
    if (t.isEmpty())
        return {};
    QVariantMap r;
    r[S("id")] = newId();
    r[S("listId")] = listIndex(listId) >= 0 ? listId : defaultListId();
    r[S("title")] = t;
    r[S("notes")] = QString();
    r[S("due")] = QString();
    r[S("hasTime")] = false;
    r[S("priority")] = 0;
    r[S("flagged")] = false;
    r[S("completed")] = false;
    r[S("completedAt")] = QString();
    r[S("notified")] = false;
    r[S("subtasks")] = QVariantList();
    r[S("created")] = now().toString(Qt::ISODate);
    m_reminders.append(r);
    const QString id = r.value(S("id")).toString();
    if (!extra.isEmpty()) {
        update(id, extra);     // emits
    } else {
        touch();
    }
    return id;
}

void ReminderStore::update(const QString &id, const QVariantMap &patch)
{
    const int i = reminderIndex(id);
    if (i < 0)
        return;
    QVariantMap r = m_reminders.at(i).toMap();
    for (auto it = patch.cbegin(); it != patch.cend(); ++it) {
        const QString k = it.key();
        if (k == S("id") || k == S("created"))
            continue;
        if (k == S("title")) {
            const QString t = it.value().toString().trimmed();
            if (!t.isEmpty())
                r[k] = t;
        } else if (k == S("listId")) {
            if (listIndex(it.value().toString()) >= 0)
                r[k] = it.value();
        } else if (k == S("priority")) {
            r[k] = qBound(0, it.value().toInt(), 3);
        } else if (k == S("subtasks")) {
            QVariantList out;
            for (const QVariant &v : it.value().toList()) {
                QVariantMap s = v.toMap();
                const QString st = s.value(S("title")).toString().trimmed();
                if (st.isEmpty())
                    continue;
                if (s.value(S("id")).toString().isEmpty())
                    s[S("id")] = newId();
                s[S("title")] = st;
                s[S("done")] = s.value(S("done")).toBool();
                out.append(s);
            }
            r[k] = out;
        } else if (k == S("completed")) {
            const bool done = it.value().toBool();
            if (done != r.value(S("completed")).toBool())
                r[S("completedAt")] = done ? now().toString(Qt::ISODate) : QString();
            r[k] = done;
        } else if (k == S("due")) {
            if (r.value(k).toString() != it.value().toString())
                r[S("notified")] = false;   // a new date re-arms the notification
            r[k] = it.value().toString();
            if (it.value().toString().isEmpty())
                r[S("hasTime")] = false;
        } else if (k == S("hasTime") || k == S("flagged")) {
            r[k] = it.value().toBool();
        } else if (k == S("notes")) {
            r[k] = it.value().toString();
        }
    }
    m_reminders[i] = r;
    touch();
}

void ReminderStore::remove(const QString &id)
{
    const int i = reminderIndex(id);
    if (i < 0)
        return;
    m_lastRemoved = m_reminders.at(i).toMap();
    m_reminders.removeAt(i);
    touch();
    emit reminderRemoved(m_lastRemoved.value(S("title")).toString());
}

bool ReminderStore::restoreRemoved()
{
    if (m_lastRemoved.isEmpty() || reminderIndex(m_lastRemoved.value(S("id")).toString()) >= 0)
        return false;
    if (listIndex(m_lastRemoved.value(S("listId")).toString()) < 0)
        m_lastRemoved[S("listId")] = defaultListId();
    m_reminders.append(m_lastRemoved);
    m_lastRemoved.clear();
    touch();
    return true;
}

void ReminderStore::setCompleted(const QString &id, bool done)
{
    update(id, {{S("completed"), done}});
}

QVariantMap ReminderStore::get(const QString &id) const
{
    const int i = reminderIndex(id);
    return i < 0 ? QVariantMap() : m_reminders.at(i).toMap();
}

int ReminderStore::clearCompleted(const QString &listId)
{
    int n = 0;
    for (int i = m_reminders.size() - 1; i >= 0; --i) {
        const QVariantMap r = m_reminders.at(i).toMap();
        if (r.value(S("completed")).toBool() && (listId.isEmpty() || r.value(S("listId")).toString() == listId)) {
            m_reminders.removeAt(i);
            ++n;
        }
    }
    if (n)
        touch();
    return n;
}

QString ReminderStore::dueText(const QString &isoDue, bool hasTime) const
{
    const QDateTime due = QDateTime::fromString(isoDue, kIso);
    if (!due.isValid())
        return {};
    const QDate today = now().date();
    const qint64 d = today.daysTo(due.date());
    QString day;
    if (d == 0)
        day = tr("Today");
    else if (d == 1)
        day = tr("Tomorrow");
    else if (d == -1)
        day = tr("Yesterday");
    else
        day = QLocale().toString(due.date(), S("ddd d MMM"));
    if (hasTime)
        return day + S(", ") + QLocale().toString(due.time(), QLocale::ShortFormat);
    return day;
}

// Section of a reminder in a smart list, and its rank (sections sort by rank):
//   today:     Overdue | Morning (before 12:00 or no time) | Afternoon (12-18) | Tonight (from 18:00)
//   scheduled: Overdue | Today | Tomorrow | each of the next 7 days ("Thursday 3 Dec") | "January 2027"
//   completed: Today | Yesterday | weekday within the last week | "Mon 9 Nov"
//   all/search: the list name
QString ReminderStore::groupFor(const QVariantMap &r, const QString &filter, int *rank) const
{
    int dummy = 0;
    int &rk = rank ? *rank : dummy;
    rk = 0;
    const QDate today = now().date();
    if (filter == S("today") || filter == S("scheduled")) {
        const QDateTime due = parseDue(r);
        const qint64 d = today.daysTo(due.date());
        if (d < 0)
            return tr("Overdue");
        if (filter == S("today")) {
            const int h = r.value(S("hasTime")).toBool() ? due.time().hour() : 0;
            rk = h < 12 ? 1 : (h < 18 ? 2 : 3);
            return rk == 1 ? tr("Morning") : (rk == 2 ? tr("Afternoon") : tr("Tonight"));
        }
        if (d <= 7) {
            rk = int(d) + 1;
            if (d == 0)
                return tr("Today");
            if (d == 1)
                return tr("Tomorrow");
            return QLocale().toString(due.date(), S("dddd d MMM"));
        }
        const int months = (due.date().year() - today.year()) * 12 + due.date().month() - today.month();
        rk = 100 + months;
        return QLocale().toString(due.date(), S("MMMM yyyy"));
    }
    if (filter == S("completed")) {
        const QDate done = QDateTime::fromString(r.value(S("completedAt")).toString(), Qt::ISODate).date();
        if (!done.isValid())
            return tr("Earlier");
        const qint64 ago = done.daysTo(today);
        if (ago <= 0)
            return tr("Today");
        if (ago == 1)
            return tr("Yesterday");
        if (ago < 7)
            return QLocale().dayName(done.dayOfWeek());
        return QLocale().toString(done, S("ddd d MMM"));
    }
    if (filter == S("all") || filter == S("search"))
        return list(r.value(S("listId")).toString()).value(S("name")).toString();
    return QString();
}

QVariantMap ReminderStore::decorate(const QVariantMap &r, const QString &group) const
{
    const QVariantMap l = list(r.value(S("listId")).toString());
    const QDateTime due = parseDue(r);
    const bool hasTime = r.value(S("hasTime")).toBool();
    const bool done = r.value(S("completed")).toBool();
    bool overdue = false;
    if (due.isValid() && !done)
        overdue = hasTime ? due < now() : due.date() < now().date();
    int sub = 0, subDone = 0;
    for (const QVariant &v : r.value(S("subtasks")).toList()) {
        ++sub;
        if (v.toMap().value(S("done")).toBool())
            ++subDone;
    }
    return QVariantMap{
        {S("id"), r.value(S("id"))},
        {S("listId"), r.value(S("listId"))},
        {S("title"), r.value(S("title"))},
        {S("hasNotes"), !r.value(S("notes")).toString().isEmpty()},
        {S("due"), r.value(S("due"))},
        {S("hasTime"), hasTime},
        {S("dueText"), due.isValid() ? dueText(r.value(S("due")).toString(), hasTime) : QString()},
        {S("overdue"), overdue},
        {S("priority"), r.value(S("priority")).toInt()},
        {S("flagged"), r.value(S("flagged")).toBool()},
        {S("completed"), done},
        {S("listName"), l.value(S("name"))},
        {S("listColor"), l.value(S("color"))},
        {S("listIcon"), l.value(S("icon"))},
        {S("subtaskCount"), sub},
        {S("subtaskDone"), subDone},
        {S("group"), group},
    };
}

QVariantList ReminderStore::query(const QString &filter, const QString &listId, const QString &text) const
{
    struct Item { QVariantMap r; int order; int listOrder; QString group; int groupRank; };
    QList<Item> items;
    const QString needle = text.trimmed();
    const QDate today = now().date();
    const bool dueSorted = filter != S("list");
    for (int i = 0; i < m_reminders.size(); ++i) {
        const QVariantMap r = m_reminders.at(i).toMap();
        const bool done = r.value(S("completed")).toBool();
        const QDateTime due = parseDue(r);
        bool take = false;
        if (filter == S("today"))
            take = !done && due.isValid() && due.date() <= today;
        else if (filter == S("scheduled"))
            take = !done && due.isValid();
        else if (filter == S("all"))
            take = !done;
        else if (filter == S("flagged"))
            take = !done && r.value(S("flagged")).toBool();
        else if (filter == S("completed"))
            take = done;
        else if (filter == S("list"))
            take = r.value(S("listId")).toString() == listId;
        else if (filter == S("search")) {
            if (needle.isEmpty())
                continue;
            take = r.value(S("title")).toString().contains(needle, Qt::CaseInsensitive)
                || r.value(S("notes")).toString().contains(needle, Qt::CaseInsensitive);
            for (const QVariant &v : r.value(S("subtasks")).toList())
                if (v.toMap().value(S("title")).toString().contains(needle, Qt::CaseInsensitive))
                    take = true;
        }
        if (!take)
            continue;
        int rank = 0;
        QString group = groupFor(r, filter, &rank);
        if (filter == S("list") || filter == S("search")) {
            if (done) {
                group = filter == S("list") ? tr("Completed") : group;
                rank = 1000;
            }
        }
        items.append({r, i, listIndex(r.value(S("listId")).toString()), group, rank});
    }
    std::stable_sort(items.begin(), items.end(), [&](const Item &a, const Item &b) {
        if (filter == S("all") || filter == S("search")) {
            if (a.groupRank != b.groupRank)
                return a.groupRank < b.groupRank;
            if (a.listOrder != b.listOrder)
                return a.listOrder < b.listOrder;
        } else if (a.groupRank != b.groupRank
                   && (filter == S("list") || filter == S("today") || filter == S("scheduled"))) {
            return a.groupRank < b.groupRank;
        }
        if (dueSorted && filter != S("completed")) {
            const QDateTime da = parseDue(a.r), db = parseDue(b.r);
            if (da.isValid() != db.isValid())
                return da.isValid();
            if (da != db)
                return da < db;
            const int pa = a.r.value(S("priority")).toInt(), pb = b.r.value(S("priority")).toInt();
            if (pa != pb)
                return pa > pb;
        }
        if (filter == S("completed"))
            return a.r.value(S("completedAt")).toString() > b.r.value(S("completedAt")).toString();
        return a.order < b.order;
    });
    QVariantList out;
    for (const Item &it : items)
        out.append(decorate(it.r, it.group));
    return out;
}

QVariantMap ReminderStore::counts() const
{
    int today = 0, scheduled = 0, all = 0, flagged = 0, completed = 0;
    const QDate d = now().date();
    for (const QVariant &v : m_reminders) {
        const QVariantMap r = v.toMap();
        if (r.value(S("completed")).toBool()) {
            ++completed;
            continue;
        }
        ++all;
        const QDateTime due = parseDue(r);
        if (due.isValid()) {
            ++scheduled;
            if (due.date() <= d)
                ++today;
        }
        if (r.value(S("flagged")).toBool())
            ++flagged;
    }
    return QVariantMap{{S("today"), today}, {S("scheduled"), scheduled}, {S("all"), all},
                       {S("flagged"), flagged}, {S("completed"), completed}};
}

QVariantMap ReminderStore::openCounts() const
{
    QVariantMap out;
    for (const QVariant &l : m_lists)
        out[l.toMap().value(S("id")).toString()] = 0;
    for (const QVariant &v : m_reminders) {
        const QVariantMap r = v.toMap();
        if (!r.value(S("completed")).toBool())
            out[r.value(S("listId")).toString()] = out.value(r.value(S("listId")).toString()).toInt() + 1;
    }
    return out;
}

int ReminderStore::openCount(const QString &listId) const
{
    int n = 0;
    for (const QVariant &v : m_reminders) {
        const QVariantMap r = v.toMap();
        if (!r.value(S("completed")).toBool() && r.value(S("listId")).toString() == listId)
            ++n;
    }
    return n;
}

QVariantList ReminderStore::takeDue(int maxAgeSecs)
{
    QVariantList out;
    const QDateTime t = now();
    bool dirty = false;
    for (int i = 0; i < m_reminders.size(); ++i) {
        QVariantMap r = m_reminders.at(i).toMap();
        if (r.value(S("completed")).toBool() || r.value(S("notified")).toBool())
            continue;
        const QDateTime due = parseDue(r);
        if (!due.isValid())
            continue;
        // Date-only reminders become due at 09:00 of their day.
        const QDateTime at = r.value(S("hasTime")).toBool() ? due : QDateTime(due.date(), QTime(9, 0));
        if (at > t)
            continue;
        if (at.secsTo(t) <= maxAgeSecs) {
            // Recent: left unmarked until the notifier confirms delivery (markNotified).
            out.append(decorate(r, QString()));
            continue;
        }
        r[S("notified")] = true;        // too old to announce: retire silently
        m_reminders[i] = r;
        dirty = true;
    }
    if (dirty) {
        ++m_revision;
        save();
        emit changed();
    }
    return out;
}

bool ReminderStore::markNotified(const QString &id)
{
    const int i = reminderIndex(id);
    if (i < 0)
        return false;
    QVariantMap r = m_reminders.at(i).toMap();
    if (r.value(S("notified")).toBool())
        return true;
    r[S("notified")] = true;
    m_reminders[i] = r;
    ++m_revision;
    save();
    emit changed();
    return true;
}

void ReminderStore::seed()
{
    const QDate today = now().date();
    auto iso = [&](int dayOffset, int h, int m) {
        return QDateTime(today.addDays(dayOffset), QTime(h, m)).toString(kIso);
    };
    auto dateOnly = [&](int dayOffset) {
        return QDateTime(today.addDays(dayOffset), QTime(0, 0)).toString(kIso);
    };
    auto mkList = [&](const char *id, const QString &name, const char *color, const char *icon) {
        m_lists.append(QVariantMap{{S("id"), S(id)}, {S("name"), name}, {S("color"), S(color)}, {S("icon"), S(icon)}});
    };
    mkList("l-reminders", tr("Reminders"), "blue", "list");
    mkList("l-home", tr("Home"), "green", "home");
    mkList("l-trip", tr("Weekend Trip"), "orange", "globe");
    mkList("l-work", tr("Work"), "purple", "folder");

    int n = 0;
    auto mk = [&](const char *list, const QString &title, const QString &due, bool hasTime, int priority,
                  bool flagged, bool done, const QString &notes, const QVariantList &subs) {
        QVariantMap r;
        r[S("id")] = S("r-") + QString::number(++n);
        r[S("listId")] = S(list);
        r[S("title")] = title;
        r[S("notes")] = notes;
        r[S("due")] = due;
        r[S("hasTime")] = hasTime;
        r[S("priority")] = priority;
        r[S("flagged")] = flagged;
        r[S("completed")] = done;
        r[S("completedAt")] = done ? QDateTime(today.addDays(-1), QTime(18, n)).toString(Qt::ISODate) : QString();
        r[S("notified")] = false;
        r[S("subtasks")] = subs;
        r[S("created")] = QDateTime(today.addDays(-3), QTime(8, n)).toString(Qt::ISODate);
        m_reminders.append(r);
    };
    auto sub = [](const QString &t, bool done) {
        return QVariantMap{{S("id"), S("s-") + t}, {S("title"), t}, {S("done"), done}};
    };

    mk("l-reminders", tr("Call the dentist"), iso(-1, 16, 0), true, 2, false, false, tr("Ask about the March appointment."), {});
    mk("l-reminders", tr("Water the plants"), iso(0, 18, 0), true, 0, false, false, QString(), {});
    mk("l-reminders", tr("Renew library books"), dateOnly(0), false, 0, true, false, QString(), {});
    mk("l-reminders", tr("Pay electricity bill"), iso(2, 10, 0), true, 3, true, false, tr("Account number is on the last statement."), {});
    mk("l-reminders", tr("Book a haircut"), dateOnly(5), false, 0, false, false, QString(), {});
    mk("l-reminders", tr("Backup the phone photos"), QString(), false, 0, false, false, QString(), {});
    mk("l-home", tr("Buy groceries"), iso(0, 17, 30), true, 1, false, false, tr("Check the pantry first."),
       {sub(tr("Oats"), true), sub(tr("Olive oil"), false), sub(tr("Tomatoes"), false), sub(tr("Coffee beans"), false)});
    mk("l-home", tr("Fix the bike tyre"), dateOnly(3), false, 0, false, false, QString(), {});
    mk("l-home", tr("Descale the kettle"), QString(), false, 0, false, false, QString(), {});
    mk("l-trip", tr("Pack the tent"), dateOnly(4), false, 0, true, false, QString(), {sub(tr("Stove"), false), sub(tr("Sleeping bags"), true)});
    mk("l-trip", tr("Check the train times"), iso(1, 8, 15), true, 2, false, false, QString(), {});
    mk("l-work", tr("Send the weekly summary"), iso(0, 12, 0), true, 2, false, false, QString(), {});
    mk("l-work", tr("Review the design notes"), dateOnly(1), false, 0, false, false, tr("Focus on the navigation section."), {});
    mk("l-work", tr("Update the roadmap"), QString(), false, 0, false, false, QString(), {});
    mk("l-reminders", tr("Return the parcel"), dateOnly(-2), false, 0, false, true, QString(), {});
    mk("l-home", tr("Take out the recycling"), dateOnly(-1), false, 0, false, true, QString(), {});
}
