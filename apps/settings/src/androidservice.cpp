// SPDX-License-Identifier: GPL-3.0-or-later
#include "androidservice.h"

#include "common.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QLoggingCategory>
#include <QTimer>
#include <algorithm>

using namespace settingsapp;

Q_LOGGING_CATEGORY(lcAndroid, "tessera.settings.android")

namespace {

const QString kUnavailable = QStringLiteral("Android apps unavailable");

// ---------------------------------------------------------------- mock

// A container that sets itself up in about two seconds (from the phone's own images: half a second),
// starts in 0.6 s and holds three apps. Without TESSERA_MOCK_ANDROID it is what a phone is out of the
// box: set up from the images that came with it, not running, F-Droid there.
class MockAndroid : public AndroidBackend
{
public:
    MockAndroid()
    {
        m_tick.setInterval(100);
        connect(&m_tick, &QTimer::timeout, this, [this] { step(); });
        // Screenshots: TESSERA_MOCK_ANDROID=absent | <state>[:<variant>] starts the fake in that state
        // ("installing:gapps:40" also sets the progress; a fourth field "bundled" = the Android system
        // came with the phone).
        const QStringList env = qEnvironmentVariable("TESSERA_MOCK_ANDROID").split(QLatin1Char(':'));
        if (env.first().isEmpty()) {
            reset(QStringLiteral("stopped"), QStringLiteral("vanilla"));
            m_bundled = true;
        } else {
            reset(env.first(), env.value(1));
            m_bundled = env.value(3) == QLatin1String("bundled");
            if (m_state == QLatin1String("installing")) {
                m_percent = env.value(2).toInt();
                QTimer::singleShot(0, this, [this] { Q_EMIT progress(m_percent, QStringLiteral("Downloading the Android system…")); });
            }
        }
    }
    bool available() const override { return m_available; }
    QString state() const override { return m_state; }
    QString variant() const override { return m_variant; }
    QList<AndroidApp> apps() const override { return m_apps; }
    bool enabled() const override { return m_enabled; }
    void setEnabled(bool on) override
    {
        m_enabled = on;
        if (!on && (m_state == QLatin1String("running") || m_state == QLatin1String("starting")))
            m_state = QStringLiteral("stopped");
        Q_EMIT changed();
        later(QStringLiteral("enable"), true, QString());
    }
    bool bundled() const override { return m_bundled; }
    void setBundled(bool on) override
    {
        m_bundled = on;
        Q_EMIT changed();
    }
    void setup(const QString &variant) override
    {
        // Like the shell: not while Android runs; setting up again (another system, a repair) is fine.
        if (m_state == QLatin1String("running") || m_state == QLatin1String("starting") || m_state == QLatin1String("installing")) {
            later(QStringLiteral("setup"), false, QStringLiteral("Stop Android first"));
            return;
        }
        m_keepApps = m_state == QLatin1String("stopped");
        m_variant = variant;
        m_percent = 0;
        m_local = m_bundled && variant == QLatin1String("vanilla");
        set(QStringLiteral("installing"));
        Q_EMIT progress(0, m_local ? QStringLiteral("Preparing Android…") : QStringLiteral("Downloading the Android system…"));
        m_tick.start();
        later(QStringLiteral("setup"), true, QString());    // Setup() itself returns at once
    }
    void startSession() override
    {
        if (!m_enabled) {
            later(QStringLiteral("start"), false, QStringLiteral("Android apps are turned off"));
            return;
        }
        if (m_state != QLatin1String("stopped") && m_state != QLatin1String("error")) {
            later(QStringLiteral("start"), m_state == QLatin1String("running"), QString());
            return;
        }
        set(QStringLiteral("starting"));
        QTimer::singleShot(600, this, [this] {
            if (m_state == QLatin1String("starting"))
                set(QStringLiteral("running"));
        });
        later(QStringLiteral("start"), true, QString());
    }
    void stopSession() override
    {
        if (m_state == QLatin1String("running") || m_state == QLatin1String("starting"))
            set(QStringLiteral("stopped"));
        later(QStringLiteral("stop"), true, QString());
    }
    void removeApp(const QString &package) override
    {
        const auto it = std::find_if(m_apps.begin(), m_apps.end(), [&](const AndroidApp &a) { return a.package == package; });
        if (it == m_apps.end()) {
            later(QStringLiteral("remove"), false, QStringLiteral("App not installed"));
            return;
        }
        QTimer::singleShot(300, this, [this, package] {
            m_apps.erase(std::remove_if(m_apps.begin(), m_apps.end(), [&](const AndroidApp &a) { return a.package == package; }), m_apps.end());
            Q_EMIT changed();
            Q_EMIT finished(QStringLiteral("remove"), true, QString());
        });
    }
    void installApk(const QString &path) override
    {
        if (!path.endsWith(QLatin1String(".apk"))) {
            later(QStringLiteral("install"), false, QStringLiteral("Not an Android app"));
            return;
        }
        QTimer::singleShot(300, this, [this, path] {
            const QString base = path.section(QLatin1Char('/'), -1).chopped(4);
            m_apps << AndroidApp{QStringLiteral("org.example.") + base.toLower(), base, QStringLiteral("waydroid.org.example.") + base.toLower() + QStringLiteral(".desktop")};
            Q_EMIT changed();
            Q_EMIT finished(QStringLiteral("install"), true, QString());
        });
    }
    void refresh() override {}
    QString error() const override { return m_state == QLatin1String("error") ? m_error : QString(); }
    void failSetup(const QString &message) override { m_failSetup = message; }
    void reset(const QString &state, const QString &variant) override
    {
        m_tick.stop();
        m_failSetup.clear();
        m_enabled = true;
        m_bundled = false;
        m_error = state == QLatin1String("error") ? QStringLiteral("Could not reach the Android download server. Check the internet connection.") : QString();
        m_available = state != QLatin1String("absent");
        m_state = m_available ? state : QString();
        m_variant = variant;
        m_apps.clear();
        if (m_state == QLatin1String("stopped") || m_state == QLatin1String("running") || m_state == QLatin1String("starting"))
            fillApps();
        Q_EMIT changed();
    }

private:
    void set(const QString &s)
    {
        m_state = s;
        Q_EMIT changed();
    }
    void later(const QString &op, bool ok, const QString &msg)
    {
        QTimer::singleShot(0, this, [this, op, ok, msg] { Q_EMIT finished(op, ok, msg); });
    }
    void fillApps()
    {
        m_apps = {{QStringLiteral("org.fdroid.fdroid"), QStringLiteral("F-Droid"), QStringLiteral("waydroid.org.fdroid.fdroid.desktop")},
                  {QStringLiteral("net.example.transit"), QStringLiteral("Transit Times"), QStringLiteral("waydroid.net.example.transit.desktop")},
                  {QStringLiteral("org.example.parcels"), QStringLiteral("Parcel Tracker"), QStringLiteral("waydroid.org.example.parcels.desktop")}};
    }
    void step()
    {
        m_percent = std::min(100, m_percent + (m_local ? 20 : 5));
        if (!m_failSetup.isEmpty() && m_percent >= 20) {
            // Like the shell: the state turns to "error" and says why.
            m_tick.stop();
            m_error = m_failSetup;
            m_failSetup.clear();
            m_variant.clear();
            set(QStringLiteral("error"));
            Q_EMIT finished(QStringLiteral("setup"), false, m_error);
            return;
        }
        const QString msg = m_local ? QStringLiteral("Preparing Android…")
                            : m_percent < 70 ? QStringLiteral("Downloading the Android system…")
                            : m_percent < 95 ? QStringLiteral("Unpacking…")
                                             : QStringLiteral("Starting Android for the first time…");
        Q_EMIT progress(m_percent, msg);
        if (m_percent >= 100) {
            m_tick.stop();
            if (m_keepApps)
                ; // setting up again keeps the apps
            else if (m_variant == QLatin1String("vanilla"))
                m_apps = {{QStringLiteral("org.fdroid.fdroid"), QStringLiteral("F-Droid"), QStringLiteral("waydroid.org.fdroid.fdroid.desktop")}};
            set(QStringLiteral("stopped"));
        }
    }

    QTimer m_tick;
    QString m_failSetup;
    QString m_error;
    QString m_state = QStringLiteral("not-installed");
    QString m_variant;
    QList<AndroidApp> m_apps;
    int m_percent = 0;
    bool m_available = true;
    bool m_enabled = true;
    bool m_bundled = false;
    bool m_local = false;    // the setup that runs uses the phone's own images
    bool m_keepApps = false;
};

// ---------------------------------------------------------------- org.tessera.Android1

const QString kService = QStringLiteral("org.tessera.Android1");
const QString kPath = QStringLiteral("/org/tessera/Android1");
const QString kIface = QStringLiteral("org.tessera.Android1");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");

// The client. Every call is asynchronous (the service lives in the shell process: a blocking call from
// here must never wait on a busy compositor). Signals are connected by name to the public slots below
// with their exact D-Bus signatures, and only once, when the object is constructed.
class DbusAndroid : public AndroidBackend
{
    Q_OBJECT
public:
    DbusAndroid()
        : m_bus(QDBusConnection::sessionBus())
    {
        if (!m_bus.isConnected())
            return;
        m_watch = new QDBusServiceWatcher(kService, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(m_watch, &QDBusServiceWatcher::serviceOwnerChanged, this,
                [this](const QString &, const QString &, const QString &owner) { setOwner(!owner.isEmpty()); });
        bool ok = true;
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("SetupProgress"), this, SLOT(onSetupProgress(int,QString)));
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("StateChanged"), this, SLOT(onStateChanged(QString)));
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("AppsChanged"), this, SLOT(onAppsChanged()));
        ok &= m_bus.connect(kService, kPath, kProps, QStringLiteral("PropertiesChanged"), this,
                            SLOT(onPropertiesChanged(QString,QVariantMap,QStringList)));
        if (!ok)
            qCWarning(lcAndroid) << "could not subscribe to org.tessera.Android1 signals";
        // Asynchronous: is anybody there yet?
        auto *w = new QDBusPendingCallWatcher(m_bus.interface()->asyncCall(QStringLiteral("NameHasOwner"), kService), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<bool> r = *w;
            if (!r.isError() && r.value())
                setOwner(true);
        });
    }
    bool available() const override { return m_owner; }
    QString state() const override { return m_state; }
    QString variant() const override { return m_variant; }
    QString error() const override { return m_state == QLatin1String("error") ? m_error : QString(); }
    QList<AndroidApp> apps() const override { return m_apps; }
    // A shell without these properties: on, nothing bundled.
    bool enabled() const override { return m_enabled; }
    bool bundled() const override { return m_bundled; }
    void setEnabled(bool on) override { call(QStringLiteral("enable"), QStringLiteral("SetEnabled"), {on}, 60000); }

    void setup(const QString &variant) override { call(QStringLiteral("setup"), QStringLiteral("Setup"), {variant}, 60000); }
    void startSession() override { call(QStringLiteral("start"), QStringLiteral("StartSession"), {}, 120000); }
    void stopSession() override { call(QStringLiteral("stop"), QStringLiteral("StopSession"), {}, 60000); }
    void removeApp(const QString &package) override { call(QStringLiteral("remove"), QStringLiteral("RemoveApp"), {package}, 120000); }
    void installApk(const QString &path) override { call(QStringLiteral("install"), QStringLiteral("InstallApk"), {path}, 300000); }
    void refresh() override
    {
        if (!m_owner)
            return;
        fetchProperties();
        fetchApps();
    }

public Q_SLOTS:
    void onSetupProgress(int percent, const QString &message) { Q_EMIT progress(percent, message); }
    void onStateChanged(const QString &state)
    {
        if (state == m_state)
            return;
        setState(state);
        Q_EMIT changed();
        fetchApps();
    }
    void onAppsChanged() { fetchApps(); }
    void onPropertiesChanged(const QString &iface, const QVariantMap &changedProps, const QStringList &invalidated)
    {
        if (iface != kIface)
            return;
        apply(changedProps);
        if (!invalidated.isEmpty())
            fetchProperties();
    }

private:
    void setOwner(bool on)
    {
        if (on == m_owner)
            return;
        m_owner = on;
        if (!on) {
            m_state.clear();
            m_error.clear();
            m_setupFailed = false;
            m_variant.clear();
            m_apps.clear();
            m_enabled = true;
            m_bundled = false;
        }
        Q_EMIT changed();
        if (on)
            refresh();
    }
    // Setup() returns at once; a setup that fails later shows as installing -> error, and the
    // reason is the Error property. Report it like a failed call, once the reason is known.
    void setState(const QString &state)
    {
        if (state == QLatin1String("error") && m_state == QLatin1String("installing")) {
            m_setupFailed = true;
            m_error.clear();
            fetchProperties(); // a shell that sends no Error with the change
        } else if (state != QLatin1String("error")) {
            m_setupFailed = false;
            m_error.clear();
        }
        m_state = state;
    }
    void apply(const QVariantMap &props)
    {
        bool any = false;
        if (props.contains(QStringLiteral("State"))) {
            const QString state = props.value(QStringLiteral("State")).toString();
            if (state != m_state)
                setState(state);
            any = true;
        }
        if (props.contains(QStringLiteral("Error"))) {
            m_error = props.value(QStringLiteral("Error")).toString();
            any = true;
            if (m_setupFailed && m_state == QLatin1String("error")) {
                m_setupFailed = false;
                Q_EMIT changed();
                Q_EMIT finished(QStringLiteral("setup"), false,
                                m_error.isEmpty() ? QStringLiteral("Android setup failed") : m_error);
                return;
            }
        }
        if (props.contains(QStringLiteral("Variant"))) {
            m_variant = props.value(QStringLiteral("Variant")).toString();
            any = true;
        }
        if (props.contains(QStringLiteral("Enabled"))) {
            m_enabled = props.value(QStringLiteral("Enabled")).toBool();
            any = true;
        }
        if (props.contains(QStringLiteral("Bundled"))) {
            m_bundled = props.value(QStringLiteral("Bundled")).toBool();
            any = true;
        }
        if (any)
            Q_EMIT changed();
    }
    void fetchProperties()
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kProps, QStringLiteral("GetAll"));
        m << kIface;
        auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<QVariantMap> r = *w;
            if (r.isError()) {
                qCWarning(lcAndroid) << "GetAll failed:" << r.error().name() << r.error().message();
                return;
            }
            apply(r.value());
        });
    }
    void fetchApps()
    {
        if (!m_owner)
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, QStringLiteral("ListApps"));
        auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            const QDBusMessage r = w->reply();
            if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty()) {
                if (w->isError())
                    qCInfo(lcAndroid) << "ListApps failed:" << w->error().name() << w->error().message();
                return;
            }
            // a(sss): package, label, desktop-file id
            QList<AndroidApp> apps;
            const QDBusArgument arg = r.arguments().first().value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                AndroidApp a;
                arg.beginStructure();
                arg >> a.package >> a.label >> a.desktopId;
                arg.endStructure();
                apps << a;
            }
            arg.endArray();
            m_apps = apps;
            Q_EMIT changed();
        });
    }
    void call(const QString &op, const QString &method, const QVariantList &args, int timeoutMs)
    {
        if (!m_owner) {
            QTimer::singleShot(0, this, [this, op] { Q_EMIT finished(op, false, kUnavailable); });
            return;
        }
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
        m.setArguments(args);
        auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, timeoutMs), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, op, method] {
            w->deleteLater();
            const QDBusMessage r = w->reply();
            if (r.type() == QDBusMessage::ErrorMessage) {
                qCWarning(lcAndroid) << method << "failed:" << r.errorName() << r.errorMessage();
                Q_EMIT finished(op, false, r.errorMessage().isEmpty() ? r.errorName() : r.errorMessage());
                return;
            }
            // InstallApk / RemoveApp answer (b ok, s message); the others nothing.
            const QVariantList out = r.arguments();
            const bool ok = out.isEmpty() || out.first().toBool();
            const QString msg = out.size() > 1 ? out.at(1).toString() : QString();
            if (!ok)
                qCWarning(lcAndroid) << method << "refused:" << msg;
            Q_EMIT finished(op, ok, msg);
            fetchApps();
        });
    }

    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watch = nullptr;
    QString m_state;
    QString m_variant;
    QString m_error;
    QList<AndroidApp> m_apps;
    bool m_owner = false;
    bool m_setupFailed = false;
    bool m_enabled = true;
    bool m_bundled = false;
};

} // namespace

namespace settingsapp {
std::unique_ptr<AndroidBackend> makeMockAndroidBackend() { return std::make_unique<MockAndroid>(); }
std::unique_ptr<AndroidBackend> makeDbusAndroidBackend() { return std::make_unique<DbusAndroid>(); }
} // namespace settingsapp

AndroidService::AndroidService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockAndroidBackend() : makeDbusAndroidBackend())
    , m_mock(mockMode())
{
    init();
}

AndroidService::AndroidService(std::unique_ptr<AndroidBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void AndroidService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &AndroidBackend::changed, this, [this] {
        if (state() != QLatin1String("installing") && m_progress != 0) {
            m_progress = 0;
            m_progressMessage.clear();
            Q_EMIT progressChanged();
        }
        Q_EMIT changed();
    });
    connect(m_b.get(), &AndroidBackend::progress, this, [this](int percent, const QString &message) {
        m_progress = std::clamp(percent, 0, 100);
        m_progressMessage = message;
        Q_EMIT progressChanged();
    });
    connect(m_b.get(), &AndroidBackend::finished, this, [this](const QString &op, bool ok, const QString &message) {
        if (op == m_busy)
            m_busy.clear();
        m_error = ok ? QString() : message;
        Q_EMIT changed();
        Q_EMIT finished(op, ok, message);
    });
}

bool AndroidService::installed() const
{
    const QString s = state();
    return s == QLatin1String("stopped") || s == QLatin1String("starting") || s == QLatin1String("running")
        || (s == QLatin1String("error") && !variant().isEmpty());
}

QVariantList AndroidService::apps() const
{
    QList<AndroidApp> l = m_b->apps();
    std::sort(l.begin(), l.end(), [](const AndroidApp &a, const AndroidApp &b) { return a.label.localeAwareCompare(b.label) < 0; });
    QVariantList out;
    for (const AndroidApp &a : l)
        out << QVariantMap{{QStringLiteral("package"), a.package}, {QStringLiteral("label"), a.label}, {QStringLiteral("desktopId"), a.desktopId}};
    return out;
}

bool AndroidService::begin(const QString &op)
{
    if (!m_busy.isEmpty())
        return false;
    m_busy = op;
    m_error.clear();
    Q_EMIT changed();
    return true;
}

void AndroidService::setup(const QString &variant)
{
    if (variant != QLatin1String("vanilla") && variant != QLatin1String("gapps"))
        return;
    if (begin(QStringLiteral("setup")))
        m_b->setup(variant);
}

void AndroidService::start()
{
    if (begin(QStringLiteral("start")))
        m_b->startSession();
}

void AndroidService::stop()
{
    if (begin(QStringLiteral("stop")))
        m_b->stopSession();
}

void AndroidService::setEnabled(bool on)
{
    if (on != enabled() && begin(QStringLiteral("enable")))
        m_b->setEnabled(on);
}

void AndroidService::mockSetBundled(bool bundled)
{
    if (m_mock)
        m_b->setBundled(bundled);
}

void AndroidService::removeApp(const QString &package)
{
    if (!package.isEmpty() && begin(QStringLiteral("remove")))
        m_b->removeApp(package);
}

void AndroidService::installApk(const QString &path)
{
    if (!path.isEmpty() && begin(QStringLiteral("install")))
        m_b->installApk(path);
}

void AndroidService::mockFailSetup(const QString &message)
{
    if (m_mock)
        m_b->failSetup(message);
}

void AndroidService::mockReset(const QString &state, const QString &variant)
{
    if (!m_mock)
        return;
    m_busy.clear();
    m_error.clear();
    m_progress = 0;
    m_progressMessage.clear();
    Q_EMIT progressChanged();
    m_b->reset(state, variant);
}

#include "androidservice.moc"
