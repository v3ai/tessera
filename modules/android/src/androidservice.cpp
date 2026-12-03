// SPDX-License-Identifier: GPL-3.0-or-later
#include "androidservice.h"

#include <QCoreApplication>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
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
const QString kStorePackage = QStringLiteral("org.fdroid.fdroid");
// Our own drawing (modules/android/assets/store.svg), not the app's icon.
const QString kStoreIcon = QStringLiteral(":/qt/qml/Tessera/Android/assets/store.svg");
const QString kStoreLabel = QStringLiteral("F-Droid");
constexpr int kStoreAttempts = 3;
} // namespace

QString AndroidService::storePackage() { return kStorePackage; }

QString AndroidService::disabledText() { return QStringLiteral("Android apps are turned off in Settings"); }

QString AndroidService::iconOverride(const QString &packageName)
{
    return packageName == kStorePackage ? kStoreIcon : QString();
}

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

    connect(m_backend, &AndroidBackend::startProgress, this, [this](int percent, const QString &message) {
        percent = qBound(0, percent, 100);
        if (percent == m_startPercent && message == m_startMessage)
            return;
        m_startPercent = percent;
        m_startMessage = message;
        Q_EMIT startProgressChanged();
    });
    m_enabled = disabledMarker().isEmpty() || !QFileInfo::exists(disabledMarker());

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

    // The launcher entry of the bundled store shows Tessera's artwork.
    AppModel::instance()->setAndroidIconOverride(kStorePackage, kStoreIcon);
    m_storeDone = QFileInfo::exists(storeMarker());
    m_storeTimer.setSingleShot(true);
    m_storeTimer.setInterval(3000);
    connect(&m_storeTimer, &QTimer::timeout, this, &AndroidService::considerStore);

    AppWindowModel *windows = AppWindowModel::instance();
    connect(windows, &AppWindowModel::countChanged, this, &AndroidService::recountWindows);
    connect(windows, &AppWindowModel::windowAdded, this, &AndroidService::recountWindows);
    connect(windows, &QAbstractItemModel::dataChanged, this, &AndroidService::recountWindows);
    connect(windows, &QAbstractItemModel::modelReset, this, &AndroidService::recountWindows);
    connect(AppModel::instance(), &AppModel::launched, this, &AndroidService::onAppLaunched);
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { m_backend->shutdown(); });
    recountWindows();
    // Once the event loop runs: set Android up from the packaged images if the first boot did
    // not, and give the store its launcher.
    QTimer::singleShot(0, this, [this] {
        considerAutoSetup();
        updateStoreLauncher();
    });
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
    if (!m_enabled && s != u"error")
        return QStringLiteral("Android apps are turned off");
    if (s == u"stopped")
        return QStringLiteral("Android is not running");
    if (m_storeState == u"installing" && (s == u"starting" || s == u"running"))
        return QStringLiteral("Installing the app store…");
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
        const QString own = iconOverride(a.packageName);
        const QString icon = own.isEmpty() ? a.icon : own;
        QString iconSource = AppModel::instance()->app(a.desktopId).value(QStringLiteral("iconSource")).toString();
        if (iconSource.isEmpty())
            iconSource = TesseraImageProvider::appIconUrl(a.desktopId, icon, QString(), QString(), a.label);
        return {{QStringLiteral("packageName"), a.packageName}, {QStringLiteral("label"), a.label},
                {QStringLiteral("desktopId"), a.desktopId},     {QStringLiteral("appId"), a.desktopId},
                {QStringLiteral("icon"), icon},                 {QStringLiteral("iconSource"), iconSource}};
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
    m_storeTimer.stop();
    m_storeDone = false;
    m_storeAttempts = 0;
    m_storeQuery = false;
    m_storeHeld = false;
    m_autoSetupTried = false;
    m_autoSetup = false;
    if (!m_enabled) {
        m_enabled = true;
        Q_EMIT enabledChanged();
    }
    if (m_startPercent != 0 || !m_startMessage.isEmpty()) {
        m_startPercent = 0;
        m_startMessage.clear();
        Q_EMIT startProgressChanged();
    }
    setStoreState(QString());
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

void AndroidService::mockFirstBoot()
{
    if (!m_mock)
        return;
    mockReset(QStringLiteral("stopped"));
    m_mock->firstBoot();
    updateStoreLauncher();
}

void AndroidService::mockSetInstallMs(int ms)
{
    if (m_mock)
        m_mock->installMs = qMax(0, ms);
}

void AndroidService::refresh()
{
    m_backend->probe();
    considerAutoSetup();
    updateStoreLauncher();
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
    m_autoSetup = false; // the user's (or a client's) own setup
    m_backend->setup(v);
    return true;
}

void AndroidService::startSession()
{
    if (!m_enabled)
        return;
    m_backend->startSession();
}

// ------------------------------------------------------------------ on / off

QString AndroidService::disabledMarker() const
{
    if (Session::instance()->ephemeral())
        return QString();
    return Session::instance()->dataDir() + QStringLiteral("/android-disabled");
}

void AndroidService::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    const QString marker = disabledMarker();
    if (!marker.isEmpty()) {
        if (on) {
            QFile::remove(marker);
        } else {
            QDir().mkpath(QFileInfo(marker).absolutePath());
            QFile f(marker);
            if (f.open(QIODevice::WriteOnly))
                f.close();
        }
    }
    qCInfo(lcWaydroid) << "Android apps turned" << (on ? "on" : "off");
    if (!on) {
        if (!m_pending.isEmpty())
            setPending(QString(), false);
        failQueue(disabledText());
        m_idleTimer.stop();
        m_backend->stopSession();
    }
    Q_EMIT enabledChanged();
    Q_EMIT statusTextChanged();
    emitPropertiesChanged();
    if (on) {
        considerAutoSetup();
        updateStoreLauncher();
    }
    updateIdle();
}

// The first boot initialises Waydroid from the packaged images (tessera-android-init). When it
// did not (an image built without the unit, a failure that early), do it now, once per session:
// the same offline setup, through the same helper.
void AndroidService::considerAutoSetup()
{
    if (!m_enabled || m_autoSetupTried || state() != u"not-installed" || !m_backend->bundledImages())
        return;
    m_autoSetupTried = true;
    qCInfo(lcWaydroid) << "Android is not initialised: setting it up from the packaged images";
    m_setupPercent = 0;
    m_setupMessage.clear();
    Q_EMIT setupProgressChanged();
    m_autoSetup = true;
    m_backend->setup(QStringLiteral("vanilla"));
}

// The store is on the home screen before Android has ever run: its launcher is written ahead,
// the app itself is installed when Android first starts (see onBackendState / considerStore).
void AndroidService::updateStoreLauncher()
{
    if (!m_enabled || m_storeDone || state() != u"stopped" || m_backend->storeApk().isEmpty())
        return;
    m_backend->ensureLauncher(kStorePackage, kStoreLabel);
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
    if (!m_enabled) {
        Q_EMIT launchFailed(packageName, disabledText());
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
    if (pkg.isEmpty())
        return;
    if (!m_enabled) {
        // The launcher's own `waydroid app launch` may start a session: onBackendState stops it.
        Q_EMIT launchFailed(pkg, disabledText());
        return;
    }
    if (running()) {
        // The launcher's own `waydroid app launch` does it, except for the store before it is
        // installed: that launch found nothing to open.
        if (pkg == kStorePackage && !m_storeDone && !m_backend->storeApk().isEmpty()) {
            setPending(pkg, true);
            m_storeHeld = true;
            m_storeTimer.stop();
            QTimer::singleShot(0, this, &AndroidService::considerStore);
        }
        return;
    }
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

    if (!m_enabled && (s == u"starting" || s == u"running")) {
        // Turned off, but something started a session (a launcher's own `waydroid app launch`).
        QTimer::singleShot(0, this, [this] {
            if (!m_enabled)
                m_backend->stopSession();
        });
    }
    if (prev == u"installing" && installed()) {
        m_storeDone = false;
        m_storeAttempts = 0;
        if (!storeMarker().isEmpty())
            QFile::remove(storeMarker());
        // A fresh Android the user asked for: bring the app store in (starts the session for
        // it). After our own first-run setup nothing starts: the store is installed when Android
        // first runs, its launcher is there already.
        if (!m_autoSetup)
            QTimer::singleShot(0, this, &AndroidService::installStore);
        m_autoSetup = false;
    } else if (s == u"running" && !m_storeDone && m_enabled) {
        m_storeTimer.start(); // not installed yet: once Android has listed its apps
    }
    if (s != u"installing")
        m_autoSetup = false;
    if (s != u"starting" && s != u"running")
        m_storeHeld = false;
    considerAutoSetup();
    updateStoreLauncher();

    if (s == u"running") {
        if (m_pending == kStorePackage && !m_storeDone && !m_backend->storeApk().isEmpty()) {
            // The store is opened before it was ever installed: install, then open.
            m_storeHeld = true;
            m_storeTimer.stop();
            QTimer::singleShot(0, this, &AndroidService::considerStore);
        } else if (!m_pending.isEmpty()) {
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

// ------------------------------------------------------------------ the bundled app store

QString AndroidService::storeMarker() const
{
    // Ephemeral sessions (tests, screenshots) remember nothing.
    if (Session::instance()->ephemeral())
        return QString();
    return Session::instance()->dataDir() + QStringLiteral("/android-store-installed");
}

void AndroidService::setStoreState(const QString &s)
{
    if (m_storeState == s)
        return;
    m_storeState = s;
    Q_EMIT storeStateChanged();
    Q_EMIT statusTextChanged();
}

void AndroidService::markStoreDone()
{
    m_storeDone = true;
    const QString marker = storeMarker();
    if (!marker.isEmpty()) {
        QDir().mkpath(QFileInfo(marker).absolutePath());
        QFile f(marker);
        if (f.open(QIODevice::WriteOnly))
            f.close();
    }
}

void AndroidService::launchHeldStore()
{
    if (!m_storeHeld)
        return;
    m_storeHeld = false;
    if (m_pending != kStorePackage || !running())
        return;
    m_backend->launchApp(kStorePackage);
    m_pendingExpiry.start();
}

void AndroidService::failHeldStore(const QString &message)
{
    if (!m_storeHeld)
        return;
    m_storeHeld = false;
    if (m_pending != kStorePackage)
        return;
    setPending(QString(), false);
    Q_EMIT launchFailed(kStorePackage, message.isEmpty() ? QStringLiteral("%1 could not be installed").arg(kStoreLabel)
                                                         : QStringLiteral("%1 could not be installed: %2").arg(kStoreLabel, message));
}

void AndroidService::considerStore()
{
    if (!running() || !m_enabled || m_storeState == u"installing" || m_storeQuery)
        return;
    if (m_storeDone) {
        launchHeldStore();
        return;
    }
    // Ask Android, not the launcher list: the store's launcher exists before the store does.
    m_storeQuery = true;
    m_backend->queryPackage(kStorePackage, [this](bool there) {
        m_storeQuery = false;
        if (!running())
            return;
        if (there) {
            // Already there (an Android that kept its data): nothing to do, now or later.
            markStoreDone();
            launchHeldStore();
            return;
        }
        if (!installStore() && m_storeState != u"installing")
            failHeldStore(QString());
    });
}

bool AndroidService::installStore()
{
    if (!installed() || m_storeState == u"installing" || m_storeAttempts >= kStoreAttempts)
        return false;
    const QString apk = m_backend->storeApk();
    if (apk.isEmpty())
        return false; // the helper could not fetch it; a later setup tries again
    ++m_storeAttempts;
    setStoreState(QStringLiteral("installing"));
    qCInfo(lcWaydroid).noquote() << "installing the app store from" << apk;
    installApk(apk, [this, apk](bool ok, const QString &message) {
        if (ok)
            markStoreDone();
        else
            qCWarning(lcWaydroid).noquote() << "app store not installed:" << message;
        setStoreState(ok ? QStringLiteral("installed") : QStringLiteral("failed"));
        Q_EMIT operationFinished(QStringLiteral("store"), apk, ok, message);
        if (ok)
            launchHeldStore();
        else
            failHeldStore(message);
    });
    return true;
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
    if (!m_enabled) {
        op.done(false, disabledText());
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
        << QVariantMap{{QStringLiteral("State"), state()},
                       {QStringLiteral("Variant"), variant()},
                       {QStringLiteral("Enabled"), m_enabled},
                       {QStringLiteral("Bundled"), bundled()},
                       {QStringLiteral("Error"), state() == u"error" ? errorMessage() : QString()}}
        << QStringList();
    m_bus.send(sig);
}
