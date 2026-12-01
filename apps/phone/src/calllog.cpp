#include "calllog.h"

#include <QDateTime>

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

QVariantMap CallLog::getById(qint64 id) const
{
    for (const QVariant &v : rows())
        if (v.toMap().value("id").toLongLong() == id)
            return v.toMap();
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

// Deterministic: times are fixed hours of the current day / previous days.
void CallLog::seedMock()
{
    const QDateTime today(QDate::currentDate(), QTime(0, 0));
    auto at = [&](int daysAgo, int h, int m) { return today.addDays(-daysAgo).addSecs(h * 3600 + m * 60).toMSecsSinceEpoch(); };
    struct Row { const char *number; const char *name; const char *dir; int dur; int days, h, m; };
    const Row seed[] = {
        { "+1 555 0142", "Mira Okonkwo", "missed", 0, 0, 0, 0 },   // times fixed below (never in the future)
        { "+1 555 0178", "Jonas Berg", "out", 312, 0, 0, 0 },
        { "+1 555 0199", "", "missed", 0, 1, 21, 14 },
        { "+1 555 0123", "Dana Whitlock", "in", 845, 1, 18, 2 },
        { "+1 555 0166", "Priya Raman", "out", 64, 2, 12, 40 },
        { "+1 555 0142", "Mira Okonkwo", "in", 128, 3, 9, 27 },
        { "+1 555 0107", "Tomas Kerr", "missed", 0, 4, 19, 55 },
        { "+1 555 0134", "Lena Fischer", "out", 1520, 6, 20, 10 },
        { "+1 555 0178", "Jonas Berg", "in", 47, 8, 8, 5 },
    };
    QVariantList rowsOut;
    int id = int(std::size(seed));
    int n = 0;
    for (const Row &r : seed) {
        // The first two rows are "today"; pin them a few hours back so tests never see the future.
        qint64 t = n < 2 ? QDateTime::currentMSecsSinceEpoch() - (n == 0 ? 25 : 190) * 60 * 1000
                         : at(r.days, r.h, r.m);
        rowsOut.append(QVariantMap { { "id", id-- }, { "number", r.number }, { "name", r.name },
                                     { "direction", r.dir }, { "time", t }, { "duration", r.dur } });
        ++n;
    }
    setRows(rowsOut);
    m_nextId = int(std::size(seed)) + 1;
}

// ---------------------------------------------------------------------------------------------

CallLogFilter::CallLogFilter(QObject *parent)
    : QSortFilterProxyModel(parent)
{
    connect(this, &QAbstractItemModel::rowsInserted, this, &CallLogFilter::countChanged);
    connect(this, &QAbstractItemModel::rowsRemoved, this, &CallLogFilter::countChanged);
    connect(this, &QAbstractItemModel::modelReset, this, &CallLogFilter::countChanged);
}

void CallLogFilter::setSource(CallLog *s)
{
    if (s == m_source)
        return;
    m_source = s;
    setSourceModel(s);
    emit sourceChanged();
}

void CallLogFilter::setMissedOnly(bool on)
{
    if (on == m_missedOnly)
        return;
#if QT_VERSION >= QT_VERSION_CHECK(6, 10, 0)
    beginFilterChange();
    m_missedOnly = on;
    endFilterChange();
#else
    m_missedOnly = on;
    invalidateFilter();
#endif
    emit missedOnlyChanged();
}

bool CallLogFilter::filterAcceptsRow(int row, const QModelIndex &) const
{
    if (!m_missedOnly || !m_source)
        return true;
    return m_source->get(row).value("direction").toString() == "missed";
}

QVariantMap CallLogFilter::get(int row) const
{
    const QModelIndex src = mapToSource(index(row, 0));
    return m_source && src.isValid() ? m_source->get(src.row()) : QVariantMap();
}

void CallLogFilter::removeAt(int row)
{
    const QModelIndex src = mapToSource(index(row, 0));
    if (m_source && src.isValid())
        m_source->removeAt(src.row());
}
