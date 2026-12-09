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
#include <QFile>
#include <QFileInfo>
#include <QProcessEnvironment>
#include <QGuiApplication>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandSeat>
#include <QtWaylandCompositor/QWaylandSurface>

#include "appmodel.h"
#include "qtquirks.h"
#include "qtquirks.h"
#include "livesettings.h"
#include "appprewarmer.h"
#include "appsuspender.h"
#include "appwindowmodel.h"
#include "devicecapabilities.h"
#include "clientbuffers.h"
#include "framethrottle.h"
#include "hardwarekeys.h"
#include "incubationcontroller.h"
#include "interactionboost.h"
#include "processreaper.h"
#include "protocolversions.h"
#include "renderlate.h"
#include "serverdecoration.h"
#include "textinputprimer.h"
#include "session.h"
#include "shellstate.h"
#include "startuptrace.h"
#include "timezonewatcher.h"
#include "unixsignals.h"
#include "xwaylandsatellite.h"

#include <memory>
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
static void exportActivationEnvironment(const QString &socket, const QString &x11Display)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QMap<QString, QString> env{
        {QStringLiteral("WAYLAND_DISPLAY"), socket},
        {QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("wayland")},
        {QStringLiteral("GDK_BACKEND"), QStringLiteral("wayland")},
        {QStringLiteral("XDG_CURRENT_DESKTOP"), QStringLiteral("Tessera")},
        {QStringLiteral("XDG_SESSION_TYPE"), QStringLiteral("wayland")},
    };
    if (!x11Display.isEmpty())
        env.insert(QStringLiteral("DISPLAY"), x11Display);
    // Tier and hardware for D-Bus-activated Kit apps, as AppModel::childEnvironment gives launched ones.
    for (const QString &line : AppModel::deviceEnvironment()) {
        const int eq = line.indexOf(QLatin1Char('='));
        env.insert(line.left(eq), line.mid(eq + 1));
    }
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

// AppWindowModel window id showing `surface` (-1 for popups, subsurfaces, unknown).
static int windowIdOfSurface(const QWaylandSurface *surface)
{
    const AppWindowModel *m = AppWindowModel::instance();
    for (int row = 0; row < m->rowCount(); ++row) {
        const QVariantMap w = m->get(row);
        if (w.value(QStringLiteral("surface")).value<QObject *>() == surface)
            return w.value(QStringLiteral("windowId")).toInt();
    }
    return -1;
}

// --eval "MS:JS": run JavaScript statements with Tessera.Core imported, MS ms after
// start (scripted compositor tests: go home, lock, close a window, ...).
static void scheduleEval(QQmlEngine *engine, const QString &spec)
{
    const int colon = spec.indexOf(QLatin1Char(':'));
    bool ok = false;
    const int ms = colon > 0 ? spec.left(colon).toInt(&ok) : 0;
    if (!ok || ms < 0) {
        qWarning("tessera: --eval expects MS:JS, got %s", qPrintable(spec));
        return;
    }
    const QString js = spec.mid(colon + 1);
    // Slow hosts (QEMU in the package check) start clients late: the script's timeline stretches
    // with TESSERA_TEST_TIMEOUT_SCALE, like run-nested.sh's screenshot delay.
    QTimer::singleShot(ms * Session::instance()->timeoutScale(), engine, [engine, js] {
        QQmlComponent c(engine);
        c.setData(QByteArrayLiteral("import QtQuick\nimport Tessera.Core\nQtObject { function run() {\n")
                      + js.toUtf8() + QByteArrayLiteral("\n} }"),
                  QUrl(QStringLiteral("qrc:/tessera-eval/Eval.qml")));
        QObject *o = c.create();
        if (!o) {
            qWarning("tessera: --eval failed: %s", qPrintable(c.errorString()));
            return;
        }
        QMetaObject::invokeMethod(o, "run");
        qInfo("tessera: eval done: %s", qPrintable(js));
        // Kept alive (owned by the engine): objects the script created from this context
        // (Qt.createComponent(...).createObject(...), e.g. a timing probe with Connections)
        // lose their bindings and handlers when the context goes away.
        o->setParent(engine);
    });
}

// Variables meant for the compositor process only (packaging request: apps given the eglfs
// environment try to drive DRM themselves).
static void dropCompositorEnvironment()
{
    const QStringList names = QProcessEnvironment::systemEnvironment().keys();
    for (const QString &k : names)
        if (k.startsWith(QLatin1String("QT_QPA_EGLFS_")))
            qunsetenv(k.toLatin1().constData());
    qunsetenv("TESSERA_SESSION");
}

// $XDG_RUNTIME_DIR/tessera-xwayland-display (":N"), the session's X display file: the app
// launcher and tessera-xwayland.service read it (the service then starts no second
// xwayland-satellite). Removed when tessera quits.
static void publishX11DisplayFile(const QString &display, QCoreApplication *app)
{
    const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (runtime.isEmpty() || display.isEmpty())
        return;
    const QString path = runtime + QStringLiteral("/tessera-xwayland-display");
    QFile f(path + QStringLiteral(".tmp"));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    f.write(display.toLocal8Bit() + '\n');
    f.close();
    QFile::remove(path);
    if (!f.rename(path))
        return;
    QObject::connect(app, &QCoreApplication::aboutToQuit, [path, display] {
        QFile g(path);
        if (g.open(QIODevice::ReadOnly) && g.readLine().trimmed() == display.toLocal8Bit())
            QFile::remove(path);
    });
}

int main(int argc, char *argv[])
{
    StartupTrace::markMain();
    // Single threaded still: a later zone change then replaces this TZ entry in place.
    TimeZoneWatcher::primeEnvironment();
    // Environment that must exist before QGuiApplication.
    tessera::applyQtQuirks();      // children (apps, the prewarmed host) inherit it
    tessera::applyQtQuirks();      // children (apps, the prewarmed host) inherit it
    if (hasArg(argc, argv, "--mock"))
        qputenv("TESSERA_MOCK", "1");
    const QByteArray qpa = qgetenv("QT_QPA_PLATFORM");
    // The on-screen keyboard runs inside the compositor. On the wayland QPA (nested)
    // Qt wants the compositor-side spelling QT_IM_MODULES.
    if (qEnvironmentVariableIsEmpty("QT_IM_MODULE") && qEnvironmentVariableIsEmpty("QT_IM_MODULES"))
        qputenv(qpa.startsWith("wayland") ? "QT_IM_MODULES" : "QT_IM_MODULE", "qtvirtualkeyboard");
    // Never QtVirtualKeyboard's desktop panel: when a field asks for input before the keyboard
    // slot exists (a client focused during boot), the plugin otherwise opens its own top-level
    // panel window, which takes the focus and keeps Keyboard.qml's InputPanel from ever
    // becoming the input context's panel (keyboard.e2e_selftype under emulation).
    if (qEnvironmentVariableIsEmpty("QT_VIRTUALKEYBOARD_DESKTOP_DISABLE"))
        qputenv("QT_VIRTUALKEYBOARD_DESKTOP_DISABLE", "1");
    // We are the session's display server (not nested, not a test run).
    const bool deviceSession = (qpa.startsWith("eglfs") || qpa.startsWith("linuxfb")
                                || qgetenv("TESSERA_SESSION") == "1")
                               && !hasArg(argc, argv, "--mock") && qEnvironmentVariableIsEmpty("TESSERA_MOCK");
    ensureRuntimeDir();
    // --device must be known before the scale is derived from it.
    const QByteArray deviceArg = argValue(argc, argv, "--device");
    if (!deviceArg.isEmpty())
        Session::instance()->loadDevice(QString::fromLocal8Bit(deviceArg));
    else if (deviceSession && Session::instance()->profileSource() == QLatin1String("default"))
        Session::instance()->loadDevice(QStringLiteral("auto")); // nothing names a profile: derive it from the panel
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
    // systemd stops the session with SIGTERM: leave the event loop so aboutToQuit flushes the settings.
    UnixSignals::quitOnTermination();
    // Not on eglfs: there the scale (QT_SCALE_FACTOR) was already derived from the DRM panel above.
    if (Session::instance()->autoDevice() && !qpa.startsWith("eglfs"))
        Session::instance()->loadAutoDevice(); // now the primary QScreen is known
    QCoreApplication::setApplicationName(QStringLiteral("tessera"));
    QCoreApplication::setApplicationVersion(Session::instance()->version());
    QGuiApplication::setDesktopFileName(QStringLiteral("org.tessera.Shell"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Tessera mobile shell and Wayland compositor"));
    parser.addHelpOption();
    parser.addVersionOption();
    QCommandLineOption mockOpt(QStringLiteral("mock"), QStringLiteral("Use mock services and apps (same as TESSERA_MOCK=1)."));
    QCommandLineOption socketOpt(QStringLiteral("socket"), QStringLiteral("Wayland socket name to serve."), QStringLiteral("name"));
    QCommandLineOption deviceOpt(QStringLiteral("device"), QStringLiteral("Device profile (a profile name such as a pmOS codename, auto, or a .json path; unknown names mean auto)."), QStringLiteral("name"));
    QCommandLineOption execOpt(QStringLiteral("exec"), QStringLiteral("Launch a client command once the compositor is up (repeatable)."), QStringLiteral("cmd"));
    QCommandLineOption unlockedOpt(QStringLiteral("unlocked"), QStringLiteral("Start unlocked."));
    QCommandLineOption touchesOpt(QStringLiteral("show-touches"), QStringLiteral("Draw touch points."));
    QCommandLineOption shotOpt(QStringLiteral("screenshot"), QStringLiteral("Save a screenshot of the output to <path>."), QStringLiteral("path"));
    QCommandLineOption shotDelayOpt(QStringLiteral("screenshot-delay"), QStringLiteral("Delay before --screenshot (ms, default 2000)."), QStringLiteral("ms"), QStringLiteral("2000"));
    QCommandLineOption quitOpt(QStringLiteral("quit-after-screenshot"), QStringLiteral("Exit after writing --screenshot."));
    QCommandLineOption evalOpt(QStringLiteral("eval"), QStringLiteral("Run JavaScript (Tessera.Core imported) MS ms after start (repeatable; tests)."), QStringLiteral("MS:JS"));
    parser.addOptions({mockOpt, socketOpt, deviceOpt, execOpt, unlockedOpt, touchesOpt, shotOpt, shotDelayOpt, quitOpt, evalOpt});
    parser.process(app);

    Session *session = Session::instance();
    session->restoreLocale();
    // Capabilities and the performance tier before anything reads a setting: the tier's defaults
    // go into SettingsStore / ShellState here.
    DeviceCapabilities::instance();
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

    // GPU buffer sharing for clients: linux-dmabuf where Qt has it (Mesa 26 has no
    // EGL_WL_bind_wayland_display any more), wl_shm always.
    {
        const bool software = qgetenv("QT_QUICK_BACKEND") == "software"
                              || QQuickWindow::graphicsApi() == QSGRendererInterface::Software;
        const QByteArray chosen = ClientBuffers::configureEnvironment(
            QCoreApplication::libraryPaths(), QGuiApplication::platformName().toLatin1(), software);
        QByteArray active = qgetenv("QT_WAYLAND_HARDWARE_INTEGRATION");
        if (active.isEmpty())
            active = qgetenv("QT_WAYLAND_CLIENT_BUFFER_INTEGRATION");
        qInfo("tessera: client buffers: %s%s", active.isEmpty() ? "Qt default" : active.constData(),
              chosen.isEmpty() ? "" : " (chosen by tessera)");
    }

    // Before the engine exists: no incremental GC (see IncubationController).
    IncubationController::configureGarbageCollector();
    QQmlApplicationEngine engine;
    engine.addImportPath(qmlImportDir());
    // Asynchronous creation (the slots Main defers past the first frame) in slices between
    // events, without rendering a frame per slice (src/incubationcontroller.h).
    engine.setIncubationController(new IncubationController(&app));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Tessera.Shell", "Compositor");
    if (engine.rootObjects().isEmpty())
        return 1;

    auto *compositor = qobject_cast<QWaylandCompositor *>(engine.rootObjects().constFirst());
    QQuickWindow *outputWindow = nullptr;
    for (QWindow *w : QGuiApplication::topLevelWindows())
        if (w->objectName() == QLatin1String("outputWindow"))
            outputWindow = qobject_cast<QQuickWindow *>(w);
    // Boot time on the log ("tessera: startup: ..."): Main is a visual child of the output window.
    QQuickItem *shellRoot = nullptr;
    if (outputWindow) {
        for (QQuickItem *c : outputWindow->contentItem()->childItems())
            if (c->objectName() == QLatin1String("shell"))
                shellRoot = c;
    }
    // Test knob: TESSERA_TEST_SLOT_DELAY="keyboard:3000,search:500" holds those deferred slots
    // back by that many ms once it is their turn (Main.bootDelays), to reproduce a slow boot.
    if (shellRoot && !qEnvironmentVariableIsEmpty("TESSERA_TEST_SLOT_DELAY")) {
        QVariantMap delays;
        const QStringList entries = qEnvironmentVariable("TESSERA_TEST_SLOT_DELAY").split(QLatin1Char(','), Qt::SkipEmptyParts);
        for (const QString &entry : entries) {
            const QStringList parts = entry.split(QLatin1Char(':'));
            if (parts.size() == 2 && parts[1].toInt() > 0)
                delays.insert(parts[0].trimmed(), parts[1].toInt());
        }
        shellRoot->setProperty("bootDelays", delays);
        qInfo("tessera: holding slots back: %s", qPrintable(entries.join(QLatin1Char(','))));
    }
    (new StartupTrace(&app))->shellCreated(outputWindow, shellRoot);
    // Render late (developer.renderLate or TESSERA_RENDER_LATE=<margin ms>, default off):
    // start frames just before the vblank (src/renderlate.h).
    if (outputWindow) {
        auto *renderLate = new RenderLate(outputWindow, &app);
        bool envOn = false;
        const double margin = RenderLate::marginFromEnvironment(qgetenv("TESSERA_RENDER_LATE"), &envOn);
        if (margin > 0)
            renderLate->setMarginMs(margin);
        LiveSettings *live = LiveSettings::instance();
        auto apply = [renderLate, live, envOn] { renderLate->setEnabled(envOn || live->renderLate()); };
        QObject::connect(live, &LiveSettings::renderLateChanged, renderLate, apply);
        apply();
    }
    // Which GPU draws the shell, on the log once. A phone that fell back to a CPU rasteriser
    // (llvmpipe: the driver failed to load, or the environment asks for it) renders every frame
    // of the shell and of each app several times slower; nothing else looks wrong, so say it.
    if (outputWindow) {
        QObject::connect(outputWindow, &QQuickWindow::sceneGraphInitialized, outputWindow, [deviceSession] {
            QOpenGLContext *ctx = QOpenGLContext::currentContext();
            if (!ctx || QQuickWindow::graphicsApi() != QSGRendererInterface::OpenGL)
                return;
            const auto text = [ctx](GLenum name) {
                const GLubyte *s = ctx->functions()->glGetString(name);
                return s ? QByteArray(reinterpret_cast<const char *>(s)) : QByteArray("?");
            };
            const QByteArray renderer = text(GL_RENDERER);
            DeviceCapabilities::instance()->setGpuRenderer(QString::fromUtf8(renderer)); // queued to the GUI thread
            const QByteArray loop = qEnvironmentVariableIsSet("QSG_RENDER_LOOP") ? qgetenv("QSG_RENDER_LOOP")
                                                                                 : QByteArray("default");
            qInfo("tessera: renderer: %s, %s, render loop %s, swap interval %d", renderer.constData(),
                  text(GL_VERSION).constData(), loop.constData(), ctx->format().swapInterval());
            const QByteArray lower = renderer.toLower();
            if (deviceSession && (lower.contains("llvmpipe") || lower.contains("softpipe") || lower.contains("swrast")))
                qWarning("tessera: the display is rendered on the CPU (%s): expect a slow interface. "
                         "Check that the GPU driver loads (LIBGL_ALWAYS_SOFTWARE, GALLIUM_DRIVER, mesa packages).",
                         renderer.constData());
        }, Qt::DirectConnection);
    }
    if (compositor) {
        // wp_viewporter: QWaylandQuickCompositor creates and initialises its own (a second one
        // here advertised the global twice, issue #15).

        // wl_seat v5 and wl_data_device_manager v3: the clipboard for clients that
        // need them (TESSERA_PROTOCOL_VERSIONS=0 keeps Qt's versions).
        if (qgetenv("TESSERA_PROTOCOL_VERSIONS") != "0") {
            auto *versions = new ProtocolVersions(compositor, &app);
            versions->setTarget("wl_seat", 5);
            versions->setTarget("wl_data_device_manager", 3);
            // xdg_wm_base v2 (what xwayland-satellite needs): over v1 it only adds the
            // tiled_* toplevel states, which are enum values, not requests or events.
            // Qt registers v1; v3 and up add requests Qt does not implement (shell core-request).
            versions->setTarget("xdg_wm_base", 2);
            versions->install();
            auto *frames = new PointerFrames(compositor, &app);
            frames->watch(outputWindow);
        }
        // GTK 3 apps (most AppImages) leave out their desktop title bar.
        if (qgetenv("TESSERA_SERVER_DECORATION") != "0" && !ServerDecoration::install(compositor->display()))
            qWarning("tessera: could not offer org_kde_kwin_server_decoration_manager");

        // Hidden windows get no frame callbacks, so background apps stop drawing and
        // stop making the shell render (TESSERA_FRAME_THROTTLE=0 turns it off).
        if (outputWindow && qgetenv("TESSERA_FRAME_THROTTLE") != "0") {
            auto *throttle = new FrameThrottle(compositor, outputWindow, &app);
            ShellState *st = ShellState::instance();
            auto covered = [throttle, st] {
                const bool lockedOver = st->property("locked").toBool() && st->property("lockProgress").toReal() <= 0;
                throttle->setBlanked(lockedOver || !st->property("screenOn").toBool());
            };
            QObject::connect(st, &ShellState::lockedChanged, throttle, covered);
            QObject::connect(st, &ShellState::lockProgressChanged, throttle, covered);
            QObject::connect(st, &ShellState::screenOnChanged, throttle, covered);
            covered();
            QObject::connect(throttle, &FrameThrottle::throttledChanged, &app, [](QWaylandSurface *s, bool paused) {
                const int id = windowIdOfSurface(s);
                if (id >= 0)
                    qInfo("tessera: window %d frames %s", id, paused ? "paused (hidden)" : "resumed");
            });
        }

        // text-input-v3: have Qt create the seat's text input object before any app
        // surface exists, or the first GTK app of a session gets no on-screen keyboard
        // (src/textinputprimer.h; TESSERA_TEXT_INPUT_PRIMER=0 turns it off).
        if (qgetenv("TESSERA_TEXT_INPUT_PRIMER") != "0") {
            auto *primer = new TextInputPrimer(compositor, &app);
            QObject::connect(primer, &TextInputPrimer::finished, primer, [primer](bool created) {
                if (!created)
                    qWarning("tessera: could not create the text-input-v3 object up front");
                primer->deleteLater();
            });
            if (primer->done())
                primer->deleteLater();
        }

        // Seat keyboard focus as clients see it (the model's focus is traced below).
        if (QWaylandSeat *seat = compositor->defaultSeat()) {
            QObject::connect(seat, &QWaylandSeat::keyboardFocusChanged, &app,
                             [](QWaylandSurface *now, QWaylandSurface *) {
                                 qInfo("tessera: keyboard focus window %d", now ? windowIdOfSurface(now) : -1);
                             });
        }
    }

    // An app process left without windows is ended (swipe-away; Camera kept the sensor).
    auto *reaper = new ProcessReaper(AppWindowModel::instance(), &app);
    if (const int grace = qEnvironmentVariableIntValue("TESSERA_REAP_GRACE_MS"); grace > 0)
        reaper->setGraceMs(grace); // tests

    // CPU/GPU clock floors for the first frames of a touch and of an app launch: tells the boost
    // helper (tessera-boostd, systemd images only) when a finger is down / a launch starts. No
    // helper socket = nothing happens (src/interactionboost.h). TESSERA_BOOST_SOCKET=off disables.
    if (compositor && !session->mock() && outputWindow) {
        auto *boost = new InteractionBoost(InteractionBoost::defaultSocketPath(), &app);
        boost->setObjectName(QStringLiteral("interactionBoost"));
        boost->install(outputWindow);
        boost->connectShell(ShellState::instance(), AppModel::instance());
    }
    // Apps out of sight: opted-in ones are frozen after a while and continued when shown; under
    // memory pressure the least recently used one is closed (src/appsuspender.h).
    if (compositor && !session->mock()) {
        auto *suspender = new AppSuspender(AppWindowModel::instance(), AppModel::instance(), &app);
        suspender->setObjectName(QStringLiteral("appSuspender"));
        suspender->setFreezing(qgetenv("TESSERA_APP_FREEZE") != "0");
        bool ok = false;
        if (const int ms = qEnvironmentVariableIntValue("TESSERA_APP_FREEZE_MS", &ok); ok && ms >= 0)
            suspender->setFreezeDelayMs(ms);
        if (const qint64 kb = qEnvironmentVariable("TESSERA_APP_LOWMEM_KB").toLongLong(&ok); ok && kb >= 0)
            suspender->setLowMemoryKb(kb);
    }

    // Apps that keep a background process of their own (X-Tessera-Prewarm=true: the browser's
    // web engine takes seconds to start, so it stays alive without a window and a launch is a
    // window map). Their process is left alone when the last window closes, and it is started
    // once at idle after boot. TESSERA_APP_PREWARM=0 turns the start off,
    // TESSERA_APP_PREWARM_DELAY_MS sets the delay (default 8 s).
    QObject::connect(AppWindowModel::instance(), &AppWindowModel::windowAdded, reaper, [reaper](int id) {
        const auto exempt = [reaper, id] {
            const QVariantMap w = AppWindowModel::instance()->window(id);
            const qint64 pid = w.value(QStringLiteral("pid")).toLongLong();
            if (pid > 1 && AppModel::instance()->keepsBackgroundProcess(w.value(QStringLiteral("appId")).toString()))
                reaper->setExempt(pid, true);
        };
        // Clients name themselves (app_id) right after creating the toplevel, not with it.
        exempt();
        QTimer::singleShot(300, reaper, exempt);
    });
    if (compositor && !AppModel::instance()->mock() && qgetenv("TESSERA_APP_PREWARM") != "0") {
        bool ok = false;
        int delay = qEnvironmentVariableIntValue("TESSERA_APP_PREWARM_DELAY_MS", &ok);
        if (!ok || delay < 0)
            delay = 8000;
        QTimer::singleShot(delay, AppModel::instance(), [] {
            if (!LiveSettings::instance()->appPrewarm())
                return; // apps.prewarm off (default on the lite/minimal tiers' small-memory phones)
            const int n = AppModel::instance()->startBackgroundApps();
            if (n > 0)
                qInfo("tessera: started %d background app process(es)", n);
        });
    }

    // X11 apps: xwayland-satellite on demand.
    QString x11Display;
    if (XWaylandSatellite::wanted(session->mock())) {
        auto *x11 = new XWaylandSatellite(&app);
        x11->setEnvironment(AppModel::childEnvironment());
        auto satellitePid = std::make_shared<qint64>(0);
        QObject::connect(x11, &XWaylandSatellite::started, reaper, [reaper, satellitePid](qint64 pid) {
            reaper->setExempt(pid, true);
            // Every X11 window belongs to satellite's connection: closing one must not signal it.
            AppWindowModel::instance()->setSharedClientPid(*satellitePid, false);
            AppWindowModel::instance()->setSharedClientPid(pid, true);
            *satellitePid = pid;
        });
        if (x11->start()) {
            x11Display = x11->display();
            // The app launcher reads this (core-request: AppModel strips DISPLAY);
            // D-Bus/systemd activated apps get DISPLAY below.
            qputenv("TESSERA_X11_DISPLAY", x11Display.toLocal8Bit());
            if (deviceSession)
                publishX11DisplayFile(x11Display, &app);
        }
    }

    qInfo("tessera: serving WAYLAND_DISPLAY=%s%s", qPrintable(socket), session->mock() ? " (mock)" : "");
    if (deviceSession) {
        exportActivationEnvironment(socket, x11Display);
        inhibitPowerKey(&app);
    }
    // Also from TESSERA_EVAL ("MS:JS|MS:JS"), for scripts that cannot add arguments.
    QStringList evals = parser.values(evalOpt);
    evals += qEnvironmentVariable("TESSERA_EVAL").split(QLatin1Char('|'), Qt::SkipEmptyParts);
    for (const QString &spec : std::as_const(evals))
        scheduleEval(&engine, spec);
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
    // First-party apps start from a prewarmed host (modules/core/src/appprewarmer.h): one idle
    // process that has Qt, the Kit and the GL driver loaded already. Only as the compositor
    // with real apps; TESSERA_APP_PREWARM=0 turns it off, TESSERA_APP_PREWARM_DELAY_MS sets
    // how long after start the first host is made (default 5 s, when boot work is over).
    if (compositor && !AppModel::instance()->mock() && qgetenv("TESSERA_APP_PREWARM") != "0") {
        AppPrewarmer *prewarmer = AppPrewarmer::instance();
        bool ok = false;
        const int delay = qEnvironmentVariableIntValue("TESSERA_APP_PREWARM_DELAY_MS", &ok);
        if (ok && delay >= 0) {
            prewarmer->setStartDelayMs(delay);
            prewarmer->setRespawnDelayMs(delay);
        }
        // apps.prewarm (a performance-tier default): the idle host costs memory small phones lack.
        LiveSettings *live = LiveSettings::instance();
        QObject::connect(live, &LiveSettings::appPrewarmChanged, prewarmer,
                         [prewarmer, live] { prewarmer->setEnabled(live->appPrewarm()); });
        prewarmer->setEnabled(live->appPrewarm());
    }

    // The eglfs/KMS variables and TESSERA_SESSION are for this process only: drop them once the
    // first frame is out (eglfs reads some of them while it creates the window surface), so no
    // child started outside AppModel (helpers, QProcess in modules) inherits them.
    if (outputWindow) {
        auto conn = std::make_shared<QMetaObject::Connection>();
        *conn = QObject::connect(outputWindow, &QQuickWindow::frameSwapped, &app, [conn] {
            QObject::disconnect(*conn);
            dropCompositorEnvironment();
        }, Qt::QueuedConnection);
    } else {
        dropCompositorEnvironment();
    }

    return app.exec();
}
