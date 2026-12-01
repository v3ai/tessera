// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QPointer>
#include <QtQml/qqmlregistration.h>
#include <QtWaylandCompositor/QWaylandQuickShellSurfaceItem>

class QWaylandSeat;
class QWaylandQuickItem;
class QTouchEvent;

// AppShellSurfaceItem — ShellSurfaceItem with touch points in surface coordinates.
//
// QWaylandQuickItem maps mouse positions into surface units (mapToSurface) but forwards
// touch points in item coordinates unchanged. With a fractional device scale the two
// differ: on the FP4 one surface unit is drawn as output.scaleFactor / dpr = 3 / 2.75
// points, so a tap 700 pt down the window reached the client at 763 pt, increasingly
// lower and further right than the finger. This item sends every touch point through
// mapToSurface; popups the item creates (xdg_popup menus) get the same mapping. When
// the item draws surface units 1:1 the stock Qt path is used unchanged.
class AppShellSurfaceItem : public QWaylandQuickShellSurfaceItem
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit AppShellSurfaceItem(QQuickItem *parent = nullptr);

    // Sends a touch event on `item` to its client in surface coordinates. Returns false
    // (nothing sent) when the item maps 1:1 or cannot take touch input, so the caller can
    // fall back to Qt's own delivery. Public for the tests.
    static bool deliverTouch(QWaylandQuickItem *item, QTouchEvent *event, QList<QPointer<QWaylandSeat>> *touching);

protected:
    void touchEvent(QTouchEvent *event) override;
    void touchUngrabEvent() override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void watchPopup(QObject *child);

    QList<QPointer<QWaylandSeat>> m_touching;
};
