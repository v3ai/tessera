// SPDX-License-Identifier: GPL-3.0-or-later
// Base for the Wi-Fi and Bluetooth list models: replaces its contents with a
// new, already sorted list while keeping row identity (rows are matched by a
// key), so views animate inserts/removes/moves instead of resetting.
#pragma once

#include <QAbstractListModel>
#include <QList>

class KeyedListModel : public QAbstractListModel
{
protected:
    using QAbstractListModel::QAbstractListModel;

    // `eq(a, b)` tells whether two rows with the same key are identical (no dataChanged then).
    template<class T, class KeyFn, class EqFn>
    void reconcile(QList<T> &cur, const QList<T> &target, KeyFn key, EqFn eq)
    {
        // 1. drop rows whose key is gone
        for (int i = int(cur.size()) - 1; i >= 0; --i) {
            bool found = false;
            for (const T &t : target)
                if (key(t) == key(cur[i])) { found = true; break; }
            if (!found) {
                beginRemoveRows({}, i, i);
                cur.removeAt(i);
                endRemoveRows();
            }
        }
        // 2. walk the target order: update, move or insert
        for (int i = 0; i < target.size(); ++i) {
            const T &t = target[i];
            int at = -1;
            for (int j = i; j < cur.size(); ++j)
                if (key(cur[j]) == key(t)) { at = j; break; }
            if (at < 0) {
                beginInsertRows({}, i, i);
                cur.insert(i, t);
                endInsertRows();
                continue;
            }
            if (at != i) {
                beginMoveRows({}, at, at, {}, i);
                cur.move(at, i);
                endMoveRows();
            }
            if (!eq(cur[i], t)) {
                cur[i] = t;
                Q_EMIT dataChanged(index(i), index(i));
            }
        }
    }
};
