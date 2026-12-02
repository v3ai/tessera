// SPDX-License-Identifier: GPL-3.0-or-later
#include "faceengine.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QImageWriter>
#include <QThread>

using namespace FaceCore;

namespace {
const QString kErrAccess = QStringLiteral("org.tessera.FaceEngine1.Error.AccessDenied");

QByteArray previewJpeg(const QImage &frame)
{
    // Centre square of the upright, lifted frame, mirrored like a mirror, 240 x 240, quality 70;
    // memory only (9). The receiver shows it as it is.
    const QImage sq = FramePrep::previewImage(frame, 240);
    if (sq.isNull())
        return {};
    QByteArray out;
    QBuffer buf(&out);
    buf.open(QIODevice::WriteOnly);
    QImageWriter w(&buf, "jpeg");
    w.setQuality(70);
    if (!w.write(sq))
        return {};
    return out;
}

// "cameraId=... rotation=90 ..." for the log (no image data in it).
QString describeInfo(const QVariantMap &info)
{
    QStringList parts;
    for (auto it = info.constBegin(); it != info.constEnd(); ++it)
        parts << it.key() + QLatin1Char('=') + it.value().toString();
    return parts.join(QLatin1Char(' '));
}

QVariant faceBoxArg(const QRectF &r)
{
    QDBusArgument a;
    a.beginStructure();
    a << r.x() << r.y() << r.width() << r.height();
    a.endStructure();
    return QVariant::fromValue(a);
}
} // namespace

struct FaceEngine::ScanSession {
    uint id = 0;
    QString owner;
    ScanMachine machine;
    qint64 start = 0;
    QString lastState;
    Vec bestVec;
    double bestScore = -1;
    EyeReference refLeft, refRight;
    BlinkDetector blink;
};

struct FaceEngine::EnrolSession {
    uint id = 0;
    QString owner;
    QString previewDest;
    int set = 0;
    int scanNo = 1;
    EnrolScan scan;
    QList<Template> scan1;
    QList<Template> scan2;
    bool waitingNext = false; // scan 1 done, waiting for EnrolNextScan
    bool done = false;        // scan 2 done, waiting for EnrolCommit
    qint64 started = 0;
    QDBusServiceWatcher *watcher = nullptr;
};

FaceEngine::FaceEngine(FrameSource *camera, std::unique_ptr<FaceModel> model, const EngineConfig &cfg, QObject *parent)
    : QObject(parent), m_camera(camera), m_model(std::move(model)), m_cfg(cfg)
{
    m_cfg.threshold = clampThreshold(m_cfg.threshold);
    m_clock.start();
    m_worker = new QThread(this);
    m_worker->setObjectName(QStringLiteral("faced-worker"));
    m_workerCtx = new QObject;
    m_workerCtx->moveToThread(m_worker);
    m_worker->start();

    if (m_camera) {
        connect(m_camera, &FrameSource::frameReady, this, &FaceEngine::onFrame, Qt::QueuedConnection);
        connect(m_camera, &FrameSource::failed, this, &FaceEngine::onCameraFailed, Qt::QueuedConnection);
    }
    m_tick.setInterval(50);
    connect(&m_tick, &QTimer::timeout, this, [this] {
        if (m_scan) {
            m_scan->machine.tick(now() - m_scan->start);
            scanStateChanged();
        }
        if (m_enrol && now() - m_enrol->started >= m_cfg.enrolTimeoutMs)
            finishEnrol(false, QStringLiteral("timeout"));
    });
    m_watchdog.setSingleShot(true);
    connect(&m_watchdog, &QTimer::timeout, this, [this] {
        qWarning("faced: watchdog: closing the camera");
        stopCamera();
        if (m_scan) {
            m_scan->machine.tick(m_scan->machine.options().maxCameraMs + 1); // relative to the scan start
            scanStateChanged();
        }
        if (m_enrol)
            finishEnrol(false, QStringLiteral("timeout"));
    });
    m_idle.setSingleShot(true);
    connect(&m_idle, &QTimer::timeout, this, [this] {
        if (m_modelsLoaded || m_scan || m_enrol) {
            touch();
            return;
        }
        qInfo("faced: idle, exiting");
        QCoreApplication::quit();
    });
    loadTemplates();
    touch();
}

FaceEngine::~FaceEngine()
{
    stopCamera();
    m_worker->quit();
    m_worker->wait();
    delete m_workerCtx;
    m_templates.wipe();
    std::fill(m_lastFailedBest.begin(), m_lastFailedBest.end(), 0.0f);
}

bool FaceEngine::registerOn(QDBusConnection bus, bool claimName)
{
    m_bus = bus;
    if (!bus.registerObject(QString::fromLatin1(FaceEngine1::kPath), this, QDBusConnection::ExportAllSlots))
        return false;
    if (claimName && !bus.registerService(QString::fromLatin1(FaceEngine1::kService))) {
        bus.unregisterObject(QString::fromLatin1(FaceEngine1::kPath));
        return false;
    }
    return true;
}

void FaceEngine::touch()
{
    if (m_cfg.idleExitMs > 0)
        m_idle.start(m_cfg.idleExitMs);
}

void FaceEngine::loadTemplates()
{
    if (m_cfg.templatesPath.isEmpty())
        return;
    const QString sha = m_model && m_model->modelsFound() ? m_model->modelSha256() : QString();
    TemplateFile tf;
    switch (TemplateFile::load(m_cfg.templatesPath, sha, &tf)) {
    case TemplateFile::Loaded:
        m_templates = tf;
        m_needsReenrol = false;
        break;
    case TemplateFile::Missing:
        m_needsReenrol = false;
        break;
    case TemplateFile::BadPermissions:
        qWarning("faced: refusing templates file with wrong owner or permissions (must be 0600)");
        m_needsReenrol = true;
        break;
    case TemplateFile::Corrupt:
        qWarning("faced: templates file unreadable");
        m_needsReenrol = true;
        break;
    case TemplateFile::ModelMismatch:
        qWarning("faced: templates were made with another model; set up face unlock again");
        tf.wipe();
        m_needsReenrol = true;
        break;
    case TemplateFile::Outdated:
        qWarning("faced: templates were made from camera frames that were not upright; set up face unlock again");
        tf.wipe();
        m_needsReenrol = true;
        break;
    }
}

// ------------------------------------------------------------------ caller check

bool FaceEngine::allowed()
{
    touch();
    if (!calledFromDBus() || !m_callerCheck)
        return true;
    QDBusConnectionInterface *iface = connection().interface();
    const QDBusReply<QString> owner = iface ? iface->serviceOwner(QString::fromLatin1(FaceEngine1::kAuthService))
                                            : QDBusReply<QString>();
    if (owner.isValid() && owner.value() == message().service())
        return true;
    deny();
    return false;
}

void FaceEngine::deny()
{
    sendErrorReply(kErrAccess, QStringLiteral("only the owner of org.tessera.Auth1 may use the face engine"));
}

// ------------------------------------------------------------------ D-Bus API

QVariantMap FaceEngine::GetInfo()
{
    if (!allowed())
        return {};
    const QVariantMap cam = m_camera ? m_camera->info() : QVariantMap();
    return {{QStringLiteral("cameraFound"), m_camera && m_camera->found()},
            {QStringLiteral("cameraId"), cam.value(QStringLiteral("cameraId")).toString()},
            {QStringLiteral("modelsFound"), m_model && m_model->modelsFound()},
            {QStringLiteral("enrolled"), m_templates.enrolled() && !m_needsReenrol},
            {QStringLiteral("templates"), int(m_templates.templates.size())},
            {QStringLiteral("alternate"), m_templates.setCount() > 1},
            {QStringLiteral("modelId"), m_cfg.modelId},
            {QStringLiteral("needsReenrol"), m_needsReenrol},
            {QStringLiteral("version"), m_cfg.version}};
}

void FaceEngine::Prepare()
{
    if (!allowed())
        return;
    if (m_modelsLoaded) {
        QDBusMessage s = QDBusMessage::createSignal(QString::fromLatin1(FaceEngine1::kPath),
                                                    QString::fromLatin1(FaceEngine1::kInterface),
                                                    QStringLiteral("Prepared"));
        s << true;
        if (m_bus.isConnected())
            m_bus.send(s);
        Q_EMIT Prepared(true);
        return;
    }
    ensureModels();
}

void FaceEngine::Release()
{
    if (!allowed())
        return;
    if (m_scan) {
        m_scan->machine.cancel();
        scanStateChanged();
    }
    if (m_enrol)
        finishEnrol(false, QStringLiteral("cancelled"));
    stopCamera();
    if (m_modelsLoaded) {
        auto model = m_model;
        QMetaObject::invokeMethod(m_workerCtx, [model] { model->unload(); }, Qt::QueuedConnection);
        m_modelsLoaded = false;
    }
    m_modelsFailed = false;
}

uint FaceEngine::Scan(const QVariantMap &opts)
{
    if (!allowed())
        return 0;
    if (m_scan) { // a new Scan cancels the running one
        m_scan->machine.cancel();
        scanStateChanged();
    }
    ScanOptions o;
    o.timeoutMs = qBound(500, opts.value(QStringLiteral("timeoutMs"), 4000).toInt(), 10000);
    o.noFaceLimitMs = qBound(500, opts.value(QStringLiteral("noFaceLimitMs"), 2500).toInt(), 10000);
    o.maxCameraMs = qBound(500, opts.value(QStringLiteral("maxCameraMs"), 6000).toInt(), 6000); // hard cap
    o.requireBlink = opts.value(QStringLiteral("requireBlink")).toBool();
    o.threshold = m_cfg.threshold;
    auto s = std::make_unique<ScanSession>();
    s->id = m_nextId++;
    s->owner = calledFromDBus() ? message().service() : QString();
    s->machine = ScanMachine(o);
    s->start = now();
    s->machine.start(0);
    const uint id = s->id;
    m_scan = std::move(s);
    m_lastEmbedT = -100000;

    if (m_enrol) {
        m_scan->machine.cameraFailed(true); // the camera belongs to the enrolment
    } else if (!m_model || !m_model->modelsFound() || !m_templates.enrolled() || m_needsReenrol) {
        m_scan->machine.noModels();
    } else {
        ensureModels();
        if (m_modelsFailed)
            m_scan->machine.noModels();
        else if (ensureCamera()) {
            m_watchdog.start(o.maxCameraMs + 500);
            m_tick.start();
        }
    }
    // Answer first, then report states (a finished scan reports asynchronously).
    QTimer::singleShot(0, this, [this, id] {
        if (m_scan && m_scan->id == id)
            scanStateChanged();
    });
    return id;
}

void FaceEngine::CancelScan(uint id)
{
    if (!allowed())
        return;
    if (m_scan && m_scan->id == id) {
        m_scan->machine.cancel();
        scanStateChanged();
    }
}

uint FaceEngine::EnrolBegin(const QString &previewDest)
{
    if (!allowed())
        return 0;
    return beginEnrol(previewDest, 0);
}

uint FaceEngine::EnrolBeginAlternate(const QString &previewDest)
{
    if (!allowed())
        return 0;
    if (!m_templates.enrolled())
        return 0; // the alternate appearance extends an enrolment
    return beginEnrol(previewDest, 1);
}

uint FaceEngine::beginEnrol(const QString &previewDest, int set)
{
    if (m_scan) {
        m_scan->machine.cancel();
        scanStateChanged();
    }
    if (m_enrol)
        finishEnrol(false, QStringLiteral("cancelled"));
    auto e = std::make_unique<EnrolSession>();
    e->id = m_nextId++;
    e->owner = calledFromDBus() ? message().service() : QString();
    e->previewDest = previewDest.isEmpty() ? e->owner : previewDest;
    e->set = set;
    e->scan = EnrolScan(1, set);
    e->started = now();
    e->scan.start(now());
    if (calledFromDBus() && !e->previewDest.isEmpty()) {
        e->watcher = new QDBusServiceWatcher(e->previewDest, connection(),
                                             QDBusServiceWatcher::WatchForUnregistration, this);
        const uint id = e->id;
        connect(e->watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this, id] {
            if (m_enrol && m_enrol->id == id)
                finishEnrol(false, QStringLiteral("cancelled")); // the preview receiver left
        });
    }
    const uint id = e->id;
    m_enrol = std::move(e);
    m_lastEmbedT = -100000;
    m_lastPreviewT = -1000;
    m_lastProgressT = -1000;
    m_tick.start();
    if (!m_model || !m_model->modelsFound()) {
        QTimer::singleShot(0, this, [this, id] {
            if (m_enrol && m_enrol->id == id)
                finishEnrol(false, QStringLiteral("noModels"));
        });
        return id;
    }
    ensureModels();
    const bool opened = ensureCamera(); // failures end the session (onCameraFailed)
    m_logFrame = true;
    if (opened && m_camera)
        qInfo().noquote() << "faced: enrolment" << id << "camera:" << describeInfo(m_camera->info());
    m_watchdog.start(m_cfg.enrolTimeoutMs + 500);
    return id;
}

void FaceEngine::EnrolNextScan(uint session)
{
    if (!allowed() || !m_enrol || m_enrol->id != session || !m_enrol->waitingNext)
        return;
    m_enrol->waitingNext = false;
    m_enrol->scanNo = 2;
    m_enrol->scan = EnrolScan(2, m_enrol->set);
    m_enrol->scan.start(now());
    ensureCamera();
}

void FaceEngine::EnrolCommit(uint session)
{
    if (!allowed() || !m_enrol || m_enrol->id != session)
        return;
    if (!m_enrol->done) {
        finishEnrol(false, QStringLiteral("incomplete"));
        return;
    }
    QList<Template> all = m_enrol->scan1 + m_enrol->scan2;
    if (m_enrol->set == 0) {
        m_templates.wipe();
        m_templates.created.clear();
    }
    m_templates.modelSha256 = m_model ? m_model->modelSha256() : QString();
    m_templates.model = m_cfg.modelId;
    m_templates.replaceSet(m_enrol->set, all);
    for (Template &t : all)
        std::fill(t.vec.begin(), t.vec.end(), 0.0f);
    const bool ok = m_cfg.templatesPath.isEmpty() || m_templates.save(m_cfg.templatesPath);
    if (ok)
        m_needsReenrol = false;
    finishEnrol(ok, ok ? QString() : QStringLiteral("ioError"));
}

void FaceEngine::EnrolCancel(uint session)
{
    if (!allowed())
        return;
    if (m_enrol && m_enrol->id == session)
        finishEnrol(false, QStringLiteral("cancelled"));
}

void FaceEngine::DeleteTemplates()
{
    if (!allowed())
        return;
    m_templates.wipe();
    m_templates.created.clear();
    if (!m_cfg.templatesPath.isEmpty())
        TemplateFile::remove(m_cfg.templatesPath);
    m_needsReenrol = false;
    std::fill(m_lastFailedBest.begin(), m_lastFailedBest.end(), 0.0f);
    m_lastFailedBest.clear();
    m_lastFailedId = 0;
}

bool FaceEngine::AddAdaptive(uint id)
{
    if (!allowed() || id == 0 || id != m_lastFailedId)
        return false;
    bool ok = false;
    if (now() - m_lastFailedAt <= 10000 && m_lastFailedScore >= kAdaptiveMin
        && m_lastFailedScore < m_cfg.threshold) {
        ok = m_templates.addAdaptive(m_lastFailedBest);
        if (ok && !m_cfg.templatesPath.isEmpty())
            ok = m_templates.save(m_cfg.templatesPath);
    }
    std::fill(m_lastFailedBest.begin(), m_lastFailedBest.end(), 0.0f);
    m_lastFailedBest.clear();
    m_lastFailedId = 0;
    return ok;
}

// ------------------------------------------------------------------ camera + models

bool FaceEngine::ensureCamera()
{
    if (!m_camera) {
        onCameraFailed(false);
        return false;
    }
    if (m_camera->running())
        return true;
    switch (m_camera->start()) {
    case FrameSource::Opened:
        return true;
    case FrameSource::Busy:
        onCameraFailed(true);
        return false;
    case FrameSource::Failed:
    case FrameSource::NoCamera:
        onCameraFailed(false);
        return false;
    }
    return false;
}

void FaceEngine::stopCamera()
{
    if (m_camera && m_camera->running())
        m_camera->stop();
    m_pending = QImage();
    m_watchdog.stop();
}

void FaceEngine::ensureModels()
{
    if (m_modelsLoaded || m_modelsLoading || !m_model)
        return;
    if (!m_model->modelsFound()) {
        m_modelsFailed = true;
        return;
    }
    m_modelsLoading = true;
    auto model = m_model;
    QPointer<FaceEngine> self(this);
    QMetaObject::invokeMethod(m_workerCtx, [self, model] {
        QElapsedTimer t;
        t.start();
        QString error;
        const bool ok = model->load(&error);
        const qint64 ms = t.elapsed();
        QMetaObject::invokeMethod(qApp, [self, ok, error, ms] {
            if (!self)
                return;
            self->m_modelsLoading = false;
            self->m_modelsLoaded = ok;
            self->m_modelsFailed = !ok;
            if (ok)
                qInfo("faced: models loaded in %lld ms", ms);
            else
                qWarning().noquote() << "faced: could not load models:" << error;
            if (self->m_bus.isConnected()) {
                QDBusMessage s = QDBusMessage::createSignal(QString::fromLatin1(FaceEngine1::kPath),
                                                            QString::fromLatin1(FaceEngine1::kInterface),
                                                            QStringLiteral("Prepared"));
                s << ok;
                self->m_bus.send(s);
            }
            Q_EMIT self->Prepared(ok);
            if (!ok) {
                if (self->m_scan) {
                    self->m_scan->machine.noModels();
                    self->scanStateChanged();
                }
                if (self->m_enrol)
                    self->finishEnrol(false, QStringLiteral("noModels"));
            }
            self->dispatch();
        }, Qt::QueuedConnection);
    }, Qt::QueuedConnection);
}

void FaceEngine::onCameraFailed(bool busy)
{
    stopCamera();
    if (m_scan) {
        m_scan->machine.cameraFailed(busy);
        // reported from the event loop so Scan() has answered first
        QTimer::singleShot(0, this, [this] { scanStateChanged(); });
    }
    if (m_enrol) {
        const uint id = m_enrol->id;
        QTimer::singleShot(0, this, [this, id, busy] {
            if (m_enrol && m_enrol->id == id)
                finishEnrol(false, busy ? QStringLiteral("cameraBusy") : QStringLiteral("cameraError"));
        });
    }
}

void FaceEngine::onFrame(const QImage &frame, qint64)
{
    if (!m_scan && !(m_enrol && !m_enrol->waitingNext && !m_enrol->done))
        return;
    m_pending = frame; // always the newest frame; older ones are dropped
    m_pendingT = now();
    dispatch();
}

void FaceEngine::dispatch()
{
    if (m_workerBusy || m_pending.isNull() || !m_modelsLoaded)
        return;
    const QImage frame = m_pending;
    const qint64 t = m_pendingT;
    m_pending = QImage();
    const bool wantEmbed = t - m_lastEmbedT >= m_cfg.embedIntervalMs;
    const bool wantEyes = m_scan && m_scan->machine.wantsBlink();
    const bool wantPreview = m_enrol && t - m_lastPreviewT >= 100;
    const FramePrep::Orientation orientation = m_camera ? m_camera->orientation() : FramePrep::Orientation();
    m_workerBusy = true;
    auto model = m_model;
    QPointer<FaceEngine> self(this);
    QMetaObject::invokeMethod(m_workerCtx, [self, model, frame, t, wantEmbed, wantEyes, wantPreview, orientation] {
        Analysis a;
        a.t = t;
        // Upright first (YuNet finds next to no upside-down faces, and templates must come from upright
        // faces), then lifted when dark; the networks and the preview see the same frame.
        QImage rgb = FramePrep::upright(frame, orientation);
        const FramePrep::Normalised lift = FramePrep::normalise(rgb);
        a.frameSize = rgb.size();
        a.rawLuma = lift.before;
        a.lifted = lift.applied;
        a.luma = FramePrep::judgedLuma(lift);
        const QList<Detection> dets = model->detect(rgb);
        a.faces = int(dets.size());
        if (!dets.isEmpty()) {
            a.face = *std::max_element(dets.begin(), dets.end(), [](const Detection &x, const Detection &y) {
                return x.box.width() * x.box.height() < y.box.width() * y.box.height();
            });
            a.widthFraction = rgb.width() > 0 ? a.face.box.width() / rgb.width() : 0;
            const QRectF r(0, 0, rgb.width(), rgb.height());
            a.eyesInside = r.contains(a.face.landmarks.leftEye) && r.contains(a.face.landmarks.rightEye);
            if (wantEmbed && qualityOk(a.widthFraction, rollDegrees(a.face.landmarks), a.eyesInside)) {
                a.embedding = model->embed(rgb, a.face);
                a.quality = a.face.score * model->sharpness(rgb, a.face);
            }
            if (wantEyes)
                a.hasEyes = model->eyePatches(rgb, a.face, &a.leftEye, &a.rightEye);
        }
        if (wantPreview)
            a.preview = previewJpeg(rgb);
        QMetaObject::invokeMethod(qApp, [self, a] {
            if (self)
                self->onAnalyzed(a);
        }, Qt::QueuedConnection);
    }, Qt::QueuedConnection);
}

void FaceEngine::onAnalyzed(const Analysis &a)
{
    m_workerBusy = false;
    if (!a.embedding.isEmpty())
        m_lastEmbedT = a.t;

    if (m_scan) {
        ScanSession &s = *m_scan;
        FrameObservation o;
        o.luma = a.luma;
        o.face = a.faces > 0;
        o.box = a.face.box;
        if (!a.embedding.isEmpty()) {
            o.score = best(a.embedding, m_templates.matchSet()).score;
            if (o.score > s.bestScore) {
                s.bestScore = o.score;
                std::fill(s.bestVec.begin(), s.bestVec.end(), 0.0f);
                s.bestVec = a.embedding;
            }
            if (m_cfg.debug)
                qInfo("faced: scan %u score %.3f", s.id, o.score);
        }
        if (s.machine.wantsBlink() && a.hasEyes) {
            if (!s.refLeft.ready()) {
                s.refLeft.add(a.leftEye);
                s.refRight.add(a.rightEye);
            } else {
                o.blink = s.blink.feed(ncc(a.leftEye, s.refLeft.reference()), ncc(a.rightEye, s.refRight.reference()),
                                       a.t);
            }
        }
        s.machine.frame(a.t - s.start, o);
        scanStateChanged();
    }

    if (m_enrol && !m_enrol->waitingNext && !m_enrol->done) {
        EnrolSession &e = *m_enrol;
        if (m_logFrame) {
            m_logFrame = false;
            qInfo("faced: enrolment %u first frame %dx%d upright, luma %.0f%s, %d face(s)", e.id,
                  a.frameSize.width(), a.frameSize.height(), a.rawLuma,
                  a.lifted ? qPrintable(QStringLiteral(" lifted to %1").arg(a.luma, 0, 'f', 0)) : "", a.faces);
        }
        EnrolFrame f;
        f.faces = a.faces;
        f.widthFraction = a.widthFraction;
        f.luma = a.luma;
        f.eyesInside = a.eyesInside;
        f.landmarks = a.face.landmarks;
        f.quality = a.quality;
        f.embedding = a.embedding;
        e.scan.feed(f, a.t);
        if (!a.preview.isEmpty()) {
            // Memory only: sent to the preview receiver, never stored (9).
            if (m_bus.isConnected() && !e.previewDest.isEmpty()) {
                QDBusMessage p = QDBusMessage::createTargetedSignal(
                    e.previewDest, QString::fromLatin1(FaceEngine1::kPath), QString::fromLatin1(FaceEngine1::kInterface),
                    QStringLiteral("EnrolPreview"));
                p << e.id << a.preview;
                m_bus.send(p);
            }
            m_lastPreviewT = a.t;
            Q_EMIT previewSent(e.id, int(a.preview.size()), a.preview);
        }
        QRectF box; // normalised to the frame (0..1) and mirrored like the preview
        if (a.faces > 0 && a.frameSize.width() > 0 && a.frameSize.height() > 0) {
            const double w = a.frameSize.width(), h = a.frameSize.height();
            const QRectF b = a.face.box;
            box = QRectF(1.0 - (b.x() + b.width()) / w, b.y() / h, b.width() / w, b.height() / h);
        }
        if (e.scan.complete(a.t)) {
            const QList<Template> t = e.scan.templates();
            if (e.scanNo == 1) {
                e.scan1 = t;
                e.waitingNext = true;
                stopCamera();
                sendEnrolProgress(QStringLiteral("scanComplete"), box);
            } else {
                QList<Vec> centre;
                for (const Template &x : e.scan1)
                    if (x.pose == QLatin1String("centre"))
                        centre.append(x.vec);
                if (!EnrolScan::consistent(t, centre)) {
                    sendEnrolProgress(QStringLiteral("inconsistent"), box);
                    e.scan = EnrolScan(2, e.set); // scan 2 restarts
                    e.scan.start(a.t);
                } else {
                    e.scan2 = t;
                    e.done = true;
                    stopCamera();
                    sendEnrolProgress(QStringLiteral("scanComplete"), box);
                }
            }
        } else if (a.t - m_lastProgressT >= 100) {
            m_lastProgressT = a.t;
            sendEnrolProgress(e.scan.guidance(), box);
        }
    }
    Q_EMIT frameAnalyzed(a.t);
    dispatch();
}

void FaceEngine::sendEnrolProgress(const QString &guidance, const QRectF &box)
{
    if (!m_enrol)
        return;
    const EnrolSession &e = *m_enrol;
    const QByteArray ticks = e.scan.ticks();
    if (m_bus.isConnected() && !e.owner.isEmpty()) {
        QDBusMessage p = QDBusMessage::createTargetedSignal(e.owner, QString::fromLatin1(FaceEngine1::kPath),
                                                            QString::fromLatin1(FaceEngine1::kInterface),
                                                            QStringLiteral("EnrolProgress"));
        p << e.id << uint(e.scanNo) << ticks << guidance << faceBoxArg(box);
        m_bus.send(p);
    }
    Q_EMIT enrolProgressSent(e.id, uint(e.scanNo), ticks, guidance);
}

void FaceEngine::finishEnrol(bool ok, const QString &reason)
{
    if (!m_enrol)
        return;
    std::unique_ptr<EnrolSession> e = std::move(m_enrol);
    stopCamera();
    if (!m_scan)
        m_tick.stop();
    for (QList<Template> *l : {&e->scan1, &e->scan2})
        for (Template &t : *l)
            std::fill(t.vec.begin(), t.vec.end(), 0.0f);
    if (e->watcher)
        e->watcher->deleteLater();
    if (m_bus.isConnected() && !e->owner.isEmpty()) {
        QDBusMessage f = QDBusMessage::createTargetedSignal(e->owner, QString::fromLatin1(FaceEngine1::kPath),
                                                            QString::fromLatin1(FaceEngine1::kInterface),
                                                            QStringLiteral("EnrolFinished"));
        f << e->id << ok << reason;
        m_bus.send(f);
    }
    Q_EMIT enrolFinishedSent(e->id, ok, reason);
    touch();
}

void FaceEngine::scanStateChanged()
{
    if (!m_scan)
        return;
    ScanSession &s = *m_scan;
    const QString name = ScanMachine::name(s.machine.state());
    if (name != s.lastState) {
        s.lastState = name;
        if (m_bus.isConnected() && !s.owner.isEmpty()) {
            QDBusMessage m = QDBusMessage::createTargetedSignal(s.owner, QString::fromLatin1(FaceEngine1::kPath),
                                                                QString::fromLatin1(FaceEngine1::kInterface),
                                                                QStringLiteral("ScanState"));
            m << s.id << name;
            m_bus.send(m);
        }
        Q_EMIT ScanState(s.id, name);
    }
    if (s.machine.finished())
        finishScan();
}

void FaceEngine::finishScan()
{
    std::unique_ptr<ScanSession> s = std::move(m_scan);
    if (!m_enrol) {
        stopCamera();
        m_tick.stop();
    }
    const QString result = ScanMachine::name(s->machine.state());
    const int elapsed = int(now() - s->start);
    if (m_cfg.debug)
        qInfo("faced: scan %u %s best %.3f in %d ms", s->id, qPrintable(result), s->bestScore, elapsed);
    if (s->machine.state() == ScanMachine::Failed && !s->bestVec.isEmpty()) {
        std::fill(m_lastFailedBest.begin(), m_lastFailedBest.end(), 0.0f);
        m_lastFailedId = s->id;
        m_lastFailedBest = s->bestVec;
        m_lastFailedScore = s->bestScore;
        m_lastFailedAt = now();
    }
    std::fill(s->bestVec.begin(), s->bestVec.end(), 0.0f);
    if (m_bus.isConnected() && !s->owner.isEmpty()) {
        QDBusMessage m = QDBusMessage::createTargetedSignal(s->owner, QString::fromLatin1(FaceEngine1::kPath),
                                                            QString::fromLatin1(FaceEngine1::kInterface),
                                                            QStringLiteral("ScanResult"));
        m << s->id << result << s->bestScore << s->machine.blinkSeen() << elapsed;
        m_bus.send(m);
    }
    Q_EMIT ScanResult(s->id, result, s->bestScore, s->machine.blinkSeen(), elapsed);
    touch();
}
