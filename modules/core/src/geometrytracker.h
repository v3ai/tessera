// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QPointF>
#include <QRectF>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

class QQuickWindow;

// GeometryTracker - where `item` lies in `source`, kept up to date without per-frame JS.
//
//   GeometryTracker { item: root; source: Backdrops.underlay; active: root.visible; pad: 24 }
//
// Outputs:
//  * `rect`: the part of `source` to capture for a blur behind `item`: item bounds (moved to a
//    multiple of `snap` when snap > 0) grown by `pad`, clamped to the source, at least 1 x 1.
//  * `offset`: where `rect` starts relative to the item's top-left.
//  * `area`: the item's bounds in source coordinates divided by the source's size (0..1 when the
//    item lies inside it).
//
// The tracker listens to the geometry, scale, rotation, transform origin, transform objects
// (Translate, Scale, Rotation...) and parent of `item` and of every ancestor between `item`
// and `source` (and of `source` itself): only when one of them changes is the mapping computed
// again, once per frame, in QQuickWindow::afterAnimating (before polish and sync, so the
// frame already uses it). While nothing moves it costs nothing, and while `active` is false it
// listens to nothing. Changes of the item's own size are applied at once; `update()` computes
// the outputs right now.
//
// Before the first computation (and while there is no source) `rect` is the item's bounds and
// `offset` is (-pad, -pad).
class GeometryTracker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickItem *item READ item WRITE setItem NOTIFY itemChanged)
    Q_PROPERTY(QQuickItem *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(qreal pad READ pad WRITE setPad NOTIFY padChanged)
    Q_PROPERTY(qreal snap READ snap WRITE setSnap NOTIFY snapChanged)
    Q_PROPERTY(QRectF rect READ rect NOTIFY rectChanged)
    Q_PROPERTY(QPointF offset READ offset NOTIFY offsetChanged)
    Q_PROPERTY(QRectF area READ area NOTIFY areaChanged)

public:
    explicit GeometryTracker(QObject *parent = nullptr);

    QQuickItem *item() const { return m_item; }
    void setItem(QQuickItem *item);
    QQuickItem *source() const { return m_source; }
    void setSource(QQuickItem *source);
    bool active() const { return m_active; }
    void setActive(bool on);
    qreal pad() const { return m_pad; }
    void setPad(qreal pad);
    qreal snap() const { return m_snap; }
    void setSnap(qreal snap);
    QRectF rect() const { return m_rect; }
    QPointF offset() const { return m_offset; }
    QRectF area() const { return m_area; }

    Q_INVOKABLE void update();

Q_SIGNALS:
    void itemChanged();
    void sourceChanged();
    void activeChanged();
    void padChanged();
    void snapChanged();
    void rectChanged();
    void offsetChanged();
    void areaChanged();

private Q_SLOTS:
    void markDirty();
    void flush();
    void rewatch();
    void itemSizeChanged();

private:
    void unwatch();
    void watch();
    void watchItem(QQuickItem *it);
    void setRect(const QRectF &r);
    void setOffset(const QPointF &p);
    void setArea(const QRectF &a);
    void setFallback();

    QPointer<QQuickItem> m_item;
    QPointer<QQuickItem> m_source;
    QPointer<QQuickWindow> m_window;
    bool m_active = false;
    bool m_dirty = false;
    bool m_computed = false;
    qreal m_pad = 0;
    qreal m_snap = 0;
    QRectF m_rect;
    QPointF m_offset;
    QRectF m_area = QRectF(0, 0, 1, 1);
    QList<QPointer<QObject>> m_watched;
};
