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

bool KitGesture::claimsAt(QQuickItem *root, qreal x, qreal y) const
{
    QQuickItem *it = root;
    QPointF p(x, y);
    int guard = 0;
    while (it && guard++ < 256) {
        if (it != root && itemClaims(it))
            return true;
        QQuickItem *child = it->childAt(p.x(), p.y());
        if (!child)
            break;
        p = it->mapToItem(child, p);
        it = child;
    }
    return false;
}
