// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QColor>
#include <QElapsedTimer>
#include <QImage>
#include <QMetaObject>
#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QWaylandSurface;

// EdgeColorSampler — the colour of a client's top edge, so the strip the shell draws above a
// window that is not edge to edge (GTK/Qt desktop apps, AppImages, X11; they keep the app area
// below the status bar) continues the app's own header instead of showing black.
//
//   AppShellSurfaceItem { id: surfaceItem ... }
//   EdgeColorSampler { item: surfaceItem; active: shown; onColorChanged: AppWindowModel.setTopColor(id, color) }
//
// Sampling follows the client: every commit of the item's surface asks for a sample, at most one
// per `interval` ms (the last commit of a burst is always sampled). Shared-memory buffers are read
// directly (a few rows, no copy, no GPU); GPU buffers (dmabuf/EGL) are grabbed through the scene
// graph at 32 px wide. The colour is the per-channel median of the top `band` surface units, so
// text and icons in a header bar do not tint it. Nothing runs while inactive or idle.
class EdgeColorSampler : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // The QWaylandQuickItem (ShellSurfaceItem) showing the client.
    Q_PROPERTY(QQuickItem *item READ item WRITE setItem NOTIFY itemChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    // Minimum ms between two samples.
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    // Height of the sampled band, surface units from the top.
    Q_PROPERTY(qreal band READ band WRITE setBand NOTIFY bandChanged)
    // Last result (invalid until the first sample).
    Q_PROPERTY(QColor color READ color NOTIFY colorChanged)
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY sampled)

public:
    explicit EdgeColorSampler(QObject *parent = nullptr);

    QQuickItem *item() const { return m_item; }
    void setItem(QQuickItem *item);
    bool active() const { return m_active; }
    void setActive(bool on);
    int interval() const { return m_interval; }
    void setInterval(int ms);
    qreal band() const { return m_band; }
    void setBand(qreal band);
    QColor color() const { return m_color; }
    int sampleCount() const { return m_count; }

    // Sample now (asynchronous for GPU buffers).
    Q_INVOKABLE void sample();
    // Sample soon, honouring `interval`.
    Q_INVOKABLE void request();

    // Pure helper (unit tests): per-channel median of the first `rows` rows of `image`
    // (at most 128 columns, evenly spread). Transparent pixels do not count; invalid when
    // nothing is left.
    static QColor edgeColor(const QImage &image, int rows);

Q_SIGNALS:
    void itemChanged();
    void activeChanged();
    void intervalChanged();
    void bandChanged();
    void colorChanged();
    void sampled();

private:
    void hookSurface();
    void setColor(const QColor &c);

    QPointer<QQuickItem> m_item;
    QPointer<QWaylandSurface> m_surface;
    QMetaObject::Connection m_surfaceConn;
    QMetaObject::Connection m_redrawConn;
    bool m_active = false;
    int m_interval = 500;
    qreal m_band = 4;
    QColor m_color;
    int m_count = 0;
    bool m_grabbing = false;
    QElapsedTimer m_last;
    QTimer m_timer;
};
