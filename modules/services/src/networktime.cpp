// SPDX-License-Identifier: GPL-3.0-or-later
#include "networktime.h"

#include "dbussignal.h"
#include "mmtelephony.h"
#include "registry.h"
#include "session.h"
#include "sysbus.h"

#include <QDBusArgument>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QTimeZone>

namespace {
const QString kMm = QStringLiteral("org.freedesktop.ModemManager1");
const QString kMmRoot = QStringLiteral("/org/freedesktop/ModemManager1");
const QString kMmTime = QStringLiteral("org.freedesktop.ModemManager1.Modem.Time");
const QString kObjMgr = QStringLiteral("org.freedesktop.DBus.ObjectManager");
const QString kTd = QStringLiteral("org.freedesktop.timedate1");
const QString kTdPath = QStringLiteral("/org/freedesktop/timedate1");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kErrAutoSync = QStringLiteral("org.freedesktop.timedate1.AutomaticTimeSyncEnabled");
} // namespace

NetworkTime::NetworkTime(const QDBusConnection &system, QObject *parent)
    : QObject(parent), m_bus(system)
{
    if (m_bus.isConnected())
        m_backend = QStringLiteral("modem");
    else
        m_backend = Session::instance()->mock() ? QStringLiteral("mock") : QStringLiteral("none");
    if (m_backend == QLatin1String("modem"))
        start();
}

NetworkTime *NetworkTime::instance()
{
    static NetworkTime *s = [] {
        const QDBusConnection bus = Session::instance()->mock() ? QDBusConnection(QString())
                                                                : SysBus::connection(SysBus::System, QStringLiteral("time"));
        auto *t = new NetworkTime(bus, nullptr);
        Registry::instance()->registerObject(QStringLiteral("NetworkTime"), t);
        return t;
    }();
    return s;
}

NetworkTime *NetworkTime::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QQmlEngine::setObjectOwnership(s, QQmlEngine::CppOwnership);
    return s;
}

QDateTime NetworkTime::parse(const QString &s)
{
    QString t = s.trimmed();
    if (t.isEmpty())
        return {};
    // GLib writes short offsets ("+02", "+0200"); Qt wants "+02:00".
    static const QRegularExpression shortOffset(QStringLiteral("([+-]\\d{2})(\\d{2})?$"));
    const QRegularExpressionMatch m = shortOffset.match(t);
    if (m.hasMatch() && m.capturedStart() > 10)
        t = t.left(m.capturedStart()) + m.captured(1) + QLatin1Char(':')
            + (m.captured(2).isEmpty() ? QStringLiteral("00") : m.captured(2));
    QDateTime d = QDateTime::fromString(t, Qt::ISODateWithMs);
    if (!d.isValid())
        d = QDateTime::fromString(t, Qt::ISODate);
    if (!d.isValid() || d.date().year() < 2020)
        return {};
    if (d.timeSpec() == Qt::LocalTime) // no zone given: ModemManager means UTC then
        d = QDateTime(d.date(), d.time(), QTimeZone::UTC);
    return d.toUTC();
}

QString NetworkTime::decide(bool ntpSynchronized, qint64 offsetMs)
{
    if (ntpSynchronized)
        return QStringLiteral("ntp");
    if (qAbs(offsetMs) < kMinOffsetMs)
        return QStringLiteral("inSync");
    return QStringLiteral("set");
}

QString NetworkTime::simulateNetworkTime(const QString &iso, bool ntpSynchronized)
{
    if (m_backend != QLatin1String("mock"))
        return QString();
    const QDateTime net = parse(iso);
    if (!net.isValid()) {
        finish(QStringLiteral("invalid"));
        return m_lastResult;
    }
    m_networkTime = net;
    m_lastOffsetMs = QDateTime::currentDateTimeUtc().msecsTo(net);
    const QString r = decide(ntpSynchronized, m_lastOffsetMs);
    if (r == QLatin1String("set"))
        Q_EMIT timeSet(net); // nothing is changed on the system in mock mode
    finish(r);
    return r;
}

void NetworkTime::finish(const QString &result)
{
    m_busy = false;
    m_lastResult = result;
    Q_EMIT changed();
}

// ------------------------------------------------------------------ modem side

void NetworkTime::start()
{
    qDBusRegisterMetaType<MmIfaceMap>();
    qDBusRegisterMetaType<MmObjectMap>();
    DBusSignal::connect(m_bus, kMm, QString(), kMmTime, QStringLiteral("NetworkTimeChanged"), this,
                        SLOT(onNetworkTimeChanged(QDBusMessage)));
    DBusSignal::connect(m_bus, kMm, kMmRoot, kObjMgr, QStringLiteral("InterfacesAdded"), this,
                        SLOT(onInterfacesAdded(QDBusMessage)));
    m_watcher = new QDBusServiceWatcher(kMm, m_bus, QDBusServiceWatcher::WatchForRegistration, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &NetworkTime::refresh);
    refresh();
}

void NetworkTime::refresh()
{
    if (m_backend != QLatin1String("modem"))
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kMm, kMmRoot, kObjMgr, QStringLiteral("GetManagedObjects"));
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 10000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty())
            return; // no ModemManager (yet): the watcher calls again when it appears
        const MmObjectMap objects = qdbus_cast<MmObjectMap>(reply.arguments().constFirst());
        for (auto it = objects.constBegin(); it != objects.constEnd(); ++it)
            if (it.value().contains(kMmTime))
                queryModem(it.key().path());
    });
}

void NetworkTime::queryModem(const QString &path)
{
    m_modems.insert(path);
    QDBusMessage m = QDBusMessage::createMethodCall(kMm, path, kMmTime, QStringLiteral("GetNetworkTime"));
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 10000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        // Not registered on a network yet: NetworkTimeChanged follows once it is.
        if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty())
            apply(parse(reply.arguments().constFirst().toString()));
    });
}

void NetworkTime::onInterfacesAdded(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 2)
        return;
    const QString path = a[0].value<QDBusObjectPath>().path();
    const MmIfaceMap ifaces = qdbus_cast<MmIfaceMap>(a[1]);
    if (ifaces.contains(kMmTime))
        queryModem(path);
}

void NetworkTime::onNetworkTimeChanged(const QDBusMessage &msg)
{
    if (msg.arguments().isEmpty())
        return;
    apply(parse(msg.arguments().constFirst().toString()));
}

// ------------------------------------------------------------------ timedated side

void NetworkTime::callTimedate(const QString &method, const QVariantList &args,
                               std::function<void(const QDBusMessage &)> done)
{
    QDBusMessage m = QDBusMessage::createMethodCall(kTd, kTdPath, method == QLatin1String("Get") ? kProps : kTd, method);
    m.setArguments(args);
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 25000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [done](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        done(call->reply());
    });
}

void NetworkTime::apply(const QDateTime &net)
{
    if (!net.isValid()) {
        finish(QStringLiteral("invalid"));
        return;
    }
    m_networkTime = net;
    m_receivedAt.start();
    if (m_busy)
        return; // the running attempt picks up m_networkTime
    m_busy = true;
    callTimedate(QStringLiteral("Get"), {kTd, QStringLiteral("NTPSynchronized")}, [this](const QDBusMessage &reply) {
        const bool synced = reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()
            && reply.arguments().constFirst().value<QDBusVariant>().variant().toBool();
        const QDateTime now = QDateTime::currentDateTimeUtc();
        const QDateTime net = m_networkTime.addMSecs(m_receivedAt.elapsed());
        m_lastOffsetMs = now.msecsTo(net);
        const QString r = decide(synced, m_lastOffsetMs);
        if (r != QLatin1String("set")) {
            finish(r);
            return;
        }
        qInfo("services: system clock is %.0f s off the cellular network time; setting it",
              m_lastOffsetMs / 1000.0);
        setTime(false);
    });
}

void NetworkTime::setTime(bool toggleNtp)
{
    // usec since the epoch, absolute, no interactive authorization (a shell never prompts here).
    auto usecNow = [this] { return (m_networkTime.toMSecsSinceEpoch() + m_receivedAt.elapsed()) * 1000; };
    callTimedate(QStringLiteral("SetTime"), {qint64(usecNow()), false, false}, [this, toggleNtp](const QDBusMessage &reply) {
        if (reply.type() == QDBusMessage::ReplyMessage) {
            const QDateTime set = m_networkTime.addMSecs(m_receivedAt.elapsed());
            Q_EMIT timeSet(set);
            if (toggleNtp) {
                // Back on, so timesyncd corrects the network time once there is data.
                callTimedate(QStringLiteral("SetNTP"), {true, false}, [this](const QDBusMessage &) {
                    finish(QStringLiteral("set"));
                });
                return;
            }
            finish(QStringLiteral("set"));
            return;
        }
        if (reply.errorName() == kErrAutoSync && !toggleNtp) {
            // timedated refuses SetTime while NTP is on (and not synchronized: no network).
            callTimedate(QStringLiteral("SetNTP"), {false, false}, [this](const QDBusMessage &r) {
                if (r.type() != QDBusMessage::ReplyMessage) {
                    finish(QStringLiteral("denied"));
                    return;
                }
                setTime(true);
            });
            return;
        }
        const bool denied = reply.errorName().contains(QLatin1String("AccessDenied"))
            || reply.errorName().contains(QLatin1String("InteractiveAuthorizationRequired"))
            || reply.errorName().contains(QLatin1String("NotAuthorized"));
        if (!denied || !m_deniedLogged)
            qWarning().noquote() << "services: could not set the clock from the network time:" << reply.errorName()
                                 << (denied ? "(polkit: allow org.freedesktop.timedate1.set-time and set-ntp)" : "");
        m_deniedLogged = m_deniedLogged || denied;
        if (toggleNtp)
            callTimedate(QStringLiteral("SetNTP"), {true, false}, [](const QDBusMessage &) {});
        finish(denied ? QStringLiteral("denied") : QStringLiteral("error"));
    });
}
