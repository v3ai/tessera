// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-faced: the face unlock engine (docs/specs/biometrics.md 3.4, 6, 12).
//
//   tessera-faced              D-Bus activated user daemon (org.tessera.FaceEngine1, session bus)
//   tessera-faced --self-test  device check: camera, formats, timings; writes no file
//
// Config: ~/.config/tessera/faced.conf  ([camera] id=, rotation=; [match] threshold=)
// Models: $TESSERA_FACE_MODELS or <datadir>/tessera/face
// Templates: $XDG_DATA_HOME/tessera/face/templates.json (0600)
#include "camera_libcamera.h"
#include "faceengine.h"
#include "model_opencv.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QSettings>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>

#include <cstdio>

#ifndef TESSERA_FACE_MODELS_DIR
#define TESSERA_FACE_MODELS_DIR "/usr/share/tessera/face"
#endif

namespace {
QString configPath()
{
    QString base = qEnvironmentVariable("XDG_CONFIG_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.config");
    return base + QStringLiteral("/tessera/faced.conf");
}

QString templatesPath()
{
    QString base = qEnvironmentVariable("XDG_DATA_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/share");
    return base + QStringLiteral("/tessera/face/templates.json");
}

QString modelsDir()
{
    const QString env = qEnvironmentVariable("TESSERA_FACE_MODELS");
    return env.isEmpty() ? QStringLiteral(TESSERA_FACE_MODELS_DIR) : env;
}

int selfTest(LibcameraSource &camera, OpenCvFaceModel &model)
{
    QTextStream out(stdout);
    camera.probe();
    if (!camera.found()) {
        out << "no front camera\n";
        return 3;
    }
    const QVariantMap probed = camera.info();
    out << "camera: " << probed.value(QStringLiteral("cameraId")).toString() << " ("
        << probed.value(QStringLiteral("model")).toString() << "), rotation "
        << probed.value(QStringLiteral("rotation")).toInt() << "\n";
    if (!model.modelsFound()) {
        out << "models: not found in " << modelsDir() << "\n";
        return 2;
    }
    QElapsedTimer t;
    t.start();
    QString error;
    if (!model.load(&error)) {
        out << "models: " << error << "\n";
        return 2;
    }
    out << "models: loaded in " << t.elapsed() << " ms\n";
    out.flush();

    QList<QImage> frames;
    qint64 firstFrameMs = -1;
    QEventLoop loop;
    QObject::connect(&camera, &FrameSource::frameReady, &loop, [&](const QImage &img, qint64) {
        if (firstFrameMs < 0)
            firstFrameMs = t.elapsed();
        if (frames.size() < 10)
            frames.append(img);
        if (frames.size() >= 10)
            loop.quit();
    }, Qt::QueuedConnection);
    t.restart();
    const FrameSource::OpenResult r = camera.start();
    if (r != FrameSource::Opened) {
        out << (r == FrameSource::Busy ? "camera busy (another app holds it)\n" : "camera could not start\n");
        return 4;
    }
    QTimer::singleShot(5000, &loop, &QEventLoop::quit);
    loop.exec();
    camera.stop(); // the camera is closed before any processing
    const QVariantMap info = camera.info();
    out << "stream: " << info.value(QStringLiteral("format")).toString() << " "
        << info.value(QStringLiteral("width")).toInt() << "x" << info.value(QStringLiteral("height")).toInt()
        << ", time to first frame " << firstFrameMs << " ms, " << frames.size() << " frames\n";
    if (frames.isEmpty())
        return 4;
    double detMs = 0, embMs = 0;
    int embedded = 0, withFace = 0;
    for (const QImage &f : std::as_const(frames)) {
        const QList<Detection> d = model.detect(f);
        detMs += model.detectMs();
        if (!d.isEmpty()) {
            ++withFace;
            model.embed(f, d.first());
            embMs += model.embedMs();
            ++embedded;
        }
    }
    out << "frames with a face: " << withFace << "/" << frames.size() << "\n";
    out << QStringLiteral("detector (YuNet): %1 ms per frame\n").arg(detMs / frames.size(), 0, 'f', 1);
    if (embedded)
        out << QStringLiteral("recogniser (SFace): %1 ms per face\n").arg(embMs / embedded, 0, 'f', 1);
    out << "no files written\n";
    return 0;
}
} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("tessera-faced"));
    const QStringList args = app.arguments();
    if (args.contains(QStringLiteral("--help"))) {
        std::puts("usage: tessera-faced [--self-test]\n"
                  "Face unlock engine for the Tessera shell (org.tessera.FaceEngine1 on the session bus).");
        return 0;
    }

    QSettings conf(configPath(), QSettings::IniFormat);
    CameraSettings cs;
    cs.id = conf.value(QStringLiteral("camera/id")).toString();
    cs.rotation = conf.value(QStringLiteral("camera/rotation"), -1).toInt();
    LibcameraSource camera(cs);
    auto model = std::make_unique<OpenCvFaceModel>(modelsDir());

    if (args.contains(QStringLiteral("--self-test")))
        return selfTest(camera, *model);

    camera.probe();
    EngineConfig cfg;
    cfg.threshold = FaceCore::clampThreshold(conf.value(QStringLiteral("match/threshold"),
                                                        FaceCore::kDefaultThreshold).toDouble());
    cfg.templatesPath = templatesPath();
    cfg.debug = qEnvironmentVariableIntValue("TESSERA_FACE_DEBUG") == 1;
    FaceEngine engine(&camera, std::move(model), cfg);
    if (!engine.registerOn(QDBusConnection::sessionBus())) {
        qWarning("faced: could not claim %s on the session bus", FaceEngine1::kService);
        return 1;
    }
    return app.exec();
}
