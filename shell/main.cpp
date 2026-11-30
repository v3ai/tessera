// SPDX-License-Identifier: GPL-3.0-or-later
// tessera — Wayland compositor + shell. OWNED BY CORE.
//
//   Nested (dev):   QT_QPA_PLATFORM=wayland tessera --mock      (scripts/run-dev.sh)
//   Device:         QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms tessera
//   Headless:       QT_QPA_PLATFORM=offscreen tessera --mock --screenshot out.png
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QTimer>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandViewporter>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "hardwarekeys.h"
#include "session.h"
#include "shellstate.h"

static QString qmlImportDir()
{
    const QString env = qEnvironmentVariable("TESSERA_QML_DIR");
    if (!env.isEmpty())
        return env;
    const QString appDir = QCoreApplication::applicationDirPath();
    for (const QString &rel : {QStringLiteral("/../qml"), QStringLiteral("/../lib/tessera/qml")}) {
        if (QFileInfo(appDir + rel + QStringLiteral("/Tessera/Core/qmldir")).exists())
            return QDir::cleanPath(appDir + rel);
    }
    return QStringLiteral(TESSERA_INSTALL_QML_DIR);
}

static bool hasArg(int argc, char **argv, const char *name)
{
    for (int i = 1; i < argc; ++i)
        if (qstrcmp(argv[i], name) == 0)
            return true;
    return false;
}

int main(int argc, char *argv[])
{
    // Environment that must exist before QGuiApplication.
    if (hasArg(argc, argv, "--mock"))
        qputenv("TESSERA_MOCK", "1");
    const QByteArray qpa = qgetenv("QT_QPA_PLATFORM");
    // The on-screen keyboard runs inside the compositor. On the wayland QPA (nested)
    // Qt wants the compositor-side spelling QT_IM_MODULES.
    if (qEnvironmentVariableIsEmpty("QT_IM_MODULE") && qEnvironmentVariableIsEmpty("QT_IM_MODULES"))
        qputenv(qpa.startsWith("wayland") ? "QT_IM_MODULES" : "QT_IM_MODULE", "qtvirtualkeyboard");
    if (qpa.startsWith("eglfs")) {
        // Device: render the logical canvas at the panel's density.
        if (qEnvironmentVariableIsEmpty("QT_SCALE_FACTOR")) {
            const double scale = Session::instance()->device().value(QStringLiteral("scale"), 1.0).toDouble();
            qputenv("QT_SCALE_FACTOR", QByteArray::number(scale));
        }
        if (qEnvironmentVariableIsEmpty("QT_SCALE_FACTOR_ROUNDING_POLICY"))
            qputenv("QT_SCALE_FACTOR_ROUNDING_POLICY", "PassThrough");
        if (qEnvironmentVariableIsEmpty("QT_QPA_EGLFS_HIDECURSOR"))
            qputenv("QT_QPA_EGLFS_HIDECURSOR", "1");
    }

    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("tessera"));
    QCoreApplication::setApplicationVersion(Session::instance()->version());
    QGuiApplication::setDesktopFileName(QStringLiteral("org.tessera.Shell"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Tessera mobile shell and Wayland compositor"));
    parser.addHelpOption();
    parser.addVersionOption();
    QCommandLineOption mockOpt(QStringLiteral("mock"), QStringLiteral("Use mock services and apps (same as TESSERA_MOCK=1)."));
    QCommandLineOption socketOpt(QStringLiteral("socket"), QStringLiteral("Wayland socket name to serve."), QStringLiteral("name"));
    QCommandLineOption deviceOpt(QStringLiteral("device"), QStringLiteral("Device profile (fairphone-fp4, generic-phone or a .json path)."), QStringLiteral("name"));
    QCommandLineOption execOpt(QStringLiteral("exec"), QStringLiteral("Launch a client command once the compositor is up (repeatable)."), QStringLiteral("cmd"));
    QCommandLineOption unlockedOpt(QStringLiteral("unlocked"), QStringLiteral("Start unlocked."));
    QCommandLineOption touchesOpt(QStringLiteral("show-touches"), QStringLiteral("Draw touch points."));
    QCommandLineOption shotOpt(QStringLiteral("screenshot"), QStringLiteral("Save a screenshot of the output to <path>."), QStringLiteral("path"));
    QCommandLineOption shotDelayOpt(QStringLiteral("screenshot-delay"), QStringLiteral("Delay before --screenshot (ms, default 2000)."), QStringLiteral("ms"), QStringLiteral("2000"));
    QCommandLineOption quitOpt(QStringLiteral("quit-after-screenshot"), QStringLiteral("Exit after writing --screenshot."));
    parser.addOptions({mockOpt, socketOpt, deviceOpt, execOpt, unlockedOpt, touchesOpt, shotOpt, shotDelayOpt, quitOpt});
    parser.process(app);

    Session *session = Session::instance();
    if (parser.isSet(deviceOpt))
        session->loadDevice(parser.value(deviceOpt));
    QString socket = parser.value(socketOpt);
    if (socket.isEmpty())
        socket = qEnvironmentVariable("TESSERA_SOCKET");
    if (socket.isEmpty()) {
        // Standalone on a device we are "the" compositor; nested we must not clash with the parent.
        const bool nested = qpa.startsWith("wayland") || qpa.startsWith("xcb");
        socket = Session::findFreeSocketName(nested ? QStringLiteral("tessera") : QStringLiteral("wayland"));
    }
    session->setSocketName(socket);
    session->setCompositor(true);
    if (parser.isSet(touchesOpt))
        session->setShowTouches(true);
    if (parser.isSet(unlockedOpt))
        ShellState::instance()->setProperty("locked", false);
    HardwareKeys::instance()->install();

    QQmlApplicationEngine engine;
    engine.addImportPath(qmlImportDir());
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Tessera.Shell", "Compositor");
    if (engine.rootObjects().isEmpty())
        return 1;

    if (auto *compositor = qobject_cast<QWaylandCompositor *>(engine.rootObjects().constFirst())) {
        auto *viewporter = new QWaylandViewporter(compositor);
        if (compositor->isCreated())
            viewporter->initialize();
    }
    qInfo("tessera: serving WAYLAND_DISPLAY=%s%s", qPrintable(socket), session->mock() ? " (mock)" : "");
    // One log line per mapped client window, once its app_id is known (clients
    // usually set it right after creating the toplevel). Used by scripts/run-nested.sh.
    QObject::connect(AppWindowModel::instance(), &AppWindowModel::windowAdded, &app, [&app](int id) {
        QTimer::singleShot(300, &app, [id] {
            const QVariantMap w = AppWindowModel::instance()->window(id);
            if (w.isEmpty())
                return;
            qInfo("tessera: window %d added app_id=%s pid=%lld", id,
                  qPrintable(w.value(QStringLiteral("waylandAppId")).toString()),
                  w.value(QStringLiteral("pid")).toLongLong());
        });
    });

    const QStringList commands = parser.values(execOpt);
    if (!commands.isEmpty()) {
        QTimer::singleShot(300, &app, [commands] {
            for (const QString &cmd : commands)
                AppModel::instance()->launchCommand(cmd);
        });
    }

    if (parser.isSet(shotOpt)) {
        const QString path = parser.value(shotOpt);
        const bool quit = parser.isSet(quitOpt);
        QTimer::singleShot(parser.value(shotDelayOpt).toInt(), &app, [path, quit] {
            QQuickWindow *window = nullptr;
            for (QWindow *w : QGuiApplication::topLevelWindows())
                if ((window = qobject_cast<QQuickWindow *>(w)))
                    break;
            int rc = 1;
            if (window) {
                const QImage img = window->grabWindow();
                if (!img.isNull() && img.save(path)) {
                    qInfo("tessera: wrote %s (%dx%d)", qPrintable(path), img.width(), img.height());
                    rc = 0;
                }
            }
            if (rc != 0)
                qWarning("tessera: screenshot failed");
            if (quit)
                QCoreApplication::exit(rc);
        });
    }
    return app.exec();
}
