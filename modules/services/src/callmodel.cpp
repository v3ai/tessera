// SPDX-License-Identifier: GPL-3.0-or-later
#include "callmodel.h"

CallModel::CallModel(QObject *parent)
    : QAbstractListModel(parent)
{
    m_clock.start();
    m_ticker.setInterval(1000);
    m_ticker.setTimerType(Qt::CoarseTimer);
    connect(&m_ticker, &QTimer::timeout, this, &CallModel::tick);
}

int CallModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_calls.size());
}

int CallModel::durationOf(int row) const
{
    const Entry &e = m_calls.at(row);
    if (e.activeSinceMs < 0 || e.info.state == QLatin1String("ended"))
        return 0;
    return int((now() - e.activeSinceMs) / 1000);
}

QVariant CallModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_calls.size())
        return {};
    const Entry &e = m_calls.at(index.row());
    switch (role) {
    case IdRole: return e.info.id;
    case NumberRole: return e.info.number;
    case NameRole: return e.info.name;
    case StateRole: return e.info.state;
    case DirectionRole: return e.info.direction;
    case StartedAtRole: return e.info.startedAt;
    case DurationRole: return durationOf(index.row());
    case HeldRole: return e.info.state == QLatin1String("held");
    }
    return {};
}

QHash<int, QByteArray> CallModel::roleNames() const
{
    return {{IdRole, "id"}, {NumberRole, "number"}, {NameRole, "name"}, {StateRole, "state"},
            {DirectionRole, "direction"}, {StartedAtRole, "startedAt"},
            {DurationRole, "duration"}, {HeldRole, "held"}};
}

QVariantMap CallModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_calls.size())
        return m;
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

int CallModel::indexOf(const QString &id) const
{
    for (int i = 0; i < m_calls.size(); ++i)
        if (m_calls.at(i).info.id == id)
            return i;
    return -1;
}

void CallModel::upsert(const CallInfo &call)
{
    if (call.state == QLatin1String("ended")) {
        remove(call.id);
        return;
    }
    const int row = indexOf(call.id);
    CallInfo c = call;
    if (!c.startedAt.isValid())
        c.startedAt = QDateTime::currentDateTime();
    if (row < 0) {
        beginInsertRows({}, int(m_calls.size()), int(m_calls.size()));
        Entry e;
        e.info = c;
        if (c.state == QLatin1String("active") || c.state == QLatin1String("held"))
            e.activeSinceMs = now();
        m_calls.append(e);
        endInsertRows();
        Q_EMIT countChanged();
    } else {
        Entry &e = m_calls[row];
        const bool wasConnected = e.activeSinceMs >= 0;
        if (e.info.name.isEmpty() == false && c.name.isEmpty())
            c.name = e.info.name;
        if (c.startedAt.isValid() && e.info.startedAt.isValid())
            c.startedAt = e.info.startedAt;
        e.info = c;
        if (!wasConnected && (c.state == QLatin1String("active") || c.state == QLatin1String("held")))
            e.activeSinceMs = now();
        Q_EMIT dataChanged(index(row), index(row));
    }
    bool anyConnected = false;
    for (const Entry &e : std::as_const(m_calls))
        anyConnected |= e.activeSinceMs >= 0;
    if (anyConnected && !m_ticker.isActive())
        m_ticker.start();
}

void CallModel::remove(const QString &id)
{
    const int row = indexOf(id);
    if (row < 0)
        return;
    beginRemoveRows({}, row, row);
    m_calls.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    if (m_calls.isEmpty())
        m_ticker.stop();
}

void CallModel::clear()
{
    if (m_calls.isEmpty())
        return;
    beginResetModel();
    m_calls.clear();
    endResetModel();
    m_ticker.stop();
    Q_EMIT countChanged();
}

void CallModel::advanceClock(qint64 ms)
{
    m_offsetMs += ms;
    tick();
}

void CallModel::tick()
{
    if (m_calls.isEmpty())
        return;
    for (int i = 0; i < m_calls.size(); ++i)
        if (m_calls.at(i).activeSinceMs >= 0)
            Q_EMIT dataChanged(index(i), index(i), {DurationRole});
    Q_EMIT durationTick();
}
