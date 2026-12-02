// SPDX-License-Identifier: GPL-3.0-or-later
#include "itemsearch.h"

namespace {

void collect(QQuickItem *item, const QString &name, QList<QQuickItem *> &out, bool firstOnly)
{
    if (item->objectName() == name) {
        out << item;
        if (firstOnly)
            return;
    }
    const QList<QQuickItem *> kids = item->childItems();
    for (QQuickItem *c : kids) {
        collect(c, name, out, firstOnly);
        if (firstOnly && !out.isEmpty())
            return;
    }
}

} // namespace

ItemSearch::ItemSearch(QObject *parent)
    : QObject(parent)
{
}

QList<QQuickItem *> ItemSearch::findAll(QQuickItem *root, const QString &name) const
{
    QList<QQuickItem *> out;
    if (root)
        collect(root, name, out, false);
    return out;
}

QQuickItem *ItemSearch::findFirst(QQuickItem *root, const QString &name) const
{
    QList<QQuickItem *> out;
    if (root)
        collect(root, name, out, true);
    return out.value(0);
}

bool ItemSearch::insideNamed(QQuickItem *item, const QString &name, QQuickItem *stop) const
{
    for (QQuickItem *p = item; p; p = p->parentItem()) {
        if (p->objectName() == name)
            return true;
        if (p == stop)
            break;
    }
    return false;
}
