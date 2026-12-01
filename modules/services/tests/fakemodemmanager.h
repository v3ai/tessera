// SPDX-License-Identifier: GPL-3.0-or-later
// (Call.State / Call.Direction are int32 on the real bus, as ModemManagerQt expects.)
// A tiny org.freedesktop.ModemManager1 on a private bus: just enough objects and methods for MmTelephony
// and for ModemManagerQt clients. Shared by the services tests and the apps/Phone seam test.
#pragma once

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>

#include "mmtelephony.h"

namespace {
const QString kSvc = QStringLiteral("org.freedesktop.ModemManager1");
const QString kRoot = QStringLiteral("/org/freedesktop/ModemManager1");
const QString kModem = QStringLiteral("/org/freedesktop/ModemManager1/Modem/0");
const QString kSim = QStringLiteral("/org/freedesktop/ModemManager1/SIM/0");
const QString kIModem = QStringLiteral("org.freedesktop.ModemManager1.Modem");
const QString kI3gpp = QStringLiteral("org.freedesktop.ModemManager1.Modem.Modem3gpp");
const QString kIVoice = QStringLiteral("org.freedesktop.ModemManager1.Modem.Voice");
const QString kIMsg = QStringLiteral("org.freedesktop.ModemManager1.Modem.Messaging");
const QString kISim = QStringLiteral("org.freedesktop.ModemManager1.Sim");
const QString kICall = QStringLiteral("org.freedesktop.ModemManager1.Call");
const QString kISms = QStringLiteral("org.freedesktop.ModemManager1.Sms");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kIObjMgr = QStringLiteral("org.freedesktop.DBus.ObjectManager");

QVariant quality(uint q)
{
    QDBusArgument a;
    a.beginStructure();
    a << q << true;
    a.endStructure();
    return QVariant::fromValue(a);
}
} // namespace

// A tiny ModemManager: just enough objects and methods for MmTelephony.
class FakeModemManager : public QDBusVirtualObject
{
public:
    explicit FakeModemManager(const QString &address)
        : m_name(QStringLiteral("fake-mm-%1").arg(quintptr(this)))
        , m_bus(QDBusConnection::connectToBus(address, m_name))
    {
        m_bus.registerVirtualObject(kRoot, this, QDBusConnection::SubPath);
    }
    ~FakeModemManager() override
    {
        m_bus.unregisterObject(kRoot);
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_name);
    }

    // Clients that discover a modem's interfaces by introspection (ModemManagerQt) read this.
    QString introspect(const QString &path) const override
    {
        if (!path.endsWith(QLatin1String("/Modem/0")))
            return QString();
        QString xml;
        for (const QString &i : {kIModem, kI3gpp, kIVoice, kIMsg, kIProps})
            xml += QStringLiteral("<interface name=\"%1\"/>").arg(i);
        return xml;
    }

    // ---- state the test pokes
    QVariantMap modem = {
        {QStringLiteral("State"), 8},
        {QStringLiteral("SignalQuality"), quality(60)},
        {QStringLiteral("AccessTechnologies"), uint(1u << 14)},
        {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(kSim))},
        {QStringLiteral("UnlockRequired"), uint(1)},
        {QStringLiteral("UnlockRetries"), QVariant::fromValue(QMap<uint, uint>{{2, 3}, {4, 10}})},
    };
    QVariantMap gpp = {{QStringLiteral("OperatorName"), QStringLiteral("Testnet")},
                       {QStringLiteral("RegistrationState"), uint(5)}}; // roaming
    QMap<QString, QVariantMap> calls, smss; // path -> props
    QStringList log;                        // "Method:arg" of everything the backend asked
    int nextCall = 1, nextSms = 1;
    bool acceptedOne = false;
    QString pin = QStringLiteral("1234");
    QString puk = QStringLiteral("87654321");
    bool failSend = false;                  // Sms.Send answers with an error

    bool registerService() { return m_bus.registerService(kSvc); }
    void unregisterService() { m_bus.unregisterService(kSvc); }

    MmIfaceMap modemIfaces() const
    {
        return {{kIModem, modem}, {kI3gpp, gpp}, {kIVoice, {}}, {kIMsg, {}}};
    }
    // The real ObjectManager exports the modem only. Calls, messages and the SIM are
    // found through Voice.ListCalls, Messaging.List and Properties.GetAll.
    MmObjectMap managed() const
    {
        MmObjectMap m;
        m.insert(QDBusObjectPath(kModem), modemIfaces());
        return m;
    }

    void addCall(const QString &path, const QVariantMap &props)
    {
        calls[path] = props;
        sendSignal(kModem, kIVoice, QStringLiteral("CallAdded"), {QVariant::fromValue(QDBusObjectPath(path))});
    }
    void addSms(const QString &path, const QVariantMap &props, bool received = true)
    {
        smss[path] = props;
        sendSignal(kModem, kIMsg, QStringLiteral("Added"), {QVariant::fromValue(QDBusObjectPath(path)), received});
    }
    void dropCall(const QString &path)
    {
        calls.remove(path);
        sendSignal(kModem, kIVoice, QStringLiteral("CallDeleted"), {QVariant::fromValue(QDBusObjectPath(path))});
    }
    void change(const QString &path, const QString &iface, const QVariantMap &props)
    {
        if (path == kModem && iface == kIModem)
            for (auto it = props.begin(); it != props.end(); ++it) modem[it.key()] = it.value();
        const int oldState = calls.contains(path) ? calls[path].value(QStringLiteral("State")).toInt() : 0;
        if (calls.contains(path))
            for (auto it = props.begin(); it != props.end(); ++it) calls[path][it.key()] = it.value();
        if (smss.contains(path))
            for (auto it = props.begin(); it != props.end(); ++it) smss[path][it.key()] = it.value();
        sendSignal(path, kIProps, QStringLiteral("PropertiesChanged"),
                   {iface, props, QStringList()});
        // ModemManager also announces a call's state change on the Call interface (iiu: old, new, reason);
        // ModemManagerQt's Call::stateChanged comes from this signal.
        if (iface == kICall && calls.contains(path) && props.contains(QStringLiteral("State")))
            sendSignal(path, kICall, QStringLiteral("StateChanged"),
                       {oldState, props.value(QStringLiteral("State")).toInt(), uint(0)});
    }

    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &) override
    {
        const QString path = msg.path(), iface = msg.interface(), member = msg.member();
        const QList<QVariant> a = msg.arguments();
        QString first;
        if (!a.isEmpty())
            first = a.first().toString();
        if (!a.isEmpty() && a.first().metaType() == QMetaType::fromType<QDBusObjectPath>())
            first = a.first().value<QDBusObjectPath>().path();
        log << member + QLatin1Char(':') + first;
        auto reply = [&](const QList<QVariant> &out = {}) {
            QDBusMessage r = msg.createReply();
            r.setArguments(out);
            m_bus.send(r);
            return true;
        };
        auto error = [&](const QString &name) {
            m_bus.send(msg.createErrorReply(name, QStringLiteral("fake error")));
            return true;
        };

        if (iface == kIObjMgr && member == QLatin1String("GetManagedObjects"))
            return reply({QVariant::fromValue(managed())});
        if (iface == kIProps && member == QLatin1String("GetAll")) {
            const QString which = a.value(0).toString();
            if (which == kIModem && path == kModem)
                return reply({modem});
            if (which == kICall && calls.contains(path))
                return reply({calls[path]});
            if (which == kISms && smss.contains(path))
                return reply({smss[path]});
            if (which == kISim && path == kSim)
                return reply({QVariantMap{{QStringLiteral("OperatorName"), QStringLiteral("SimOp")}}});
            return error(QStringLiteral("org.freedesktop.DBus.Error.UnknownObject"));
        }
        if (iface == kIProps && member == QLatin1String("Get")) {   // QDBusAbstractInterface::property() (ModemManagerQt)
            const QString which = a.value(0).toString(), name = a.value(1).toString();
            const QVariantMap *props = nullptr;
            if (which == kIModem && path == kModem)
                props = &modem;
            else if (which == kI3gpp && path == kModem)
                props = &gpp;
            else if (which == kICall && calls.contains(path))
                props = &calls[path];
            else if (which == kISms && smss.contains(path))
                props = &smss[path];
            if (!props || !props->contains(name))
                return error(QStringLiteral("org.freedesktop.DBus.Error.InvalidArgs"));
            return reply({QVariant::fromValue(QDBusVariant(props->value(name)))});
        }
        if (iface == kIVoice && member == QLatin1String("ListCalls")) {
            QList<QDBusObjectPath> l;
            for (auto it = calls.begin(); it != calls.end(); ++it)
                l << QDBusObjectPath(it.key());
            return reply({QVariant::fromValue(l)});
        }
        if (iface == kIMsg && member == QLatin1String("List")) {
            QList<QDBusObjectPath> l;
            for (auto it = smss.begin(); it != smss.end(); ++it)
                l << QDBusObjectPath(it.key());
            return reply({QVariant::fromValue(l)});
        }
        if (iface == kISim && member == QLatin1String("SendPin"))
            return unlockPin(a.value(0).toString(), reply, error);
        if (iface == kISim && member == QLatin1String("SendPuk"))
            return unlockPuk(a.value(0).toString(), reply, error);
        if (iface == kIVoice && member == QLatin1String("CreateCall")) {
            const QString p = QStringLiteral("/org/freedesktop/ModemManager1/Call/%1").arg(nextCall++);
            const QVariantMap in = qdbus_cast<QVariantMap>(a.value(0).value<QDBusArgument>());
            QVariantMap props{{QStringLiteral("State"), int(0)}, {QStringLiteral("Direction"), int(2)},
                              {QStringLiteral("Number"), in.value(QStringLiteral("number"))}};
            addCall(p, props);
            return reply({QVariant::fromValue(QDBusObjectPath(p))});
        }
        if (iface == kICall && calls.contains(path)) {
            if (member == QLatin1String("Start")) { change(path, kICall, {{QStringLiteral("State"), int(2)}}); return reply(); }
            if (member == QLatin1String("Accept")) {
                // Only a call that is RINGING_IN may be accepted (not WAITING).
                if (calls[path].value(QStringLiteral("State")).toUInt() != 3)
                    return error(QStringLiteral("org.freedesktop.ModemManager1.Error.Core.WrongState"));
                change(path, kICall, {{QStringLiteral("State"), int(4)}});
                return reply();
            }
            if (member == QLatin1String("Hangup")) { change(path, kICall, {{QStringLiteral("State"), int(7)}}); return reply(); }
            if (member == QLatin1String("SendDtmf")) return reply();
        }
        if (iface == kIVoice && member == QLatin1String("DeleteCall")) {
            dropCall(a.value(0).value<QDBusObjectPath>().path());
            return reply();
        }
        if (iface == kIVoice && (member == QLatin1String("HoldAndAccept") || member == QLatin1String("HangupAndAccept"))) {
            const bool hangup = member == QLatin1String("HangupAndAccept");
            const QStringList paths = calls.keys();
            for (const QString &c : paths) {
                const uint st = calls[c].value(QStringLiteral("State")).toUInt();
                if (st == 4)
                    change(c, kICall, {{QStringLiteral("State"), int(hangup ? 7 : 5)}});
                else if (st == 6 || (st == 5 && !hangup && !acceptedOne)) {
                    change(c, kICall, {{QStringLiteral("State"), int(4)}});
                    acceptedOne = true;
                }
            }
            acceptedOne = false;
            return reply();
        }
        if (iface == kIMsg && member == QLatin1String("Create")) {
            const QString p = QStringLiteral("/org/freedesktop/ModemManager1/SMS/%1").arg(nextSms++);
            const QVariantMap in = qdbus_cast<QVariantMap>(a.value(0).value<QDBusArgument>());
            addSms(p, {{QStringLiteral("State"), uint(1)}, {QStringLiteral("PduType"), uint(2)},
                       {QStringLiteral("Number"), in.value(QStringLiteral("number"))},
                       {QStringLiteral("Text"), in.value(QStringLiteral("text"))}}, false);
            return reply({QVariant::fromValue(QDBusObjectPath(p))});
        }
        if (iface == kISms && member == QLatin1String("Send") && smss.contains(path)) {
            if (failSend)
                return error(QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.NetworkNotAllowed"));
            change(path, kISms, {{QStringLiteral("State"), uint(4)}});
            change(path, kISms, {{QStringLiteral("State"), uint(5)}});
            return reply();
        }
        if (iface == kIMsg && member == QLatin1String("Delete")) {
            const QString p = a.value(0).value<QDBusObjectPath>().path();
            smss.remove(p);
            sendSignal(kModem, kIMsg, QStringLiteral("Deleted"), {QVariant::fromValue(QDBusObjectPath(p))});
            return reply();
        }
        return false;
    }

private:
    template<class R, class E>
    bool unlockPin(const QString &given, R reply, E error)
    {
        QMap<uint, uint> r = modem.value(QStringLiteral("UnlockRetries")).value<QMap<uint, uint>>();
        if (given == pin) {
            change(kModem, kIModem, {{QStringLiteral("UnlockRequired"), uint(1)}});
            return reply();
        }
        r[2] = r.value(2) - 1;
        QVariantMap ch{{QStringLiteral("UnlockRetries"), QVariant::fromValue(r)}};
        if (r.value(2) == 0)
            ch.insert(QStringLiteral("UnlockRequired"), uint(4));   // MM_MODEM_LOCK_SIM_PUK
        modem[QStringLiteral("UnlockRetries")] = ch.value(QStringLiteral("UnlockRetries"));
        if (ch.contains(QStringLiteral("UnlockRequired")))
            modem[QStringLiteral("UnlockRequired")] = uint(4);
        return error(QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.IncorrectPassword"));
    }
    template<class R, class E>
    bool unlockPuk(const QString &given, R reply, E error)
    {
        if (given == puk) {
            modem[QStringLiteral("UnlockRetries")] = QVariant::fromValue(QMap<uint, uint>{{2, 3}, {4, 10}});
            change(kModem, kIModem, {{QStringLiteral("UnlockRequired"), uint(1)}});
            return reply();
        }
        return error(QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.IncorrectPassword"));
    }
    void sendSignal(const QString &path, const QString &iface, const QString &name, const QList<QVariant> &args)
    {
        QDBusMessage s = QDBusMessage::createSignal(path, iface, name);
        s.setArguments(args);
        m_bus.send(s);
    }

    QString m_name;
    QDBusConnection m_bus;
};

