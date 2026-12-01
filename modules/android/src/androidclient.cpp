// SPDX-License-Identifier: GPL-3.0-or-later
#include "androidclient.h"

#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>

#include "androidadaptor.h"

namespace {
const QString kName = QStringLiteral("org.tessera.Android1");
const QString kPath = QStringLiteral("/org/tessera/Android1");
const QString kIface = QStringLiteral("org.tessera.Android1");
} // namespace

AndroidClient::AndroidClient(QObject *parent)
    : QObject(parent)
    , m_bus(QDBusConnection::sessionBus())
{
    registerAndroidDBusTypes();
    // Attach once the creator had a chance to call setConnection().
    QMetaObject::invokeMethod(this, [this] {
        if (!m_attached)
            attach();
    }, Qt::QueuedConnection);
}

void AndroidClient::setConnection(const QDBusConnection &bus)
{
    if (m_attached && m_bus.isConnected()) {
        m_bus.disconnect(kName, kPath, kIface, QStringLiteral("StateChanged"), this, SLOT(onStateChanged(QString)));
        m_bus.disconnect(kName, kPath, kIface, QStringLiteral("SetupProgress"), this, SLOT(onSetupProgress(int, QString)));
        m_bus.disconnect(kName, kPath, kIface, QStringLiteral("AppsChanged"), this, SLOT(onAppsChanged()));
    }
    delete m_watcher;
    m_watcher = nullptr;
    m_bus = bus;
    setAvailable(false);
    attach();
}

void AndroidClient::attach()
{
    m_attached = true;
    if (!m_bus.isConnected())
        return; // no session bus at all: stays unavailable
    m_watcher = new QDBusServiceWatcher(kName, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
            [this](const QString &, const QString &, const QString &newOwner) {
        if (newOwner.isEmpty())
            setAvailable(false);
        else
            refresh();
    });
    m_bus.connect(kName, kPath, kIface, QStringLiteral("StateChanged"), this, SLOT(onStateChanged(QString)));
    m_bus.connect(kName, kPath, kIface, QStringLiteral("SetupProgress"), this, SLOT(onSetupProgress(int, QString)));
    m_bus.connect(kName, kPath, kIface, QStringLiteral("AppsChanged"), this, SLOT(onAppsChanged()));
    refresh();
}

QString AndroidClient::statusText() const
{
    if (!m_available || m_state.isEmpty() || m_state == u"unsupported")
        return QStringLiteral("Android apps unavailable");
    if (m_state == u"not-installed")
        return QStringLiteral("Android is not set up");
    if (m_state == u"installing")
        return m_setupMessage.isEmpty() ? QStringLiteral("Setting up Android…") : m_setupMessage;
    if (m_state == u"stopped")
        return QStringLiteral("Android is not running");
    if (m_state == u"starting")
        return QStringLiteral("Starting Android…");
    if (m_state == u"running")
        return QStringLiteral("Android is running");
    return QStringLiteral("Android could not start");
}

void AndroidClient::setAvailable(bool available)
{
    if (!available) {
        setState(QString());
        setVariant(QString());
        if (!m_apps.isEmpty()) {
            m_apps.clear();
            Q_EMIT appsChanged();
        }
    }
    if (m_available == available)
        return;
    m_available = available;
    Q_EMIT availableChanged();
    Q_EMIT statusTextChanged();
}

void AndroidClient::setState(const QString &state)
{
    if (m_state == state)
        return;
    m_state = state;
    Q_EMIT stateChanged();
    Q_EMIT statusTextChanged();
}

void AndroidClient::setVariant(const QString &variant)
{
    if (m_variant == variant)
        return;
    m_variant = variant;
    Q_EMIT variantChanged();
}

void AndroidClient::refresh()
{
    if (!m_bus.isConnected())
        return;
    fetchProperties();
    fetchApps();
}

void AndroidClient::fetchProperties()
{
    QDBusMessage m = QDBusMessage::createMethodCall(kName, kPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("GetAll"));
    m << kIface;
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 5000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        QDBusPendingReply<QVariantMap> reply = *call;
        if (reply.isError()) {
            setAvailable(false);
            return;
        }
        const QVariantMap props = reply.value();
        setState(props.value(QStringLiteral("State")).toString());
        setVariant(props.value(QStringLiteral("Variant")).toString());
        setAvailable(true);
    });
}

void AndroidClient::fetchApps()
{
    QDBusMessage m = QDBusMessage::createMethodCall(kName, kPath, kIface, QStringLiteral("ListApps"));
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 5000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        QDBusPendingReply<AndroidAppEntryList> reply = *call;
        if (reply.isError())
            return;
        QVariantList apps;
        for (const AndroidAppEntry &e : reply.value())
            apps << QVariantMap{{QStringLiteral("packageName"), e.packageName}, {QStringLiteral("label"), e.label},
                                {QStringLiteral("desktopId"), e.desktopId}};
        if (apps != m_apps) {
            m_apps = apps;
            Q_EMIT appsChanged();
        }
    });
}

void AndroidClient::onStateChanged(const QString &state)
{
    setState(state);
    if (!m_available)
        refresh();
}

void AndroidClient::onSetupProgress(int percent, const QString &message)
{
    m_setupPercent = percent;
    m_setupMessage = message;
    Q_EMIT setupProgressChanged();
    if (m_state == u"installing")
        Q_EMIT statusTextChanged();
}

void AndroidClient::onAppsChanged()
{
    fetchApps();
}

void AndroidClient::callNoReply(const QString &method, const QVariantList &args)
{
    if (!m_available)
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kName, kPath, kIface, method);
    m.setArguments(args);
    m_bus.asyncCall(m, 5000);
}

void AndroidClient::setup(const QString &variant) { callNoReply(QStringLiteral("Setup"), {variant}); }
void AndroidClient::startSession() { callNoReply(QStringLiteral("StartSession")); }
void AndroidClient::stopSession() { callNoReply(QStringLiteral("StopSession")); }

void AndroidClient::callResult(const QString &operation, const QString &method, const QString &arg)
{
    if (!m_available) {
        Q_EMIT operationFinished(operation, arg, false, statusText());
        return;
    }
    QDBusMessage m = QDBusMessage::createMethodCall(kName, kPath, kIface, method);
    m << arg;
    // Installing may first boot Android: allow the service's own 120 s queue timeout.
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 150000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, operation, arg](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        QDBusPendingReply<bool, QString> reply = *call;
        if (reply.isError())
            Q_EMIT operationFinished(operation, arg, false, reply.error().message());
        else
            Q_EMIT operationFinished(operation, arg, reply.argumentAt<0>(), reply.argumentAt<1>());
    });
}

void AndroidClient::installApk(const QString &path) { callResult(QStringLiteral("install"), QStringLiteral("InstallApk"), path); }
void AndroidClient::removeApp(const QString &packageName) { callResult(QStringLiteral("remove"), QStringLiteral("RemoveApp"), packageName); }
