// SPDX-License-Identifier: GPL-3.0-or-later
#include "appsurfaceitem.h"

#include <QTouchEvent>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandSeat>
#include <QtWaylandCompositor/QWaylandSurface>

AppShellSurfaceItem::AppShellSurfaceItem(QQuickItem *parent)
    : QWaylandQuickShellSurfaceItem(parent)
{
}

bool AppShellSurfaceItem::deliverTouch(QWaylandQuickItem *item, QTouchEvent *event,
                                       QList<QPointer<QWaylandSeat>> *touching)
{
    if (!item || !item->surface() || !item->compositor() || !item->inputEventsEnabled()
        || !item->touchEventsEnabled())
        return false;
    // Surface units per item point; 1:1 means Qt's own path is already right.
    const QPointF unit = item->mapToSurface(QPointF(1000, 1000)) - item->mapToSurface(QPointF(0, 0));
    if (qAbs(unit.x() - 1000) < 0.5 && qAbs(unit.y() - 1000) < 0.5)
        return false;

    QWaylandSurface *surface = item->surface();
    QWaylandSeat *seat = item->compositor()->seatFor(event);
    if (!seat)
        return false;
    QWaylandClient *client = surface->client();

    if (event->type() == QEvent::TouchCancel) {
        seat->sendTouchCancelEvent(client);
        if (touching)
            touching->removeAll(seat);
        event->accept();
        return true;
    }

    const QList<QEventPoint> &points = event->points();
    if (points.isEmpty())
        return false;
    const QPointF first = points.first().position();
    if (event->type() == QEvent::TouchBegin && !item->inputRegionContains(first)) {
        event->ignore();
        return true;
    }

    event->accept();
    // As Qt does: give the view pointer focus first (sendMouseMoveEvent maps to surface itself).
    if (seat->mouseFocus() != item->view())
        seat->sendMouseMoveEvent(item->view(), first, item->mapToScene(first));
    for (const QEventPoint &tp : points) {
        if (tp.state() == QEventPoint::Stationary)
            continue;
        seat->sendTouchPointEvent(surface, tp.id(), item->mapToSurface(tp.position()),
                                  static_cast<Qt::TouchPointState>(tp.state()));
    }
    seat->sendTouchFrameEvent(client);

    if (touching) {
        if (event->type() == QEvent::TouchBegin && !touching->contains(seat))
            touching->append(seat);
        else if (event->type() == QEvent::TouchEnd)
            touching->removeAll(seat);
    }
    if (event->type() == QEvent::TouchBegin && item->focusOnClick())
        item->takeFocus(seat);
    return true;
}

void AppShellSurfaceItem::touchEvent(QTouchEvent *event)
{
    if (!deliverTouch(this, event, &m_touching))
        QWaylandQuickShellSurfaceItem::touchEvent(event);
}

void AppShellSurfaceItem::touchUngrabEvent()
{
    // Another item (a shell gesture) took the touch: the client must drop its touch sequence.
    if (surface() && inputEventsEnabled()) {
        for (const QPointer<QWaylandSeat> &seat : std::as_const(m_touching)) {
            if (seat)
                seat->sendTouchCancelEvent(surface()->client());
        }
    }
    m_touching.clear();
    QWaylandQuickShellSurfaceItem::touchUngrabEvent();
}

void AppShellSurfaceItem::itemChange(ItemChange change, const ItemChangeData &data)
{
    // autoCreatePopupItems makes plain ShellSurfaceItems as our children: map their touches too.
    if (change == ItemChildAddedChange)
        watchPopup(data.item);
    QWaylandQuickShellSurfaceItem::itemChange(change, data);
}

void AppShellSurfaceItem::watchPopup(QObject *child)
{
    auto *popup = qobject_cast<QWaylandQuickItem *>(child);
    if (!popup || qobject_cast<AppShellSurfaceItem *>(popup))
        return;
    popup->removeEventFilter(this);
    popup->installEventFilter(this);
}

bool AppShellSurfaceItem::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::ChildAdded: {
        // Nested popups (a submenu) are children of their parent popup item. ChildAdded
        // arrives from the child's QObject constructor, before it is a QWaylandQuickItem.
        QPointer<QObject> child = static_cast<QChildEvent *>(event)->child();
        QMetaObject::invokeMethod(this, [this, child] {
            if (child)
                watchPopup(child);
        }, Qt::QueuedConnection);
        break;
    }
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
    case QEvent::TouchCancel:
        return deliverTouch(qobject_cast<QWaylandQuickItem *>(watched), static_cast<QTouchEvent *>(event), nullptr);
    default:
        break;
    }
    return QWaylandQuickShellSurfaceItem::eventFilter(watched, event);
}
