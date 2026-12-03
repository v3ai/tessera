// SPDX-License-Identifier: GPL-3.0-or-later
#include "androidadaptor.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>

#include "androidservice.h"

QDBusArgument &operator<<(QDBusArgument &arg, const AndroidAppEntry &e)
{
    arg.beginStructure();
    arg << e.packageName << e.label << e.desktopId;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, AndroidAppEntry &e)
{
    arg.beginStructure();
    arg >> e.packageName >> e.label >> e.desktopId;
    arg.endStructure();
    return arg;
}

void registerAndroidDBusTypes()
{
    static const bool done = [] {
        qDBusRegisterMetaType<AndroidAppEntry>();
        qDBusRegisterMetaType<AndroidAppEntryList>();
        return true;
    }();
    Q_UNUSED(done)
}

AndroidAdaptor::AndroidAdaptor(AndroidService *service)
    : QDBusAbstractAdaptor(service)
    , m_service(service)
{
    registerAndroidDBusTypes();
    setAutoRelaySignals(false);
    connect(service, &AndroidService::setupProgress, this, &AndroidAdaptor::SetupProgress);
    connect(service, &AndroidService::stateChanged, this, [this] { Q_EMIT StateChanged(m_service->state()); });
    connect(service, &AndroidService::appsChanged, this, &AndroidAdaptor::AppsChanged);
}

QString AndroidAdaptor::state() const { return m_service->state(); }
QString AndroidAdaptor::variant() const { return m_service->variant(); }
QString AndroidAdaptor::error() const
{
    return m_service->state() == u"error" ? m_service->errorMessage() : QString();
}

void AndroidAdaptor::Setup(const QString &variant)
{
    const bool fromBus = m_service->calledFromDBus();
    if (variant != u"vanilla" && variant != u"gapps") {
        if (fromBus)
            m_service->sendErrorReply(QDBusError::InvalidArgs,
                                      QStringLiteral("Unknown variant \"%1\" (vanilla or gapps)").arg(variant));
        return;
    }
    if (m_service->state() == u"unsupported") {
        if (fromBus)
            m_service->sendErrorReply(QStringLiteral("org.tessera.Android1.Error.Unsupported"), m_service->errorMessage());
        return;
    }
    if (m_service->state() == u"installing") {
        if (fromBus)
            m_service->sendErrorReply(QStringLiteral("org.tessera.Android1.Error.Busy"),
                                      QStringLiteral("Android is already being set up"));
        return;
    }
    m_service->setup(variant);
}

// Both reply when the operation is done (it may have to start the session first).
bool AndroidAdaptor::InstallApk(const QString &path, QString &message)
{
    if (!m_service->calledFromDBus()) {
        message = QStringLiteral("not called over D-Bus");
        return false;
    }
    m_service->setDelayedReply(true);
    const QDBusMessage call = m_service->message();
    QDBusConnection conn = m_service->connection();
    m_service->installApk(path, [call, conn](bool ok, const QString &msg) {
        conn.send(call.createReply(QVariantList{ok, msg}));
    });
    return false;
}

bool AndroidAdaptor::RemoveApp(const QString &package, QString &message)
{
    if (!m_service->calledFromDBus()) {
        message = QStringLiteral("not called over D-Bus");
        return false;
    }
    m_service->setDelayedReply(true);
    const QDBusMessage call = m_service->message();
    QDBusConnection conn = m_service->connection();
    m_service->removeApp(package, [call, conn](bool ok, const QString &msg) {
        conn.send(call.createReply(QVariantList{ok, msg}));
    });
    return false;
}

void AndroidAdaptor::StartSession() { m_service->startSession(); }
void AndroidAdaptor::StopSession() { m_service->stopSession(); }
void AndroidAdaptor::SetEnabled(bool enabled) { m_service->setEnabled(enabled); }
bool AndroidAdaptor::enabled() const { return m_service->enabled(); }
bool AndroidAdaptor::bundled() const { return m_service->bundled(); }

AndroidAppEntryList AndroidAdaptor::ListApps()
{
    AndroidAppEntryList out;
    for (const AndroidApp &a : m_service->appList())
        out << AndroidAppEntry{a.packageName, a.label, a.desktopId};
    return out;
}
