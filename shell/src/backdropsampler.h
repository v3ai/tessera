// SPDX-License-Identifier: GPL-3.0-or-later
// BackdropSampler — mean luminance of what the shell draws behind a screen
// region (the status bar band). OWNED BY CORE (shell).
//
//   BackdropSampler {
//       sources: [underlay, searchSlot.item, lockSlot.item]   // bottom -> top
//       region: Qt.rect(0, 0, width, Theme.statusBarHeight)  // scene coordinates
//   }
//   StatusBar { backdropLuminance: sampler.luminance }
//
// Each visible source is grabbed at a small size (grabToImage, so shaders and
// client surfaces are included), the region is alpha-composited bottom to top
// over black (the window colour) and averaged to a gamma-space luma 0..1.
// Sampling is event driven: request() coalesces bursts of state changes into
// one grab now and one after animations settle; nothing runs per frame.
#pragma once

#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickItemGrabResult>
#include <QRectF>
#include <QSharedPointer>
#include <QTimer>
#include <QVariantList>

class QQuickItem;

class BackdropSampler : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // Items drawn behind the region, bottom first. Invisible / transparent ones are skipped.
    Q_PROPERTY(QVariantList sources READ sources WRITE setSources NOTIFY sourcesChanged)
    // Scene rectangle to measure (points).
    Q_PROPERTY(QRectF region READ region WRITE setRegion NOTIFY regionChanged)
    // Result of the last completed sample (0 black .. 1 white).
    Q_PROPERTY(qreal luminance READ luminance NOTIFY luminanceChanged)
    // Grab width in pixels; the height follows each source's aspect ratio.
    Q_PROPERTY(int sampleWidth READ sampleWidth WRITE setSampleWidth NOTIFY sampleWidthChanged)
    // Delay of the follow-up sample that catches the end of springs/fades (ms).
    Q_PROPERTY(int settleDelay READ settleDelay WRITE setSettleDelay NOTIFY settleDelayChanged)
    // Completed samples (tests wait on it).
    Q_PROPERTY(int sampleCount READ sampleCount NOTIFY sampled)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit BackdropSampler(QObject *parent = nullptr);

    QVariantList sources() const;
    void setSources(const QVariantList &sources);
    QRectF region() const { return m_region; }
    void setRegion(const QRectF &r);
    qreal luminance() const { return m_luminance; }
    int sampleWidth() const { return m_sampleWidth; }
    void setSampleWidth(int w);
    int settleDelay() const { return m_settle.interval(); }
    void setSettleDelay(int ms);
    int sampleCount() const { return m_count; }
    bool busy() const { return m_pending > 0; }

    // Sample soon and once more after `settleDelay` (coalesces bursts of calls).
    Q_INVOKABLE void request();
    // Sample right away (asynchronous: luminance/sampled follow when the grabs are ready).
    Q_INVOKABLE void sample();

    // Pure helpers (unit tests). `layers` are grabs of whole items, `rects` the
    // region inside each image in that image's pixels. Composited over black.
    static qreal compositeLuminance(const QList<QImage> &layers, const QList<QRectF> &rects);
    static qreal luma(qreal r, qreal g, qreal b) { return 0.2126 * r + 0.7152 * g + 0.0722 * b; }

Q_SIGNALS:
    void sourcesChanged();
    void regionChanged();
    void luminanceChanged();
    void sampleWidthChanged();
    void settleDelayChanged();
    void busyChanged();
    void sampled();

private:
    void finish(quint64 generation);
    void setLuminance(qreal l);

    struct Pending {
        QSharedPointer<QQuickItemGrabResult> result;
        QRectF rect; // region in result-image pixels
    };
    QList<QPointer<QQuickItem>> m_sources;
    QRectF m_region;
    qreal m_luminance = 0;
    int m_sampleWidth = 48;
    int m_count = 0;
    int m_pending = 0;
    quint64 m_generation = 0;
    QList<Pending> m_grabs;
    QTimer m_soon;
    QTimer m_settle;
};
