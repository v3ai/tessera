#include "androidapps.h"

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDebug>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QTimer>

namespace {
const QString kService = QStringLiteral("org.tessera.Android1");
const QString kPath = QStringLiteral("/org/tessera/Android1");
const QString kIface = QStringLiteral("org.tessera.Android1");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");
// Installing can take a while on a phone (copy, verify, dex optimisation).
constexpr int kInstallTimeoutMs = 10 * 60 * 1000;
} // namespace

AndroidApps::AndroidApps(QObject *parent) : QObject(parent), m_bus(QString())
{
    const bool mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    init(mock, qEnvironmentVariable("TESSERA_ANDROID_BUS"));
}

AndroidApps::AndroidApps(bool mock, const QString &busAddress, QObject *parent) : QObject(parent), m_bus(QString())
{
    init(mock, busAddress);
}

AndroidApps::~AndroidApps()
{
    delete m_watcher;
    m_watcher = nullptr;
    if (m_private) {
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_connName);
    }
}

void AndroidApps::init(bool mock, const QString &busAddress)
{
    m_mock = mock;
    if (m_mock) {
        const QString s = qEnvironmentVariable("TESSERA_FAKE_ANDROID_STATE");
        m_state = s.isEmpty() ? QStringLiteral("running") : s;
        return;
    }
    m_connName = QStringLiteral("tessera-files-android-%1").arg(quintptr(this));
    m_private = !busAddress.isEmpty();
    m_bus = m_private ? QDBusConnection::connectToBus(busAddress, m_connName) : QDBusConnection::sessionBus();
    if (!m_bus.isConnected())
        return;
    m_watcher = new QDBusServiceWatcher(kService, m_bus, QDBusServiceWatcher::WatchForOwnerChange);
    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &AndroidApps::readState);
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &AndroidApps::serviceGone);
    connectService();
    if (m_bus.interface() && m_bus.interface()->isServiceRegistered(kService))
        readState();
}

void AndroidApps::connectService()
{
    // Both name slots of this class: a missing one would only print "Could not connect".
    if (!m_bus.connect(kService, kPath, kIface, QStringLiteral("StateChanged"), this, SLOT(onStateChanged(QString))))
        qWarning().noquote() << "files: could not subscribe to Android StateChanged";
    if (!m_bus.connect(kService, kPath, kIProps, QStringLiteral("PropertiesChanged"), this,
                       SLOT(onPropertiesChanged(QDBusMessage))))
        qWarning().noquote() << "files: could not subscribe to Android PropertiesChanged";
}

void AndroidApps::readState()
{
    QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIProps, QStringLiteral("Get"));
    m << kIface << QStringLiteral("State");
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        const QDBusMessage r = w->reply();
        w->deleteLater();
        if (r.type() == QDBusMessage::ErrorMessage) {
            setState(QString());
            return;
        }
        setState(r.arguments().value(0).value<QDBusVariant>().variant().toString());
    });
}

void AndroidApps::serviceGone()
{
    setState(QString());
}

void AndroidApps::onStateChanged(const QString &state)
{
    setState(state);
}

void AndroidApps::onPropertiesChanged(const QDBusMessage &msg)
{
    if (msg.arguments().value(0).toString() != kIface)
        return;
    QVariantMap changed;
    const QVariant v = msg.arguments().value(1);
    if (v.canConvert<QDBusArgument>())
        v.value<QDBusArgument>() >> changed;
    else
        changed = v.toMap();
    if (changed.contains(QStringLiteral("State")))
        setState(changed.value(QStringLiteral("State")).toString());
}

void AndroidApps::setState(const QString &s)
{
    if (s == m_state)
        return;
    m_state = s;
    emit stateChanged();
}

void AndroidApps::setMockState(const QString &state)
{
    if (m_mock)
        setState(state);
}

bool AndroidApps::available() const
{
    return !m_state.isEmpty() && m_state != QLatin1String("unsupported");
}

bool AndroidApps::canInstall() const
{
    return m_state == QLatin1String("stopped") || m_state == QLatin1String("starting")
        || m_state == QLatin1String("running");
}

QString AndroidApps::statusText() const
{
    if (m_state.isEmpty() || m_state == QLatin1String("unsupported"))
        return tr("Android apps unavailable");
    if (m_state == QLatin1String("not-installed"))
        return tr("Android apps are not set up. Turn them on in Settings.");
    if (m_state == QLatin1String("installing"))
        return tr("Android is still being set up.");
    if (m_state == QLatin1String("error"))
        return tr("Android apps are not working right now.");
    return QString();
}

bool AndroidApps::isApk(const QString &path) const
{
    if (path.isEmpty() || QFileInfo(path).isDir())
        return false;
    if (QFileInfo(path).suffix().compare(QLatin1String("apk"), Qt::CaseInsensitive) == 0)
        return true;
    return QMimeDatabase().mimeTypeForFile(path).name() == QLatin1String("application/vnd.android.package-archive");
}

bool AndroidApps::install(const QString &path)
{
    if (m_installing || !isApk(path) || !canInstall())
        return false;
    m_installing = true;
    emit installingChanged();
    if (m_mock) {
        QTimer::singleShot(mockDelayMs, this, [this, path]() {
            const QString name = QFileInfo(path).completeBaseName();
            if (name.contains(QLatin1String("broken"), Qt::CaseInsensitive))
                finish(path, false, tr("The package is damaged."));
            else
                finish(path, true, tr("%1 is installed.").arg(name));
        });
        return true;
    }
    QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, QStringLiteral("InstallApk"));
    m << QFileInfo(path).absoluteFilePath();
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, kInstallTimeoutMs), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, path]() {
        const QDBusMessage r = w->reply();
        w->deleteLater();
        if (r.type() == QDBusMessage::ErrorMessage) {
            const bool gone = r.errorName() == QLatin1String("org.freedesktop.DBus.Error.ServiceUnknown")
                || r.errorName() == QLatin1String("org.freedesktop.DBus.Error.NameHasNoOwner");
            finish(path, false, gone ? tr("Android apps unavailable") : r.errorMessage());
            return;
        }
        const bool ok = r.arguments().value(0).toBool();
        QString message = r.arguments().value(1).toString();
        if (message.isEmpty())
            message = ok ? tr("%1 is installed.").arg(QFileInfo(path).completeBaseName()) : tr("The app could not be installed.");
        finish(path, ok, message);
    });
    return true;
}

void AndroidApps::finish(const QString &path, bool ok, const QString &message)
{
    m_installing = false;
    emit installingChanged();
    emit installFinished(path, ok, message);
}
