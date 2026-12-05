// SPDX-License-Identifier: GPL-3.0-or-later
#include "edgecolorsampler.h"

#include "readbackgate.h"

#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QtWaylandCompositor/QWaylandBufferRef>
#include <QtWaylandCompositor/QWaylandQuickItem>
#include <QtWaylandCompositor/QWaylandSurface>
#include <QtWaylandCompositor/QWaylandView>

#include <algorithm>

EdgeColorSampler::EdgeColorSampler(QObject *parent)
    : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &EdgeColorSampler::sample);
}

void EdgeColorSampler::setItem(QQuickItem *item)
{
    if (m_item == item)
        return;
    QObject::disconnect(m_surfaceConn);
    m_item = item;
    if (auto *qi = qobject_cast<QWaylandQuickItem *>(item))
        m_surfaceConn = connect(qi, &QWaylandQuickItem::surfaceChanged, this, &EdgeColorSampler::hookSurface);
    hookSurface();
    Q_EMIT itemChanged();
}

void EdgeColorSampler::hookSurface()
{
    auto *qi = qobject_cast<QWaylandQuickItem *>(m_item.data());
    QWaylandSurface *surface = qi ? qi->surface() : nullptr;
    if (surface == m_surface)
        return;
    QObject::disconnect(m_redrawConn);
    m_surface = surface;
    // A commit with new content: the top edge may have changed.
    if (surface)
        m_redrawConn = connect(surface, &QWaylandSurface::redraw, this, &EdgeColorSampler::request);
    request();
}

void EdgeColorSampler::setActive(bool on)
{
    if (m_active == on)
        return;
    m_active = on;
    if (on)
        request();
    else
        m_timer.stop();
    Q_EMIT activeChanged();
}

void EdgeColorSampler::setInterval(int ms)
{
    ms = qMax(0, ms);
    if (m_interval == ms)
        return;
    m_interval = ms;
    Q_EMIT intervalChanged();
}

void EdgeColorSampler::setBand(qreal band)
{
    band = qMax<qreal>(1, band);
    if (qFuzzyCompare(m_band, band))
        return;
    m_band = band;
    Q_EMIT bandChanged();
}

void EdgeColorSampler::request()
{
    if (!m_active || !m_item || m_timer.isActive())
        return;
    const qint64 since = m_last.isValid() ? m_last.elapsed() : m_interval;
    m_timer.start(int(qMax<qint64>(0, m_interval - since)));
}

void EdgeColorSampler::setColor(const QColor &c)
{
    ++m_count;
    if (c.isValid() && c != m_color) {
        m_color = c;
        Q_EMIT colorChanged();
    }
    Q_EMIT sampled();
}

void EdgeColorSampler::sample()
{
    if (!m_item || m_grabbing)
        return;
    m_last.start();
    auto *qi = qobject_cast<QWaylandQuickItem *>(m_item.data());
    if (qi && qi->view() && qi->surface()) {
        const QWaylandBufferRef buffer = qi->view()->currentBuffer();
        if (buffer.hasBuffer() && buffer.isSharedMemory()) {
            const QImage image = buffer.image();
            if (!image.isNull()) {
                const int rows = qMax(1, qRound(m_band * qMax(1, qi->surface()->bufferScale())));
                setColor(edgeColor(image, rows));
                return;
            }
        }
        if (!qi->surface()->hasContent())
            return;
    }
    // GPU buffers: render the item into a small image (the scene graph does the readback).
    // That is a stall of the render thread, so it waits until nothing is moving or touched.
    if (!m_item->window() || !m_item->isVisible() || m_item->width() < 1 || m_item->height() < 1)
        return;
    ReadbackGate *gate = ReadbackGate::instance();
    gate->watch(m_item->window());
    m_grabbing = true;
    QPointer<EdgeColorSampler> self(this);
    gate->runWhenIdle(QStringLiteral("edgecolor:") + QString::number(quintptr(this)), [self] {
        if (!self)
            return;
        QQuickItem *item = self->m_item;
        if (!item || !item->window() || !item->isVisible() || item->width() < 1 || item->height() < 1) {
            self->m_grabbing = false;
            return;
        }
        const QSize target(32, qMax(1, qRound(32 * item->height() / item->width())));
        ReadbackGate::instance()->noteReadback();
        const QSharedPointer<QQuickItemGrabResult> grab = item->grabToImage(target);
        if (!grab) {
            self->m_grabbing = false;
            return;
        }
        const int rows = qMax(1, qRound(self->m_band * target.height() / item->height()));
        connect(grab.data(), &QQuickItemGrabResult::ready, self.data(), [self, grab, rows] {
            if (!self)
                return;
            self->m_grabbing = false;
            self->setColor(edgeColor(grab->image(), rows));
        });
    }, [self] {
        if (self)
            self->m_grabbing = false;   // dropped by the gate
    });
}

QColor EdgeColorSampler::edgeColor(const QImage &image, int rows)
{
    if (image.isNull() || image.width() < 1)
        return {};
    const QImage img = image.format() == QImage::Format_ARGB32 || image.format() == QImage::Format_RGB32
                           || image.format() == QImage::Format_ARGB32_Premultiplied
                       ? image
                       : image.copy(0, 0, image.width(), qMin(image.height(), qMax(1, rows)))
                             .convertToFormat(QImage::Format_ARGB32_Premultiplied);
    const int h = qMin(img.height(), qMax(1, rows));
    const int columns = qMin(img.width(), 128);
    QList<int> r, g, b;
    r.reserve(columns * h);
    g.reserve(columns * h);
    b.reserve(columns * h);
    for (int y = 0; y < h; ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int i = 0; i < columns; ++i) {
            const int x = columns > 1 ? int(qint64(i) * (img.width() - 1) / (columns - 1)) : 0;
            QRgb px = line[x];
            if (img.format() == QImage::Format_ARGB32_Premultiplied) {
                if (qAlpha(px) < 128)
                    continue;
                px = qUnpremultiply(px);
            } else if (img.format() == QImage::Format_ARGB32 && qAlpha(px) < 128) {
                continue;
            }
            r << qRed(px);
            g << qGreen(px);
            b << qBlue(px);
        }
    }
    if (r.isEmpty())
        return {};
    auto median = [](QList<int> &v) {
        auto mid = v.begin() + v.size() / 2;
        std::nth_element(v.begin(), mid, v.end());
        return *mid;
    };
    return QColor(median(r), median(g), median(b));
}
