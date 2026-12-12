// SPDX-License-Identifier: GPL-3.0-or-later
#include "mobileservice.h"

#include "common.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QTimer>

#ifdef SETTINGS_HAVE_NETWORKMANAGERQT
#include <NetworkManagerQt/ActiveConnection>
#include <NetworkManagerQt/Connection>
#include <NetworkManagerQt/ConnectionSettings>
#include <NetworkManagerQt/Manager>
#include <NetworkManagerQt/Settings>
#endif

using namespace settingsapp;

namespace {

// ---------------------------------------------------------------- mock

class MockModem : public ModemBackend
{
public:
    MockModem()
    {
        m_info.present = true;
        m_info.simPresent = true;
        m_info.signal = 75;
        m_info.operatorName = QStringLiteral("Vera Mobile");
        m_info.imei = QStringLiteral("356938035643809");
        m_info.number = QStringLiteral("+31 6 1234 5678");
        m_info.pinAttemptsLeft = 3;
        m_info.pukAttemptsLeft = 10;
        m_info.simSlots = {{true, SimSlot::Physical, QStringLiteral("8931000000000000003")}, {true, SimSlot::Esim, QString()}};
        m_info.primarySlot = 1;
    }
    void setPrimarySlot(int slot) override
    {
        m_info.primarySlot = slot;
        Q_EMIT changed();
    }
    bool radioEnabled() const override { return m_radio; }
    void setRadioEnabled(bool on) override
    {
        if (m_radio == on)
            return;
        m_radio = on;
        Q_EMIT changed();
    }
    ModemInfo info() const override { return m_info; }
    bool dataEnabled() const override { return m_data; }
    void setDataEnabled(bool on) override
    {
        m_data = on;
        Q_EMIT changed();
    }
    void setPinLock(const QString &pin, bool enabled) override { finish(QStringLiteral("lock"), pin, [this, enabled] { m_info.pinLockEnabled = enabled; }); }
    void changePin(const QString &oldPin, const QString &newPin) override
    {
        finish(QStringLiteral("change"), oldPin, [this, newPin] { m_pin = newPin; });
    }
    void unlock(const QString &pin) override { finish(QStringLiteral("unlock"), pin, [this] { m_info.simLocked = false; }); }

private:
    template<typename F>
    void finish(const QString &op, const QString &pin, F apply)
    {
        QTimer::singleShot(200, this, [this, op, pin, apply] {
            static const QString kPuk = QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.SimPuk");
            static const QString kBad = QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.IncorrectPassword");
            if (m_info.simBlocked) {
                Q_EMIT operationFinished(op, false, simErrorText(kPuk));
                return;
            }
            if (pin != m_pin) {
                m_info.pinAttemptsLeft = qMax(0, m_info.pinAttemptsLeft - 1);
                m_info.simBlocked = m_info.pinAttemptsLeft == 0;
                Q_EMIT changed();
                Q_EMIT operationFinished(op, false, simErrorText(m_info.simBlocked ? kPuk : kBad));
                return;
            }
            m_info.pinAttemptsLeft = 3;
            apply();
            Q_EMIT changed();
            Q_EMIT operationFinished(op, true, QString());
        });
    }
    ModemInfo m_info;
    QString m_pin = QStringLiteral("1234");
    bool m_data = true;
    bool m_radio = true;   // never touched by setDataEnabled
};

// ---------------------------------------------------------------- ModemManager + NetworkManager over D-Bus

const QString kMM = QStringLiteral("org.freedesktop.ModemManager1");
const QString kModemIf = QStringLiteral("org.freedesktop.ModemManager1.Modem");
const QString kGppIf = QStringLiteral("org.freedesktop.ModemManager1.Modem.Modem3gpp");
const QString kSimIf = QStringLiteral("org.freedesktop.ModemManager1.Sim");
const QString kNM = QStringLiteral("org.freedesktop.NetworkManager");
const QString kPropsIf = QStringLiteral("org.freedesktop.DBus.Properties");

class MmModem : public ModemBackend
{
    Q_OBJECT
public:
    MmModem()
    {
        qDBusRegisterMetaType<QMap<QString, QVariantMap>>();
        qDBusRegisterMetaType<QMap<QDBusObjectPath, QMap<QString, QVariantMap>>>();
        m_timer.setSingleShot(true);
        m_timer.setInterval(200);
        connect(&m_timer, &QTimer::timeout, this, [this] { refresh(); });
        QDBusConnection sys = QDBusConnection::systemBus();
        if (!sys.isConnected())
            return;
        sys.connect(kMM, QString(), QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("InterfacesAdded"), this, SLOT(schedule()));
        sys.connect(kMM, QString(), QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("InterfacesRemoved"), this, SLOT(schedule()));
        sys.connect(kMM, QString(), kPropsIf, QStringLiteral("PropertiesChanged"), this, SLOT(schedule()));
        sys.connect(kNM, QStringLiteral("/org/freedesktop/NetworkManager"), kPropsIf, QStringLiteral("PropertiesChanged"), this, SLOT(schedule()));
        refresh();
    }
    ModemInfo info() const override { return m_info; }
    bool dataEnabled() const override { return m_data; }
    bool radioEnabled() const override { return m_radioOn; }
    void setRadioEnabled(bool on) override
    {
        if (m_modemPath.isEmpty())
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kMM, m_modemPath, kModemIf, QStringLiteral("SetPowerState"));
        m << uint(on ? 3 : 2);                           // MM_MODEM_POWER_STATE_ON / _LOW
        m.setInteractiveAuthorizationAllowed(true);
        QDBusConnection::systemBus().asyncCall(m);
        m_radioOn = on;
        Q_EMIT changed();
    }
    // Same semantics as the shell's cellular-data toggle (NmNetworkBackend::setCellularData): flip autoconnect
    // on the Gsm connections and drop the active one. NetworkManager's WwanEnabled is the modem radio:
    // switching that off would stop calls and SMS, so it is never written from here.
    void setDataEnabled(bool on) override
    {
#ifdef SETTINGS_HAVE_NETWORKMANAGERQT
        using namespace NetworkManager;
        const Connection::List conns = listConnections();
        for (const Connection::Ptr &c : conns) {
            ConnectionSettings::Ptr cs = c->settings();
            if (cs->connectionType() != ConnectionSettings::Gsm)
                continue;
            if (cs->autoconnect() != on) {
                cs->setAutoconnect(on);
                c->update(cs->toMap());
            }
        }
        if (!on) {
            const ActiveConnection::List actives = activeConnections();
            for (const ActiveConnection::Ptr &ac : actives)
                if (ac->type() == ConnectionSettings::Gsm)
                    deactivateConnection(ac->path());
        }
        m_data = on;
        Q_EMIT changed();
        schedule();
#else
        Q_UNUSED(on)
#endif
    }
    void setPinLock(const QString &pin, bool enabled) override
    {
        simCall(QStringLiteral("lock"), QStringLiteral("EnablePin"), {pin, enabled});
    }
    void changePin(const QString &oldPin, const QString &newPin) override
    {
        simCall(QStringLiteral("change"), QStringLiteral("ChangePin"), {oldPin, newPin});
    }
    void unlock(const QString &pin) override { simCall(QStringLiteral("unlock"), QStringLiteral("SendPin"), {pin}); }
    void setPrimarySlot(int slot) override
    {
        if (m_modemPath.isEmpty() || slot < 1)
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kMM, m_modemPath, kModemIf, QStringLiteral("SetPrimarySimSlot"));
        m << uint(slot);
        m.setInteractiveAuthorizationAllowed(true);
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, slot] {
            w->deleteLater();
            if (w->isError())
                qInfo("Settings: the modem did not switch to SIM slot %d: %s", slot, qPrintable(w->error().message()));
            schedule();
        });
    }

public Q_SLOTS:
    void schedule() { m_timer.start(); }

private:
    static bool computeData()
    {
#ifdef SETTINGS_HAVE_NETWORKMANAGERQT
        using namespace NetworkManager;
        bool any = false;
        for (const Connection::Ptr &c : listConnections()) {
            ConnectionSettings::Ptr cs = c->settings();
            if (cs->connectionType() != ConnectionSettings::Gsm)
                continue;
            any = true;
            if (cs->autoconnect())
                return true;
        }
        return !any;
#else
        return false;
#endif
    }
    void simCall(const QString &op, const QString &method, const QVariantList &args)
    {
        if (m_simPath.isEmpty()) {
            Q_EMIT operationFinished(op, false, QStringLiteral("No SIM"));
            return;
        }
        QDBusMessage m = QDBusMessage::createMethodCall(kMM, m_simPath, kSimIf, method);
        m.setArguments(args);
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, op] {
            w->deleteLater();
            const bool ok = !w->isError();
            Q_EMIT operationFinished(op, ok, ok ? QString() : simErrorText(w->error().name()));
            schedule();
        });
    }
    void refresh()
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kMM, QStringLiteral("/org/freedesktop/ModemManager1"),
                                                         QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("GetManagedObjects"));
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<QMap<QDBusObjectPath, QMap<QString, QVariantMap>>> r = *w;
            ModemInfo info;
            QString sim;
            if (!r.isError()) {
                const auto objs = r.value();
                for (auto it = objs.constBegin(); it != objs.constEnd(); ++it) {
                    if (!it.value().contains(kModemIf))
                        continue;
                    const QVariantMap mp = it.value().value(kModemIf);
                    const QVariantMap g = it.value().value(kGppIf);
                    info.present = true;
                    m_modemPath = it.key().path();
                    m_radioOn = mp.value(QStringLiteral("PowerState"), 3u).toUInt() >= 3;
                    sim = qvariant_cast<QDBusObjectPath>(mp.value(QStringLiteral("Sim"))).path();
                    info.simPresent = !sim.isEmpty() && sim != QLatin1String("/");
                    const uint req = mp.value(QStringLiteral("UnlockRequired")).toUInt();
                    info.simLocked = req == 2;                // MM_MODEM_LOCK_SIM_PIN
                    info.simBlocked = req == 4;               // MM_MODEM_LOCK_SIM_PUK
                    const QVariant rv = mp.value(QStringLiteral("UnlockRetries"));
                    if (rv.canConvert<QDBusArgument>()) {
                        const QMap<uint, uint> retries = qdbus_cast<QMap<uint, uint>>(rv.value<QDBusArgument>());
                        if (retries.contains(2))
                            info.pinAttemptsLeft = int(retries.value(2));
                        if (retries.contains(4))
                            info.pukAttemptsLeft = int(retries.value(4));
                    }
                    info.pinLockEnabled = (g.value(QStringLiteral("EnabledFacilityLocks")).toUInt() & 1u) != 0; // SIM facility
                    // Modem3gpp is not exported while the SIM is PIN-locked; EquipmentIdentifier always is.
                    info.imei = g.value(QStringLiteral("Imei")).toString();
                    if (info.imei.isEmpty())
                        info.imei = mp.value(QStringLiteral("EquipmentIdentifier")).toString();
                    info.operatorName = g.value(QStringLiteral("OperatorName")).toString();
                    const QDBusArgument q = qvariant_cast<QDBusArgument>(mp.value(QStringLiteral("SignalQuality")));
                    if (q.currentType() == QDBusArgument::StructureType) {
                        uint pct = 0;
                        bool recent = false;
                        q.beginStructure();
                        q >> pct >> recent;
                        q.endStructure();
                        info.signal = int(pct);
                    }
                    const QList<QDBusObjectPath> slotPaths = qdbus_cast<QList<QDBusObjectPath>>(mp.value(QStringLiteral("SimSlots")));
                    for (const QDBusObjectPath &sp : slotPaths) {
                        const QVariantMap s = objs.value(sp).value(kSimIf);
                        SimSlot slot;                     // "/" = empty slot
                        slot.present = !s.isEmpty();
                        const uint type = s.value(QStringLiteral("SimType")).toUInt();
                        slot.type = type == 1 ? SimSlot::Physical : (type == 2 ? SimSlot::Esim : SimSlot::Unknown);
                        slot.iccid = s.value(QStringLiteral("SimIdentifier")).toString();
                        info.simSlots << slot;
                    }
                    info.primarySlot = int(mp.value(QStringLiteral("PrimarySimSlot")).toUInt());
                    const QStringList numbers = mp.value(QStringLiteral("OwnNumbers")).toStringList();
                    if (!numbers.isEmpty())
                        info.number = numbers.first();
                    break;
                }
            }
            m_info = info;
            m_simPath = sim;
            m_data = computeData();
            Q_EMIT changed();
        });
    }

    ModemInfo m_info;
    QString m_simPath;
    QString m_modemPath;
    bool m_radioOn = true;
    bool m_data = false;
    QTimer m_timer;
};

} // namespace

namespace settingsapp {
std::unique_ptr<ModemBackend> makeMockModemBackend() { return std::make_unique<MockModem>(); }
std::unique_ptr<ModemBackend> makeModemManagerBackend() { return std::make_unique<MmModem>(); }

QString simErrorText(const QString &name)
{
    if (name.contains(QLatin1String("IncorrectPassword")))
        return QStringLiteral("Incorrect PIN");
    if (name.contains(QLatin1String("SimPuk")))
        return QStringLiteral("SIM blocked");
    if (name.endsWith(QLatin1String("Busy")) || name.endsWith(QLatin1String("Retry")))
        return QStringLiteral("Try again");
    return QStringLiteral("Could not change the SIM");
}
} // namespace settingsapp

MobileService::MobileService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockModemBackend() : makeModemManagerBackend())
{
    init();
}

MobileService::MobileService(std::unique_ptr<ModemBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void MobileService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &ModemBackend::changed, this, &MobileService::changed);
    connect(m_b.get(), &ModemBackend::operationFinished, this, [this](const QString &op, bool ok, const QString &err) {
        m_busy = false;
        Q_EMIT busyChanged();
        Q_EMIT operationFinished(op, ok, err);
    });
}

bool MobileService::begin()
{
    if (m_busy)
        return false;
    m_busy = true;
    Q_EMIT busyChanged();
    return true;
}

void MobileService::setPinLock(const QString &pin, bool enabled)
{
    if (begin())
        m_b->setPinLock(pin, enabled);
}

void MobileService::changePin(const QString &oldPin, const QString &newPin)
{
    if (begin())
        m_b->changePin(oldPin, newPin);
}

void MobileService::unlock(const QString &pin)
{
    if (begin())
        m_b->unlock(pin);
}

#include "mobileservice.moc"
