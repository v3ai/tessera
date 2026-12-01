// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitlayout.h"

#include <QMetaObject>

KitLayout::KitLayout(QObject *parent)
    : QObject(parent)
    , m_item(qobject_cast<QQuickItem *>(parent))
{
}

KitLayout *KitLayout::qmlAttachedProperties(QObject *object)
{
    return new KitLayout(object);
}

void KitLayout::setImmediate(bool on)
{
    if (m_immediate == on)
        return;
    m_immediate = on;
    if (m_item) {
        if (on) {
            connect(m_item, &QQuickItem::childrenChanged, this, &KitLayout::onChildrenChanged);
            connect(m_item, &QQuickItem::visibleChildrenChanged, this, &KitLayout::relayout);
            onChildrenChanged();
        } else {
            disconnect(m_item, nullptr, this, nullptr);
            unhookAll();
        }
    }
    Q_EMIT immediateChanged();
}

void KitLayout::unhookAll()
{
    for (QQuickItem *c : std::as_const(m_hooked))
        disconnect(c, nullptr, this, nullptr);
    m_hooked.clear();
}

void KitLayout::onChildrenChanged()
{
    if (!m_item)
        return;
    const QList<QQuickItem *> kids = m_item->childItems();
    // Drop children that left (reparented); destroyed ones remove themselves.
    const QSet<QQuickItem *> now(kids.begin(), kids.end());
    for (auto it = m_hooked.begin(); it != m_hooked.end();) {
        if (!now.contains(*it)) {
            disconnect(*it, nullptr, this, nullptr);
            it = m_hooked.erase(it);
        } else {
            ++it;
        }
    }
    for (QQuickItem *c : kids) {
        if (m_hooked.contains(c))
            continue;
        m_hooked.insert(c);
        connect(c, &QQuickItem::heightChanged, this, &KitLayout::relayout);
        connect(c, &QQuickItem::widthChanged, this, &KitLayout::relayout);
        connect(c, &QQuickItem::visibleChanged, this, &KitLayout::relayout);
        connect(c, &QObject::destroyed, this, [this, c] { m_hooked.remove(c); });
    }
    relayout();
}

void KitLayout::relayout()
{
    if (!m_item || !m_immediate)
        return;
    if (m_item->metaObject()->indexOfMethod("forceLayout()") < 0)
        return;     // not a positioner
    if (m_busy) {
        m_again = true;
        return;
    }
    m_busy = true;
    // forceLayout() (Column, Row, Grid, Flow) positions now if anything changed since the last pass.
    int rounds = 0;
    do {
        m_again = false;
        QMetaObject::invokeMethod(m_item, "forceLayout", Qt::DirectConnection);
    } while (m_again && ++rounds < 4);
    m_busy = false;
}
