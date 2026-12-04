// SPDX-License-Identifier: GPL-3.0-or-later
#include "backdropsampler.h"

#include "readbackgate.h"

#include <QDateTime>
#include <QImage>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtMath>

BackdropSampler::BackdropSampler(QObject *parent)
    : QObject(parent)
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(40);
    connect(&m_soon, &QTimer::timeout, this, [this] { queue(false); });
    m_settle.setSingleShot(true);
    m_settle.setInterval(700);
    connect(&m_settle, &QTimer::timeout, this, [this] { queue(false); });
}

QVariantList BackdropSampler::sources() const
{
    QVariantList out;
    for (const QPointer<QQuickItem> &s : m_sources)
        out << QVariant::fromValue<QObject *>(s.data());
    return out;
}

void BackdropSampler::setSources(const QVariantList &sources)
{
    QList<QPointer<QQuickItem>> next;
    for (const QVariant &v : sources) {
        if (auto *item = qobject_cast<QQuickItem *>(v.value<QObject *>()))
            next << item;
    }
    if (next == m_sources)
        return;
    m_sources = next;
    for (const QPointer<QQuickItem> &item : std::as_const(m_sources)) {
        if (item)
            ReadbackGate::instance()->watch(item->window());
    }
    m_known.clear();
    Q_EMIT sourcesChanged();
    request();
}

void BackdropSampler::setRegion(const QRectF &r)
{
    if (r == m_region)
        return;
    m_region = r;
    m_known.clear();
    Q_EMIT regionChanged();
    request();
}

void BackdropSampler::setSampleWidth(int w)
{
    w = qBound(4, w, 512);
    if (w == m_sampleWidth)
        return;
    m_sampleWidth = w;
    Q_EMIT sampleWidthChanged();
}

void BackdropSampler::setSettleDelay(int ms)
{
    if (ms == m_settle.interval())
        return;
    m_settle.setInterval(qMax(0, ms));
    Q_EMIT settleDelayChanged();
}

void BackdropSampler::setStateKey(const QString &key)
{
    if (key == m_stateKey)
        return;
    m_stateKey = key;
    Q_EMIT stateKeyChanged();
    // The key is what decides what is under the region: a change is a request (a handler
    // that ran before the key updated saw the old one).
    request();
}

void BackdropSampler::setMemoryMs(int ms)
{
    ms = qMax(0, ms);
    if (ms == m_memoryMs)
        return;
    m_memoryMs = ms;
    Q_EMIT memoryMsChanged();
}

void BackdropSampler::invalidate()
{
    m_known.clear();
}

void BackdropSampler::request()
{
    for (const QPointer<QQuickItem> &item : std::as_const(m_sources)) {
        if (item)
            ReadbackGate::instance()->watch(item->window());
    }
    // Seen this combination of states before: what sits under the bar is the same.
    auto it = m_stateKey.isEmpty() ? m_known.end() : m_known.find(m_stateKey);
    if (it != m_known.end() && QDateTime::currentMSecsSinceEpoch() - it->at > m_memoryMs) {
        m_known.erase(it); // too old: the content may have changed on its own
        it = m_known.end();
    }
    if (it != m_known.end()) {
        m_soon.stop();
        m_settle.stop();
        setLuminance(it->luminance);
        return;
    }
    m_soon.start();
    m_settle.start();
}

void BackdropSampler::sample()
{
    queue(true);
}

void BackdropSampler::queue(bool explicitly)
{
    // Timers (request) and direct calls alike: the readback waits for rest.
    m_explicit = m_explicit || explicitly;
    if (m_waiting)
        return;
    m_waiting = true;
    Q_EMIT busyChanged();
    QPointer<BackdropSampler> self(this);
    ReadbackGate::instance()->runWhenIdle(QStringLiteral("backdropsampler:") + QString::number(quintptr(this)), [self] {
        if (self)
            self->grab();
    }, [self] {
        if (!self || !self->m_waiting)
            return;
        self->m_waiting = false;   // dropped by the gate: a later queue() asks again
        Q_EMIT self->busyChanged();
    });
}

void BackdropSampler::grab()
{
    m_waiting = false;
    if (m_explicit)
        m_known.clear();
    m_explicit = false;
    m_grabKey = m_stateKey;
    const quint64 gen = ++m_generation;
    const bool wasBusy = true; // busyChanged was emitted when the request was queued
    m_grabs.clear();
    m_pending = 0;

    for (const QPointer<QQuickItem> &s : std::as_const(m_sources)) {
        QQuickItem *item = s.data();
        if (!item || !item->window() || !item->isVisible() || item->opacity() <= 0.001
            || item->width() < 1 || item->height() < 1)
            continue;
        // The region in the item's own coordinates, clipped to the item.
        const QRectF local = item->mapRectFromScene(m_region).intersected(QRectF(0, 0, item->width(), item->height()));
        if (local.isEmpty())
            continue;
        const int w = m_sampleWidth;
        const int h = qMax(4, qRound(w * item->height() / item->width()));
        ReadbackGate::instance()->noteReadback();
        auto result = item->grabToImage(QSize(w, h));
        if (!result)
            continue;
        ++m_grabCount;
        const qreal sx = w / item->width(), sy = h / item->height();
        Pending p;
        p.result = result;
        p.rect = QRectF(local.x() * sx, local.y() * sy, local.width() * sx, local.height() * sy);
        m_grabs << p;
        ++m_pending;
        connect(result.data(), &QQuickItemGrabResult::ready, this, [this, gen] {
            if (gen != m_generation)
                return;
            if (--m_pending == 0)
                finish(gen);
        });
    }
    if (m_pending == 0) {
        // Nothing drawn behind the region: the black window shows through.
        finish(gen);
    }
    if (wasBusy != busy())
        Q_EMIT busyChanged();
}

void BackdropSampler::finish(quint64 generation)
{
    if (generation != m_generation)
        return;
    QList<QImage> layers;
    QList<QRectF> rects;
    for (const Pending &p : std::as_const(m_grabs)) {
        layers << p.result->image();
        rects << p.rect;
    }
    m_grabs.clear();
    const qreal l = compositeLuminance(layers, rects);
    setLuminance(l);
    if (!m_grabKey.isEmpty() && m_grabKey == m_stateKey) {
        // Expired entries are only dropped when looked up: sweep them as new ones come in.
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        for (auto it = m_known.begin(); it != m_known.end();) {
            if (now - it->at > m_memoryMs)
                it = m_known.erase(it);
            else
                ++it;
        }
        m_known.insert(m_grabKey, {qBound<qreal>(0, l, 1), now});
    }
    ++m_count;
    Q_EMIT busyChanged();
    Q_EMIT sampled();
}

void BackdropSampler::setLuminance(qreal l)
{
    l = qBound<qreal>(0, l, 1);
    if (qAbs(l - m_luminance) < 0.002)
        return;
    m_luminance = l;
    Q_EMIT luminanceChanged();
}

qreal BackdropSampler::compositeLuminance(const QList<QImage> &layers, const QList<QRectF> &rects)
{
    if (layers.isEmpty())
        return 0;
    // A common grid: the region of the first layer (all grabs share the sample
    // width, so cells line up closely enough for an average).
    const QRectF base = rects.value(0);
    const int cols = qMax(1, qRound(base.width()));
    const int rows = qMax(1, qRound(base.height()));
    QList<qreal> r(cols * rows, 0.0), g(cols * rows, 0.0), b(cols * rows, 0.0);
    for (int li = 0; li < layers.size(); ++li) {
        const QImage img = layers.at(li).convertToFormat(QImage::Format_ARGB32_Premultiplied);
        const QRectF rect = rects.value(li);
        if (img.isNull() || rect.isEmpty())
            continue;
        for (int y = 0; y < rows; ++y) {
            const int py = qBound(0, int(rect.y() + (y + 0.5) * rect.height() / rows), img.height() - 1);
            const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(py));
            for (int x = 0; x < cols; ++x) {
                const int px = qBound(0, int(rect.x() + (x + 0.5) * rect.width() / cols), img.width() - 1);
                const QRgb c = line[px];
                const qreal a = qAlpha(c) / 255.0;
                const int i = y * cols + x;
                r[i] = qRed(c) / 255.0 + (1 - a) * r[i];
                g[i] = qGreen(c) / 255.0 + (1 - a) * g[i];
                b[i] = qBlue(c) / 255.0 + (1 - a) * b[i];
            }
        }
    }
    qreal sum = 0;
    for (int i = 0; i < r.size(); ++i)
        sum += luma(r.at(i), g.at(i), b.at(i));
    return sum / r.size();
}
