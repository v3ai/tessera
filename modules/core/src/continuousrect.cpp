// SPDX-License-Identifier: GPL-3.0-or-later
#include "continuousrect.h"

#include <QPainter>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGNode>
#include <QSGRendererInterface>
#include <QSGRenderNode>
#include <QSGVertexColorMaterial>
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
    : QQuickItem(parent)
    , m_border(new ContinuousRectBorder(this))
{
    setFlag(ItemHasContents, true);
    connect(m_border, &ContinuousRectBorder::changed, this, [this] {
        Q_EMIT strokeChanged();
        touch();
    });
}

void ContinuousRect::touch()
{
    m_dirty = true;
    update();
}

void ContinuousRect::setRadius(qreal r)
{
    r = qMax<qreal>(0, r);
    if (qFuzzyCompare(m_radius + 1, r + 1))
        return;
    m_radius = r;
    Q_EMIT shapeChanged();
    touch();
}

void ContinuousRect::setCorner(int i, qreal r)
{
    if (qFuzzyCompare(m_corner[i] + 1, r + 1))
        return;
    m_corner[i] = r;
    Q_EMIT shapeChanged();
    touch();
}

void ContinuousRect::setSmoothing(qreal s)
{
    s = qBound<qreal>(0, s, 1);
    if (qFuzzyCompare(m_smoothing + 1, s + 1))
        return;
    m_smoothing = s;
    Q_EMIT shapeChanged();
    touch();
}

void ContinuousRect::setSuperellipse(bool on)
{
    if (m_superellipse == on)
        return;
    m_superellipse = on;
    Q_EMIT shapeChanged();
    touch();
}

void ContinuousRect::setColor(const QColor &c)
{
    if (m_color == c)
        return;
    m_color = c;
    Q_EMIT colorChanged();
    touch();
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

QPainterPath ContinuousRect::superellipsePath(const QRectF &rect, int steps)
{
    // |x|^n + |y|^n = 1 (n = 5), the app-icon tile (imageprovider.cpp tilePath).
    QPainterPath out;
    const qreal n = 5.0;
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

QPainterPath ContinuousRect::currentPath(qreal inset, int steps) const
{
    const QRectF r = QRectF(0, 0, width(), height()).adjusted(inset, inset, -inset, -inset);
    if (m_superellipse)
        return superellipsePath(r, steps);
    qreal radii[4];
    for (int i = 0; i < 4; ++i)
        radii[i] = qMax<qreal>(0, (m_corner[i] >= 0 ? m_corner[i] : m_radius) - inset);
    return path(r, radii, m_smoothing);
}

bool ContinuousRect::contains(const QPointF &point) const
{
    return currentPath().contains(point);
}

namespace {

using Poly = QVector<QPointF>;

// The outline as a polygon in item units, flattened for `dpr` device pixels per unit, with
// clockwise (on screen) orientation and without repeated points.
Poly flatten(const QPainterPath &path, qreal dpr)
{
    const QList<QPolygonF> subs = path.toSubpathPolygons(QTransform::fromScale(dpr, dpr));
    Poly out;
    if (subs.isEmpty())
        return out;
    const QPolygonF &src = subs.first();
    out.reserve(src.size());
    for (const QPointF &p : src) {
        const QPointF q = p / dpr;
        if (out.isEmpty() || qAbs(q.x() - out.last().x()) + qAbs(q.y() - out.last().y()) > 0.05 / dpr)
            out.append(q);
    }
    while (out.size() > 1 && qAbs(out.first().x() - out.last().x()) + qAbs(out.first().y() - out.last().y()) <= 0.05 / dpr)
        out.removeLast();
    qreal area = 0;
    for (int i = 0; i < out.size(); ++i) {
        const QPointF &a = out[i], &b = out[(i + 1) % out.size()];
        area += a.x() * b.y() - b.x() * a.y();
    }
    if (area < 0)
        std::reverse(out.begin(), out.end());
    return out;
}

// The polygon moved outwards by `d` (inwards when negative), mitred.
Poly offset(const Poly &poly, qreal d)
{
    const int n = poly.size();
    Poly out(n);
    for (int i = 0; i < n; ++i) {
        const QPointF a = poly[(i + n - 1) % n], b = poly[i], c = poly[(i + 1) % n];
        QPointF e1 = b - a, e2 = c - b;
        const qreal l1 = std::hypot(e1.x(), e1.y()), l2 = std::hypot(e2.x(), e2.y());
        e1 = l1 > 0 ? e1 / l1 : QPointF(1, 0);
        e2 = l2 > 0 ? e2 / l2 : e1;
        const QPointF n1(e1.y(), -e1.x()), n2(e2.y(), -e2.x());
        const qreal denom = qMax<qreal>(0.3, 1.0 + n1.x() * n2.x() + n1.y() * n2.y());
        out[i] = b + (n1 + n2) * (d / denom);
    }
    return out;
}

struct Rgba
{
    uchar r = 0, g = 0, b = 0, a = 0;
    static Rgba premultiplied(const QColor &c)
    {
        const qreal a = c.alphaF();
        return {uchar(qRound(c.redF() * a * 255)), uchar(qRound(c.greenF() * a * 255)),
                uchar(qRound(c.blueF() * a * 255)), uchar(qRound(a * 255))};
    }
};

// Triangle mesh builder: vertices with premultiplied colours, 16 bit indices.
struct Mesh
{
    QVector<QSGGeometry::ColoredPoint2D> v;
    QVector<quint16> idx;

    int add(const QPointF &p, Rgba c)
    {
        QSGGeometry::ColoredPoint2D pt;
        pt.set(float(p.x()), float(p.y()), c.r, c.g, c.b, c.a);
        v.append(pt);
        return v.size() - 1;
    }
    void tri(int a, int b, int c) { idx << quint16(a) << quint16(b) << quint16(c); }
    QVector<int> addAll(const Poly &p, Rgba c)
    {
        QVector<int> ids;
        ids.reserve(p.size());
        for (const QPointF &pt : p)
            ids << add(pt, c);
        return ids;
    }
    void fan(const QVector<int> &ring, const QPointF &centre, Rgba c)
    {
        const int ctr = add(centre, c);
        for (int i = 0; i < ring.size(); ++i)
            tri(ctr, ring[i], ring[(i + 1) % ring.size()]);
    }
    // Two rings with matching start and winding: the band between them.
    void band(const Poly &pa, const QVector<int> &a, const Poly &pb, const QVector<int> &b)
    {
        const auto cumulative = [](const Poly &p) {
            QVector<qreal> t(p.size() + 1, 0);
            for (int i = 0; i < p.size(); ++i) {
                const QPointF d = p[(i + 1) % p.size()] - p[i];
                t[i + 1] = t[i] + std::hypot(d.x(), d.y());
            }
            const qreal total = t.last();
            for (qreal &x : t)
                x = total > 0 ? x / total : 1;
            return t;
        };
        const QVector<qreal> ta = cumulative(pa), tb = cumulative(pb);
        const int na = a.size(), nb = b.size();
        int i = 0, j = 0;
        while (i < na || j < nb) {
            const qreal nextA = i < na ? ta[i + 1] : 2, nextB = j < nb ? tb[j + 1] : 2;
            if (nextA <= nextB) {
                tri(a[i % na], a[(i + 1) % na], b[j % nb]);
                ++i;
            } else {
                tri(b[j % nb], b[(j + 1) % nb], a[i % na]);
                ++j;
            }
        }
    }
};

// The GL path: one geometry node with the vertex colour material.
class ShapeNode : public QSGGeometryNode
{
public:
    ShapeNode()
        : m_geometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0, 0, QSGGeometry::UnsignedShortType)
    {
        m_geometry.setDrawingMode(QSGGeometry::DrawTriangles);
        m_material.setFlag(QSGMaterial::Blending, true);
        setGeometry(&m_geometry);
        setMaterial(&m_material);
    }
    void set(const Mesh &m)
    {
        m_geometry.allocate(m.v.size(), m.idx.size());
        memcpy(m_geometry.vertexData(), m.v.constData(), m.v.size() * sizeof(QSGGeometry::ColoredPoint2D));
        memcpy(m_geometry.indexData(), m.idx.constData(), m.idx.size() * sizeof(quint16));
        m_geometry.markVertexDataDirty();
        m_geometry.markIndexDataDirty();
        markDirty(DirtyGeometry);
    }

private:
    QSGGeometry m_geometry;
    QSGVertexColorMaterial m_material;
};

// The software renderer has no custom materials: it draws the exact outline with its QPainter.
class PainterNode : public QSGRenderNode
{
public:
    QQuickWindow *window = nullptr;
    QPainterPath outer, inner;
    QColor fill, border;
    bool ring = false;
    QRectF bounds;

    StateFlags changedStates() const override { return {}; }
    RenderingFlags flags() const override { return BoundedRectRendering; }
    QRectF rect() const override { return bounds; }
    void render(const RenderState *state) override
    {
        auto *painter = static_cast<QPainter *>(
            window->rendererInterface()->getResource(window, QSGRendererInterface::PainterResource));
        if (!painter)
            return;
        painter->save();
        if (state->clipRegion() && !state->clipRegion()->isEmpty())
            painter->setClipRegion(*state->clipRegion(), Qt::IntersectClip);  // device coordinates
        painter->setTransform(matrix()->toTransform());
        painter->setOpacity(inheritedOpacity());
        painter->setRenderHint(QPainter::Antialiasing, true);
        painter->setPen(Qt::NoPen);
        if (ring) {
            painter->fillPath(outer.subtracted(inner), border);
            if (fill.alpha() > 0)
                painter->fillPath(inner, fill);
        } else if (fill.alpha() > 0) {
            painter->fillPath(outer, fill);
        }
        painter->restore();
    }
};

}  // namespace

void ContinuousRect::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        touch();
}

// Below one pixel there is nothing to draw (e.g. a Material growing from zero width).
QSGNode *ContinuousRect::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    QQuickWindow *win = window();
    const qreal dpr = win ? win->effectiveDevicePixelRatio() : 1.0;
    const qreal bw = qMin(m_border->width(), qMin(width(), height()) / 2.0);
    const bool ring = bw > 0 && m_border->color().alpha() > 0;
    if (!win || width() * dpr < 1.0 || height() * dpr < 1.0 || (m_color.alpha() == 0 && !ring)) {
        delete oldNode;
        m_dirty = true;
        return nullptr;
    }
    const bool software = win->rendererInterface()->graphicsApi() == QSGRendererInterface::Software;
    if (oldNode && !m_dirty && qFuzzyCompare(m_builtDpr, dpr) && m_builtSize == QSizeF(width(), height())
        && (dynamic_cast<PainterNode *>(oldNode) != nullptr) == software)
        return oldNode;
    m_dirty = false;
    m_builtDpr = dpr;
    m_builtSize = QSizeF(width(), height());

    if (software) {
        auto *node = dynamic_cast<PainterNode *>(oldNode);
        if (!node) {
            delete oldNode;
            node = new PainterNode;
        }
        node->window = win;
        node->bounds = QRectF(0, 0, width(), height());
        node->outer = currentPath();
        node->ring = ring;
        node->inner = ring ? currentPath(bw) : QPainterPath();
        node->fill = m_color;
        node->border = m_border->color();
        node->markDirty(QSGNode::DirtyMaterial);
        return node;
    }

    auto *node = dynamic_cast<ShapeNode *>(oldNode);
    if (!node) {
        delete oldNode;
        node = new ShapeNode;
    }

    // Coverage ramps from 1 half a device pixel inside the outline to 0 half a pixel outside.
    const qreal half = 0.5 / dpr;
    const Poly outline = flatten(currentPath(0, 96), dpr);
    if (outline.size() < 3) {
        delete node;
        return nullptr;
    }
    const QPointF centre = QRectF(0, 0, width(), height()).center();
    Mesh mesh;
    const Rgba clear;
    const Rgba fill = Rgba::premultiplied(m_color);
    const Rgba edge = ring ? Rgba::premultiplied(m_border->color()) : fill;

    Poly inner;
    if (ring) {
        inner = flatten(currentPath(bw, 96), dpr);
        if (inner.size() < 3)
            inner.clear();
    }
    const Poly solid = offset(outline, -(ring ? qMin(half, bw) : half));
    const QVector<int> solidIds = mesh.addAll(solid, edge);
    const QVector<int> fringeIds = mesh.addAll(offset(outline, half), clear);
    for (int i = 0; i < solid.size(); ++i) {
        const int j = (i + 1) % solid.size();
        mesh.tri(solidIds[i], fringeIds[i], fringeIds[j]);
        mesh.tri(solidIds[i], fringeIds[j], solidIds[j]);
    }
    if (ring && !inner.isEmpty()) {
        // The inner boundary is antialiased like the outer one: the edge colour runs up to half a
        // device pixel before the true boundary (never above the outer solid line, for hairlines)
        // and ramps to the fill (to transparent without one) half a pixel after it.
        const qreal edgeDepth = qMax(qMin(half, bw), bw - half);
        const Poly innerEdge = offset(inner, bw - edgeDepth);
        const QVector<int> innerEdgeIds = mesh.addAll(innerEdge, edge);
        mesh.band(solid, solidIds, innerEdge, innerEdgeIds);
        const Poly innerFringe = offset(inner, -half);
        const QVector<int> innerFringeIds = mesh.addAll(innerFringe, fill);
        mesh.band(innerEdge, innerEdgeIds, innerFringe, innerFringeIds);
        if (fill.a > 0)
            mesh.fan(innerFringeIds, centre, fill);
    } else {
        mesh.fan(solidIds, centre, edge);
    }
    node->set(mesh);
    return node;
}
