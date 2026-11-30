// SPDX-License-Identifier: GPL-3.0-or-later
#include "mmtelephony.h"

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMetaType>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QDebug>

#include <functional>

namespace {
const QString kRoot = QStringLiteral("/org/freedesktop/ModemManager1");
const QString kIModem = QStringLiteral("org.freedesktop.ModemManager1.Modem");
const QString kI3gpp = QStringLiteral("org.freedesktop.ModemManager1.Modem.Modem3gpp");
const QString kIVoice = QStringLiteral("org.freedesktop.ModemManager1.Modem.Voice");
const QString kIMessaging = QStringLiteral("org.freedesktop.ModemManager1.Modem.Messaging");
const QString kISim = QStringLiteral("org.freedesktop.ModemManager1.Sim");
const QString kICall = QStringLiteral("org.freedesktop.ModemManager1.Call");
const QString kISms = QStringLiteral("org.freedesktop.ModemManager1.Sms");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");

// MMModemLock
constexpr uint kLockSimPin = 2;
constexpr uint kLockSimPuk = 3;

qreal parseQuality(const QVariant &v)
{
    if (!v.canConvert<QDBusArgument>())
        return 0;
    const QDBusArgument a = v.value<QDBusArgument>();
    uint q = 0;
    bool recent = false;
    a.beginStructure();
    a >> q >> recent;
    a.endStructure();
    return qBound<qreal>(0, q / 100.0, 1);
}

QMap<uint, uint> parseRetries(const QVariant &v)
{
    QMap<uint, uint> m;
    if (v.canConvert<QDBusArgument>())
        m = qdbus_cast<QMap<uint, uint>>(v.value<QDBusArgument>());
    return m;
}

QString callState(uint s)
{
    switch (s) {
    case 1: case 2: return QStringLiteral("dialing");
    case 3: case 6: return QStringLiteral("ringing");
    case 4: return QStringLiteral("active");
    case 5: return QStringLiteral("held");
    case 7: return QStringLiteral("ended");
    default: return QString();
    }
}
} // namespace

MmTelephony::MmTelephony(const QString &busAddress, QObject *parent)
    : TelephonyBackend(parent)
    , m_connName(QStringLiteral("tessera-mm-%1").arg(quintptr(this)))
    , m_bus(m_connName)
{
    static bool registered = [] {
        qDBusRegisterMetaType<MmIfaceMap>();
        qDBusRegisterMetaType<MmObjectMap>();
        qDBusRegisterMetaType<QMap<uint, uint>>();
        return true;
    }();
    Q_UNUSED(registered);
    const QString address = busAddress.isEmpty() ? qEnvironmentVariable("TESSERA_MM_BUS") : busAddress;
    m_bus = address.isEmpty() ? QDBusConnection::systemBus()
                              : QDBusConnection::connectToBus(address, m_connName);
    m_private = !address.isEmpty();
}

MmTelephony::~MmTelephony()
{
    if (m_private) {
        delete m_watcher;
        m_watcher = nullptr;
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_connName);
    }
}

void MmTelephony::start()
{
    if (!m_bus.isConnected()) {
        qInfo().noquote() << "telephony: no D-Bus connection; telephony unavailable";
        Q_EMIT statusChanged(m_status);
        return;
    }
    m_watcher = new QDBusServiceWatcher(QString::fromLatin1(kService), m_bus,
                                        QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &MmTelephony::load);
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &MmTelephony::unload);
    Q_EMIT statusChanged(m_status);
    if (m_bus.interface() && m_bus.interface()->isServiceRegistered(QString::fromLatin1(kService)))
        load();
}

// ----------------------------------------------------------------- discovery

void MmTelephony::load()
{
    if (!m_subscribed) {
        const QString svc = QString::fromLatin1(kService);
        m_bus.connect(svc, QString(), kIProps, QStringLiteral("PropertiesChanged"),
                      this, SLOT(onPropertiesChanged(QDBusMessage)));
        m_bus.connect(svc, kRoot, QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                      QStringLiteral("InterfacesAdded"), this, SLOT(onInterfacesAdded(QDBusMessage)));
        m_bus.connect(svc, kRoot, QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                      QStringLiteral("InterfacesRemoved"), this, SLOT(onInterfacesRemoved(QDBusMessage)));
        m_subscribed = true;
    }
    m_loaded = false;
    asyncCall(kRoot, QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("GetManagedObjects"), {},
              [this](const QDBusMessage &reply) {
        if (reply.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "telephony: GetManagedObjects failed:" << reply.errorMessage();
            return;
        }
        const MmObjectMap objs = qdbus_cast<MmObjectMap>(reply.arguments().value(0).value<QDBusArgument>());
        for (auto it = objs.begin(); it != objs.end(); ++it)
            ingest(it.key().path(), it.value());
        m_loaded = true;
        publishStatus();
    });
}

void MmTelephony::unload()
{
    const QStringList paths = m_objects.keys();
    for (const QString &p : paths) {
        const MmIfaceMap &m = m_objects[p];
        if (m.contains(kICall) && !m_endedCalls.contains(p))
            Q_EMIT callEnded(p);
    }
    m_objects.clear();
    m_endedCalls.clear();
    m_modem.clear();
    m_loaded = false;
    publishStatus();
}

QString MmTelephony::pickModem() const
{
    QStringList modems;
    for (auto it = m_objects.begin(); it != m_objects.end(); ++it)
        if (it.value().contains(kIModem))
            modems << it.key();
    modems.sort();
    return modems.value(0);
}

QString MmTelephony::voicePath() const
{
    return m_objects.value(m_modem).contains(kIVoice) ? m_modem : QString();
}

void MmTelephony::ingest(const QString &path, const MmIfaceMap &ifaces)
{
    for (auto it = ifaces.begin(); it != ifaces.end(); ++it)
        merge(path, it.key(), it.value());
}

void MmTelephony::merge(const QString &path, const QString &iface, const QVariantMap &props)
{
    QVariantMap &cur = m_objects[path][iface];
    for (auto it = props.begin(); it != props.end(); ++it)
        cur.insert(it.key(), it.value());
    if (iface == kIModem && m_modem.isEmpty())
        m_modem = pickModem();
    refreshAfterMerge(path, iface);
}

void MmTelephony::refreshAfterMerge(const QString &path, const QString &iface)
{
    if (!m_loaded && iface != kICall && iface != kISms)
        return; // initial dump: publish once at the end
    if (iface == kICall)
        publishCall(path);
    else if (iface == kISms)
        publishSms(path);
    else if (path == m_modem || iface == kISim)
        publishStatus();
}

void MmTelephony::onPropertiesChanged(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2)
        return;
    const QString iface = a.at(0).toString();
    const QVariantMap changed = qdbus_cast<QVariantMap>(a.at(1).value<QDBusArgument>());
    const QString path = msg.path();
    if (!m_objects.contains(path))
        return; // not announced through InterfacesAdded (yet)
    merge(path, iface, changed);
}

void MmTelephony::onInterfacesAdded(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2)
        return;
    const QString path = a.at(0).value<QDBusObjectPath>().path();
    ingest(path, qdbus_cast<MmIfaceMap>(a.at(1).value<QDBusArgument>()));
    // A modem that appeared after startup (hot-plug, MM restart).
    if (m_modem.isEmpty())
        m_modem = pickModem();
    publishStatus();
}

void MmTelephony::onInterfacesRemoved(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2)
        return;
    const QString path = a.at(0).value<QDBusObjectPath>().path();
    const QStringList gone = a.at(1).toStringList();
    MmIfaceMap &m = m_objects[path];
    for (const QString &i : gone) {
        if (i == kICall && !m_endedCalls.contains(path))
            Q_EMIT callEnded(path);
        if (i == kISms) {
            m_knownSms.remove(path);
            Q_EMIT smsDeleted(path);
        }
        m.remove(i);
    }
    if (m.isEmpty())
        m_objects.remove(path);
    m_endedCalls.remove(path);
    if (path == m_modem) {
        m_modem = pickModem();
        publishStatus();
    }
}

// ---------------------------------------------------------------------- state

QString MmTelephony::technologyFor(uint m)
{
    if (m & (1u << 15)) return QStringLiteral("5G");
    if (m & (1u << 14)) return QStringLiteral("LTE");
    if (m & ((1u << 4) | (1u << 5) | (1u << 6) | (1u << 7) | (1u << 8) | (1u << 10) | (1u << 11) | (1u << 12)))
        return QStringLiteral("3G");
    if (m & (1u << 3)) return QStringLiteral("E");
    if (m & ((1u << 1) | (1u << 2) | (1u << 9))) return QStringLiteral("2G");
    return QString();
}

void MmTelephony::publishStatus()
{
    ModemStatus s;
    if (!m_modem.isEmpty() && m_objects.contains(m_modem)) {
        const MmIfaceMap &o = m_objects[m_modem];
        const QVariantMap modem = o.value(kIModem);
        s.available = true;
        const QString simPath = modem.value(QStringLiteral("Sim")).value<QDBusObjectPath>().path();
        const int state = modem.value(QStringLiteral("State"), 0).toInt();
        const uint failed = modem.value(QStringLiteral("StateFailedReason"), 0).toUInt();
        s.simPresent = !simPath.isEmpty() && simPath != QLatin1String("/");
        if (state == -1 && failed == 2) // sim-missing
            s.simPresent = false;

        const uint req = modem.value(QStringLiteral("UnlockRequired"), 1).toUInt();
        const QMap<uint, uint> retries = parseRetries(modem.value(QStringLiteral("UnlockRetries")));
        s.pinRetries = retries.contains(kLockSimPin) ? int(retries.value(kLockSimPin)) : -1;
        s.pukRetries = retries.contains(kLockSimPuk) ? int(retries.value(kLockSimPuk)) : -1;
        if (req == kLockSimPin)
            s.lock = QStringLiteral("pin");
        else if (req == kLockSimPuk)
            s.lock = s.pukRetries == 0 ? QStringLiteral("blocked") : QStringLiteral("puk");

        s.signal = parseQuality(modem.value(QStringLiteral("SignalQuality")));
        const QVariantMap g3 = o.value(kI3gpp);
        s.operatorName = g3.value(QStringLiteral("OperatorName")).toString();
        if (s.operatorName.isEmpty() && m_objects.contains(simPath))
            s.operatorName = m_objects[simPath].value(kISim).value(QStringLiteral("OperatorName")).toString();
        if (state >= 7) // searching / registered / connected
            s.technology = technologyFor(modem.value(QStringLiteral("AccessTechnologies")).toUInt());
        const uint reg = g3.value(QStringLiteral("RegistrationState"), 0).toUInt();
        s.roaming = reg == 5 || reg == 7 || reg == 10;
    }
    m_status = s;
    Q_EMIT statusChanged(s);
}

void MmTelephony::publishCall(const QString &path)
{
    if (m_endedCalls.contains(path))
        return;
    const QVariantMap p = m_objects.value(path).value(kICall);
    const QString st = callState(p.value(QStringLiteral("State")).toUInt());
    if (st.isEmpty())
        return; // unknown yet
    CallInfo c;
    c.id = path;
    c.number = p.value(QStringLiteral("Number")).toString();
    c.state = st;
    c.direction = p.value(QStringLiteral("Direction")).toUInt() == 1 ? QStringLiteral("incoming")
                                                                       : QStringLiteral("outgoing");
    c.startedAt = QDateTime::currentDateTime();
    if (st == QLatin1String("ended")) {
        m_endedCalls.insert(path);
        Q_EMIT callEnded(path);
        // Terminated calls linger on the bus until deleted.
        if (!voicePath().isEmpty())
            asyncCall(voicePath(), kIVoice, QStringLiteral("DeleteCall"), {QVariant::fromValue(QDBusObjectPath(path))});
        return;
    }
    Q_EMIT callChanged(c);
}

void MmTelephony::publishSms(const QString &path)
{
    const QVariantMap p = m_objects.value(path).value(kISms);
    const uint state = p.value(QStringLiteral("State")).toUInt();
    const uint pdu = p.value(QStringLiteral("PduType")).toUInt(); // 1 deliver, 2 submit
    SmsInfo s;
    s.id = path;
    s.number = p.value(QStringLiteral("Number")).toString();
    s.text = p.value(QStringLiteral("Text")).toString();
    s.incoming = pdu == 1 || (pdu == 0 && state == 3);
    switch (state) {
    case 3: s.state = QStringLiteral("received"); s.incoming = true; break;
    case 4: s.state = QStringLiteral("sending"); s.incoming = false; break;
    case 5: s.state = QStringLiteral("sent"); s.incoming = false; break;
    case 1:
        if (pdu != 1 && pdu != 0) { s.state = QStringLiteral("sent"); s.incoming = false; break; }
        s.state = QStringLiteral("received");
        s.incoming = true;
        break;
    default: return; // unknown / still receiving / draft
    }
    if (s.number.isEmpty() && s.text.isEmpty())
        return;
    const QString ts = p.value(QStringLiteral("Timestamp")).toString();
    s.time = QDateTime::fromString(ts, Qt::ISODate);
    if (!s.time.isValid())
        s.time = QDateTime::currentDateTime();
    s.fresh = s.incoming && m_loaded && !m_knownSms.contains(path);
    m_knownSms.insert(path);
    Q_EMIT smsChanged(s);
}

// -------------------------------------------------------------------- actions

void MmTelephony::asyncCall(const QString &path, const QString &iface, const QString &method,
                            const QVariantList &args, std::function<void(const QDBusMessage &)> done)
{
    QDBusMessage m = QDBusMessage::createMethodCall(QString::fromLatin1(kService), path, iface, method);
    m.setArguments(args);
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [w, done, method](QDBusPendingCallWatcher *) {
        const QDBusMessage r = w->reply();
        w->deleteLater();
        if (r.type() == QDBusMessage::ErrorMessage && !done)
            qWarning().noquote() << "telephony:" << method << "failed:" << r.errorName() << r.errorMessage();
        if (done)
            done(r);
    });
}

void MmTelephony::dial(const QString &number)
{
    const QString voice = voicePath();
    if (voice.isEmpty()) {
        qWarning().noquote() << "telephony: dial: no modem with voice support";
        return;
    }
    asyncCall(voice, kIVoice, QStringLiteral("CreateCall"), {QVariant(QVariantMap{{QStringLiteral("number"), number}})},
              [this](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "telephony: CreateCall failed:" << r.errorMessage();
            return;
        }
        const QString call = r.arguments().value(0).value<QDBusObjectPath>().path();
        asyncCall(call, kICall, QStringLiteral("Start"), {});
    });
}

void MmTelephony::accept(const QString &callId)
{
    asyncCall(callId, kICall, QStringLiteral("Accept"), {});
}

void MmTelephony::hangup(const QString &callId)
{
    asyncCall(callId, kICall, QStringLiteral("Hangup"), {});
}

bool MmTelephony::hold(const QString &callId, bool on)
{
    Q_UNUSED(callId);
    const QString voice = voicePath();
    if (voice.isEmpty())
        return false;
    // HoldAndAccept parks the active call and activates the waiting/held one.
    bool waiting = false, held = false;
    for (auto it = m_objects.begin(); it != m_objects.end(); ++it) {
        if (!it.value().contains(kICall) || m_endedCalls.contains(it.key()))
            continue;
        const QString st = callState(it.value().value(kICall).value(QStringLiteral("State")).toUInt());
        waiting |= st == QLatin1String("ringing");
        held |= st == QLatin1String("held");
    }
    if (on ? !waiting : !held)
        return false;
    asyncCall(voice, kIVoice, QStringLiteral("HoldAndAccept"), {});
    return true;
}

void MmTelephony::sendDtmf(const QString &callId, const QString &tones)
{
    asyncCall(callId, kICall, QStringLiteral("SendDtmf"), {tones});
}

void MmTelephony::sendSms(const QString &number, const QString &text)
{
    if (m_modem.isEmpty() || !m_objects.value(m_modem).contains(kIMessaging)) {
        qWarning().noquote() << "telephony: sendSms: no modem with messaging";
        return;
    }
    asyncCall(m_modem, kIMessaging, QStringLiteral("Create"),
              {QVariant(QVariantMap{{QStringLiteral("number"), number}, {QStringLiteral("text"), text}})},
              [this](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "telephony: Messaging.Create failed:" << r.errorMessage();
            return;
        }
        asyncCall(r.arguments().value(0).value<QDBusObjectPath>().path(), kISms, QStringLiteral("Send"), {});
    });
}

void MmTelephony::deleteSms(const QString &id)
{
    if (m_modem.isEmpty())
        return;
    m_knownSms.remove(id);
    asyncCall(m_modem, kIMessaging, QStringLiteral("Delete"), {QVariant::fromValue(QDBusObjectPath(id))});
}

void MmTelephony::unlock(quint64 request, bool puk, const QString &code, const QString &newPin)
{
    const QString simPath = m_objects.value(m_modem).value(kIModem).value(QStringLiteral("Sim"))
                                .value<QDBusObjectPath>().path();
    if (m_modem.isEmpty() || simPath.isEmpty() || simPath == QLatin1String("/")) {
        QMetaObject::invokeMethod(this, [this, request] {
            Q_EMIT unlockFinished(request, false, m_status.lock, -1);
        }, Qt::QueuedConnection);
        return;
    }
    const QVariantList args = puk ? QVariantList{code, newPin} : QVariantList{code};
    asyncCall(simPath, kISim, puk ? QStringLiteral("SendPuk") : QStringLiteral("SendPin"), args,
              [this, request](const QDBusMessage &r) {
        if (r.type() != QDBusMessage::ErrorMessage) {
            // Unlocked. The modem state follows through PropertiesChanged.
            Q_EMIT unlockFinished(request, true, QStringLiteral("none"), -1);
            return;
        }
        // Wrong code: read back what is left (the modem decrements before answering).
        asyncCall(m_modem, kIProps, QStringLiteral("GetAll"), {kIModem},
                  [this, request](const QDBusMessage &p) {
            if (p.type() != QDBusMessage::ErrorMessage) {
                const QVariantMap props = qdbus_cast<QVariantMap>(p.arguments().value(0).value<QDBusArgument>());
                merge(m_modem, kIModem, props);
            }
            publishStatus();
            const QString lock = m_status.lock;
            const int retries = lock == QLatin1String("pin") ? m_status.pinRetries
                              : lock == QLatin1String("puk") ? m_status.pukRetries : -1;
            Q_EMIT unlockFinished(request, false, lock, retries);
        });
    });
}
