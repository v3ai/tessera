// SPDX-License-Identifier: GPL-3.0-or-later
#include "androidservice.h"

#include <QCoreApplication>
#include <QDBusMessage>
#include <QJSEngine>
#include <QLoggingCategory>

#include "androidadaptor.h"
#include "appmodel.h"
#include "appwindowmodel.h"
#include "imageprovider.h"
#include "mockandroidbackend.h"
#include "registry.h"
#include "session.h"
#include "waydroidbackend.h"

Q_DECLARE_LOGGING_CATEGORY(lcWaydroid)

namespace {
const char kBusName[] = "org.tessera.Android1";
const char kBusPath[] = "/org/tessera/Android1";
const QString kPrefix = QStringLiteral("waydroid.");
} // namespace

AndroidService::AndroidService(AndroidBackend *backend, QObject *parent)
    : QObject(parent)
    , m_backend(backend)
    , m_mock(qobject_cast<MockAndroidBackend *>(backend))
{
    m_backend->setParent(this);
    m_lastState = m_backend->state();
    if (qEnvironmentVariableIsSet("TESSERA_ANDROID_IDLE_STOP_MS"))
        m_idleStopMs = qMax(0, qEnvironmentVariableIntValue("TESSERA_ANDROID_IDLE_STOP_MS"));

    connect(m_backend, &AndroidBackend::stateChanged, this, &AndroidService::onBackendState);
    connect(m_backend, &AndroidBackend::variantChanged, this, [this] {
        Q_EMIT variantChanged();
        emitPropertiesChanged();
    });
    connect(m_backend, &AndroidBackend::errorMessageChanged, this, [this] {
        Q_EMIT errorMessageChanged();
        Q_EMIT statusTextChanged();
    });
    connect(m_backend, &AndroidBackend::appsChanged, this, &AndroidService::appsChanged);
    connect(m_backend, &AndroidBackend::setupProgress, this, [this](int percent, const QString &message) {
        m_setupPercent = percent;
        m_setupMessage = message;
        Q_EMIT setupProgressChanged();
        Q_EMIT setupProgress(percent, message);
        if (state() == u"installing")
            Q_EMIT statusTextChanged();
    });

    m_idleTimer.setSingleShot(true);
    connect(&m_idleTimer, &QTimer::timeout, this, [this] {
        Q_EMIT idleTimerActiveChanged();
        if (!running() || m_windowCount > 0 || queuedOperations() > 0 || launchPending())
            return;
        qCInfo(lcWaydroid) << "no Android windows for" << m_idleStopMs << "ms: stopping the session";
        m_backend->stopSession();
        Q_EMIT idleStopped();
    });

    m_relaunchTimer.setSingleShot(true);
    m_relaunchTimer.setInterval(kRelaunchGraceMs);
    connect(&m_relaunchTimer, &QTimer::timeout, this, [this] {
        if (!m_pending.isEmpty() && running()
            && AppWindowModel::instance()->findByAppId(kPrefix + m_pending) < 0)
            m_backend->launchApp(m_pending);
    });
    m_pendingExpiry.setSingleShot(true);
    m_pendingExpiry.setInterval(kPendingExpiryMs);
    connect(&m_pendingExpiry, &QTimer::timeout, this, [this] { setPending(QString(), false); });

    m_opTimeout.setSingleShot(true);
    m_opTimeout.setInterval(kOperationTimeoutMs);
    connect(&m_opTimeout, &QTimer::timeout, this, [this] {
        if (!m_queue.isEmpty() && !running())
            failQueue(QStringLiteral("Android did not start in time"));
    });

    AppWindowModel *windows = AppWindowModel::instance();
    connect(windows, &AppWindowModel::countChanged, this, &AndroidService::recountWindows);
    connect(windows, &AppWindowModel::windowAdded, this, &AndroidService::recountWindows);
    connect(windows, &QAbstractItemModel::dataChanged, this, &AndroidService::recountWindows);
    connect(windows, &QAbstractItemModel::modelReset, this, &AndroidService::recountWindows);
    connect(AppModel::instance(), &AppModel::launched, this, &AndroidService::onAppLaunched);
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { m_backend->shutdown(); });
    recountWindows();
}

AndroidService::~AndroidService()
{
    unregisterFromBus();
}

AndroidService *AndroidService::instance()
{
    static AndroidService *s = [] {
        AndroidBackend *backend = Session::instance()->mock() ? static_cast<AndroidBackend *>(new MockAndroidBackend)
                                                              : static_cast<AndroidBackend *>(new WaydroidBackend);
        auto *service = new AndroidService(backend, nullptr);
        Registry::instance()->registerObject(QStringLiteral("Android"), service);
        if (!Session::instance()->mock())
            service->registerOnBus(QDBusConnection::sessionBus());
        return service;
    }();
    return s;
}

AndroidService *AndroidService::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

// ------------------------------------------------------------------ properties

bool AndroidService::installed() const
{
    const QString s = state();
    if (s == u"unsupported" || s == u"not-installed" || s == u"installing")
        return false;
    return s != u"error" || !variant().isEmpty();
}

QString AndroidService::statusText() const
{
    const QString s = state();
    if (s == u"unsupported")
        return QStringLiteral("Android apps unavailable");
    if (s == u"not-installed")
        return QStringLiteral("Android is not set up");
    if (s == u"installing")
        return m_setupMessage.isEmpty() ? QStringLiteral("Setting up Android…") : m_setupMessage;
    if (s == u"stopped")
        return QStringLiteral("Android is not running");
    if (s == u"starting")
        return QStringLiteral("Starting Android…");
    if (s == u"running")
        return QStringLiteral("Android is running");
    return errorMessage().isEmpty() ? QStringLiteral("Android apps unavailable") : errorMessage();
}

QVariantList AndroidService::apps() const
{
    QVariantList out;
    for (const AndroidApp &a : m_backend->apps())
        out << app(a.packageName);
    return out;
}

QVariantMap AndroidService::app(const QString &packageName) const
{
    for (const AndroidApp &a : m_backend->apps()) {
        if (a.packageName != packageName)
            continue;
        // Installed launchers are AppModel entries; others (mock apps) get a tile with their initial.
        QString iconSource = AppModel::instance()->app(a.desktopId).value(QStringLiteral("iconSource")).toString();
        if (iconSource.isEmpty())
            iconSource = TesseraImageProvider::appIconUrl(a.desktopId, a.icon, QString(), QString(), a.label);
        return {{QStringLiteral("packageName"), a.packageName}, {QStringLiteral("label"), a.label},
                {QStringLiteral("desktopId"), a.desktopId},     {QStringLiteral("appId"), a.desktopId},
                {QStringLiteral("icon"), a.icon},               {QStringLiteral("iconSource"), iconSource}};
    }
    return {};
}

QString AndroidService::pendingLabel() const
{
    if (m_pending.isEmpty())
        return QString();
    const QString label = app(m_pending).value(QStringLiteral("label")).toString();
    return label.isEmpty() ? m_pending : label;
}

void AndroidService::setIdleStopMs(int ms)
{
    ms = qMax(0, ms);
    if (ms == m_idleStopMs)
        return;
    m_idleStopMs = ms;
    Q_EMIT idleStopMsChanged();
    m_idleTimer.stop();
    updateIdle();
}

int AndroidService::mockStepMs() const { return m_mock ? m_mock->stepMs : 0; }
void AndroidService::setMockStepMs(int ms)
{
    if (!m_mock || m_mock->stepMs == ms)
        return;
    m_mock->stepMs = ms;
    Q_EMIT mockChanged();
}
int AndroidService::mockBootMs() const { return m_mock ? m_mock->bootMs : 0; }
void AndroidService::setMockBootMs(int ms)
{
    if (!m_mock || m_mock->bootMs == ms)
        return;
    m_mock->bootMs = ms;
    Q_EMIT mockChanged();
}
QString AndroidService::mockFailNext() const { return m_mock ? m_mock->failNext : QString(); }
void AndroidService::setMockFailNext(const QString &message)
{
    if (!m_mock || m_mock->failNext == message)
        return;
    m_mock->failNext = message;
    Q_EMIT mockChanged();
}

void AndroidService::mockReset(const QString &st)
{
    if (!m_mock)
        return;
    m_queue.clear();
    m_opRunning = false;
    m_opTimeout.stop();
    m_relaunchTimer.stop();
    m_pendingExpiry.stop();
    setPending(QString(), false);
    m_setupPercent = 0;
    m_setupMessage.clear();
    Q_EMIT setupProgressChanged();
    m_mock->stepMs = 300;
    m_mock->bootMs = 1500;
    m_mock->reset(st);
    Q_EMIT mockChanged();
    Q_EMIT queuedOperationsChanged();
    setIdleStopMs(kDefaultIdleStopMs);
    m_idleTimer.stop();
    Q_EMIT idleTimerActiveChanged();
    updateIdle();
}

// ------------------------------------------------------------------ helpers

bool AndroidService::isAndroidAppId(const QString &appId)
{
    return appId.startsWith(kPrefix, Qt::CaseInsensitive) || appId.compare(u"Waydroid", Qt::CaseInsensitive) == 0;
}

QString AndroidService::packageOf(const QString &appId)
{
    return appId.startsWith(kPrefix, Qt::CaseInsensitive) ? appId.mid(kPrefix.size()) : QString();
}

// ------------------------------------------------------------------ actions

bool AndroidService::setup(const QString &v)
{
    if (v != u"vanilla" && v != u"gapps")
        return false;
    const QString s = state();
    if (s == u"unsupported" || s == u"installing" || s == u"starting" || s == u"running")
        return false;
    m_setupPercent = 0;
    m_setupMessage.clear();
    Q_EMIT setupProgressChanged();
    m_backend->setup(v);
    return true;
}

void AndroidService::startSession()
{
    m_backend->startSession();
}

void AndroidService::stopSession()
{
    m_idleTimer.stop();
    m_backend->stopSession();
}

void AndroidService::setPending(const QString &packageName, bool external)
{
    m_pendingExternal = external;
    if (packageName.isEmpty()) {
        m_relaunchTimer.stop();
        m_pendingExpiry.stop();
    }
    if (m_pending == packageName)
        return;
    m_pending = packageName;
    Q_EMIT pendingLaunchChanged();
    updateIdle();
}

void AndroidService::launchApp(const QString &packageName)
{
    if (packageName.isEmpty())
        return;
    if (running()) {
        m_backend->launchApp(packageName);
        return;
    }
    if (!installed()) {
        Q_EMIT launchFailed(packageName, statusText());
        return;
    }
    setPending(packageName, false);
    m_backend->startSession();
}

void AndroidService::cancelPendingLaunch()
{
    setPending(QString(), false);
}

void AndroidService::onAppLaunched(const QString &appId)
{
    const QString pkg = packageOf(appId);
    if (pkg.isEmpty() || running())
        return; // running: the launcher's own `waydroid app launch` does it
    if (!installed()) {
        Q_EMIT launchFailed(pkg, statusText());
        return;
    }
    setPending(pkg, true);
    m_backend->startSession();
}

void AndroidService::onBackendState()
{
    const QString s = state();
    const QString prev = m_lastState;
    m_lastState = s;
    Q_EMIT stateChanged();
    Q_EMIT statusTextChanged();
    emitPropertiesChanged();

    if (s == u"running") {
        if (!m_pending.isEmpty()) {
            if (m_pendingExternal)
                m_relaunchTimer.start(); // the desktop file's Exec may already have done it
            else
                m_backend->launchApp(m_pending);
            m_pendingExpiry.start();
        }
        pump();
    } else if (s == u"error" || s == u"stopped" || s == u"not-installed" || s == u"unsupported") {
        if (!m_pending.isEmpty()) {
            const QString pkg = m_pending;
            setPending(QString(), false);
            if (s != u"stopped" || prev == u"starting")
                Q_EMIT launchFailed(pkg, statusText());
        }
        if (s != u"stopped" || prev == u"running" || prev == u"starting")
            failQueue(s == u"stopped" ? QStringLiteral("The Android session stopped") : statusText());
    }
    updateIdle();
}

// ------------------------------------------------------------------ windows / idle

void AndroidService::recountWindows()
{
    const AppWindowModel *windows = AppWindowModel::instance();
    int n = 0;
    bool pendingMapped = false;
    for (int row = 0; row < windows->rowCount(); ++row) {
        const QModelIndex i = windows->index(row);
        const QString appId = windows->data(i, AppWindowModel::AppIdRole).toString();
        const QString wl = windows->data(i, AppWindowModel::WaylandAppIdRole).toString();
        if (!isAndroidAppId(appId) && !isAndroidAppId(wl))
            continue;
        ++n;
        if (!m_pending.isEmpty() && (packageOf(appId) == m_pending || packageOf(wl) == m_pending))
            pendingMapped = true;
    }
    if (pendingMapped)
        setPending(QString(), false); // the launch resolved: its window is there
    if (n != m_windowCount) {
        m_windowCount = n;
        Q_EMIT windowCountChanged();
    }
    updateIdle();
}

void AndroidService::updateIdle()
{
    const bool idle = running() && m_windowCount == 0 && queuedOperations() == 0 && !launchPending() && m_idleStopMs > 0;
    const bool was = m_idleTimer.isActive();
    if (!idle)
        m_idleTimer.stop();
    else if (!was)
        m_idleTimer.start(m_idleStopMs);
    if (was != m_idleTimer.isActive())
        Q_EMIT idleTimerActiveChanged();
}

// ------------------------------------------------------------------ operation queue

void AndroidService::installApk(const QString &path)
{
    installApk(path, [this, path](bool ok, const QString &message) {
        Q_EMIT operationFinished(QStringLiteral("install"), path, ok, message);
    });
}

void AndroidService::removeApp(const QString &packageName)
{
    removeApp(packageName, [this, packageName](bool ok, const QString &message) {
        Q_EMIT operationFinished(QStringLiteral("remove"), packageName, ok, message);
    });
}

void AndroidService::installApk(const QString &path, Done done)
{
    if (path.trimmed().isEmpty()) {
        done(false, QStringLiteral("No such APK: %1").arg(path));
        return;
    }
    enqueue({[this, path](Done d) { m_backend->installApk(path, d); }, std::move(done)});
}

void AndroidService::removeApp(const QString &packageName, Done done)
{
    if (!WaydroidBackend::isPackageName(packageName)) {
        done(false, QStringLiteral("Not a package name: %1").arg(packageName));
        return;
    }
    enqueue({[this, packageName](Done d) { m_backend->removeApp(packageName, d); }, std::move(done)});
}

void AndroidService::enqueue(Op op)
{
    if (!installed()) {
        op.done(false, state() == u"unsupported" ? statusText() : QStringLiteral("Android is not set up"));
        return;
    }
    m_queue << std::move(op);
    Q_EMIT queuedOperationsChanged();
    updateIdle();
    if (running()) {
        pump();
        return;
    }
    m_opTimeout.start();
    m_backend->startSession();
}

void AndroidService::pump()
{
    if (m_opRunning || m_queue.isEmpty() || !running())
        return;
    m_opTimeout.stop();
    Op op = m_queue.takeFirst();
    m_opRunning = true;
    Q_EMIT queuedOperationsChanged();
    // The backend may answer synchronously (mock) or much later (CLI).
    Done done = op.done;
    op.run([this, done](bool ok, const QString &message) {
        m_opRunning = false;
        if (done)
            done(ok, message);
        Q_EMIT queuedOperationsChanged();
        QTimer::singleShot(0, this, [this] {
            pump();
            updateIdle();
        });
    });
}

void AndroidService::failQueue(const QString &message)
{
    m_opTimeout.stop();
    const QList<Op> queue = std::exchange(m_queue, {});
    for (const Op &op : queue)
        if (op.done)
            op.done(false, message);
    if (!queue.isEmpty())
        Q_EMIT queuedOperationsChanged();
}

// ------------------------------------------------------------------ D-Bus

bool AndroidService::registerOnBus(const QDBusConnection &bus)
{
    if (m_onBus)
        return true;
    if (!bus.isConnected())
        return false;
    QDBusConnection conn = bus;
    if (!m_adaptor)
        m_adaptor = new AndroidAdaptor(this);
    if (!conn.registerObject(QString::fromLatin1(kBusPath), this))
        return false;
    if (!conn.registerService(QString::fromLatin1(kBusName))) {
        conn.unregisterObject(QString::fromLatin1(kBusPath));
        return false;
    }
    m_bus = conn;
    m_onBus = true;
    Q_EMIT onBusChanged();
    return true;
}

void AndroidService::unregisterFromBus()
{
    if (!m_onBus)
        return;
    m_bus.unregisterService(QString::fromLatin1(kBusName));
    m_bus.unregisterObject(QString::fromLatin1(kBusPath));
    m_bus = QDBusConnection(QString());
    m_onBus = false;
    Q_EMIT onBusChanged();
}

void AndroidService::emitPropertiesChanged()
{
    if (!m_onBus)
        return;
    QDBusMessage sig = QDBusMessage::createSignal(QString::fromLatin1(kBusPath),
                                                  QStringLiteral("org.freedesktop.DBus.Properties"),
                                                  QStringLiteral("PropertiesChanged"));
    sig << QString::fromLatin1(kBusName)
        << QVariantMap{{QStringLiteral("State"), state()}, {QStringLiteral("Variant"), variant()}} << QStringList();
    m_bus.send(sig);
}
