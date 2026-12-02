// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-faced's engine (docs/specs/biometrics.md 3.4, 6): the org.tessera.FaceEngine1 D-Bus object,
// scan and enrolment sessions, caller check, watchdog and idle exit. The camera (FrameSource) and the
// networks (FaceModel) are interfaces: libcamera + OpenCV on the phone (camera_libcamera.cpp,
// model_opencv.cpp), fakes in the host tests. Nothing here writes an image; only the template file.
#pragma once

#include "facecore.h"
#include "frameprep.h"

#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusMessage>
#include <QElapsedTimer>
#include <QHash>
#include <QImage>
#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QTimer>
#include <QVariantMap>

#include <memory>

class QThread;

namespace FaceEngine1 {
constexpr const char *kService = "org.tessera.FaceEngine1";
constexpr const char *kPath = "/org/tessera/FaceEngine1";
constexpr const char *kInterface = "org.tessera.FaceEngine1";
constexpr const char *kAuthService = "org.tessera.Auth1"; // the only allowed caller
} // namespace FaceEngine1

struct Detection {
    QRectF box;
    float score = 0;
    FaceCore::Landmarks landmarks;
};

// Detector + recogniser. Called from the engine's worker thread only.
class FaceModel
{
public:
    virtual ~FaceModel() = default;
    virtual bool modelsFound() const = 0;
    virtual bool load(QString *error) = 0;
    virtual void unload() = 0;
    virtual bool loaded() const = 0;
    virtual QString modelSha256() const = 0;
    // Faces in an upright RGB888 frame, full-frame coordinates.
    virtual QList<Detection> detect(const QImage &frame) = 0;
    // Aligned 112 x 112 crop -> 128 floats, L2-normalised.
    virtual FaceCore::Vec embed(const QImage &frame, const Detection &d) = 0;
    // 24 x 14 grey patches around both eyes of the aligned crop, normalised (6.6).
    virtual bool eyePatches(const QImage &frame, const Detection &d, QList<float> *left, QList<float> *right) = 0;
    // Variance of the Laplacian of the aligned crop.
    virtual double sharpness(const QImage &frame, const Detection &d) = 0;
};

// The front camera. start()/stop() run on the engine's thread; frames may arrive on any thread.
// Frames come as the sensor delivers them (RGB, possibly downscaled); the engine turns them upright
// by orientation() and lifts dark ones (FramePrep) on its worker, for the networks and the preview alike.
class FrameSource : public QObject
{
    Q_OBJECT
public:
    enum OpenResult { Opened, Busy, Failed, NoCamera };
    using QObject::QObject;
    virtual bool found() const = 0;
    virtual QVariantMap info() const = 0; // cameraId, size, format, rotation, orientation
    virtual OpenResult start() = 0;       // acquire + configure + start; one try, never a retry loop
    virtual void stop() = 0;              // stop + release, within 100 ms
    virtual bool running() const = 0;
    // How the frames of the current stream sit (valid after start()).
    virtual FramePrep::Orientation orientation() const { return {}; }
Q_SIGNALS:
    void frameReady(const QImage &frame, qint64 tMs); // as captured, see orientation()
    void failed(bool busy);
};

struct EngineConfig {
    double threshold = FaceCore::kDefaultThreshold;
    QString templatesPath;   // $XDG_DATA_HOME/tessera/face/templates.json
    QString modelId = QStringLiteral("sface-2021dec");
    int idleExitMs = 300000; // exit after 300 s with no models loaded and no call (0 = never)
    int enrolTimeoutMs = 90000;
    int embedIntervalMs = 100; // SFace at most 10 fps (6.2); tests use 0
    bool debug = false;      // TESSERA_FACE_DEBUG=1: log scores (never embeddings)
    QString version = QStringLiteral("1");
};

class FaceEngine : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.FaceEngine1")
    // Signals are sent by hand (unicast to the caller / the preview receiver), so the
    // introspection data is spelled out here.
    Q_CLASSINFO("D-Bus Introspection", ""
        "  <interface name=\"org.tessera.FaceEngine1\">\n"
        "    <method name=\"GetInfo\"><arg direction=\"out\" type=\"a{sv}\"/>"
        "<annotation name=\"org.qtproject.QtDBus.QtTypeName.Out0\" value=\"QVariantMap\"/></method>\n"
        "    <method name=\"Prepare\"/>\n"
        "    <method name=\"Release\"/>\n"
        "    <method name=\"Scan\"><arg name=\"opts\" direction=\"in\" type=\"a{sv}\"/>"
        "<arg direction=\"out\" type=\"u\"/>"
        "<annotation name=\"org.qtproject.QtDBus.QtTypeName.In0\" value=\"QVariantMap\"/></method>\n"
        "    <method name=\"CancelScan\"><arg name=\"id\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolBegin\"><arg name=\"previewDest\" direction=\"in\" type=\"s\"/>"
        "<arg direction=\"out\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolBeginAlternate\"><arg name=\"previewDest\" direction=\"in\" type=\"s\"/>"
        "<arg direction=\"out\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolNextScan\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolCommit\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolCancel\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"DeleteTemplates\"/>\n"
        "    <method name=\"AddAdaptive\"><arg name=\"id\" direction=\"in\" type=\"u\"/>"
        "<arg direction=\"out\" type=\"b\"/></method>\n"
        "    <signal name=\"Prepared\"><arg name=\"ok\" type=\"b\"/></signal>\n"
        "    <signal name=\"ScanState\"><arg name=\"id\" type=\"u\"/><arg name=\"state\" type=\"s\"/></signal>\n"
        "    <signal name=\"ScanResult\"><arg name=\"id\" type=\"u\"/><arg name=\"result\" type=\"s\"/>"
        "<arg name=\"bestScore\" type=\"d\"/><arg name=\"blinkSeen\" type=\"b\"/>"
        "<arg name=\"elapsedMs\" type=\"i\"/></signal>\n"
        "    <signal name=\"EnrolProgress\"><arg name=\"session\" type=\"u\"/><arg name=\"scan\" type=\"u\"/>"
        "<arg name=\"ticks72\" type=\"ay\"/><arg name=\"guidance\" type=\"s\"/>"
        "<arg name=\"faceBox\" type=\"(dddd)\"/></signal>\n"
        "    <signal name=\"EnrolPreview\"><arg name=\"session\" type=\"u\"/><arg name=\"jpeg\" type=\"ay\"/></signal>\n"
        "    <signal name=\"EnrolFinished\"><arg name=\"session\" type=\"u\"/><arg name=\"ok\" type=\"b\"/>"
        "<arg name=\"reason\" type=\"s\"/></signal>\n"
        "  </interface>\n")

public:
    FaceEngine(FrameSource *camera, std::unique_ptr<FaceModel> model, const EngineConfig &cfg,
               QObject *parent = nullptr);
    ~FaceEngine() override;

    // Exports the object and claims org.tessera.FaceEngine1 (claimName false: tests on a private bus).
    bool registerOn(QDBusConnection bus, bool claimName = true);
    // Tests: skip the GetNameOwner(org.tessera.Auth1) check.
    void setCallerCheck(bool on) { m_callerCheck = on; }
    // Monotonic ms used for scan timing (tests may replace the frame clock by passing tMs).
    qint64 now() const { return m_clock.elapsed(); }
    const FaceCore::TemplateFile &templates() const { return m_templates; }
    bool needsReenrol() const { return m_needsReenrol; }
    bool scanning() const { return m_scan != nullptr; }
    bool enrolling() const { return m_enrol != nullptr; }

public Q_SLOTS:
    QVariantMap GetInfo();
    void Prepare();
    void Release();
    uint Scan(const QVariantMap &opts);
    void CancelScan(uint id);
    uint EnrolBegin(const QString &previewDest);
    // Tessera extension (SV-4): enrol the alternate appearance (set 1) without touching set 0.
    uint EnrolBeginAlternate(const QString &previewDest);
    void EnrolNextScan(uint session);
    void EnrolCommit(uint session);
    void EnrolCancel(uint session);
    void DeleteTemplates();
    // Tessera extension (6.9, SV-4): the passcode was entered within 10 s of failed scan `id` whose
    // best score was 0.35 <= best < T: keep that scan's best embedding as an adaptive template.
    bool AddAdaptive(uint id);

Q_SIGNALS:
    void Prepared(bool ok);
    void ScanState(uint id, const QString &state);
    void ScanResult(uint id, const QString &result, double bestScore, bool blinkSeen, int elapsedMs);
    // C++ side (tests): an enrolment progress / finish was sent.
    void enrolProgressSent(uint session, uint scan, const QByteArray &ticks, const QString &guidance);
    void enrolFinishedSent(uint session, bool ok, const QString &reason);
    void previewSent(uint session, int bytes, const QByteArray &jpeg);
    void frameAnalyzed(qint64 tMs);

private:
    struct Analysis {
        qint64 t = 0;
        QSize frameSize;
        double luma = 0;     // judged luma (FramePrep::judgedLuma)
        double rawLuma = 0;  // as the camera delivered it
        bool lifted = false; // FramePrep::normalise brightened the frame
        int faces = 0;
        Detection face;
        double widthFraction = 0;
        bool eyesInside = false;
        FaceCore::Vec embedding;
        double quality = 0;
        QList<float> leftEye, rightEye;
        bool hasEyes = false;
        QByteArray preview; // JPEG, enrolment only
    };
    struct ScanSession;
    struct EnrolSession;

    bool allowed();
    void deny();
    void onFrame(const QImage &frame, qint64 tMs);
    void onAnalyzed(const Analysis &a);
    void onCameraFailed(bool busy);
    void dispatch();
    bool ensureCamera();
    void stopCamera();
    void ensureModels();
    void finishScan();
    void scanStateChanged();
    void finishEnrol(bool ok, const QString &reason);
    void sendEnrolProgress(const QString &guidance, const QRectF &box);
    void touch();
    uint beginEnrol(const QString &previewDest, int set);
    void loadTemplates();

    FrameSource *m_camera;
    std::shared_ptr<FaceModel> m_model;
    EngineConfig m_cfg;
    QDBusConnection m_bus = QDBusConnection(QString());
    bool m_callerCheck = true;
    QElapsedTimer m_clock;
    QThread *m_worker = nullptr;
    QObject *m_workerCtx = nullptr;
    bool m_workerBusy = false;
    bool m_modelsLoaded = false;
    bool m_modelsLoading = false;
    bool m_modelsFailed = false;
    QImage m_pending;
    qint64 m_pendingT = -1;
    qint64 m_lastEmbedT = -1000;
    qint64 m_lastPreviewT = -1000;
    qint64 m_lastProgressT = -1000;
    bool m_logFrame = false; // log the first analysed frame of an enrolment (orientation, light)
    uint m_nextId = 1;
    std::unique_ptr<ScanSession> m_scan;
    std::unique_ptr<EnrolSession> m_enrol;
    FaceCore::TemplateFile m_templates;
    bool m_needsReenrol = false;
    // The last failed scan, for AddAdaptive within 10 s.
    uint m_lastFailedId = 0;
    FaceCore::Vec m_lastFailedBest;
    double m_lastFailedScore = -1;
    qint64 m_lastFailedAt = -1;
    QTimer m_tick;      // scan / enrol timeouts
    QTimer m_watchdog;  // camera hard cap
    QTimer m_idle;      // idle exit
};
