// SPDX-License-Identifier: GPL-3.0-or-later
#include "notificationmodel.h"

#include <algorithm>

QVariantMap Notification::toMap() const
{
    return {
        {QStringLiteral("id"), id},
        {QStringLiteral("appId"), appId},
        {QStringLiteral("appName"), appName},
        {QStringLiteral("summary"), summary},
        {QStringLiteral("body"), body},
        {QStringLiteral("iconName"), iconName},
        {QStringLiteral("imagePath"), imagePath},
        {QStringLiteral("category"), category},
        {QStringLiteral("group"), group},
        {QStringLiteral("appKey"), appKey},
        {QStringLiteral("thread"), thread},
        {QStringLiteral("level"), level},
        {QStringLiteral("hiddenBody"), hiddenBody},
        {QStringLiteral("seen"), seen},
        {QStringLiteral("silenced"), silenced},
        {QStringLiteral("time"), time},
        {QStringLiteral("urgency"), urgency},
        {QStringLiteral("actions"), actions},
        {QStringLiteral("transient"), transient},
        {QStringLiteral("resident"), resident},
        {QStringLiteral("silent"), silent},
        {QStringLiteral("expireTimeout"), expireTimeout},
        {QStringLiteral("expiresAt"), expiresAt},
    };
}

Notification Notification::fromMap(const QVariantMap &m)
{
    Notification n;
    n.id = m.value(QStringLiteral("id")).toUInt();
    n.appId = m.value(QStringLiteral("appId")).toString();
    n.appName = m.value(QStringLiteral("appName")).toString();
    n.summary = m.value(QStringLiteral("summary")).toString();
    n.body = m.value(QStringLiteral("body")).toString();
    n.iconName = m.value(QStringLiteral("iconName")).toString();
    n.imagePath = m.value(QStringLiteral("imagePath")).toString();
    n.category = m.value(QStringLiteral("category")).toString();
    n.group = m.value(QStringLiteral("group")).toString();
    n.appKey = m.value(QStringLiteral("appKey")).toString();
    if (n.appKey.isEmpty())
        n.appKey = n.appId.isEmpty() ? n.appName : n.appId;
    n.thread = m.value(QStringLiteral("thread")).toString();
    n.level = m.value(QStringLiteral("level"), QStringLiteral("active")).toString();
    n.hiddenBody = m.value(QStringLiteral("hiddenBody")).toString();
    n.seen = m.value(QStringLiteral("seen")).toBool();
    n.silenced = m.value(QStringLiteral("silenced")).toBool();
    n.time = m.value(QStringLiteral("time")).toDateTime();
    n.urgency = qBound(0, m.value(QStringLiteral("urgency"), 1).toInt(), 2);
    n.actions = m.value(QStringLiteral("actions")).toList();
    n.transient = m.value(QStringLiteral("transient")).toBool();
    n.resident = m.value(QStringLiteral("resident")).toBool();
    n.silent = m.value(QStringLiteral("silent")).toBool();
    n.expireTimeout = m.value(QStringLiteral("expireTimeout"), -1).toInt();
    n.expiresAt = m.value(QStringLiteral("expiresAt")).toLongLong();
    return n;
}

// ------------------------------------------------------------ NotificationModel

NotificationModel::NotificationModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int NotificationModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

QHash<int, QByteArray> NotificationModel::roleNames() const
{
    return {
        {IdRole, "id"}, {AppIdRole, "appId"}, {AppNameRole, "appName"}, {SummaryRole, "summary"},
        {BodyRole, "body"}, {IconNameRole, "iconName"}, {ImagePathRole, "imagePath"},
        {CategoryRole, "category"}, {GroupRole, "group"}, {TimeRole, "time"}, {UrgencyRole, "urgency"},
        {ActionsRole, "actions"}, {TransientRole, "transient"}, {ResidentRole, "resident"},
        {SilentRole, "silent"}, {AppKeyRole, "appKey"}, {ThreadRole, "thread"}, {LevelRole, "level"},
        {HiddenBodyRole, "hiddenBody"}, {SeenRole, "seen"}, {SilencedRole, "silenced"},
    };
}

QVariant NotificationModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_items.size())
        return {};
    const Notification &n = m_items.at(index.row());
    switch (role) {
    case IdRole: return n.id;
    case AppIdRole: return n.appId;
    case AppNameRole: return n.appName;
    case SummaryRole: return n.summary;
    case BodyRole: return n.body;
    case IconNameRole: return n.iconName;
    case ImagePathRole: return n.imagePath;
    case CategoryRole: return n.category;
    case GroupRole: return n.group;
    case TimeRole: return n.time;
    case UrgencyRole: return n.urgency;
    case ActionsRole: return n.actions;
    case TransientRole: return n.transient;
    case ResidentRole: return n.resident;
    case SilentRole: return n.silent;
    case AppKeyRole: return n.appKey;
    case ThreadRole: return n.thread;
    case LevelRole: return n.level;
    case HiddenBodyRole: return n.hiddenBody;
    case SeenRole: return n.seen;
    case SilencedRole: return n.silenced;
    default: return {};
    }
}

int NotificationModel::indexOfId(uint id) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items.at(i).id == id)
            return i;
    return -1;
}

QVariantMap NotificationModel::get(int row) const
{
    if (row < 0 || row >= m_items.size())
        return {};
    return m_items.at(row).toMap();
}

void NotificationModel::prepend(const Notification &n)
{
    beginInsertRows({}, 0, 0);
    m_items.prepend(n);
    endInsertRows();
    Q_EMIT countChanged();
}

void NotificationModel::replace(int row, const Notification &n)
{
    if (row < 0 || row >= m_items.size())
        return;
    if (row != 0) {
        beginMoveRows({}, row, row, {}, 0);
        m_items.move(row, 0);
        endMoveRows();
    }
    m_items[0] = n;
    Q_EMIT dataChanged(index(0), index(0));
}

void NotificationModel::removeAt(int row)
{
    if (row < 0 || row >= m_items.size())
        return;
    beginRemoveRows({}, row, row);
    m_items.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
}

void NotificationModel::clearAll()
{
    if (m_items.isEmpty())
        return;
    beginResetModel();
    m_items.clear();
    endResetModel();
    Q_EMIT countChanged();
}

int NotificationModel::setSeen(const QList<int> &rows)
{
    int changed = 0;
    int first = -1, last = -1;
    for (int row : rows) {
        if (row < 0 || row >= m_items.size() || m_items.at(row).seen)
            continue;
        m_items[row].seen = true;
        ++changed;
        first = first < 0 ? row : qMin(first, row);
        last = qMax(last, row);
    }
    if (changed > 0)
        Q_EMIT dataChanged(index(first), index(last), {SeenRole});
    return changed;
}

// ------------------------------------------------------- NotificationGroupModel

bool NotificationGroupModel::Group::sameAs(const Group &o) const
{
    return key == o.key && groupKey == o.groupKey && history == o.history && appKey == o.appKey && appId == o.appId && appName == o.appName && iconName == o.iconName
           && count == o.count && urgency == o.urgency && latestTime == o.latestTime
           && latestSummary == o.latestSummary && latestBody == o.latestBody && items == o.items;
}

NotificationGroupModel::NotificationGroupModel(NotificationModel *source, Filter filter, QObject *parent)
    : QAbstractListModel(parent)
    , m_source(source)
    , m_filter(filter)
{
    auto rb = [this] { rebuild(); };
    connect(source, &QAbstractItemModel::rowsInserted, this, rb);
    connect(source, &QAbstractItemModel::rowsRemoved, this, rb);
    connect(source, &QAbstractItemModel::rowsMoved, this, rb);
    connect(source, &QAbstractItemModel::dataChanged, this, rb);
    connect(source, &QAbstractItemModel::modelReset, this, rb);
    rebuild();
}

int NotificationGroupModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_groups.size());
}

QHash<int, QByteArray> NotificationGroupModel::roleNames() const
{
    return {
        {KeyRole, "key"}, {AppIdRole, "appId"}, {AppNameRole, "appName"}, {IconNameRole, "iconName"},
        {CountRole, "count"}, {LatestTimeRole, "latestTime"}, {LatestSummaryRole, "latestSummary"},
        {LatestBodyRole, "latestBody"}, {UrgencyRole, "urgency"}, {ItemsRole, "items"},
        {GroupKeyRole, "groupKey"}, {HistoryRole, "history"}, {AppKeyRole, "appKey"},
    };
}

QVariant NotificationGroupModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_groups.size())
        return {};
    const Group &g = m_groups.at(index.row());
    switch (role) {
    case KeyRole: return g.key;
    case AppIdRole: return g.appId;
    case AppNameRole: return g.appName;
    case IconNameRole: return g.iconName;
    case CountRole: return g.count;
    case LatestTimeRole: return g.latestTime;
    case LatestSummaryRole: return g.latestSummary;
    case LatestBodyRole: return g.latestBody;
    case UrgencyRole: return g.urgency;
    case ItemsRole: return g.items;
    case GroupKeyRole: return g.groupKey;
    case HistoryRole: return g.history;
    case AppKeyRole: return g.appKey;
    default: return {};
    }
}

QVariantMap NotificationGroupModel::get(int row) const
{
    if (row < 0 || row >= m_groups.size())
        return {};
    const Group &g = m_groups.at(row);
    return {{QStringLiteral("key"), g.key}, {QStringLiteral("appId"), g.appId},
            {QStringLiteral("appName"), g.appName}, {QStringLiteral("iconName"), g.iconName},
            {QStringLiteral("count"), g.count}, {QStringLiteral("latestTime"), g.latestTime},
            {QStringLiteral("latestSummary"), g.latestSummary}, {QStringLiteral("latestBody"), g.latestBody},
            {QStringLiteral("urgency"), g.urgency}, {QStringLiteral("items"), g.items},
            {QStringLiteral("groupKey"), g.groupKey}, {QStringLiteral("history"), g.history},
            {QStringLiteral("appKey"), g.appKey}};
}

QList<NotificationGroupModel::Group> NotificationGroupModel::compute() const
{
    QList<Group> out;
    // One pass per section: recent (not seen) first, then history (seen). All has a single pass.
    const QList<bool> passes = m_filter == All ? QList<bool>{false}
                               : m_filter == Recent ? QList<bool>{false}
                               : m_filter == History ? QList<bool>{true}
                                                     : QList<bool>{false, true};
    for (const bool historyPass : passes) {
        const qsizetype passStart = out.size();
        for (const Notification &n : m_source->items()) {
            if (n.transient || (m_filter != All && n.seen != historyPass))
                continue;
            const QString key = (m_filter == Sections && historyPass) ? n.group + QStringLiteral("#history") : n.group;
            auto it = std::find_if(out.begin() + passStart, out.end(), [&](const Group &g) { return g.key == key; });
            if (it == out.end()) {
                Group g;
                g.key = key;
                g.groupKey = n.group;
                g.history = historyPass;
                g.appId = n.appId;
                g.appName = n.appName;
                g.appKey = n.appKey;
                g.iconName = n.iconName;
                g.latestTime = n.time;
                g.latestSummary = n.summary;
                g.latestBody = n.body;
                out.append(g);
                it = out.end() - 1;
            }
            it->count++;
            it->urgency = qMax(it->urgency, n.urgency);
            if (it->iconName.isEmpty())
                it->iconName = n.iconName;
            it->items.append(n.toMap());
        }
    }
    return out;
}

void NotificationGroupModel::rebuild()
{
    const QList<Group> fresh = compute();
    auto indexOfKey = [](const QList<Group> &l, const QString &key, int from) {
        for (int i = from; i < l.size(); ++i)
            if (l.at(i).key == key)
                return i;
        return -1;
    };
    const int before = int(m_groups.size());

    for (int i = int(m_groups.size()) - 1; i >= 0; --i) {
        if (indexOfKey(fresh, m_groups.at(i).key, 0) < 0) {
            beginRemoveRows({}, i, i);
            m_groups.removeAt(i);
            endRemoveRows();
        }
    }
    for (int i = 0; i < fresh.size(); ++i) {
        if (i < m_groups.size() && m_groups.at(i).key == fresh.at(i).key) {
            if (!m_groups.at(i).sameAs(fresh.at(i))) {
                m_groups[i] = fresh.at(i);
                Q_EMIT dataChanged(index(i), index(i));
            }
            continue;
        }
        const int j = indexOfKey(m_groups, fresh.at(i).key, i + 1);
        if (j < 0) {
            beginInsertRows({}, i, i);
            m_groups.insert(i, fresh.at(i));
            endInsertRows();
        } else {
            beginMoveRows({}, j, j, {}, i);
            m_groups.move(j, i);
            endMoveRows();
            m_groups[i] = fresh.at(i);
            Q_EMIT dataChanged(index(i), index(i));
        }
    }
    if (before != m_groups.size())
        Q_EMIT countChanged();
}
