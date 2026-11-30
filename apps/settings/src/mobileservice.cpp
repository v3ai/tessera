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
        m_info.operatorName = QStringLiteral("Tessera Mobile");
        m_info.imei = QStringLiteral("356938035643809");
        m_info.number = QStringLiteral("+31 6 1234 5678");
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
            if (pin != m_pin) {
                m_info.pinAttemptsLeft = qMax(0, m_info.pinAttemptsLeft - 1);
                Q_EMIT changed();
                Q_EMIT operationFinished(op, false, QStringLiteral("Incorrect PIN"));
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
    void setDataEnabled(bool on) override
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kNM, QStringLiteral("/org/freedesktop/NetworkManager"), kPropsIf, QStringLiteral("Set"));
        m << kNM << QStringLiteral("WwanEnabled") << QVariant::fromValue(QDBusVariant(on));
        QDBusConnection::systemBus().asyncCall(m);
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

public Q_SLOTS:
    void schedule() { m_timer.start(); }

private:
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
            Q_EMIT operationFinished(op, ok, ok ? QString() : QStringLiteral("Incorrect PIN"));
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
                    sim = qvariant_cast<QDBusObjectPath>(mp.value(QStringLiteral("Sim"))).path();
                    info.simPresent = !sim.isEmpty() && sim != QLatin1String("/");
                    info.simLocked = mp.value(QStringLiteral("UnlockRequired")).toUInt() == 2; // MM_MODEM_LOCK_SIM_PIN
                    info.pinLockEnabled = (g.value(QStringLiteral("EnabledFacilityLocks")).toUInt() & 1u) != 0; // SIM facility
                    info.imei = g.value(QStringLiteral("Imei")).toString();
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
                    const QStringList numbers = mp.value(QStringLiteral("OwnNumbers")).toStringList();
                    if (!numbers.isEmpty())
                        info.number = numbers.first();
                    break;
                }
            }
            m_info = info;
            m_simPath = sim;
            QDBusMessage get = QDBusMessage::createMethodCall(kNM, QStringLiteral("/org/freedesktop/NetworkManager"), kPropsIf, QStringLiteral("Get"));
            get << kNM << QStringLiteral("WwanEnabled");
            auto *w2 = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get), this);
            connect(w2, &QDBusPendingCallWatcher::finished, this, [this, w2] {
                w2->deleteLater();
                QDBusPendingReply<QDBusVariant> rr = *w2;
                m_data = rr.isError() ? false : rr.value().variant().toBool();
                Q_EMIT changed();
            });
        });
    }

    ModemInfo m_info;
    QString m_simPath;
    bool m_data = false;
    QTimer m_timer;
};

} // namespace

namespace settingsapp {
std::unique_ptr<ModemBackend> makeMockModemBackend() { return std::make_unique<MockModem>(); }
std::unique_ptr<ModemBackend> makeModemManagerBackend() { return std::make_unique<MmModem>(); }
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
    connect(m_b.get(), &ModemBackend::operationFinished, this, &MobileService::operationFinished);
}

#include "mobileservice.moc"
