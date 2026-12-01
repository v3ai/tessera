// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QSet>
#include <QtQml/qqmlregistration.h>

// Attached: lay a positioner out at once instead of at the next frame.
//   Column { KitLayout.immediate: true; ... }
// Column / Row position their children in the polish pass right before the next frame. Until then
// the children keep their old positions, so a tap that arrives before that frame (typing into a
// search field that shows or hides list sections, then tapping a result on a busy phone) is
// delivered against stale geometry and reaches no item. With `immediate` the positioner re-lays
// out synchronously whenever a child is added, removed, shown, hidden or resized, so geometry is
// always current when input arrives. GroupedList and ListSection use it.
class KitLayout : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("KitLayout is only available as an attached property")
    QML_ATTACHED(KitLayout)
    Q_PROPERTY(bool immediate READ immediate WRITE setImmediate NOTIFY immediateChanged)

public:
    explicit KitLayout(QObject *parent = nullptr);
    static KitLayout *qmlAttachedProperties(QObject *object);

    bool immediate() const { return m_immediate; }
    void setImmediate(bool on);

Q_SIGNALS:
    void immediateChanged();

private:
    void onChildrenChanged();
    void relayout();
    void unhookAll();

    QPointer<QQuickItem> m_item;
    QSet<QQuickItem *> m_hooked;
    bool m_immediate = false;
    bool m_busy = false;
    bool m_again = false;
};
