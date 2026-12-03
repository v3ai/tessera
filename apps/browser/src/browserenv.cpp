// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserenv.h"

#include "urlutil.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QElapsedTimer>
#include <QLocale>
#include <QPointingDevice>
#include <QTest>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSaveFile>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <functional>
#include <unistd.h>

namespace {
const QString kService = QStringLiteral("org.tessera.Browser");

bool mockMode()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

// The switch name of "--name=value" / "--name".
QString switchName(const QString &s)
{
    return s.section(QLatin1Char('='), 0, 0);
}
}

// ---------------------------------------------------------------------------------- trace
namespace {
// Wall-clock time of exec(), from the start time in /proc (10 ms resolution).
double execEpochMs()
{
    static const double value = [] {
        const double now = double(QDateTime::currentMSecsSinceEpoch());
        QFile stat(QStringLiteral("/proc/self/stat"));
        QFile up(QStringLiteral("/proc/uptime"));
        if (!stat.open(QIODevice::ReadOnly) || !up.open(QIODevice::ReadOnly))
            return now;
        const QByteArray s = stat.readAll();
        const QList<QByteArray> f = s.mid(s.lastIndexOf(')') + 2).split(' ');
        if (f.size() < 20)
            return now;
        const double startS = f.at(19).toDouble() / double(sysconf(_SC_CLK_TCK));
        const double uptimeS = up.readAll().split(' ').value(0).toDouble();
        return now - (uptimeS - startS) * 1000.0;
    }();
    return value;
}

// Set by the "activated" event: the next frame is the one the user was waiting for.
bool g_awaitFrame = false;
// Asked for by a "scenario ..." event: report the frames so far now (a page that animates
// never rests, so its bursts never end by themselves).
std::function<void()> g_flushFrames;

// Frame pacing: frameSwapped times of the app window, reported per burst (frames followed by
// 250 ms of rest).
class FrameTrace : public QObject
{
public:
    explicit FrameTrace(QQuickWindow *w)
        : QObject(w)
    {
        m_rest.setSingleShot(true);
        m_rest.setInterval(250);
        connect(&m_rest, &QTimer::timeout, this, &FrameTrace::report);
        g_flushFrames = [this] { report(); };
        // Where a first map spends its time: window exposed, scene graph up, first sync.
        connect(w, &QQuickWindow::sceneGraphInitialized, this, [] {
            BrowserEnv::trace(QStringLiteral("scene-graph-ready"));
        }, Qt::DirectConnection);
        connect(w, &QWindow::visibleChanged, this, [](bool on) {
            BrowserEnv::trace(on ? QStringLiteral("window-visible") : QStringLiteral("window-hidden"));
        });
        connect(w, &QQuickWindow::beforeSynchronizing, this, [this] {
            if (!m_synced.exchange(true))
                BrowserEnv::trace(QStringLiteral("first-sync"));
        }, Qt::DirectConnection);
        // frameSwapped comes from the render thread: hop to ours with the time it happened.
        connect(w, &QQuickWindow::frameSwapped, this, [this] {
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            static QElapsedTimer clock;
            if (!clock.isValid())
                clock.start();
            const qint64 ns = clock.nsecsElapsed();
            QMetaObject::invokeMethod(this, [this, now, ns] { frame(now, ns); }, Qt::QueuedConnection);
        }, Qt::DirectConnection);
    }

private:
    void frame(qint64 epochMs, qint64 ns)
    {
        if (!m_first) {
            m_first = true;
            g_awaitFrame = false;
            BrowserEnv::traceAt(QStringLiteral("first-frame"), double(epochMs));
        } else if (g_awaitFrame) {
            g_awaitFrame = false;
            BrowserEnv::traceAt(QStringLiteral("frame-after-activate"), double(epochMs));
        }
        if (m_last >= 0)
            m_gaps.append(double(ns - m_last) / 1e6);
        m_last = ns;
        m_rest.start();
    }
    void report()
    {
        QList<double> g;
        g.swap(m_gaps);
        m_last = -1;
        if (g.size() < 8)
            return;
        std::sort(g.begin(), g.end());
        int over20 = 0, over34 = 0;
        double sum = 0;
        for (double v : std::as_const(g)) {
            sum += v;
            over20 += v > 20.0;
            over34 += v > 34.0;
        }
        BrowserEnv::trace(QStringLiteral("frames n=%1 fps=%2 p50=%3 p95=%4 max=%5 over20=%6 over34=%7")
                              .arg(g.size())
                              .arg(1000.0 * double(g.size()) / sum, 0, 'f', 1)
                              .arg(g.at(g.size() / 2), 0, 'f', 1)
                              .arg(g.at(qMin(g.size() - 1, g.size() * 95 / 100)), 0, 'f', 1)
                              .arg(g.last(), 0, 'f', 1)
                              .arg(over20)
                              .arg(over34));
    }

    QTimer m_rest;
    std::atomic<bool> m_synced{false};
    QList<double> m_gaps;
    qint64 m_last = -1;
    bool m_first = false;
};
} // namespace

namespace {
// Synthetic fingers for the trace scenario: touch events through the platform's own input
// queue (as QtTest sends them), 120 a second.
class TouchScript : public QObject
{
public:
    struct Step {
        QString label;          // announced when the step starts ("" = keep silent)
        int ms = 0;
        QPointF from[2], to[2];
        int fingers = 0;        // 0 = wait
        bool release = true;    // lift at the end (false: the next step continues the touch)
    };

    TouchScript(QQuickItem *item, bool quit)
        : QObject(item)
        , m_item(item)
        , m_quit(quit)
        , m_device(QTest::createTouchDevice())
    {
        const qreal w = item->width(), h = item->height();
        const QPointF mid(w / 2, h / 2);
        auto wait = [](int ms) { Step s; s.ms = ms; return s; };
        auto one = [](const QString &label, QPointF a, QPointF b, int ms) {
            Step s; s.label = label; s.ms = ms; s.fingers = 1; s.from[0] = a; s.to[0] = b; return s;
        };
        for (int i = 1; i <= 3; ++i) {
            m_steps << one(QStringLiteral("fling-%1").arg(i), QPointF(w / 2, h * 0.75), QPointF(w / 2, h * 0.25), 140);
            m_steps << wait(1600);
        }
        m_steps << one(QStringLiteral("drag"), QPointF(w / 2, h * 0.8), QPointF(w / 2, h * 0.15), 2000) << wait(700);
        Step out;
        out.label = QStringLiteral("pinch");
        out.ms = 900;
        out.fingers = 2;
        out.from[0] = mid + QPointF(-30, -30);
        out.from[1] = mid + QPointF(30, 30);
        out.to[0] = mid + QPointF(-130, -160);
        out.to[1] = mid + QPointF(130, 160);
        out.release = false;
        Step in = out;
        in.label.clear();
        std::swap(in.from[0], in.to[0]);
        std::swap(in.from[1], in.to[1]);
        in.release = true;
        m_steps << out << in << wait(700);
        m_clock.start();
        m_timer.setInterval(8);
        m_timer.setTimerType(Qt::PreciseTimer);
        connect(&m_timer, &QTimer::timeout, this, &TouchScript::tick);
        QTimer::singleShot(1500, this, [this] { begin(); m_timer.start(); });
    }

private:
    void begin()
    {
        if (m_at >= m_steps.size()) {
            m_timer.stop();
            // Where the page ended up tells whether the fingers reached it at all.
            BrowserEnv::trace(QStringLiteral("scenario done scrollY=%1 scale=%2")
                                  .arg(m_item->property("scrollPosition").toPointF().y(), 0, 'f', 0)
                                  .arg(m_item->property("contentsSize").toSizeF().height(), 0, 'f', 0));
            if (m_quit)
                QTimer::singleShot(400, qApp, &QCoreApplication::quit);
            deleteLater();
            return;
        }
        const Step &s = m_steps.at(m_at);
        m_stepStart = m_clock.elapsed();
        if (!s.label.isEmpty())
            BrowserEnv::trace(QStringLiteral("scenario ") + s.label);
        if (s.fingers > 0 && !m_down)
            send(Press, s, 0);
    }
    void tick()
    {
        const Step &s = m_steps.at(m_at);
        const qreal t = qMin(1.0, qreal(m_clock.elapsed() - m_stepStart) / qMax(1, s.ms));
        if (s.fingers > 0)
            send(Move, s, t);
        if (t < 1)
            return;
        if (s.fingers > 0 && s.release)
            send(Release, s, 1);
        ++m_at;
        begin();
    }
    enum Action { Press, Move, Release };
    void send(Action action, const Step &s, qreal t)
    {
        QQuickWindow *w = m_item->window();
        if (!w)
            return;
        QTest::QTouchEventSequence touch = QTest::touchEvent(w, m_device, false);
        for (int i = 0; i < s.fingers; ++i) {
            const QPoint p = m_item->mapToScene(s.from[i] + (s.to[i] - s.from[i]) * t).toPoint();
            if (action == Press)
                touch.press(i + 1, p, w);
            else if (action == Move)
                touch.move(i + 1, p, w);
            else
                touch.release(i + 1, p, w);
        }
        touch.commit(false);
        m_down = action != Release;
    }

    QQuickItem *m_item;
    bool m_quit;
    QPointingDevice *m_device;
    QList<Step> m_steps;
    QElapsedTimer m_clock;
    QTimer m_timer;
    qsizetype m_at = 0;
    qint64 m_stepStart = 0;
    bool m_down = false;
};
} // namespace

void BrowserEnv::traceScenario(QQuickItem *item)
{
    static bool started = false;
    const QStringList want = qEnvironmentVariable("TESSERA_BROWSER_TRACE_SCENARIO").split(QLatin1Char(','), Qt::SkipEmptyParts);
    if (started || !tracing() || !item || !want.contains(QLatin1String("scroll")))
        return;
    started = true;
    new TouchScript(item, want.contains(QLatin1String("quit")));
}

bool BrowserEnv::tracing()
{
    static const bool on = qEnvironmentVariableIntValue("TESSERA_BROWSER_TRACE") > 0;
    return on;
}

void BrowserEnv::trace(const QString &event)
{
    traceAt(event, double(QDateTime::currentMSecsSinceEpoch()));
}

void BrowserEnv::traceAt(const QString &event, double epochMs)
{
    if (!tracing())
        return;
    if (event == QLatin1String("activated"))
        g_awaitFrame = true;
    if (event.startsWith(QLatin1String("scenario ")) && g_flushFrames)
        g_flushFrames();
    fprintf(stderr, "browser-trace: %.0f %s\n", epochMs - execEpochMs(), qPrintable(event));
    fflush(stderr);
}

#ifdef BROWSER_HAS_WEBENGINE
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
namespace {
// QtWebEngine must be initialised before the QGuiApplication exists. This library is linked
// into the executable, so a static initialiser runs early enough and the shared app runner
// needs no browser-specific hook. The Chromium switches must be in the environment by then too.
struct EngineInit {
    EngineInit()
    {
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS",
                BrowserEnv::mergedChromiumFlags(qEnvironmentVariable("QTWEBENGINE_CHROMIUM_FLAGS"),
                                                BrowserEnv::mobileChromiumSwitches()
                                                    + BrowserEnv::environmentChromiumSwitches())
                    .toUtf8());
        QtWebEngineQuick::initialize();
        BrowserEnv::trace(QStringLiteral("engine-init"));
    }
} engineInit;
}
#endif

bool BrowserEnv::busEnabled()
{
    return !mockMode() || qEnvironmentVariable("TESSERA_BROWSER_DBUS") == QLatin1String("1");
}

// Runs while QCoreApplication is being constructed, before any QML is loaded: a second instance
// started with URLs hands them to the running one and exits without building a window.
static void forwardToRunningInstance()
{
    if (!BrowserEnv::busEnabled())
        return;
    const QStringList urls = BrowserEnv::urlsFromArguments(QCoreApplication::arguments());
    if (urls.isEmpty())
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(kService))
        return;
    bool ok = true;
    for (const QString &u : urls) {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, QStringLiteral("/"), kService, QStringLiteral("Open"));
        m << u;
        ok = bus.call(m, QDBus::Block, 2000).type() != QDBusMessage::ErrorMessage && ok;
    }
    if (ok)
        _exit(0);
}
Q_COREAPP_STARTUP_FUNCTION(forwardToRunningInstance)

BrowserEnv::BrowserEnv(QObject *parent)
    : QObject(parent)
{
    m_mock = mockMode();
    if (tracing()) {
        trace(QStringLiteral("app"));
        // The window does not exist yet: the QML that made us is still loading.
        QTimer::singleShot(0, this, [] {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *w : windows)
                if (auto *q = qobject_cast<QQuickWindow *>(w))
                    new FrameTrace(q);
        });
    }
    m_startUrls = urlsFromArguments(QCoreApplication::arguments());
    if (busEnabled()) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected() && bus.registerService(kService))
            bus.registerObject(QStringLiteral("/"), this, QDBusConnection::ExportScriptableSlots);
    }
    m_startHidden = !m_mock && QCoreApplication::arguments().contains(QLatin1String("--background"));
    listen();
    // Hidden and unreachable (another engine holds the socket, or there is no runtime dir):
    // nobody could ever ask for the window.
    if (m_startHidden && !m_server)
        QMetaObject::invokeMethod(qApp, &QCoreApplication::quit, Qt::QueuedConnection);
    if (m_mock) {
        // A folder of this process alone (a shared /tmp name belongs to whoever ran first, and
        // parallel test runs would see each other's files); removed with us.
        m_mockDir = std::make_unique<QTemporaryDir>(QDir::tempPath() + QStringLiteral("/tessera-browser-mock-XXXXXX"));
        m_downloads = m_mockDir->filePath(QStringLiteral("downloads"));
    } else {
        m_downloads = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (m_downloads.isEmpty())
            m_downloads = QDir::homePath() + QStringLiteral("/Downloads");
    }
    QDir().mkpath(m_downloads);
    loadSnapshot();
}

BrowserEnv::~BrowserEnv() = default;

// ------------------------------------------------------------------------------ staying alive
QString BrowserEnv::controlSocketPath()
{
    const QString fixed = qEnvironmentVariable("TESSERA_BROWSER_SOCKET");
    if (!fixed.isEmpty())
        return fixed;
    const QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    return run.isEmpty() ? QString() : run + QStringLiteral("/tessera-browser.sock");
}

QStringList BrowserEnv::parseControl(const QByteArray &message, bool *show)
{
    QStringList args{QString()};
    bool ping = false, other = false;
    const QList<QByteArray> lines = message.split('\n');
    for (const QByteArray &raw : lines) {
        const QByteArray line = raw.trimmed();
        if (line.startsWith("open "))
            args << QString::fromUtf8(line.mid(5));
        else if (line == "ping")
            ping = true;
        else if (!line.isEmpty())
            other = true;
    }
    const QStringList urls = urlsFromArguments(args);
    if (show)
        *show = other || args.size() > 1 || !ping;
    return urls;
}

void BrowserEnv::listen()
{
    // Mock runs (tests, screenshots) are short-lived and may run side by side: no socket unless
    // a test names one.
    if (m_mock ? !qEnvironmentVariableIsSet("TESSERA_BROWSER_SOCKET")
               : qEnvironmentVariable("TESSERA_BROWSER_KEEPALIVE") == QLatin1String("0"))
        return;
    const QString path = controlSocketPath();
    if (path.isEmpty())
        return;
    {
        // Somebody alive already answers there: leave it alone (we are a stray second engine).
        QLocalSocket probe;
        probe.connectToServer(path);
        if (probe.waitForConnected(200))
            return;
    }
    QLocalServer::removeServer(path);
    auto *server = new QLocalServer(this);
    server->setSocketOptions(QLocalServer::UserAccessOption);
    if (!server->listen(path)) {
        delete server;
        return;
    }
    m_server = server;
    connect(server, &QLocalServer::newConnection, this, [this, server] {
        while (QLocalSocket *c = server->nextPendingConnection()) {
            // The launcher sends its lines and half-closes; a full line is enough to act on.
            auto handle = [this, c] {
                if (c->property("done").toBool() || !c->peek(4096).contains('\n'))
                    return;
                c->setProperty("done", true);
                bool show = true;
                const QByteArray message = c->readAll();
                const QStringList urls = parseControl(message, &show);
                c->write("ok\n");
                c->flush();
                c->disconnectFromServer();
                const QList<QByteArray> lines = message.split('\n');
                if (lines.contains("quit")) {
                    QCoreApplication::quit();
                    return;
                }
                if (lines.contains("close")) {
                    Q_EMIT closeRequested();
                    return;
                }
                for (const QString &u : urls)
                    Q_EMIT openRequested(u);
                if (show)
                    Q_EMIT activateRequested();
            };
            connect(c, &QLocalSocket::readyRead, this, handle);
            connect(c, &QLocalSocket::disconnected, c, &QObject::deleteLater);
            handle();
        }
    });
    // Closing the window hides it; the process stays for the next launch.
    QGuiApplication::setQuitOnLastWindowClosed(false);
}

// ------------------------------------------------------------------ memory while in the background
namespace {
qint64 memInfoKb(const char *key)
{
    QFile f(QStringLiteral("/proc/meminfo"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QByteArray prefix = QByteArray(key) + ':';
    const QList<QByteArray> lines = f.readAll().split('\n');
    for (const QByteArray &line : lines)
        if (line.startsWith(prefix))
            return line.mid(prefix.size()).trimmed().split(' ').value(0).toLongLong();
    return -1;
}
} // namespace

BrowserEnv::BackgroundStep BrowserEnv::backgroundStep(qint64 availableKb, qint64 limitKb, qint64 secondsInBackground,
                                                      qint64 pageKeepSeconds)
{
    if (limitKb > 0 && availableKb >= 0 && availableKb < limitKb)
        return Quit;
    if (pageKeepSeconds > 0 && secondsInBackground >= pageKeepSeconds)
        return DropPages;
    return Keep;
}

qint64 BrowserEnv::lowMemoryLimitKb(qint64 totalKb)
{
    bool ok = false;
    const qint64 fixed = qEnvironmentVariable("TESSERA_APP_LOWMEM_KB").toLongLong(&ok);
    if (ok && fixed >= 0)
        return fixed;
    if (totalKb <= 0)
        return 0;
    return qMax<qint64>(totalKb * 12 / 100, 256 * 1024);
}

qint64 BrowserEnv::pageKeepSeconds()
{
    bool ok = false;
    const qint64 s = qEnvironmentVariable("TESSERA_BROWSER_PAGE_KEEP_S").toLongLong(&ok);
    return ok && s >= 0 ? s : 600;
}

void BrowserEnv::setInBackground(bool on)
{
    if (!keepAlive())
        return;
    if (!on) {
        if (m_backgroundTimer)
            m_backgroundTimer->stop();
        return;
    }
    if (!m_backgroundTimer) {
        m_backgroundTimer = new QTimer(this);
        m_backgroundTimer->setInterval(15000);
        m_backgroundTimer->setTimerType(Qt::VeryCoarseTimer);
        connect(m_backgroundTimer, &QTimer::timeout, this, &BrowserEnv::checkBackground);
    }
    m_backgroundSince = QDateTime::currentSecsSinceEpoch();
    m_pagesDropped = false;
    m_backgroundTimer->start();
}

void BrowserEnv::checkBackground()
{
    const qint64 waited = QDateTime::currentSecsSinceEpoch() - m_backgroundSince;
    switch (backgroundStep(memInfoKb("MemAvailable"), lowMemoryLimitKb(memInfoKb("MemTotal")), waited, pageKeepSeconds())) {
    case Quit:
        trace(QStringLiteral("background quit (memory low)"));
        QCoreApplication::quit();
        break;
    case DropPages:
        if (!m_pagesDropped) {
            m_pagesDropped = true;
            trace(QStringLiteral("background pages dropped"));
            Q_EMIT dropPagesRequested();
        }
        break;
    case Keep:
        break;
    }
}

// ---------------------------------------------------------------------------- last page picture
QString BrowserEnv::snapshotDir() const
{
    if (m_mockDir)
        return m_mockDir->filePath(QStringLiteral("snapshot"));
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/tessera/browser");
}

void BrowserEnv::loadSnapshot()
{
    if (m_mock)
        return;
    QFile meta(snapshotDir() + QStringLiteral("/last-page.json"));
    const QString picture = snapshotDir() + QStringLiteral("/last-page.jpg");
    if (!meta.open(QIODevice::ReadOnly) || !QFileInfo::exists(picture))
        return;
    m_snapshotUrl = QJsonDocument::fromJson(meta.readAll()).object().value(QLatin1String("url")).toString();
    if (!m_snapshotUrl.isEmpty())
        m_snapshotSource = QUrl::fromLocalFile(picture).toString();
}

bool BrowserEnv::saveSnapshot(QQuickItem *item, const QString &url)
{
    if (url.isEmpty() || !item || !item->window() || !item->window()->isVisible() || item->width() < 1 || item->height() < 1) {
        if (url.isEmpty())
            clearSnapshot();
        return false;
    }
    QQuickWindow *w = item->window();
    const QImage whole = w->grabWindow();
    if (whole.isNull())
        return false;
    const qreal dpr = whole.devicePixelRatio();
    const QRectF r = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
    const QImage page = whole.copy(QRectF(r.x() * dpr, r.y() * dpr, r.width() * dpr, r.height() * dpr).toRect()
                                       .intersected(whole.rect()));
    if (page.isNull() || !QDir().mkpath(snapshotDir()))
        return false;
    const QString picture = snapshotDir() + QStringLiteral("/last-page.jpg");
    QSaveFile image(picture);
    if (!image.open(QIODevice::WriteOnly) || !page.save(&image, "JPG", 82) || !image.commit())
        return false;
    QSaveFile meta(snapshotDir() + QStringLiteral("/last-page.json"));
    if (!meta.open(QIODevice::WriteOnly))
        return false;
    meta.write(QJsonDocument(QJsonObject{{QStringLiteral("url"), url}}).toJson(QJsonDocument::Compact));
    if (!meta.commit())
        return false;
    m_snapshotUrl = url;
    m_snapshotSource = QUrl::fromLocalFile(picture).toString();
    Q_EMIT snapshotChanged();
    return true;
}

void BrowserEnv::clearSnapshot()
{
    QFile::remove(snapshotDir() + QStringLiteral("/last-page.jpg"));
    QFile::remove(snapshotDir() + QStringLiteral("/last-page.json"));
    if (m_snapshotUrl.isEmpty() && m_snapshotSource.isEmpty())
        return;
    m_snapshotUrl.clear();
    m_snapshotSource.clear();
    Q_EMIT snapshotChanged();
}

QStringList BrowserEnv::mobileChromiumSwitches()
{
    return { QStringLiteral("--enable-viewport"), QStringLiteral("--enable-features=OverlayScrollbar"),
             QStringLiteral("--touch-events=enabled"), QStringLiteral("--enable-pinch") };
}

QStringList BrowserEnv::environmentChromiumSwitches(const QString &shmDir)
{
    const QByteArray dir = QFile::encodeName(shmDir);
    if (::access(dir.constData(), W_OK | X_OK) == 0)
        return {};
    return { QStringLiteral("--disable-dev-shm-usage") };
}

QString BrowserEnv::mergedChromiumFlags(const QString &existing, const QStringList &add)
{
    QStringList out = existing.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    const QString features = QStringLiteral("--enable-features");
    for (const QString &sw : add) {
        const QString name = switchName(sw);
        int at = -1;
        for (int i = 0; i < out.size(); ++i)
            if (switchName(out.at(i)) == name)
                at = i;
        if (at < 0) {
            out.append(sw);
        } else if (name == features) {
            // Both sides list features: keep the user's and add ours that are missing.
            QStringList have = out.at(at).section(QLatin1Char('='), 1).split(QLatin1Char(','), Qt::SkipEmptyParts);
            const QStringList ours = sw.section(QLatin1Char('='), 1).split(QLatin1Char(','), Qt::SkipEmptyParts);
            for (const QString &f : ours)
                if (!have.contains(f))
                    have.append(f);
            out[at] = features + QLatin1Char('=') + have.join(QLatin1Char(','));
        }
    }
    return out.join(QLatin1Char(' '));
}

QString BrowserEnv::mobileUserAgent(const QString &engineDefault)
{
    QString ua = engineDefault.trimmed();
    if (ua.isEmpty() || ua.contains(QLatin1String(" Mobile")))
        return ua;
    // Platform token: the first "( ... )" group, e.g. "(X11; Linux aarch64)".
    static const QRegularExpression platform(QStringLiteral("\\(([^)]*)\\)"));
    const QRegularExpressionMatch m = platform.match(ua);
    if (m.hasMatch()) {
        QString arch = QSysInfo::currentCpuArchitecture();
        static const QRegularExpression archRe(QStringLiteral("Linux ([A-Za-z0-9_]+)"));
        const QRegularExpressionMatch a = archRe.match(m.captured(1));
        if (a.hasMatch())
            arch = a.captured(1);
        ua.replace(m.capturedStart(0), m.capturedLength(0), QStringLiteral("(Linux %1; Mobile)").arg(arch));
    }
    // "Mobile" before the last product token (the convention sites look for).
    const int last = ua.lastIndexOf(QLatin1Char(' '));
    if (last > 0)
        ua.insert(last, QStringLiteral(" Mobile"));
    else
        ua += QStringLiteral(" Mobile");
    return ua;
}

QStringList BrowserEnv::urlsFromArguments(const QStringList &args)
{
    QStringList out;
    for (int i = 1; i < args.size(); ++i) {
        const QString a = args.at(i).trimmed();
        if (a.isEmpty() || a.startsWith(QLatin1Char('-')))
            continue;
        QString u;
        if (a.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) || a.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)
            || a.startsWith(QLatin1String("file:"), Qt::CaseInsensitive) || a.startsWith(QLatin1String("chrome://"), Qt::CaseInsensitive))
            u = a;
        else if (QFileInfo::exists(a)) {
            // Local documents only (a test runner's own .qml arguments are not pages).
            static const QStringList docs = { QStringLiteral("html"), QStringLiteral("htm"), QStringLiteral("xhtml"),
                                              QStringLiteral("shtml"), QStringLiteral("svg"), QStringLiteral("txt"),
                                              QStringLiteral("pdf") };
            const QFileInfo fi(a);
            if (docs.contains(fi.suffix().toLower()))
                u = QUrl::fromLocalFile(fi.absoluteFilePath()).toString();
        } else if (!isExternalScheme(a) && UrlUtil::looksLikeUrl(a))
            u = UrlUtil::resolve(a);
        if (!u.isEmpty())
            out.append(u);
    }
    return out;
}

bool BrowserEnv::isExternalScheme(const QString &url)
{
    static const QRegularExpression scheme(QStringLiteral("^([a-zA-Z][a-zA-Z0-9+.-]*):"));
    const QRegularExpressionMatch m = scheme.match(url.trimmed());
    if (!m.hasMatch())
        return false;
    const QString s = m.captured(1).toLower();
    // "example.org:8080/x" and "localhost:8080" are addresses, not schemes.
    if (s.contains(QLatin1Char('.')) || s == QLatin1String("localhost"))
        return false;
    static const QStringList web = { QStringLiteral("http"), QStringLiteral("https"), QStringLiteral("file"),
                                     QStringLiteral("about"), QStringLiteral("data"), QStringLiteral("blob"),
                                     QStringLiteral("tessera"), QStringLiteral("view-source"),
                                     QStringLiteral("chrome") };   // the engine's own pages (chrome://gpu)
    return !web.contains(s);
}

QString BrowserEnv::externalAppName(const QString &url)
{
    const QString s = url.trimmed().section(QLatin1Char(':'), 0, 0).toLower();
    if (s == QLatin1String("tel"))
        return QStringLiteral("Phone");
    if (s == QLatin1String("sms"))
        return QStringLiteral("Messages");
    if (s == QLatin1String("mailto"))
        return QStringLiteral("Mail");
    if (s == QLatin1String("tessera-settings"))
        return QStringLiteral("Settings");
    if (s == QLatin1String("geo"))
        return QStringLiteral("Maps");
    return QStringLiteral("another app");
}

bool BrowserEnv::openExternally(const QString &url)
{
    if (m_mock)
        return true;
    return QDesktopServices::openUrl(QUrl(url));
}

void BrowserEnv::request(const QString &url)
{
    const QString u = url.trimmed();
    if (u.isEmpty())
        return;
    Q_EMIT openRequested(UrlUtil::looksLikeUrl(u) ? UrlUtil::resolve(u) : u);
}

void BrowserEnv::Open(const QString &url)
{
    request(url);
}

QString BrowserEnv::dataDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera/browser");
}

bool BrowserEnv::engineAvailable()
{
#ifdef BROWSER_HAS_WEBENGINE
    return true;
#else
    return false;
#endif
}

QString BrowserEnv::sanitizedFileName(const QString &name)
{
    QString n = name;
    n.replace(QLatin1Char('/'), QLatin1Char('_')).replace(QLatin1Char('\\'), QLatin1Char('_'));
    QString out;
    for (const QChar c : std::as_const(n))
        if (c.unicode() >= 0x20 && c.unicode() != 0x7f)
            out += c;
    out = out.trimmed();
    while (out.startsWith(QLatin1Char('.')))
        out.remove(0, 1);
    return out.isEmpty() ? QStringLiteral("download") : out;
}

QString BrowserEnv::uniquePath(const QString &dir, const QString &fileName)
{
    const QString clean = sanitizedFileName(fileName);
    const QFileInfo fi(clean);
    const QString base = fi.completeBaseName();
    const QString suffix = fi.suffix().isEmpty() ? QString() : QStringLiteral(".") + fi.suffix();
    QString path = dir + QLatin1Char('/') + clean;
    for (int i = 1; QFileInfo::exists(path); ++i)
        path = dir + QLatin1Char('/') + base + QStringLiteral(" (%1)").arg(i) + suffix;
    return path;
}

QString BrowserEnv::uniqueName(const QString &dir, const QString &fileName)
{
    return QFileInfo(uniquePath(dir, fileName)).fileName();
}

QString BrowserEnv::writeMockDownload(const QString &fileName)
{
    const QString path = uniquePath(m_downloads, fileName);
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return QString();
    f.write("Sample file written by the Tessera browser in mock mode.\n");
    return path;
}

void BrowserEnv::copyText(const QString &text)
{
    if (QGuiApplication::clipboard())
        QGuiApplication::clipboard()->setText(text);
}

QString BrowserEnv::humanSize(qint64 bytes)
{
    return QLocale::c().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}
