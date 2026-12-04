// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QCameraDevice>
#include <QCameraFormat>
#include <QList>
#include <QObject>
#include <QSize>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <QCamera>

// Which camera the app may open, and through what.
//
// Qt Multimedia lists every video node it can see. On a phone whose cameras sit behind libcamera
// (Fairphone 4: qcom-camss) that includes the raw camera-subsystem nodes (/dev/video0..), which
// cannot stream without a configured media graph and a software ISP: opening one fails ("S_FMT
// failed for YUYV @ 8191x8191: Resource busy") and can block the real libcamera user. CameraSources
// never hands those out. It prefers, in order:
//   libcamera  the app's own GStreamer libcamerasrc pipeline (PipelineCamera), then PipeWire's
//              camera nodes through pipewiresrc as its fallback (pipelineCandidates())
//   pipewire   the same when only PipeWire offers cameras
//   qt         Qt Multimedia, for a plain (UVC) webcam; also the last resort after the own
//              pipeline when Qt lists a libcamera / PipeWire camera (`fallback` "qt")
//   none       no usable camera ("No camera available")
// The own pipeline comes first for libcamera / PipeWire cameras because Qt Multimedia asks them for
// one exact format (no size ladder, no converter in front) and fails with "Internal data stream
// error ... not-negotiated" when the camera adjusts it; it has no flash / zoom / focus control for
// them either. TESSERA_CAMERA_PIPELINE=qt|libcamera|pipewire|test|none forces a choice (test =
// videotestsrc; test-unnegotiated, test-large and test-busy misbehave on purpose). Nothing is probed until probe() is called (mock mode never does).
class CameraSources : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool probed READ probed NOTIFY changed)
    Q_PROPERTY(QString backend READ backend NOTIFY changed)
    // The backend to switch to when the chosen one fails at run time ("" = none): the own pipeline
    // after Qt Multimedia, or "qt" after the own pipeline.
    Q_PROPERTY(QString fallback READ fallback NOTIFY changed)
    Q_PROPERTY(int qtDeviceCount READ qtDeviceCount NOTIFY changed)
    Q_PROPERTY(int pipelineDeviceCount READ pipelineDeviceCount NOTIFY changed)
    // One line per device and the decision, for logs and diagnostics.
    Q_PROPERTY(QStringList report READ report NOTIFY changed)
    // With backend "none": why there is no camera, in words for the screen ("" when the probe
    // found nothing particular to say).
    Q_PROPERTY(QString diagnosis READ diagnosis NOTIFY changed)

public:
    explicit CameraSources(QObject *parent = nullptr);

    bool probed() const { return m_probed; }
    QString backend() const { return m_backend; }
    QString fallback() const { return m_fallback; }
    int qtDeviceCount() const { return int(m_qt.size()); }
    int pipelineDeviceCount() const;
    QStringList report() const { return m_report; }
    QString diagnosis() const { return m_diagnosis; }

    // What the probe saw of the system, for diagnose().
    struct Facts {
        int deviceNodes = 0;         // /dev/video* and /dev/media*
        int accessibleNodes = 0;     // of those, readable and writable by this user
        int rawNodes = 0;            // camera-subsystem / ISP capture nodes (only libcamera drives them)
        bool mediaController = false; // a /dev/media* node exists (a camera subsystem, not a webcam)
        bool gstreamer = false;      // GStreamer could be loaded
        bool libcameraSource = false; // its libcamerasrc element is installed
        bool cameraService = false;  // a PipeWire socket exists (a camera node may still appear)
    };
    // The reason no camera can be used, most specific first: nothing there, no permission,
    // software missing, or hardware the kernel / libcamera cannot drive yet.
    static QString diagnose(const Facts &facts);
    static Facts systemFacts(int rawNodes);

    Q_INVOKABLE void probe();
    // probe() again with a fresh GStreamer device list (a PipeWire node or libcamera camera that
    // was not there at start).
    Q_INVOKABLE void reprobe();
    // False when this machine clearly has no camera that could still appear: no /dev/video* or
    // /dev/media* node and no PipeWire socket. Then there is nothing to wait for.
    Q_INVOKABLE bool cameraMayAppear() const;
    // The Qt Multimedia device for the back (front = false) or front camera; null when none.
    Q_INVOKABLE QCameraDevice qtDevice(bool front) const;
    // Display name of the GStreamer device for the own pipeline ("" = the source's default).
    Q_INVOKABLE QString pipelineDevice(bool front) const;
    // What the own pipeline should try for the back / front camera, in order: [{ source, device,
    // sizes }], the chosen kind first (libcamera, then PipeWire), then the other kind.
    Q_INVOKABLE QVariantList pipelineCandidates(bool front) const;
    // Kind of the device the app streams from: "libcamera", "pipewire", "v4l2", "test" or "".
    Q_INVOKABLE QString kindFor(bool front) const;
    // Clockwise rotation (0/90/180/270) that shows the sensor image upright in portrait.
    Q_INVOKABLE int rotationFor(bool front) const;
    // A sensor's libcamera Rotation (counter-clockwise correction) as the clockwise angle above.
    static int clockwiseFromSensorRotation(int rotation);
    // A preview / capture format no larger than `maxSize` on its long side (the software ISP pays
    // per pixel); null when the device lists none.
    Q_INVOKABLE QCameraFormat bestFormat(const QCameraDevice &device, int maxSize = 1920) const;
    // Sets bestFormat() of the camera's device on it (no-op when the device lists no formats).
    Q_INVOKABLE void applyBestFormat(QCamera *camera, int maxSize = 1920) const;
    // QCamera::Feature::CustomFocusPoint, without naming the enum in QML (Qt 6.12 has no
    // `Camera.Feature` in QML: "Cannot read property 'CustomFocusPoint' of undefined").
    Q_INVOKABLE static bool hasCustomFocus(int supportedFeatures);
    Q_INVOKABLE static bool cameraHasCustomFocus(QCamera *camera);
    // One line in the app log ("tessera.camera" category), for the QML side of the camera paths.
    Q_INVOKABLE static void log(const QString &line);
    // Starts the shareable log file (cameralog.h); call before probe(), never in mock mode.
    // Returns the path with the home directory as "~", "" when no file is written.
    Q_INVOKABLE static QString enableLogFile();
    // A camera error in words for the screen: GStreamer's "Internal data stream error" and
    // friends say nothing to a user. Unknown messages come back unchanged; the raw text stays in
    // the detail line and in the log.
    Q_INVOKABLE static QString friendlyError(const QString &raw, const QString &detail = QString());

    // Classification of one Qt Multimedia device: "libcamera", "pipewire", "v4l2" (usable) or
    // "raw" (a camera-subsystem / ISP node that must not be opened). `gstKind` / `gstDriver` come
    // from the GStreamer device of the same name when known; `libcameraPresent` says whether
    // libcamera (directly or through PipeWire) manages cameras on this system.
    static QString classify(const QString &description, const QList<QSize> &sizes, const QString &gstKind,
                            const QString &gstDriver, bool libcameraPresent);
    // Position from a description / location hint: 1 back, 2 front, 0 unknown.
    static int positionHint(const QString &description, const QString &location);
    // Which of several cameras is the back (front = false) or front one. `names` and `positions`
    // (1 back, 2 front, 0 unknown) run in parallel; `prefer` is a part of the wanted camera's name
    // ("" = none). With several cameras on the wanted side the first by name wins: libcamera names
    // a camera by its firmware path, so the main sensor (FP4: .../i2c-bus@0/camera@1a) comes
    // before the ultra-wide one (.../i2c-bus@1/camera@1a) whatever order they were found in.
    // -1 when the list is empty.
    static int choose(const QStringList &names, const QList<int> &positions, bool front, const QString &prefer);

signals:
    void changed();

private:
    struct Entry {
        QCameraDevice device;          // Qt path
        QString name;                  // description / display name
        QString kind;
        int position = 0;              // 1 back, 2 front, 0 unknown
        int rotation = -1;
        QList<QSize> sizes;            // fixed sizes the GStreamer device lists
        QSize largest;                 // the largest frame it can give (the whole sensor area)
    };
    int pick(const QList<Entry> &list, bool front) const;
    void probeWith(bool refresh);

    bool m_probed = false;
    QString m_backend = QStringLiteral("none");
    QString m_fallback;
    QList<Entry> m_qt;
    QList<Entry> m_pipeline;           // devices of the chosen own-pipeline kind (flip, rotation)
    QList<Entry> m_allPipeline;        // libcamera and PipeWire devices (candidates)
    QStringList m_report;
    QString m_diagnosis;
};
