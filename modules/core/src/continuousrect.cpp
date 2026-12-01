// SPDX-License-Identifier: GPL-3.0-or-later
#include "continuousrect.h"

#include <QPainter>
#include <QQuickWindow>
#include <QSGNode>
#include <QtMath>

#include <cmath>

void ContinuousRectBorder::setWidth(qreal w)
{
    w = qMax<qreal>(0, w);
    if (qFuzzyCompare(m_width + 1, w + 1))
        return;
    m_width = w;
    Q_EMIT changed();
}

void ContinuousRectBorder::setColor(const QColor &c)
{
    if (m_color == c)
        return;
    m_color = c;
    Q_EMIT changed();
}

ContinuousRect::ContinuousRect(QQuickItem *parent)
    : QQuickPaintedItem(parent)
    , m_border(new ContinuousRectBorder(this))
{
    setAntialiasing(true);
    setOpaquePainting(false);
    connect(m_border, &ContinuousRectBorder::changed, this, [this] {
        Q_EMIT strokeChanged();
        update();
    });
    connect(this, &QQuickItem::widthChanged, this, [this] { update(); });
    connect(this, &QQuickItem::heightChanged, this, [this] { update(); });
}

void ContinuousRect::setRadius(qreal r)
{
    r = qMax<qreal>(0, r);
    if (qFuzzyCompare(m_radius + 1, r + 1))
        return;
    m_radius = r;
    Q_EMIT shapeChanged();
    update();
}

void ContinuousRect::setCorner(int i, qreal r)
{
    if (qFuzzyCompare(m_corner[i] + 1, r + 1))
        return;
    m_corner[i] = r;
    Q_EMIT shapeChanged();
    update();
}

void ContinuousRect::setSmoothing(qreal s)
{
    s = qBound<qreal>(0, s, 1);
    if (qFuzzyCompare(m_smoothing + 1, s + 1))
        return;
    m_smoothing = s;
    Q_EMIT shapeChanged();
    update();
}

void ContinuousRect::setSuperellipse(bool on)
{
    if (m_superellipse == on)
        return;
    m_superellipse = on;
    Q_EMIT shapeChanged();
    update();
}

void ContinuousRect::setColor(const QColor &c)
{
    if (m_color == c)
        return;
    m_color = c;
    Q_EMIT colorChanged();
    update();
}

// One corner, traversed clockwise (screen coordinates): `c` is the corner point, `u` the unit
// direction of the edge arriving at it, `v` the unit direction of the edge leaving it.
static void appendCorner(QPainterPath &path, QPointF c, QPointF u, QPointF v, qreal r, qreal p, qreal s, bool first)
{
    if (r <= 0) {
        if (first)
            path.moveTo(c);
        else
            path.lineTo(c);
        return;
    }
    // Share of the 90 degree turn done by the circular arc: all of it at s = 0, 20 % at 0.6.
    const qreal arcDeg = 90.0 * qMax<qreal>(0, 1.0 - s / 0.75);
    const qreal alpha = qDegreesToRadians((90.0 - arcDeg) / 2.0);  // turn of each Bezier
    const qreal arcLen = std::sin(qDegreesToRadians(arcDeg / 2.0)) * r * M_SQRT2;
    const qreal cc = r * std::tan(alpha / 2.0) * std::cos(alpha);
    const qreal d = cc * std::tan(alpha);
    const qreal b = qMax<qreal>(0, (p - arcLen - cc - d) / 3.0);
    const qreal a = qMax<qreal>(0, p - arcLen - cc - d - b);

    const QPointF start = c - p * u;
    const QPointF p3 = start + (a + b + cc) * u + d * v;
    const QPointF p4 = c - d * u + (p - a - b - cc) * v;
    const QPointF end = c + p * v;
    if (first)
        path.moveTo(start);
    else
        path.lineTo(start);
    path.cubicTo(start + a * u, start + (a + b) * u, p3);
    if (arcDeg > 0.01) {
        const QPointF o = c - r * u + r * v;
        const qreal a0 = qRadiansToDegrees(std::atan2(-(p3.y() - o.y()), p3.x() - o.x()));
        const qreal a1 = qRadiansToDegrees(std::atan2(-(p4.y() - o.y()), p4.x() - o.x()));
        qreal sweep = a1 - a0;
        while (sweep > 180)
            sweep -= 360;
        while (sweep < -180)
            sweep += 360;
        path.arcTo(QRectF(o.x() - r, o.y() - r, 2 * r, 2 * r), a0, sweep);
    } else {
        path.lineTo(p4);
    }
    path.cubicTo(p4 + d * u + cc * v, p4 + d * u + (b + cc) * v, end);
}

QPainterPath ContinuousRect::path(const QRectF &rect, const qreal radii[4], qreal smoothing)
{
    QPainterPath out;
    if (rect.width() <= 0 || rect.height() <= 0)
        return out;
    const qreal maxP = qMin(rect.width(), rect.height()) / 2.0;
    smoothing = qBound<qreal>(0, smoothing, 1);
    // corners clockwise from the top-left, with arriving / leaving edge directions
    const QPointF corners[4] = {rect.topLeft(), rect.topRight(), rect.bottomRight(), rect.bottomLeft()};
    const QPointF dirs[4] = {QPointF(0, -1), QPointF(1, 0), QPointF(0, 1), QPointF(-1, 0)};
    for (int i = 0; i < 4; ++i) {
        const qreal r = qBound<qreal>(0, radii[i], maxP);
        qreal p = (1.0 + 0.88 * smoothing) * r;
        qreal s = smoothing;
        if (p > maxP) {
            // Not enough edge: reduce the smoothing until it fits (plain arc at the limit).
            p = maxP;
            s = r > 0 ? qMax<qreal>(0, (p / r - 1.0) / 0.88) : 0;
        }
        appendCorner(out, corners[i], dirs[i], dirs[(i + 1) % 4], r, p, s, i == 0);
    }
    out.closeSubpath();
    return out;
}

QPainterPath ContinuousRect::path(const QRectF &rect, qreal radius, qreal smoothing)
{
    const qreal radii[4] = {radius, radius, radius, radius};
    return path(rect, radii, smoothing);
}

QPainterPath ContinuousRect::superellipsePath(const QRectF &rect)
{
    // |x|^n + |y|^n = 1 (n = 5), the app-icon tile (imageprovider.cpp tilePath).
    QPainterPath out;
    const qreal n = 5.0;
    const int steps = 256;
    const qreal rx = rect.width() / 2.0, ry = rect.height() / 2.0;
    const QPointF ctr = rect.center();
    for (int i = 0; i <= steps; ++i) {
        const qreal t = 2.0 * M_PI * i / steps;
        const qreal c = std::cos(t), sn = std::sin(t);
        const QPointF pt(ctr.x() + rx * std::copysign(std::pow(std::abs(c), 2.0 / n), c),
                         ctr.y() + ry * std::copysign(std::pow(std::abs(sn), 2.0 / n), sn));
        if (i == 0)
            out.moveTo(pt);
        else
            out.lineTo(pt);
    }
    out.closeSubpath();
    return out;
}

QPainterPath ContinuousRect::currentPath(qreal inset) const
{
    const QRectF r = QRectF(0, 0, width(), height()).adjusted(inset, inset, -inset, -inset);
    if (m_superellipse)
        return superellipsePath(r);
    qreal radii[4];
    for (int i = 0; i < 4; ++i)
        radii[i] = qMax<qreal>(0, (m_corner[i] >= 0 ? m_corner[i] : m_radius) - inset);
    return path(r, radii, m_smoothing);
}

bool ContinuousRect::contains(const QPointF &point) const
{
    return currentPath().contains(point);
}

// Below one pixel the painted item's backing store is empty and QPainter warns on every frame
// (e.g. a Material growing from zero width): draw nothing until there is something to draw.
QSGNode *ContinuousRect::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data)
{
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    if (width() * dpr < 1.0 || height() * dpr < 1.0) {
        delete oldNode;
        return nullptr;
    }
    return QQuickPaintedItem::updatePaintNode(oldNode, data);
}

void ContinuousRect::paint(QPainter *painter)
{
    if (width() <= 0 || height() <= 0)
        return;
    painter->setRenderHint(QPainter::Antialiasing, true);
    painter->setPen(Qt::NoPen);
    const QPainterPath outer = currentPath();
    const qreal bw = qMin(m_border->width(), qMin(width(), height()) / 2.0);
    if (bw > 0 && m_border->color().alpha() > 0) {
        const QPainterPath inner = currentPath(bw);
        painter->fillPath(outer.subtracted(inner), m_border->color());
        if (m_color.alpha() > 0)
            painter->fillPath(inner, m_color);
    } else if (m_color.alpha() > 0) {
        painter->fillPath(outer, m_color);
    }
}
