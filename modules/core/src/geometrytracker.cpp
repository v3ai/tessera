// SPDX-License-Identifier: GPL-3.0-or-later
#include "geometrytracker.h"

#include <QMetaMethod>
#include <QMetaProperty>
#include <QQuickWindow>
#include <QSet>

#include <algorithm>
#include <cmath>

GeometryTracker::GeometryTracker(QObject *parent)
    : QObject(parent)
    , m_offset(0, 0)
{
}

void GeometryTracker::setItem(QQuickItem *item)
{
    if (m_item == item)
        return;
    unwatch();
    if (m_item) {
        disconnect(m_item, &QQuickItem::widthChanged, this, &GeometryTracker::itemSizeChanged);
        disconnect(m_item, &QQuickItem::heightChanged, this, &GeometryTracker::itemSizeChanged);
    }
    m_item = item;
    m_computed = false;
    if (m_item) {
        connect(m_item, &QQuickItem::widthChanged, this, &GeometryTracker::itemSizeChanged);
        connect(m_item, &QQuickItem::heightChanged, this, &GeometryTracker::itemSizeChanged);
    }
    Q_EMIT itemChanged();
    watch();
    update();
}

void GeometryTracker::setSource(QQuickItem *source)
{
    if (m_source == source)
        return;
    unwatch();
    m_source = source;
    Q_EMIT sourceChanged();
    watch();
    update();
}

void GeometryTracker::setActive(bool on)
{
    if (m_active == on)
        return;
    m_active = on;
    if (on) {
        watch();
        update();
    } else {
        unwatch();
        m_dirty = false;
    }
    Q_EMIT activeChanged();
}

void GeometryTracker::setPad(qreal pad)
{
    if (m_pad == pad)
        return;
    m_pad = pad;
    Q_EMIT padChanged();
    update();
}

void GeometryTracker::setSnap(qreal snap)
{
    if (m_snap == snap)
        return;
    m_snap = snap;
    Q_EMIT snapChanged();
    update();
}

void GeometryTracker::setRect(const QRectF &r)
{
    if (m_rect == r)
        return;
    m_rect = r;
    Q_EMIT rectChanged();
}

void GeometryTracker::setOffset(const QPointF &p)
{
    if (m_offset == p)
        return;
    m_offset = p;
    Q_EMIT offsetChanged();
}

void GeometryTracker::setArea(const QRectF &a)
{
    if (m_area == a)
        return;
    m_area = a;
    Q_EMIT areaChanged();
}

void GeometryTracker::setFallback()
{
    setRect(m_item ? QRectF(0, 0, m_item->width(), m_item->height()) : QRectF());
    setOffset(QPointF(-m_pad, -m_pad));
}

void GeometryTracker::itemSizeChanged()
{
    update();
}

void GeometryTracker::unwatch()
{
    for (const QPointer<QObject> &o : std::as_const(m_watched)) {
        if (!o)
            continue;
        if (auto *it = qobject_cast<QQuickItem *>(o)) {
            disconnect(it, &QQuickItem::xChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::yChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::widthChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::heightChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::scaleChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::rotationChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::transformOriginChanged, this, &GeometryTracker::markDirty);
            disconnect(it, &QQuickItem::parentChanged, this, &GeometryTracker::rewatch);
            disconnect(it, &QQuickItem::windowChanged, this, &GeometryTracker::rewatch);
        } else {
            disconnect(o, nullptr, this, nullptr);
        }
    }
    m_watched.clear();
    m_dirty = false;  // the pending flush (if any) is disconnected below
    if (m_window)
        disconnect(m_window, &QQuickWindow::afterAnimating, this, &GeometryTracker::flush);
    m_window = nullptr;
}

void GeometryTracker::watchItem(QQuickItem *it)
{
    if (m_watched.contains(it))
        return;
    m_watched.append(it);
    connect(it, &QQuickItem::xChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::yChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::widthChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::heightChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::scaleChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::rotationChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::transformOriginChanged, this, &GeometryTracker::markDirty);
    connect(it, &QQuickItem::parentChanged, this, &GeometryTracker::rewatch);
    connect(it, &QQuickItem::windowChanged, this, &GeometryTracker::rewatch);
    // Transform objects declared on the item (Translate, Scale, Rotation, Matrix4x4...): any
    // property of theirs that changes moves the item.
    static const int markDirtyIndex = staticMetaObject.indexOfSlot("markDirty()");
    const QMetaMethod markSlot = staticMetaObject.method(markDirtyIndex);
    for (QObject *child : it->children()) {
        bool isTransform = false;
        for (const QMetaObject *mo = child->metaObject(); mo && !isTransform; mo = mo->superClass())
            isTransform = qstrcmp(mo->className(), "QQuickTransform") == 0;
        if (!isTransform)
            continue;
        m_watched.append(child);
        const QMetaObject *mo = child->metaObject();
        for (int i = 0; i < mo->propertyCount(); ++i) {
            const QMetaProperty prop = mo->property(i);
            if (prop.hasNotifySignal() && qstrcmp(prop.name(), "objectName") != 0)
                connect(child, prop.notifySignal(), this, markSlot);
        }
    }
}

// Listen to everything that moves `item` relative to `source`: the item, the ancestors of both up
// to (not including) their closest common ancestor, and the source itself (its size).
void GeometryTracker::watch()
{
    if (!m_active || !m_item || !m_source)
        return;
    QSet<QQuickItem *> sourceChain;
    for (QQuickItem *s = m_source; s; s = s->parentItem())
        sourceChain.insert(s);
    QQuickItem *common = nullptr;
    for (QQuickItem *it = m_item; it; it = it->parentItem()) {
        if (sourceChain.contains(it)) {
            common = it;
            break;
        }
        watchItem(it);
    }
    for (QQuickItem *s = m_source; s && s != common; s = s->parentItem())
        watchItem(s);
    // The source's own size always counts (clamping, normalised area).
    watchItem(m_source);
    watchItem(m_item);
    m_window = m_item->window();
}

void GeometryTracker::rewatch()
{
    unwatch();
    if (m_active) {
        watch();
        markDirty();
    }
}

void GeometryTracker::markDirty()
{
    if (!m_active || m_dirty)
        return;
    m_dirty = true;
    if (m_window)
        connect(m_window, &QQuickWindow::afterAnimating, this, &GeometryTracker::flush, Qt::UniqueConnection);
    else
        update();
}

void GeometryTracker::flush()
{
    if (m_window)
        disconnect(m_window, &QQuickWindow::afterAnimating, this, &GeometryTracker::flush);
    if (m_dirty)
        update();
}

void GeometryTracker::update()
{
    m_dirty = false;
    if (!m_item)
        return;
    QQuickItem *s = m_source;
    if (!s || !m_active) {
        if (!m_computed)
            setFallback();
        return;
    }
    m_computed = true;
    const qreal w = m_item->width(), h = m_item->height();
    QPointF p = m_item->mapToItem(s, QPointF(0, 0));
    const QPointF p1 = m_item->mapToItem(s, QPointF(w, h));
    const qreal sw = s->width(), sh = s->height();
    if (sw > 0 && sh > 0)
        setArea(QRectF(p.x() / sw, p.y() / sh, (p1.x() - p.x()) / sw, (p1.y() - p.y()) / sh));
    if (m_snap > 0)
        p = QPointF(std::round(p.x() / m_snap) * m_snap, std::round(p.y() / m_snap) * m_snap);
    const qreal x0 = std::max<qreal>(0, p.x() - m_pad), y0 = std::max<qreal>(0, p.y() - m_pad);
    const qreal x1 = std::min<qreal>(sw, p.x() + w + m_pad), y1 = std::min<qreal>(sh, p.y() + h + m_pad);
    setRect(QRectF(x0, y0, std::max<qreal>(1, x1 - x0), std::max<qreal>(1, y1 - y0)));
    setOffset(QPointF(x0 - p.x(), y0 - p.y()));
}
