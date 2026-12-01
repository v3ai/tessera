// SPDX-License-Identifier: GPL-3.0-or-later
#include "mmtelephony.h"

#include "dbussignal.h"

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
constexpr uint kLockSimPuk = 4;   // 3 is SIM_PIN2: not a prompt the user can answer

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
    case 3: return QStringLiteral("ringing");
    case 6: return QStringLiteral("waiting");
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
        qDBusRegisterMetaType<QList<QDBusObjectPath>>();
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
        const QString objMgr = QStringLiteral("org.freedesktop.DBus.ObjectManager");
        DBusSignal::connect(m_bus, svc, QString(), kIProps, QStringLiteral("PropertiesChanged"),
                            this, SLOT(onPropertiesChanged(QDBusMessage)));
        DBusSignal::connect(m_bus, svc, kRoot, objMgr, QStringLiteral("InterfacesAdded"), this, SLOT(onInterfacesAdded(QDBusMessage)));
        DBusSignal::connect(m_bus, svc, kRoot, objMgr, QStringLiteral("InterfacesRemoved"), this, SLOT(onInterfacesRemoved(QDBusMessage)));
        // The ObjectManager only exports modems; calls and messages are announced on the modem.
        DBusSignal::connect(m_bus, svc, QString(), kIVoice, QStringLiteral("CallAdded"), this, SLOT(onCallAdded(QDBusMessage)));
        DBusSignal::connect(m_bus, svc, QString(), kIVoice, QStringLiteral("CallDeleted"), this, SLOT(onCallDeleted(QDBusMessage)));
        DBusSignal::connect(m_bus, svc, QString(), kIMessaging, QStringLiteral("Added"), this, SLOT(onSmsAdded(QDBusMessage)));
        DBusSignal::connect(m_bus, svc, QString(), kIMessaging, QStringLiteral("Deleted"), this, SLOT(onSmsDeleted(QDBusMessage)));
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
        if (m_modem.isEmpty())
            m_modem = pickModem();
        syncModem();
    });
}

// Read what is already there (calls, stored messages, SIM) once the modem is known,
// then publish. Everything found here is "old": no fresh flag, no ring.
void MmTelephony::syncModem()
{
    if (m_modem.isEmpty()) {
        m_loaded = true;
        publishStatus();
        return;
    }
    ++m_pending;
    auto finish = [this] {
        if (--m_pending == 0) {
            m_loaded = true;
            publishStatus();
        }
    };
    fetchSim();
    const MmIfaceMap ifaces = m_objects.value(m_modem);
    auto list = [this, finish](const QString &iface, const QString &method, const QString &objIface) {
        ++m_pending;
        asyncCall(m_modem, iface, method, {}, [this, finish, objIface](const QDBusMessage &r) {
            if (r.type() != QDBusMessage::ErrorMessage) {
                const QList<QDBusObjectPath> paths =
                    qdbus_cast<QList<QDBusObjectPath>>(r.arguments().value(0).value<QDBusArgument>());
                for (const QDBusObjectPath &p : paths) {
                    ++m_pending;
                    fetchObject(p.path(), objIface, finish);
                }
            } else {
                qWarning().noquote() << "telephony: listing" << objIface << "failed:" << r.errorMessage();
            }
            finish();
        });
    };
    if (ifaces.contains(kIVoice))
        list(kIVoice, QStringLiteral("ListCalls"), kICall);
    if (ifaces.contains(kIMessaging))
        list(kIMessaging, QStringLiteral("List"), kISms);
    finish();
}

void MmTelephony::fetchObject(const QString &path, const QString &iface, std::function<void()> done)
{
    asyncCall(path, kIProps, QStringLiteral("GetAll"), {iface}, [this, path, iface, done](const QDBusMessage &r) {
        if (r.type() != QDBusMessage::ErrorMessage) {
            const QVariantMap props = qdbus_cast<QVariantMap>(r.arguments().value(0).value<QDBusArgument>());
            merge(path, iface, props);
        } else {
            qWarning().noquote() << "telephony: reading" << path << "failed:" << r.errorMessage();
        }
        if (done)
            done();
    });
}

void MmTelephony::fetchSim()
{
    const QString simPath = m_objects.value(m_modem).value(kIModem).value(QStringLiteral("Sim"))
                                .value<QDBusObjectPath>().path();
    if (simPath.isEmpty() || simPath == QLatin1String("/")) {
        m_simFetched.clear();
        return;
    }
    if (simPath == m_simFetched)
        return;
    m_simFetched = simPath;
    fetchObject(simPath, kISim, [this] { if (m_loaded) publishStatus(); });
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
    m_knownSms.clear();
    m_sendingSms.clear();
    m_failedSms.clear();
    m_simFetched.clear();
    m_modem.clear();
    m_pending = 0;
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
    if (iface == kIModem && path == m_modem && props.contains(QStringLiteral("Sim")))
        fetchSim();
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
    if (m_modem.isEmpty()) {
        m_modem = pickModem();
        if (!m_modem.isEmpty()) {
            m_loaded = false;
            syncModem();
            return;
        }
    }
    publishStatus();
}

void MmTelephony::onInterfacesRemoved(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2)
        return;
    const QString path = a.at(0).value<QDBusObjectPath>().path();
    const QStringList gone = a.at(1).toStringList();
    for (const QString &i : gone) {
        if (i == kICall)
            removeCall(path);
        else if (i == kISms)
            removeSms(path);
        else if (m_objects.contains(path))
            m_objects[path].remove(i);
    }
    if (m_objects.contains(path) && m_objects[path].isEmpty())
        m_objects.remove(path);
    if (path == m_modem && !m_objects.contains(path)) {
        m_modem = pickModem();
        publishStatus();
    }
}

void MmTelephony::onCallAdded(const QDBusMessage &msg)
{
    if (msg.path() != m_modem)
        return;
    fetchObject(msg.arguments().value(0).value<QDBusObjectPath>().path(), kICall);
}

void MmTelephony::onCallDeleted(const QDBusMessage &msg)
{
    if (msg.path() != m_modem)
        return;
    removeCall(msg.arguments().value(0).value<QDBusObjectPath>().path());
}

void MmTelephony::onSmsAdded(const QDBusMessage &msg)
{
    if (msg.path() != m_modem)
        return;
    const QString path = msg.arguments().value(0).value<QDBusObjectPath>().path();
    // ModemManager replays every SMS kept in modem/SIM storage while the modem is
    // being enabled (state < ENABLED). Those are old messages, not new arrivals.
    // Judge by the state at announcement time: the async property read below may
    // complete after the modem reached ENABLED.
    const int state = m_objects.value(m_modem).value(kIModem).value(QStringLiteral("State"), 0).toInt();
    if (state < 6)
        m_knownSms.insert(path);
    fetchObject(path, kISms);
}

void MmTelephony::onSmsDeleted(const QDBusMessage &msg)
{
    if (msg.path() != m_modem)
        return;
    removeSms(msg.arguments().value(0).value<QDBusObjectPath>().path());
}

void MmTelephony::removeCall(const QString &path)
{
    const auto it = m_objects.find(path);
    if (it == m_objects.end() || !it->contains(kICall))
        return;
    if (!m_endedCalls.contains(path))
        Q_EMIT callEnded(path);
    m_endedCalls.remove(path);
    m_objects.erase(it);
}

void MmTelephony::removeSms(const QString &path)
{
    const bool known = m_knownSms.remove(path) || m_objects.value(path).contains(kISms);
    m_sendingSms.remove(path);
    m_failedSms.remove(path);
    m_objects.remove(path);
    if (known)
        Q_EMIT smsDeleted(path);
}

// ---------------------------------------------------------------------- state

QString MmTelephony::technologyFor(uint m)
{
    // MMModemAccessTechnology bits: GSM 1<<1, GSM_COMPACT 2, GPRS 3, EDGE 4, UMTS 5,
    // HSDPA 6, HSUPA 7, HSPA 8, HSPA_PLUS 9, 1XRTT 10, EVDO0/A/B 11..13, LTE 14,
    // 5GNR 15, LTE_CAT_M 16, LTE_NB_IOT 17.
    auto any = [m](std::initializer_list<int> bits) {
        for (int b : bits)
            if (m & (1u << b))
                return true;
        return false;
    };
    if (any({15})) return QStringLiteral("5G");
    if (any({14, 16, 17})) return QStringLiteral("LTE");
    if (any({9})) return QStringLiteral("H+");
    if (any({5, 6, 7, 8, 11, 12, 13})) return QStringLiteral("3G");
    if (any({4})) return QStringLiteral("E");
    if (any({3})) return QStringLiteral("G");
    if (any({1, 2, 10})) return QStringLiteral("2G");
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
        // Other locks (PIN2, PUK2, PH-*) are not something the user can answer here.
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
    const uint state = p.value(QStringLiteral("State")).toUInt(); // 1 stored, 3 received, 4 sending, 5 sent
    const uint pdu = p.value(QStringLiteral("PduType")).toUInt(); // 1 deliver, 2 submit
    const bool submit = pdu != 1 && !(pdu == 0 && state == 3);
    SmsInfo s;
    s.id = path;
    s.number = p.value(QStringLiteral("Number")).toString();
    s.text = p.value(QStringLiteral("Text")).toString();
    s.incoming = !submit;
    if (m_failedSms.contains(path) && state != 5) {
        s.state = QStringLiteral("failed");
        s.incoming = false;
    } else {
        switch (state) {
        case 3: s.state = QStringLiteral("received"); s.incoming = true; break;
        case 4: s.state = QStringLiteral("sending"); s.incoming = false; break;
        case 5: s.state = QStringLiteral("sent"); s.incoming = false; break;
        case 0:
        case 1:
            if (submit) {
                // Created but not (yet) sent: ours while Send runs; otherwise an unsent
                // draft that is not shown.
                if (!m_sendingSms.contains(path))
                    return;
                s.state = QStringLiteral("sending");
                s.incoming = false;
            } else if (state == 1) {
                s.state = QStringLiteral("received");
                s.incoming = true;
            } else {
                return;
            }
            break;
        default: return; // still receiving
        }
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
    asyncCall(callId, kICall, QStringLiteral("Accept"), {}, [this, callId](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "telephony: Accept failed:" << r.errorMessage();
            Q_EMIT callActionFailed(QStringLiteral("accept"), callId);
        }
    });
}

void MmTelephony::acceptWaiting(const QString &callId, bool endActive)
{
    const QString voice = voicePath();
    if (voice.isEmpty()) {
        Q_EMIT callActionFailed(QStringLiteral("accept"), callId);
        return;
    }
    asyncCall(voice, kIVoice, endActive ? QStringLiteral("HangupAndAccept") : QStringLiteral("HoldAndAccept"), {},
              [this, callId](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "telephony: accepting the waiting call failed:" << r.errorMessage();
            Q_EMIT callActionFailed(QStringLiteral("accept"), callId);
        }
    });
}

void MmTelephony::hangup(const QString &callId)
{
    asyncCall(callId, kICall, QStringLiteral("Hangup"), {});
}

bool MmTelephony::hold(const QString &callId, bool on)
{
    const QString voice = voicePath();
    if (voice.isEmpty())
        return false;
    // ModemManager has no hold for one call. HoldAndAccept swaps the active call with a
    // held one (on), or resumes the held call when nothing is active (off).
    bool active = false, held = false;
    for (auto it = m_objects.begin(); it != m_objects.end(); ++it) {
        if (!it.value().contains(kICall) || m_endedCalls.contains(it.key()))
            continue;
        const QString st = callState(it.value().value(kICall).value(QStringLiteral("State")).toUInt());
        active |= st == QLatin1String("active");
        held |= st == QLatin1String("held");
    }
    if (!held || (on && !active) || (!on && active))
        return false;
    asyncCall(voice, kIVoice, QStringLiteral("HoldAndAccept"), {}, [this, callId](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage)
            Q_EMIT callActionFailed(QStringLiteral("hold"), callId);
    });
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
        const QString path = r.arguments().value(0).value<QDBusObjectPath>().path();
        m_sendingSms.insert(path);
        fetchObject(path, kISms, [this, path] {
            asyncCall(path, kISms, QStringLiteral("Send"), {}, [this, path](const QDBusMessage &sr) {
                m_sendingSms.remove(path);
                if (sr.type() == QDBusMessage::ErrorMessage) {
                    qWarning().noquote() << "telephony: Sms.Send failed:" << sr.errorMessage();
                    m_failedSms.insert(path);
                    publishSms(path);
                } else {
                    fetchObject(path, kISms); // the state is SENT by now
                }
            });
        });
    });
}

void MmTelephony::deleteSms(const QString &id)
{
    if (m_modem.isEmpty())
        return;
    m_knownSms.remove(id);
    m_failedSms.remove(id);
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
