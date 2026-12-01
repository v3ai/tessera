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
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <thread>

namespace gstrt { struct Element; struct Bus; struct Sample; }

// The Camera app's own capture pipeline: a libcamera (or PipeWire) source through GStreamer into a
// QVideoSink, used when Qt Multimedia only offers raw camera-subsystem nodes it cannot drive.
//
//   preview    <source> ! capsfilter(<= maxWidth) ! videoconvert ! appsink        -> videoSink
//   recording  <source> ! capsfilter ! tee ! (appsink) + (encoder ! mux ! filesink) + <mic> ! encoder
//
// Photos are the latest frame, saved as JPEG on a worker thread. Recording rebuilds the pipeline
// with an encoder branch (the first that works of v4l2h264enc, x264enc, openh264enc -> MP4, then
// vp8enc -> WebM) and the default microphone; when the microphone fails it records again without
// sound and says so. The sensor is released whenever `active` is false and when this object dies.
class PipelineCamera : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // "libcamera", "pipewire", "test" (videotestsrc, for tests and screenshots) or "" (none).
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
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
    Q_PROPERTY(int frameCount READ frameCount NOTIFY frameCountChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)

public:
    explicit PipelineCamera(QObject *parent = nullptr);
    ~PipelineCamera() override;

    QString source() const { return m_source; }
    void setSource(const QString &s);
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
    int frameCount() const { return m_frameCount; }
    QString errorString() const { return m_error; }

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

private:
    bool start(bool record);
    gstrt::Element *makeSource();
    void stop();
    void sync();
    void pollBus();
    QString drainError();
    void finishRecording(bool ok, const QString &message = QString());
    bool nextRecordingSetup();
    bool beginRecording();
    void announceRecording();
    void setStreaming(bool on);
    void setError(const QString &e);
    void pullLoop();
    void deliver(const QVideoFrame &frame);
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

    gstrt::Element *m_pipeline = nullptr;
    gstrt::Element *m_sink = nullptr;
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
