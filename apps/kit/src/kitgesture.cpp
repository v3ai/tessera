// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitgesture.h"

#include <QQmlEngine>
#include <QQuickItem>
#include <QtQml/qqml.h>

KitGesture::KitGesture(QObject *parent)
    : QObject(parent)
{
}

KitGesture *KitGesture::qmlAttachedProperties(QObject *object)
{
    return new KitGesture(object);
}

void KitGesture::setClaimsHorizontal(bool on)
{
    if (m_claimsHorizontal == on)
        return;
    m_claimsHorizontal = on;
    Q_EMIT claimsHorizontalChanged();
}

static bool isKitControl(const QQuickItem *item)
{
    // QML types defined in the Kit: Slider_QMLTYPE_12, Toggle_QMLTYPE_3, ...
    const QByteArray cls = item->metaObject()->className();
    static const char *const names[] = {"Slider_QMLTYPE", "Toggle_QMLTYPE", "SegmentedControl_QMLTYPE",
                                        "Stepper_QMLTYPE", "SectionIndex_QMLTYPE"};
    for (const char *n : names) {
        if (cls.startsWith(n))
            return true;
    }
    return false;
}

bool KitGesture::itemClaims(QQuickItem *item)
{
    if (!item)
        return false;
    if (auto *a = qobject_cast<KitGesture *>(qmlAttachedPropertiesObject<KitGesture>(item, false));
        a && a->claimsHorizontal())
        return true;
    if (isKitControl(item))
        return true;
    // Horizontal Flickable that can still scroll towards its start.
    const QVariant dir = item->property("flickableDirection");
    if (dir.isValid()) {
        const qreal contentX = item->property("contentX").toReal();
        const qreal originX = item->property("originX").toReal();
        const qreal contentWidth = item->property("contentWidth").toReal();
        if (contentWidth > item->width() + 1 && contentX > originX + 0.5)
            return true;
    }
    // Text being edited or selected.
    if (item->property("cursorPosition").isValid() && (item->hasActiveFocus()
            || !item->property("selectedText").toString().isEmpty()))
        return true;
    return false;
}

// Every visible item under the point counts, not only the topmost child at each level: pages hold
// full-size helper items (bar layers, loaders) above their content, and a childAt() walk would stop
// in those and never reach the slider or viewer underneath.
static bool claimsBelow(QQuickItem *item, const QPointF &p, int depth)
{
    if (depth > 64)
        return false;
    const bool inside = item->contains(p);
    if (item->clip() && !inside)
        return false;
    const QList<QQuickItem *> kids = item->childItems();
    for (QQuickItem *child : kids) {
        if (!child->isVisible() || !child->isEnabled())
            continue;
        const QPointF cp = item->mapToItem(child, p);
        if (child->contains(cp) && KitGesture::itemClaims(child))
            return true;
        if (claimsBelow(child, cp, depth + 1))
            return true;
    }
    return false;
}

bool KitGesture::claimsAt(QQuickItem *root, qreal x, qreal y) const
{
    return root && claimsBelow(root, QPointF(x, y), 0);
}
