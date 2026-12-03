// SPDX-License-Identifier: GPL-3.0-or-later
#include "mockandroidbackend.h"

#include <QFileInfo>
#include <QRegularExpression>

#include "androidservice.h"
#include "appwindowmodel.h"

namespace {
const QString kPrefix = QStringLiteral("waydroid.");

QString initialState()
{
    const QString s = qEnvironmentVariable("TESSERA_MOCK_ANDROID");
    static const QStringList known = {QStringLiteral("unsupported"), QStringLiteral("not-installed"),
                                      QStringLiteral("stopped"), QStringLiteral("running")};
    return known.contains(s) ? s : QStringLiteral("stopped");
}
} // namespace

MockAndroidBackend::MockAndroidBackend(QObject *parent)
    : AndroidBackend(parent)
{
    m_setupTimer.setInterval(stepMs);
    connect(&m_setupTimer, &QTimer::timeout, this, &MockAndroidBackend::step);
    m_bootTimer.setSingleShot(true);
    connect(&m_bootTimer, &QTimer::timeout, this, [this] {
        const QString fail = takeFailure();
        m_bootTick.stop();
        if (!fail.isEmpty()) {
            setState(QStringLiteral("error"), fail);
            return;
        }
        Q_EMIT startProgress(100, QStringLiteral("Android is running"));
        setState(QStringLiteral("running"));
    });
    m_bootTick.setInterval(50);
    connect(&m_bootTick, &QTimer::timeout, this, [this] {
        if (state() != u"starting") {
            m_bootTick.stop();
            return;
        }
        const int p = bootMs > 0 ? int(qMin<qint64>(95, m_bootClock.elapsed() * 100 / bootMs)) : 95;
        Q_EMIT startProgress(p, p < 50 ? QStringLiteral("Starting Android…") : QStringLiteral("Loading Android…"));
    });
    reset(QString());
}

QList<AndroidApp> MockAndroidBackend::fakeApps()
{
    auto app = [](const char *pkg, const char *label, const char *color) {
        const QString p = QString::fromLatin1(pkg);
        return AndroidApp{p, QString::fromUtf8(label), kPrefix + p, AndroidService::iconOverride(p),
                          QString::fromLatin1(color)};
    };
    return {app("org.fdroid.fdroid", "F-Droid", "#1976D2"), app("com.example.transit", "Transit", "#2E7D32"),
            app("com.example.bank", "Bank", "#6A1B9A"), app("com.example.chat", "Chat", "#00897B")};
}

void MockAndroidBackend::reset(const QString &state)
{
    m_setupTimer.stop();
    m_bootTimer.stop();
    failNext.clear();
    storeApkPath.clear();
    bundled = false;
    installMs = 0;
    m_bootTick.stop();
    m_placeholders.clear();
    m_percent = 0;
    const QString s = state.isEmpty() ? initialState() : state;
    const bool installed = s != u"unsupported" && s != u"not-installed" && s != u"installing";
    setVariant(installed ? QStringLiteral("vanilla") : QString());
    setApps(installed ? fakeApps() : QList<AndroidApp>{});
    setState(s, s == u"unsupported" ? QStringLiteral("Waydroid is not installed") : QString());
}

void MockAndroidBackend::firstBoot()
{
    reset(QStringLiteral("stopped"));
    bundled = true;
    storeApkPath = QStringLiteral("/usr/share/tessera/android/store/F-Droid.apk");
    QList<AndroidApp> list = fakeApps();
    list.removeFirst();
    setApps(list);
}

void MockAndroidBackend::queryPackage(const QString &packageName, std::function<void(bool)> done)
{
    bool found = false;
    for (const AndroidApp &a : apps())
        found = found || a.packageName == packageName;
    done(found && !m_placeholders.contains(packageName));
}

void MockAndroidBackend::ensureLauncher(const QString &packageName, const QString &label)
{
    QList<AndroidApp> list = apps();
    for (const AndroidApp &a : list)
        if (a.packageName == packageName)
            return;
    m_placeholders.insert(packageName);
    list.prepend(AndroidApp{packageName, label, kPrefix + packageName, AndroidService::iconOverride(packageName),
                            QStringLiteral("#1976D2")});
    setApps(list);
}

QString MockAndroidBackend::takeFailure()
{
    const QString f = failNext;
    failNext.clear();
    return f;
}

void MockAndroidBackend::setup(const QString &variant)
{
    if (state() == u"unsupported" || state() == u"installing")
        return;
    m_pendingVariant = variant;
    m_percent = 0;
    setState(QStringLiteral("installing"));
    Q_EMIT setupProgress(0, QStringLiteral("Preparing"));
    m_setupTimer.setInterval(qMax(1, stepMs));
    m_setupTimer.start();
}

void MockAndroidBackend::step()
{
    m_percent = qMin(100, m_percent + 10);
    const QString msg = bundled && m_pendingVariant == u"vanilla" ? QStringLiteral("Preparing Android")
        : m_percent < 60 ? QStringLiteral("Downloading system image")
        : m_percent < 90 ? QStringLiteral("Downloading vendor image")
                         : QStringLiteral("Initialising");
    if (m_percent < 100) {
        Q_EMIT setupProgress(m_percent, msg);
        return;
    }
    m_setupTimer.stop();
    const QString fail = takeFailure();
    if (!fail.isEmpty()) {
        setState(QStringLiteral("error"), fail);
        return;
    }
    Q_EMIT setupProgress(100, QStringLiteral("Done"));
    setVariant(m_pendingVariant);
    QList<AndroidApp> list = fakeApps();
    if (!storeApkPath.isEmpty())
        list.removeFirst(); // the store arrives through installApk(storeApkPath)
    setApps(list);
    setState(QStringLiteral("stopped"));
}

void MockAndroidBackend::startSession()
{
    if (variant().isEmpty() || state() == u"starting" || state() == u"running" || state() == u"installing")
        return;
    setState(QStringLiteral("starting"));
    m_bootClock.start();
    m_bootTick.start();
    Q_EMIT startProgress(0, QStringLiteral("Starting Android…"));
    m_bootTimer.start(qMax(0, bootMs));
}

void MockAndroidBackend::stopSession()
{
    if (state() != u"starting" && state() != u"running")
        return;
    m_bootTimer.stop();
    // The container's windows go with it.
    AppWindowModel *windows = AppWindowModel::instance();
    for (int row = windows->count() - 1; row >= 0; --row) {
        const QVariantMap w = windows->get(row);
        if (w.value(QStringLiteral("appId")).toString().startsWith(kPrefix))
            windows->close(w.value(QStringLiteral("windowId")).toInt());
    }
    setState(QStringLiteral("stopped"));
}

void MockAndroidBackend::launchApp(const QString &packageName)
{
    if (state() != u"running" || m_placeholders.contains(packageName))
        return; // a launcher without its app opens nothing
    QString label = packageName, color = QStringLiteral("#3DDC84");
    for (const AndroidApp &a : apps()) {
        if (a.packageName == packageName) {
            label = a.label;
            if (!a.color.isEmpty())
                color = a.color;
        }
    }
    AppWindowModel *windows = AppWindowModel::instance();
    const int existing = windows->findByAppId(kPrefix + packageName);
    if (existing >= 0)
        windows->activate(existing);
    else
        windows->addMockWindow(kPrefix + packageName, label, color);
}

void MockAndroidBackend::installApk(const QString &path, Done done)
{
    if (!path.endsWith(QStringLiteral(".apk"), Qt::CaseInsensitive)) {
        done(false, QStringLiteral("No such APK: %1").arg(path));
        return;
    }
    if (!storeApkPath.isEmpty() && path == storeApkPath && installMs > 0) {
        // Takes a while, like the real thing; then as below.
        const int ms = installMs;
        installMs = 0;
        QTimer::singleShot(ms, this, [this, path, done, ms] {
            if (state() == u"running")
                installApk(path, done);
            else
                done(false, QStringLiteral("The Android session stopped"));
            installMs = ms;
        });
        return;
    }
    if (!storeApkPath.isEmpty() && path == storeApkPath) {
        const QString fail = takeFailure();
        if (!fail.isEmpty()) {
            done(false, fail);
            return;
        }
        QList<AndroidApp> withStore = apps();
        const AndroidApp store = fakeApps().first();
        if (m_placeholders.remove(store.packageName))
            withStore.removeIf([&store](const AndroidApp &a) { return a.packageName == store.packageName; });
        if (!withStore.contains(store))
            withStore.prepend(store);
        setApps(withStore);
        done(true, QStringLiteral("Installed %1").arg(store.label));
        return;
    }
    const QString base = QFileInfo(path).completeBaseName();
    QString id = base.toLower();
    id.remove(QRegularExpression(QStringLiteral("[^a-z0-9_]")));
    if (id.isEmpty() || !id.at(0).isLetter())
        id.prepend(QLatin1Char('a'));
    const QString pkg = QStringLiteral("com.example.") + id;
    QList<AndroidApp> list = apps();
    bool found = false;
    for (const AndroidApp &a : list)
        found = found || a.packageName == pkg;
    if (!found) {
        list << AndroidApp{pkg, base, kPrefix + pkg, QString(), QStringLiteral("#EF6C00")};
        setApps(list);
    }
    done(true, QStringLiteral("Installed %1").arg(base));
}

void MockAndroidBackend::removeApp(const QString &packageName, Done done)
{
    QList<AndroidApp> list = apps();
    for (int i = 0; i < list.size(); ++i) {
        if (list.at(i).packageName == packageName) {
            const QString label = list.at(i).label;
            list.removeAt(i);
            setApps(list);
            done(true, QStringLiteral("Removed %1").arg(label));
            return;
        }
    }
    done(false, QStringLiteral("Not installed: %1").arg(packageName));
}
