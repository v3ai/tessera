// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QSize>
#include <QString>
#include <QTimer>
#include <QVideoFrame>
#include <QVideoSink>
#include <QVariantList>
#include <QStringList>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <thread>

namespace gstrt { struct Element; struct Bus; struct Sample; struct Message; }

// The Camera app's own capture pipeline: a libcamera (or PipeWire) source through GStreamer into a
// QVideoSink, used when Qt Multimedia only offers raw camera-subsystem nodes it cannot drive.
//
//   preview    <source> ! <head> ! videoconvert ! capsfilter(formats Qt takes) ! appsink -> videoSink
//   recording  <source> ! <head> ! tee ! (preview) + (encoder ! mux ! filesink) + <mic> ! encoder
//
// The source does not always give what is asked: libcamera adjusts a size it cannot stream and the
// pipeline then stops with "Internal data stream error ... not-negotiated"; the camera can still be
// held by another process (face unlock, a PipeWire node, an app that has not let go). So the
// preview walks a ladder of attempts, one candidate source after the other (`candidates`, usually
// libcamera then PipeWire), and for each a list of heads:
//   "full"   the largest frame the device can give (the whole sensor area: libcamera's software
//            ISP crops, it does not scale, so a smaller size is a narrower view), scaled down to
//            maxSize for the preview while a second sink keeps the full frame for photos
//   the fixed sizes the device lists (<= maxSize, largest first)
//   "fit"    any size within maxSize, chosen by the source
//   1280x720, 640x480
//   "any"    whatever the source streams by default, converted and scaled down
// An attempt fails when it cannot be linked or started, posts an error before its first frame, or
// gives no frame within `firstFrameTimeout`. "Busy" errors are retried on the same attempt with a
// growing pause first. Once every attempt failed, `state` is "failed", `errorString` / `errorDetail`
// say why (the GStreamer / libcamera message and debug string) and streamFailed() is emitted;
// retry() (or going inactive and active again) starts over. Every pipeline and every bus error is
// logged in the "tessera.camera" category.
//
// Photos are the latest frame, saved as JPEG on a worker thread. Recording rebuilds the pipeline
// with the attempt that streamed and an encoder branch (the first that works of v4l2h264enc, x264enc,
// openh264enc -> MP4, then vp8enc -> WebM) and the default microphone; when the microphone fails it
// records again without sound and says so. The sensor is released whenever `active` is false, before
// every new attempt, and when this object dies.
class PipelineCamera : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // "libcamera", "pipewire", "test" (videotestsrc, for tests and screenshots) or "" (none).
    // Test sources that misbehave on purpose: "test-large" (only streams 2592x1944, like a sensor
    // that cannot give a small size), "test-unnegotiated" (buffers without caps: every attempt ends
    // in "not-negotiated"), "test-busy" ("busy" for its first two starts, then a test pattern),
    // "test-sensor" (any size up to 2592x1944, like a sensor behind the software ISP).
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    // Sources to try in order, each { source, device } (device "" = the first of that kind);
    // overrides source / device when not empty.
    Q_PROPERTY(QVariantList candidates READ candidates WRITE setCandidates NOTIFY sourceChanged)
    // Display name of the device of that kind ("" = the first one).
    Q_PROPERTY(QString device READ device WRITE setDevice NOTIFY deviceChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QVideoSink *videoSink READ videoSink WRITE setVideoSink NOTIFY videoSinkChanged)
    // Largest stream width / height asked from the source (the software ISP pays per pixel).
    Q_PROPERTY(int maxSize READ maxSize WRITE setMaxSize NOTIFY maxSizeChanged)
    // Microphone element ("" = default: pulsesrc, pipewiresrc or autoaudiosrc; "none" = no sound).
    Q_PROPERTY(QString audioSource READ audioSource WRITE setAudioSource NOTIFY audioSourceChanged)
    // GStreamer and the source element are installed (and, for devices, one was found).
    Q_PROPERTY(bool available READ available NOTIFY sourceChanged)
    // A pipeline runs and frames arrive.
    Q_PROPERTY(bool streaming READ streaming NOTIFY streamingChanged)
    Q_PROPERTY(bool recording READ recording NOTIFY recordingChanged)
    Q_PROPERTY(bool recordingAudio READ recordingAudio NOTIFY recordingChanged)
    // File extension recordings get ("mp4" or "webm"), from the encoders that are installed.
    Q_PROPERTY(QString videoExtension READ videoExtension NOTIFY sourceChanged)
    Q_PROPERTY(QSize frameSize READ frameSize NOTIFY frameSizeChanged)
    // True while the running attempt keeps full-size frames for photos beside the scaled preview.
    Q_PROPERTY(bool fullSizeStills READ fullSizeStills NOTIFY diagnosticsChanged)
    Q_PROPERTY(int frameCount READ frameCount NOTIFY frameCountChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)
    // "idle", "starting" (an attempt runs, no frame yet), "retrying" (waiting to try again),
    // "streaming" or "failed" (every attempt failed).
    Q_PROPERTY(QString state READ state NOTIFY diagnosticsChanged)
    // The attempt in use or last tried, e.g. "libcamera 'imx582' 1280x720 (3/9)".
    Q_PROPERTY(QString attempt READ attempt NOTIFY diagnosticsChanged)
    // Element, error domain / code and debug string of the last error ("" when none).
    Q_PROPERTY(QString errorDetail READ errorDetail NOTIFY diagnosticsChanged)
    // The full description of the last pipeline started.
    Q_PROPERTY(QString pipelineDescription READ pipelineDescription NOTIFY diagnosticsChanged)
    // One line per attempt that failed since the last start over.
    Q_PROPERTY(QStringList attemptLog READ attemptLog NOTIFY diagnosticsChanged)
    // How long an attempt may take to deliver its first frame (ms).
    Q_PROPERTY(int firstFrameTimeout READ firstFrameTimeout WRITE setFirstFrameTimeout NOTIFY diagnosticsChanged)

public:
    explicit PipelineCamera(QObject *parent = nullptr);
    ~PipelineCamera() override;

    QString source() const { return m_source; }
    void setSource(const QString &s);
    QVariantList candidates() const { return m_candidates; }
    void setCandidates(const QVariantList &list);
    QString device() const { return m_device; }
    void setDevice(const QString &d);
    bool active() const { return m_active; }
    void setActive(bool on);
    QVideoSink *videoSink() const { return m_videoSink; }
    void setVideoSink(QVideoSink *sink);
    int maxSize() const { return m_maxSize; }
    void setMaxSize(int px);
    QString audioSource() const { return m_audioSource; }
    void setAudioSource(const QString &s);
    bool available() const;
    bool streaming() const { return m_streaming; }
    bool recording() const { return m_recording; }
    bool recordingAudio() const { return m_recording && m_withAudio; }
    QString videoExtension() const;
    QSize frameSize() const { return m_frameSize; }
    bool fullSizeStills() const { return m_still != nullptr; }
    int frameCount() const { return m_frameCount; }
    QString errorString() const { return m_error; }
    QString state() const { return m_state; }
    QString attempt() const;
    QString errorDetail() const { return m_errorDetail; }
    QString pipelineDescription() const { return m_description; }
    QStringList attemptLog() const { return m_attemptLog; }
    int firstFrameTimeout() const { return m_firstFrameTimeout; }
    void setFirstFrameTimeout(int ms);

    // Starts over (all attempts, fresh device list) after a failure.
    Q_INVOKABLE void retry();
    // Saves the latest frame as JPEG (photoSaved / photoFailed).
    Q_INVOKABLE void capturePhoto(const QString &path);
    // `path` may get another extension when only a WebM encoder is installed; recordingSaved
    // reports where the file really is.
    Q_INVOKABLE void startRecording(const QString &path);
    Q_INVOKABLE void stopRecording();
    // Whether a source kind can work here at all (GStreamer, element, device).
    Q_INVOKABLE static bool sourceAvailable(const QString &source);
    // The encoder chain that would be used for a recording ("" if none), e.g. "x264enc mp4mux".
    Q_INVOKABLE static QString encoderDescription();

    // One rung of the ladder: which source, and what is asked of it.
    struct Attempt {
        QString source;
        QString device;
        QString head;           // pipeline text between the source and the preview tail
        QString label;          // "full 3996x2256", "1280x720", "fit", "any"
    };
    // The attempts for these candidates ({ source, device, sizes, largest }) in order (see the
    // class comment).
    static QList<Attempt> ladder(const QVariantList &candidates, int maxSize);
    // The preview size for a `full` frame: within maxSize, same shape, even numbers.
    static QSize previewSize(const QSize &full, int maxSize);
    // The largest frame worth asking for whole (pixels): above it the software ISP is too slow
    // and the "full" rung is left out. TESSERA_CAMERA_FULL=0 leaves it out always.
    static constexpr qint64 kMaxFullPixels = 13500000;
    // A GStreamer error that means "someone else has the camera": worth waiting for.
    static bool isBusyError(const QString &domain, int code, const QString &message, const QString &debug);

signals:
    void sourceChanged();
    void deviceChanged();
    void activeChanged();
    void videoSinkChanged();
    void maxSizeChanged();
    void audioSourceChanged();
    void streamingChanged();
    void recordingChanged();
    void frameSizeChanged();
    void frameCountChanged();
    void errorStringChanged();
    void photoSaved(const QString &path);
    void photoFailed(const QString &path, const QString &message);
    void recordingSaved(const QString &path);
    void failed(const QString &message);
    void notice(const QString &message);
    // Every attempt failed (state "failed"); `message` is the last error.
    void streamFailed(const QString &message);
    void diagnosticsChanged();

private:
    struct BusError {
        QString element, message, debug, domain;
        int code = 0;
        bool busy() const { return isBusyError(domain, code, message, debug); }
    };
    bool start(bool record);
    gstrt::Element *makeSource(const Attempt &at, QString *description);
    void stop();
    void sync();
    void reset();
    void beginStreaming();
    void tryAttempt();
    void attemptFailed(const BusError &e);
    void giveUp();
    void setState(const QString &s);
    void setDetail(const BusError &e);
    QList<Attempt> buildAttempts() const;
    QVariantList effectiveCandidates() const;
    void pollBus();
    BusError takeBusError(gstrt::Message *msg);
    QString drainError();
    void finishRecording(bool ok, const QString &message = QString());
    bool nextRecordingSetup();
    bool beginRecording();
    void announceRecording();
    void setStreaming(bool on);
    void setError(const QString &e);
    void pullLoop(int generation);
    void deliver(const QVideoFrame &frame, int generation);
    QString recordBranch(QString *ext) const;

    QString m_source;
    QString m_device;
    bool m_active = false;
    QPointer<QVideoSink> m_videoSink;
    int m_maxSize = 1920;
    QString m_audioSource;
    bool m_streaming = false;
    bool m_recording = false;
    bool m_stopping = false;
    bool m_withAudio = true;
    bool m_micDropped = false;          // the microphone failed: tell once the recording runs
    QString m_errorFrom;                // element that posted the last error
    int m_encoder = 0;                  // index into the installed encoder list
    QString m_recPath;                  // as asked
    QString m_recFile;                  // as written (extension of the encoder in use)
    QElapsedTimer m_recClock;
    QElapsedTimer m_stopClock;
    QSize m_frameSize;
    int m_frameCount = 0;
    QString m_error;
    QVariantList m_candidates;
    QList<Attempt> m_attempts;
    int m_attemptIndex = -1;
    int m_busyRetries = 0;              // of the current attempt
    int m_restarts = 0;                 // after it had streamed
    int m_testBusyLeft = 2;             // "test-busy"
    bool m_gotFrame = false;            // the running pipeline delivered a frame
    QString m_state = QStringLiteral("idle");
    QString m_errorDetail;
    BusError m_startError;              // why the last start() failed, when GStreamer said
    QString m_description;
    QStringList m_attemptLog;
    int m_firstFrameTimeout = 6000;
    QTimer m_firstFrameTimer;
    QTimer m_retryTimer;
    std::atomic<int> m_generation { 0 };

    gstrt::Element *m_pipeline = nullptr;
    gstrt::Element *m_sink = nullptr;
    gstrt::Element *m_still = nullptr;  // full-size frames for photos ("full" attempts)
    gstrt::Bus *m_bus = nullptr;
    QTimer m_busTimer;
    std::thread m_worker;
    std::atomic<bool> m_run { false };
    std::atomic<bool> m_framePending { false };
    QMutex m_lastLock;
    QVideoFrame m_last;
};

// What the own pipeline can do here, for QML (tests, diagnostics): PipelineCameraProbe.available("libcamera").
class PipelineCameraProbe : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
public:
    using QObject::QObject;
    Q_INVOKABLE bool available(const QString &source) const { return PipelineCamera::sourceAvailable(source); }
    Q_INVOKABLE QString encoder() const { return PipelineCamera::encoderDescription(); }
    Q_INVOKABLE bool hasElement(const QString &factory) const;
};
