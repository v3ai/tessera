// SPDX-License-Identifier: GPL-3.0-or-later
#include "librarycardmodel.h"

#include <QVariantMap>
#include <algorithm>

LibraryCardModel::LibraryCardModel(QObject *parent) : QAbstractListModel(parent) {}

int LibraryCardModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_cards.size());
}

QVariant LibraryCardModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_cards.size())
        return {};
    const Card &c = m_cards.at(index.row());
    switch (role) {
    case CardIdRole: return c.id;
    case TitleRole: return c.title;
    case AppsRole: return c.apps;
    case LaunchOnlyRole: return c.launchOnly;
    default: return {};
    }
}

QHash<int, QByteArray> LibraryCardModel::roleNames() const
{
    return { { CardIdRole, "cardId" }, { TitleRole, "title" }, { AppsRole, "apps" },
             { LaunchOnlyRole, "launchOnly" } };
}

QStringList LibraryCardModel::sortedIds(const QVariantList &apps)
{
    QStringList ids;
    for (const QVariant &a : apps)
        ids << a.toMap().value(QStringLiteral("appId")).toString();
    ids.sort();
    return ids;
}

void LibraryCardModel::setCards(const QVariantList &cards)
{
    QList<Card> target;
    for (const QVariant &v : cards) {
        const QVariantMap m = v.toMap();
        target.append({ m.value(QStringLiteral("id")).toString(), m.value(QStringLiteral("title")).toString(),
                        m.value(QStringLiteral("apps")).toList(), m.value(QStringLiteral("launchOnly")).toBool() });
    }

    bool content = false;
    const int oldCount = int(m_cards.size());

    for (int i = 0; i < target.size(); ++i) {
        int j = -1;
        for (int k = i; k < m_cards.size(); ++k)
            if (m_cards.at(k).id == target.at(i).id) { j = k; break; }
        if (j < 0) {
            beginInsertRows({}, i, i);
            m_cards.insert(i, target.at(i));
            endInsertRows();
            content = true;
        } else if (j != i) {
            beginMoveRows({}, j, j, {}, i);
            m_cards.move(j, i);
            endMoveRows();
        }
        Card &cur = m_cards[i];
        const Card &want = target.at(i);
        QList<int> roles;
        if (cur.title != want.title) roles << TitleRole;
        if (cur.launchOnly != want.launchOnly) roles << LaunchOnlyRole;
        if (cur.apps != want.apps) {
            roles << AppsRole;
            if (!want.launchOnly && sortedIds(cur.apps) != sortedIds(want.apps)) content = true;
        }
        if (cur.title != want.title || cur.launchOnly != want.launchOnly)
            content = true;
        if (!roles.isEmpty()) {
            cur = want;
            Q_EMIT dataChanged(index(i), index(i), roles);
        }
    }
    if (m_cards.size() > target.size()) {
        beginRemoveRows({}, int(target.size()), int(m_cards.size()) - 1);
        m_cards.erase(m_cards.begin() + target.size(), m_cards.end());
        endRemoveRows();
        content = true;
    }
    if (oldCount != m_cards.size())
        Q_EMIT countChanged();
    if (content)
        Q_EMIT contentChanged();
}
