// SPDX-License-Identifier: GPL-3.0-or-later
// tessera — Wayland compositor + shell. OWNED BY CORE.
//
//   Nested (dev):   QT_QPA_PLATFORM=wayland tessera --mock      (scripts/run-dev.sh)
//   Device:         QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms tessera
//   Headless:       QT_QPA_PLATFORM=offscreen tessera --mock --screenshot out.png
#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusUnixFileDescriptor>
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

#include <unistd.h>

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

// Value of "--name value" or "--name=value" (before QCommandLineParser exists).
static QByteArray argValue(int argc, char **argv, const char *name)
{
    const QByteArray eq = QByteArray(name) + '=';
    for (int i = 1; i < argc; ++i) {
        if (qstrcmp(argv[i], name) == 0 && i + 1 < argc)
            return argv[i + 1];
        if (QByteArray(argv[i]).startsWith(eq))
            return QByteArray(argv[i]).mid(eq.size());
    }
    return {};
}

// Make sure XDG_RUNTIME_DIR exists: the Wayland socket lives there.
static void ensureRuntimeDir()
{
    const QByteArray cur = qgetenv("XDG_RUNTIME_DIR");
    if (!cur.isEmpty() && ::access(cur.constData(), W_OK) == 0)
        return;
    const QByteArray userRun = "/run/user/" + QByteArray::number(::getuid());
    QByteArray dir = ::access(userRun.constData(), W_OK) == 0 ? userRun : QByteArray();
    if (dir.isEmpty()) {
        dir = QFile::encodeName(QDir::tempPath()) + "/tessera-runtime-" + QByteArray::number(::getuid());
        QDir().mkpath(QFile::decodeName(dir));
        QFile::setPermissions(QFile::decodeName(dir), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    }
    qWarning("tessera: XDG_RUNTIME_DIR unset or not writable, using %s", dir.constData());
    qputenv("XDG_RUNTIME_DIR", dir);
}

// Device session only: tell the session bus (and systemd --user, if any) how
// D-Bus-activated apps reach us. tessera-session scopes the eglfs variables to
// tessera, so the bus never hands them to activated apps.
static void exportActivationEnvironment(const QString &socket)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    const QMap<QString, QString> env{
        {QStringLiteral("WAYLAND_DISPLAY"), socket},
        {QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("wayland")},
        {QStringLiteral("GDK_BACKEND"), QStringLiteral("wayland")},
        {QStringLiteral("XDG_CURRENT_DESKTOP"), QStringLiteral("Tessera")},
        {QStringLiteral("XDG_SESSION_TYPE"), QStringLiteral("wayland")},
    };
    qDBusRegisterMetaType<QMap<QString, QString>>();
    QDBusMessage update = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("UpdateActivationEnvironment"));
    update << QVariant::fromValue(env);
    bus.asyncCall(update);
    // systemd user sessions (a harmless error when there is no systemd --user).
    QStringList assignments;
    for (auto it = env.cbegin(); it != env.cend(); ++it)
        assignments << it.key() + QLatin1Char('=') + it.value();
    QDBusMessage systemd = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.systemd1"), QStringLiteral("/org/freedesktop/systemd1"),
        QStringLiteral("org.freedesktop.systemd1.Manager"), QStringLiteral("SetEnvironment"));
    systemd << assignments;
    systemd.setAutoStartService(false);
    bus.asyncCall(systemd);
}

// Device session only: stop logind/elogind from acting on the power key itself
// (HandlePowerKey=poweroff would turn the phone off on a short "lock" press).
// The inhibitor lasts as long as we hold the returned fd.
static void inhibitPowerKey(QObject *owner)
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
        QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("Inhibit"));
    msg << QStringLiteral("handle-power-key:handle-suspend-key") << QStringLiteral("Tessera")
        << QStringLiteral("The shell handles the power key") << QStringLiteral("block");
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), owner);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, owner, [owner](QDBusPendingCallWatcher *w) {
        QDBusPendingReply<QDBusUnixFileDescriptor> reply = *w;
        if (reply.isError()) {
            qWarning("tessera: could not inhibit logind power key handling: %s",
                     qPrintable(reply.error().message()));
        } else {
            // Keep the fd open for the lifetime of the process.
            owner->setProperty("tesseraPowerKeyInhibitor", QVariant::fromValue(reply.value()));
            qInfo("tessera: logind power key handling inhibited");
        }
        w->deleteLater();
    });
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
    // We are the session's display server (not nested, not a test run).
    const bool deviceSession = (qpa.startsWith("eglfs") || qpa.startsWith("linuxfb")
                                || qgetenv("TESSERA_SESSION") == "1")
                               && !hasArg(argc, argv, "--mock") && qEnvironmentVariableIsEmpty("TESSERA_MOCK");
    ensureRuntimeDir();
    // --device must be known before the scale is derived from it.
    const QByteArray deviceArg = argValue(argc, argv, "--device");
    if (!deviceArg.isEmpty())
        Session::instance()->loadDevice(QString::fromLocal8Bit(deviceArg));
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
    session->restoreLocale();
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
    if (deviceSession) {
        exportActivationEnvironment(socket);
        inhibitPowerKey(&app);
    }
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

    // Window-management trace (scripts/run-nested.sh --expect-final-focus).
    auto traceFocus = [] {
        const AppWindowModel *m = AppWindowModel::instance();
        qInfo("tessera: focus window %d (app window %d)", m->focusWindowId(), m->activeWindowId());
    };
    QObject::connect(AppWindowModel::instance(), &AppWindowModel::focusChanged, &app, traceFocus);
    QObject::connect(AppWindowModel::instance(), &AppWindowModel::activeChanged, &app, traceFocus);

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
