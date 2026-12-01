#include "calllog.h"

#include <QDateTime>
#include <QHash>

#include "phonenumber.h"

CallLog::CallLog(QObject *parent)
    : MapListModel({ "id", "number", "name", "direction", "time", "duration" }, parent)
{
    const QString path = defaultPath("recents.json");
    if (path.isEmpty())
        seedMock();
    else
        setStoragePath(path);
}

void CallLog::loaded()
{
    for (const QVariant &v : rows())
        m_nextId = qMax(m_nextId, v.toMap().value("id").toLongLong() + 1);
}

int CallLog::missedCount() const
{
    int n = 0;
    for (const QVariant &v : rows())
        n += v.toMap().value("direction").toString() == "missed";
    return n;
}

void CallLog::add(const QString &number, const QString &name, const QString &direction, int duration,
                  qint64 time)
{
    prepend({ { "id", m_nextId++ },
              { "number", number },
              { "name", name },
              { "direction", direction },
              { "time", time > 0 ? time : QDateTime::currentMSecsSinceEpoch() },
              { "duration", duration } });
    truncate(kMaxRows);
}

void CallLog::removeId(qint64 id)
{
    for (int i = 0; i < count(); ++i) {
        if (get(i).value("id").toLongLong() == id) {
            removeAt(i);
            return;
        }
    }
}

void CallLog::removeIds(const QVariantList &ids)
{
    for (const QVariant &id : ids)
        removeId(id.toLongLong());
}

QVariantMap CallLog::getById(qint64 id) const
{
    for (const QVariant &v : rows())
        if (v.toMap().value("id").toLongLong() == id)
            return v.toMap();
    return {};
}

QString CallLog::lastOutgoing() const
{
    for (const QVariant &v : rows())
        if (v.toMap().value("direction").toString() == QLatin1String("out"))
            return v.toMap().value("number").toString();
    return {};
}

QVariantList CallLog::forNumber(const QString &number) const
{
    QVariantList out;
    for (const QVariant &v : rows())
        if (phone::sameNumber(v.toMap().value("number").toString(), number))
            out << v;
    return out;
}

void CallLog::removeNumber(const QString &number)
{
    for (int i = count() - 1; i >= 0; --i)
        if (phone::sameNumber(get(i).value("number").toString(), number))
            removeAt(i);
}

// Deterministic: people from the shared mock book, times at fixed hours of previous days. The
// newest calls are pinned a few minutes back so they are always "today" and never in the future.
void CallLog::seedMock()
{
    const QDateTime today(QDate::currentDate(), QTime(0, 0));
    auto at = [&](int daysAgo, int h, int m) { return today.addDays(-daysAgo).addSecs(h * 3600 + m * 60).toMSecsSinceEpoch(); };
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    struct Row { const char *number; const char *name; const char *dir; int dur; int days, h, m; int minutesAgo; };
    const Row seed[] = {
        { "+1 555 0101", "Amir Haddad", "missed", 0, 0, 0, 0, 12 },
        { "+1 555 0101", "Amir Haddad", "missed", 0, 0, 0, 0, 14 },
        { "+49 555 0118", "Jonas Weber", "out", 312, 0, 0, 0, 16 },
        { "+1 555 0148", "", "missed", 0, 1, 21, 14, 0 },
        { "+1 555 0107", "Dana Whitfield", "in", 845, 1, 18, 2, 0 },
        { "+91 555 0126", "Priya Raman", "out", 64, 2, 12, 40, 0 },
        { "+1 555 0100", "Ada Brandt", "in", 128, 3, 9, 27, 0 },
        { "+420 555 0131", "Tomas Novak", "missed", 0, 4, 19, 55, 0 },
        { "+1 555 0134", "Wren Calloway", "out", 1520, 6, 20, 10, 0 },
        { "+49 555 0118", "Jonas Weber", "in", 47, 8, 8, 5, 0 },
        { "+1 555 0190", "Ada Brandt", "out", 95, 9, 17, 30, 0 },
    };
    QVariantList rowsOut;
    int id = int(std::size(seed));
    for (const Row &r : seed) {
        const qint64 t = r.minutesAgo > 0 ? now - qint64(r.minutesAgo) * 60 * 1000 : at(r.days, r.h, r.m);
        rowsOut.append(QVariantMap { { "id", id-- }, { "number", r.number }, { "name", r.name },
                                     { "direction", r.dir }, { "time", t }, { "duration", r.dur } });
    }
    setRows(rowsOut);
    m_nextId = int(std::size(seed)) + 1;
}

// ---------------------------------------------------------------------------------------------

namespace {
enum RecentRole { Key = Qt::UserRole + 1, Id, Ids, Number, Name, Direction, Missed, Time, Count, Calls };
}

RecentsModel::RecentsModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int RecentsModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_groups.size());
}

QHash<int, QByteArray> RecentsModel::roleNames() const
{
    return { { Key, "key" }, { Id, "id" }, { Ids, "ids" }, { Number, "number" }, { Name, "name" },
             { Direction, "direction" }, { Missed, "missed" }, { Time, "time" }, { Count, "count" },
             { Calls, "calls" } };
}

QVariantMap RecentsModel::toMap(const Group &g) const
{
    const QVariantMap newest = g.calls.value(0).toMap();
    QVariantList ids;
    for (const QVariant &c : g.calls)
        ids << c.toMap().value("id");
    return { { "key", g.key }, { "id", newest.value("id") }, { "ids", ids }, { "number", newest.value("number") },
             { "name", newest.value("name") }, { "direction", newest.value("direction") }, { "missed", g.missed },
             { "time", newest.value("time") }, { "count", int(g.calls.size()) }, { "calls", g.calls } };
}

QVariant RecentsModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_groups.size())
        return {};
    const QVariantMap m = toMap(m_groups.at(index.row()));
    return m.value(QString::fromLatin1(roleNames().value(role)));
}

void RecentsModel::setSource(CallLog *s)
{
    if (s == m_source)
        return;
    if (m_source)
        m_source->disconnect(this);
    m_source = s;
    if (s) {
        connect(s, &QAbstractItemModel::rowsInserted, this, &RecentsModel::sync);
        connect(s, &QAbstractItemModel::rowsRemoved, this, &RecentsModel::sync);
        connect(s, &QAbstractItemModel::modelReset, this, &RecentsModel::sync);
        connect(s, &QAbstractItemModel::dataChanged, this, &RecentsModel::sync);
        connect(s, &QObject::destroyed, this, &RecentsModel::sync);
    }
    sync();
    emit sourceChanged();
}

void RecentsModel::setMissedOnly(bool on)
{
    if (on == m_missedOnly)
        return;
    m_missedOnly = on;
    sync();
    emit missedOnlyChanged();
}

QList<RecentsModel::Group> RecentsModel::build() const
{
    QList<Group> out;
    if (!m_source)
        return out;
    QDate day;
    QString number;
    for (int i = 0; i < m_source->count(); ++i) {
        const QVariantMap c = m_source->get(i);
        const bool missed = c.value("direction").toString() == QLatin1String("missed");
        const QDate d = QDateTime::fromMSecsSinceEpoch(c.value("time").toLongLong()).date();
        const QString n = c.value("number").toString();
        const bool joins = !out.isEmpty() && out.last().missed == missed && d == day
                           && (phone::sameNumber(n, number) || (n == number));
        if (!joins) {
            out.append(Group());
            out.last().missed = missed;
            day = d;
            number = n;
        }
        out.last().calls.append(c);
        out.last().key = c.value("id").toLongLong();   // the oldest call so far: stable as newer calls join
    }
    if (m_missedOnly) {
        QList<Group> missed;
        for (const Group &g : std::as_const(out))
            if (g.missed)
                missed << g;
        return missed;
    }
    return out;
}

// Turn the current rows into the new ones with inserts, removals, moves and changes only.
void RecentsModel::sync()
{
    const QList<Group> next = build();
    const int before = int(m_groups.size());
    QSet<qint64> nextKeys;
    for (const Group &g : next)
        nextKeys.insert(g.key);
    for (int i = int(m_groups.size()) - 1; i >= 0; --i) {
        if (!nextKeys.contains(m_groups.at(i).key)) {
            beginRemoveRows({}, i, i);
            m_groups.removeAt(i);
            endRemoveRows();
        }
    }
    for (int i = 0; i < next.size(); ++i) {
        const Group &g = next.at(i);
        int at = -1;
        for (int k = i; k < m_groups.size(); ++k) {
            if (m_groups.at(k).key == g.key) {
                at = k;
                break;
            }
        }
        if (at < 0) {
            beginInsertRows({}, i, i);
            m_groups.insert(i, g);
            endInsertRows();
            continue;
        }
        if (at != i) {
            beginMoveRows({}, at, at, {}, i);
            m_groups.move(at, i);
            endMoveRows();
        }
        if (m_groups.at(i).calls != g.calls || m_groups.at(i).missed != g.missed) {
            m_groups[i] = g;
            emit dataChanged(index(i), index(i));
        }
    }
    if (before != m_groups.size())
        emit countChanged();
}

QVariantMap RecentsModel::get(int row) const
{
    return row >= 0 && row < m_groups.size() ? toMap(m_groups.at(row)) : QVariantMap();
}

int RecentsModel::rowOfKey(qint64 key) const
{
    for (int i = 0; i < m_groups.size(); ++i)
        if (m_groups.at(i).key == key)
            return i;
    return -1;
}

void RecentsModel::removeAt(int row)
{
    if (!m_source || row < 0 || row >= m_groups.size())
        return;
    QVariantList ids;
    for (const QVariant &c : m_groups.at(row).calls)
        ids << c.toMap().value("id");
    m_source->removeIds(ids);
}

void RecentsModel::removeKey(qint64 key)
{
    removeAt(rowOfKey(key));
}
