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
// one grab soon and one after animations settle; nothing runs per frame.
// A grab is a GPU readback, so it never happens while a finger is down or the
// shell is animating: sample() waits for ReadbackGate to report rest. Results
// are remembered per `stateKey` (what is under the bar for that combination of
// shell states), so going back to a state seen before needs no readback.
#pragma once

#include <QHash>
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
    // Identifies the combination of shell states that decides what is under the region (lock,
    // panels open, dark mode, ...). A request() for a key with a remembered result applies that
    // result without a readback. Empty: no memory. Changing sources/region or calling
    // invalidate() forgets everything.
    Q_PROPERTY(QString stateKey READ stateKey WRITE setStateKey NOTIFY stateKeyChanged)
    // How long a remembered result stays valid (ms): content under the bar (widgets, clocks,
    // pages) changes without any shell state changing, so memory is short.
    Q_PROPERTY(int memoryMs READ memoryMs WRITE setMemoryMs NOTIFY memoryMsChanged)
    // Readbacks issued so far (tests assert none happen during gestures).
    Q_PROPERTY(int grabCount READ grabCount NOTIFY sampled)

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
    bool busy() const { return m_pending > 0 || m_waiting; }
    QString stateKey() const { return m_stateKey; }
    void setStateKey(const QString &key);
    int memoryMs() const { return m_memoryMs; }
    void setMemoryMs(int ms);
    int grabCount() const { return m_grabCount; }
    // Forget remembered results (wallpaper or appearance changed under the same state).
    Q_INVOKABLE void invalidate();

    // Sample soon and once more after `settleDelay` (coalesces bursts of calls).
    Q_INVOKABLE void request();
    // Sample as soon as the shell is at rest (asynchronous: luminance/sampled follow when the
    // grabs are ready). Always reads back, ignoring remembered results.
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
    void stateKeyChanged();
    void memoryMsChanged();
    void sampled();

private:
    void queue(bool explicitly);
    void grab();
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
    bool m_waiting = false;          // a grab is queued in ReadbackGate
    bool m_explicit = false;         // the queued grab came from sample(): do not trust the cache
    int m_grabCount = 0;
    QString m_stateKey;
    QString m_grabKey;               // stateKey at the time the grab started
    struct Known { qreal luminance; qint64 at; };
    QHash<QString, Known> m_known;
    int m_memoryMs = 20000;
    QList<Pending> m_grabs;
    QTimer m_soon;
    QTimer m_settle;
};
