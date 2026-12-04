// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QColor>
#include <QObject>
#include <QPainterPath>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

// Border group of ContinuousRect (`border.width`, `border.color`, like Rectangle).
class ContinuousRectBorder : public QObject
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(qreal width READ width WRITE setWidth NOTIFY changed)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY changed)

public:
    using QObject::QObject;
    qreal width() const { return m_width; }
    void setWidth(qreal w);
    QColor color() const { return m_color; }
    void setColor(const QColor &c);

Q_SIGNALS:
    void changed();

private:
    qreal m_width = 0;
    QColor m_color = Qt::black;
};

// ContinuousRect — a rounded rectangle with continuous ("smoothed") corners (foundations 6.1).
//
//   ContinuousRect { anchors.fill: parent; radius: Theme.radius.groupedCard; color: Theme.background }
//
// `color` defaults to transparent (an outline needs only `border`).
//
// Each corner of radius r starts curving (1 + 0.88 * smoothing) * r from the corner along each
// edge (1.528 r at the default smoothing 0.6): a cubic Bezier ramps the curvature up, a circular
// arc of radius r covers the middle of the turn (20 % of it at 0.6) and a mirrored Bezier ramps it
// down. When an edge is too short for that, the smoothing shrinks until the corner is a plain
// circular arc; capsules (radius >= half the short side) are plain semicircles. smoothing 0 is an
// ordinary rounded rectangle.
//
// `superellipse: true` draws the app-icon tile shape instead (|x|^5 + |y|^5 = 1 over the whole
// item, the same curve as the `appicon` image provider), e.g. for overlays masked to an icon.
//
// Rendering: the outline is flattened once per change into a triangle mesh (solid core plus a
// one device pixel antialiasing fringe, premultiplied vertex colours) drawn by Qt's built-in
// vertex colour material: no texture, no CPU rasterisation, no upload, and resizing only
// rebuilds a few hundred vertices. The software renderer (tests) draws the same outline with a
// QPainter render node. Use it for containers with radius >= 12 pt; small controls and capsules
// may keep Rectangle.
class ContinuousRect : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal radius READ radius WRITE setRadius NOTIFY shapeChanged)
    // Per-corner radii; negative (default) = `radius`.
    Q_PROPERTY(qreal topLeftRadius READ topLeftRadius WRITE setTopLeftRadius NOTIFY shapeChanged)
    Q_PROPERTY(qreal topRightRadius READ topRightRadius WRITE setTopRightRadius NOTIFY shapeChanged)
    Q_PROPERTY(qreal bottomLeftRadius READ bottomLeftRadius WRITE setBottomLeftRadius NOTIFY shapeChanged)
    Q_PROPERTY(qreal bottomRightRadius READ bottomRightRadius WRITE setBottomRightRadius NOTIFY shapeChanged)
    Q_PROPERTY(qreal smoothing READ smoothing WRITE setSmoothing NOTIFY shapeChanged)
    Q_PROPERTY(bool superellipse READ superellipse WRITE setSuperellipse NOTIFY shapeChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(ContinuousRectBorder *border READ border CONSTANT)
    // Shape-style names (same as color / border.color / border.width), so code written for the
    // widgets module's former local ContinuousRect keeps working.
    Q_PROPERTY(QColor fillColor READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(QColor strokeColor READ strokeColor WRITE setStrokeColor NOTIFY strokeChanged)
    Q_PROPERTY(qreal strokeWidth READ strokeWidth WRITE setStrokeWidth NOTIFY strokeChanged)

public:
    explicit ContinuousRect(QQuickItem *parent = nullptr);

    qreal radius() const { return m_radius; }
    void setRadius(qreal r);
    qreal topLeftRadius() const { return m_corner[0]; }
    void setTopLeftRadius(qreal r) { setCorner(0, r); }
    qreal topRightRadius() const { return m_corner[1]; }
    void setTopRightRadius(qreal r) { setCorner(1, r); }
    qreal bottomRightRadius() const { return m_corner[2]; }
    void setBottomRightRadius(qreal r) { setCorner(2, r); }
    qreal bottomLeftRadius() const { return m_corner[3]; }
    void setBottomLeftRadius(qreal r) { setCorner(3, r); }
    qreal smoothing() const { return m_smoothing; }
    void setSmoothing(qreal s);
    bool superellipse() const { return m_superellipse; }
    void setSuperellipse(bool on);
    QColor color() const { return m_color; }
    void setColor(const QColor &c);
    ContinuousRectBorder *border() const { return m_border; }
    QColor strokeColor() const { return m_border->color(); }
    void setStrokeColor(const QColor &c) { m_border->setColor(c); }
    qreal strokeWidth() const { return m_border->width(); }
    void setStrokeWidth(qreal w) { m_border->setWidth(w); }

    // The outline for `rect` with corner radii {topLeft, topRight, bottomRight, bottomLeft}.
    static QPainterPath path(const QRectF &rect, const qreal radii[4], qreal smoothing);
    static QPainterPath path(const QRectF &rect, qreal radius, qreal smoothing = 0.6);
    // The app-icon superellipse inscribed in `rect`.
    static QPainterPath superellipsePath(const QRectF &rect, int steps = 256);
    // Is the item-local point inside the shape? (hit tests, tests)
    bool contains(const QPointF &point) const override;

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;

Q_SIGNALS:
    void shapeChanged();
    void colorChanged();
    void strokeChanged();

private:
    void setCorner(int i, qreal r);
    QPainterPath currentPath(qreal inset = 0, int steps = 256) const;
    void touch();

    qreal m_radius = 0;
    qreal m_corner[4] = {-1, -1, -1, -1};
    qreal m_smoothing = 0.6;
    bool m_superellipse = false;
    QColor m_color = Qt::transparent;
    ContinuousRectBorder *m_border;
    bool m_dirty = true;
    QSizeF m_builtSize;
    qreal m_builtDpr = 0;
};
