// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>


// Attached gesture hints for Kit gesture arbitration.
//   Item { KitGesture.claimsHorizontal: true }    // a horizontal drag starting here is ours:
//                                                 // no content back swipe from this item
// NavigationStack asks claimsAt() before it starts a back swipe from the page content. Besides
// items with the flag it recognises horizontal Flickables that can still scroll left, focused
// text inputs and the Kit's horizontal controls (Slider, Toggle, SegmentedControl, Stepper).
class KitGesture : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("KitGesture is only available as an attached property")
    QML_ATTACHED(KitGesture)
    Q_PROPERTY(bool claimsHorizontal READ claimsHorizontal WRITE setClaimsHorizontal NOTIFY claimsHorizontalChanged)

public:
    explicit KitGesture(QObject *parent = nullptr);
    static KitGesture *qmlAttachedProperties(QObject *object);

    bool claimsHorizontal() const { return m_claimsHorizontal; }
    void setClaimsHorizontal(bool on);

    // Does the topmost item chain under (x, y) (in `root` coordinates) want horizontal drags?
    Q_INVOKABLE bool claimsAt(QQuickItem *root, qreal x, qreal y) const;
    // Same test for one item, without descending.
    static bool itemClaims(QQuickItem *item);

Q_SIGNALS:
    void claimsHorizontalChanged();

private:
    bool m_claimsHorizontal = false;
};
