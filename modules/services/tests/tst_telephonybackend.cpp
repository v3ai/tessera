// SPDX-License-Identifier: GPL-3.0-or-later
// Telephony: number matching, thread/call models, and the ModemManager backend
// against a fake org.freedesktop.ModemManager1 on a private dbus-daemon.
#include <QAbstractItemModelTester>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QGuiApplication>
#include <QProcess>
#include <QSignalSpy>
#include <QTest>

#include "callmodel.h"
#include "messagemodel.h"
#include "mmtelephony.h"
#include "telephony.h"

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

    QString introspect(const QString &) const override { return QString(); }

    // ---- state the test pokes
    QVariantMap modem = {
        {QStringLiteral("State"), 8},
        {QStringLiteral("SignalQuality"), quality(60)},
        {QStringLiteral("AccessTechnologies"), uint(1u << 14)},
        {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(kSim))},
        {QStringLiteral("UnlockRequired"), uint(1)},
        {QStringLiteral("UnlockRetries"), QVariant::fromValue(QMap<uint, uint>{{2, 3}, {3, 10}})},
    };
    QVariantMap gpp = {{QStringLiteral("OperatorName"), QStringLiteral("Testnet")},
                       {QStringLiteral("RegistrationState"), uint(5)}}; // roaming
    QMap<QString, QVariantMap> calls, smss; // path -> props
    QStringList log;                        // "Method:arg" of everything the backend asked
    int nextCall = 1, nextSms = 1;
    QString pin = QStringLiteral("1234");
    QString puk = QStringLiteral("87654321");

    bool registerService() { return m_bus.registerService(kSvc); }
    void unregisterService() { m_bus.unregisterService(kSvc); }

    MmIfaceMap modemIfaces() const
    {
        return {{kIModem, modem}, {kI3gpp, gpp}, {kIVoice, {}}, {kIMsg, {}}};
    }
    MmObjectMap managed() const
    {
        MmObjectMap m;
        m.insert(QDBusObjectPath(kModem), modemIfaces());
        m.insert(QDBusObjectPath(kSim), {{kISim, {{QStringLiteral("OperatorName"), QStringLiteral("SimOp")}}}});
        for (auto it = calls.begin(); it != calls.end(); ++it)
            m.insert(QDBusObjectPath(it.key()), {{kICall, it.value()}});
        for (auto it = smss.begin(); it != smss.end(); ++it)
            m.insert(QDBusObjectPath(it.key()), {{kISms, it.value()}});
        return m;
    }

    void addCall(const QString &path, const QVariantMap &props)
    {
        calls[path] = props;
        sendSignal(kRoot, kIObjMgr, QStringLiteral("InterfacesAdded"),
                   {QVariant::fromValue(QDBusObjectPath(path)), QVariant::fromValue(MmIfaceMap{{kICall, props}})});
    }
    void addSms(const QString &path, const QVariantMap &props)
    {
        smss[path] = props;
        sendSignal(kRoot, kIObjMgr, QStringLiteral("InterfacesAdded"),
                   {QVariant::fromValue(QDBusObjectPath(path)), QVariant::fromValue(MmIfaceMap{{kISms, props}})});
    }
    void change(const QString &path, const QString &iface, const QVariantMap &props)
    {
        if (path == kModem && iface == kIModem)
            for (auto it = props.begin(); it != props.end(); ++it) modem[it.key()] = it.value();
        if (calls.contains(path))
            for (auto it = props.begin(); it != props.end(); ++it) calls[path][it.key()] = it.value();
        if (smss.contains(path))
            for (auto it = props.begin(); it != props.end(); ++it) smss[path][it.key()] = it.value();
        sendSignal(path, kIProps, QStringLiteral("PropertiesChanged"),
                   {iface, props, QStringList()});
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
            return reply({QVariantMap()});
        }
        if (iface == kISim && member == QLatin1String("SendPin"))
            return unlockPin(a.value(0).toString(), reply, error);
        if (iface == kISim && member == QLatin1String("SendPuk"))
            return unlockPuk(a.value(0).toString(), reply, error);
        if (iface == kIVoice && member == QLatin1String("CreateCall")) {
            const QString p = QStringLiteral("/org/freedesktop/ModemManager1/Call/%1").arg(nextCall++);
            const QVariantMap in = qdbus_cast<QVariantMap>(a.value(0).value<QDBusArgument>());
            QVariantMap props{{QStringLiteral("State"), uint(0)}, {QStringLiteral("Direction"), uint(2)},
                              {QStringLiteral("Number"), in.value(QStringLiteral("number"))}};
            addCall(p, props);
            return reply({QVariant::fromValue(QDBusObjectPath(p))});
        }
        if (iface == kICall && calls.contains(path)) {
            if (member == QLatin1String("Start")) { change(path, kICall, {{QStringLiteral("State"), uint(2)}}); return reply(); }
            if (member == QLatin1String("Accept")) { change(path, kICall, {{QStringLiteral("State"), uint(4)}}); return reply(); }
            if (member == QLatin1String("Hangup")) { change(path, kICall, {{QStringLiteral("State"), uint(7)}}); return reply(); }
            if (member == QLatin1String("SendDtmf")) return reply();
        }
        if (iface == kIVoice && member == QLatin1String("DeleteCall")) {
            const QString p = a.value(0).value<QDBusObjectPath>().path();
            calls.remove(p);
            sendSignal(kRoot, kIObjMgr, QStringLiteral("InterfacesRemoved"),
                       {QVariant::fromValue(QDBusObjectPath(p)), QStringList{kICall}});
            return reply();
        }
        if (iface == kIVoice && member == QLatin1String("HoldAndAccept"))
            return reply();
        if (iface == kIMsg && member == QLatin1String("Create")) {
            const QString p = QStringLiteral("/org/freedesktop/ModemManager1/SMS/%1").arg(nextSms++);
            const QVariantMap in = qdbus_cast<QVariantMap>(a.value(0).value<QDBusArgument>());
            smss[p] = {{QStringLiteral("State"), uint(0)}, {QStringLiteral("PduType"), uint(2)},
                       {QStringLiteral("Number"), in.value(QStringLiteral("number"))},
                       {QStringLiteral("Text"), in.value(QStringLiteral("text"))}};
            return reply({QVariant::fromValue(QDBusObjectPath(p))});
        }
        if (iface == kISms && member == QLatin1String("Send") && smss.contains(path)) {
            addSms(path, smss[path]);                                // announced when sent
            change(path, kISms, {{QStringLiteral("State"), uint(4)}});
            change(path, kISms, {{QStringLiteral("State"), uint(5)}});
            return reply();
        }
        if (iface == kIMsg && member == QLatin1String("Delete")) {
            const QString p = a.value(0).value<QDBusObjectPath>().path();
            smss.remove(p);
            sendSignal(kRoot, kIObjMgr, QStringLiteral("InterfacesRemoved"),
                       {QVariant::fromValue(QDBusObjectPath(p)), QStringList{kISms}});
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
            ch.insert(QStringLiteral("UnlockRequired"), uint(3));
        modem[QStringLiteral("UnlockRetries")] = ch.value(QStringLiteral("UnlockRetries"));
        if (ch.contains(QStringLiteral("UnlockRequired")))
            modem[QStringLiteral("UnlockRequired")] = uint(3);
        return error(QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.IncorrectPassword"));
    }
    template<class R, class E>
    bool unlockPuk(const QString &given, R reply, E error)
    {
        if (given == puk) {
            modem[QStringLiteral("UnlockRetries")] = QVariant::fromValue(QMap<uint, uint>{{2, 3}, {3, 10}});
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

class TestTelephony : public QObject
{
    Q_OBJECT

    QProcess m_daemon;
    QString m_address;

    // Backend + fake with the service registered and the first dump loaded.
    struct Rig
    {
        std::unique_ptr<FakeModemManager> mm;
        std::unique_ptr<MmTelephony> be;
        std::unique_ptr<QSignalSpy> status, call, ended, sms, smsGone, unlock;
    };
    std::unique_ptr<Rig> makeRig(bool registered = true)
    {
        auto r = std::make_unique<Rig>();
        r->mm = std::make_unique<FakeModemManager>(m_address);
        r->be = std::make_unique<MmTelephony>(m_address);
        r->status = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::statusChanged);
        r->call = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::callChanged);
        r->ended = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::callEnded);
        r->sms = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::smsChanged);
        r->smsGone = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::smsDeleted);
        r->unlock = std::make_unique<QSignalSpy>(r->be.get(), &TelephonyBackend::unlockFinished);
        if (registered)
            r->mm->registerService();
        r->be->start();
        return r;
    }
    static ModemStatus lastStatus(Rig &r) { return r.status->last().at(0).value<ModemStatus>(); }
    static void waitAvailable(Rig &r)
    {
        QTRY_VERIFY2(!r.status->isEmpty() && lastStatus(r).available, "modem not seen");
    }

private Q_SLOTS:
    void initTestCase()
    {
        qDBusRegisterMetaType<MmIfaceMap>();
        qDBusRegisterMetaType<MmObjectMap>();
        qDBusRegisterMetaType<QMap<uint, uint>>();
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(m_address.startsWith(QLatin1String("unix:")));
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    // ------------------------------------------------------------------ pure

    void numberNormalizeAndMatch()
    {
        using namespace TelephonyNumbers;
        QCOMPARE(normalize(QStringLiteral("+49 (151) 123-456")), QStringLiteral("+49151123456"));
        QCOMPARE(normalize(QStringLiteral("0049 151 123456")), QStringLiteral("+49151123456"));
        QCOMPARE(normalize(QStringLiteral(" BANK ")), QStringLiteral("bank"));
        QVERIFY(same(QStringLiteral("+49 151 123456"), QStringLiteral("0151/123456")));
        QVERIFY(!same(QStringLiteral("+49 151 123456"), QStringLiteral("+49 151 123457")));
        QVERIFY(!same(QStringLiteral("112"), QStringLiteral("0112")));    // too short to be fuzzy
        QVERIFY(same(QStringLiteral("BANK"), QStringLiteral("bank")));
        QVERIFY(!same(QStringLiteral("BANK"), QStringLiteral("+49 151 123456")));
    }

    void bars()
    {
        QCOMPARE(Telephony::barsFor(0), 0);
        QCOMPARE(Telephony::barsFor(0.29), 1);
        QCOMPARE(Telephony::barsFor(0.30), 2);
        QCOMPARE(Telephony::barsFor(0.79), 3);
        QCOMPARE(Telephony::barsFor(0.80), 4);
        QCOMPARE(MmTelephony::technologyFor(1u << 14), QStringLiteral("LTE"));
        QCOMPARE(MmTelephony::technologyFor((1u << 14) | (1u << 8)), QStringLiteral("LTE"));
        QCOMPARE(MmTelephony::technologyFor(1u << 15), QStringLiteral("5G"));
        QCOMPARE(MmTelephony::technologyFor(1u << 8), QStringLiteral("3G"));
        QCOMPARE(MmTelephony::technologyFor(1u << 3), QStringLiteral("E"));
        QCOMPARE(MmTelephony::technologyFor(0), QString());
    }

    void modelsAreWellFormed()
    {
        // QAbstractItemModelTester catches wrong begin/end calls, esp. in the thread moves.
        MessageModel msgs;
        ThreadModel threads(&msgs);
        CallModel calls;
        QAbstractItemModelTester t1(&msgs), t2(&threads), t3(&calls);
        auto sms = [&](const QString &id, const QString &num, int sec, bool in = true) {
            SmsInfo s;
            s.id = id; s.number = num; s.text = id; s.incoming = in; s.fresh = in;
            s.time = QDateTime::fromSecsSinceEpoch(1000 + sec);
            msgs.upsert(s);
        };
        sms(QStringLiteral("a1"), QStringLiteral("+49 151 111111"), 1);
        sms(QStringLiteral("b1"), QStringLiteral("+49 170 222222"), 2);
        sms(QStringLiteral("c1"), QStringLiteral("+49 160 333333"), 3);
        QCOMPARE(threads.rowCount(), 3);
        QCOMPARE(threads.get(0).value(QStringLiteral("number")).toString(), QStringLiteral("+49 160 333333"));
        sms(QStringLiteral("a2"), QStringLiteral("0151 111111"), 4);    // oldest thread to the top
        QCOMPARE(threads.get(0).value(QStringLiteral("lastText")).toString(), QStringLiteral("a2"));
        QCOMPARE(threads.get(2).value(QStringLiteral("number")).toString(), QStringLiteral("+49 170 222222"));
        sms(QStringLiteral("c2"), QStringLiteral("+49 160 333333"), 5); // middle to the top
        QCOMPARE(threads.get(0).value(QStringLiteral("number")).toString(), QStringLiteral("+49 160 333333"));
        QCOMPARE(threads.rowCount(), 3);
        msgs.remove(QStringLiteral("c1"));
        msgs.remove(QStringLiteral("c2"));
        QCOMPARE(threads.rowCount(), 2);
        msgs.markThreadRead(QStringLiteral("+49 151 111111"));
        QCOMPARE(msgs.unread(), 1);
        msgs.removeThread(QStringLiteral("+49 170 222222"));
        QCOMPARE(msgs.unread(), 0);

        CallInfo c;
        c.id = QStringLiteral("x"); c.number = QStringLiteral("1"); c.state = QStringLiteral("ringing");
        calls.upsert(c);
        c.state = QStringLiteral("active");
        calls.upsert(c);
        calls.advanceClock(7000);
        QCOMPARE(calls.get(0).value(QStringLiteral("duration")).toInt(), 7);
        c.state = QStringLiteral("ended");
        calls.upsert(c);
        QCOMPARE(calls.rowCount(), 0);
    }

    // -------------------------------------------------------------- ModemManager

    void noBusIsNotFatal()
    {
        QTest::ignoreMessage(QtWarningMsg, "telephony: dial: no modem with voice support");
        QTest::ignoreMessage(QtWarningMsg, "telephony: sendSms: no modem with messaging");
        MmTelephony be(QStringLiteral("unix:path=/nonexistent/tessera-test-bus"));
        QSignalSpy st(&be, &TelephonyBackend::statusChanged);
        be.start();
        QVERIFY(st.count() >= 1);
        QVERIFY(!st.last().at(0).value<ModemStatus>().available);
        be.dial(QStringLiteral("123"));                      // no-ops, no crash
        be.sendSms(QStringLiteral("1"), QStringLiteral("x"));
        be.accept(QStringLiteral("/x"));
        QVERIFY(!be.hold(QStringLiteral("/x"), true));
    }

    void missingServiceThenAppears()
    {
        auto r = makeRig(false);
        QVERIFY(!lastStatus(*r).available);
        r->mm->registerService();
        waitAvailable(*r);
        const ModemStatus s = lastStatus(*r);
        QVERIFY(s.simPresent);
        QCOMPARE(s.lock, QStringLiteral("none"));
        QCOMPARE(s.operatorName, QStringLiteral("Testnet"));
        QCOMPARE(s.technology, QStringLiteral("LTE"));
        QVERIFY(s.roaming);
        QCOMPARE(s.signal, 0.6);
        QCOMPARE(s.pinRetries, 3);
        QCOMPARE(s.pukRetries, 10);

        // The service goes away: unavailable again, no crash.
        r->mm->unregisterService();
        QTRY_VERIFY(!lastStatus(*r).available);
    }

    void liveStatusUpdates()
    {
        auto r = makeRig();
        waitAvailable(*r);
        r->mm->change(kModem, kIModem, {{QStringLiteral("SignalQuality"), quality(20)},
                                        {QStringLiteral("AccessTechnologies"), uint(1u << 15)}});
        QTRY_COMPARE(lastStatus(*r).signal, 0.2);
        QCOMPARE(lastStatus(*r).technology, QStringLiteral("5G"));
        r->mm->change(kModem, kI3gpp, {{QStringLiteral("RegistrationState"), uint(1)}});
        // I3gpp is merged on the modem path: roaming flag follows.
        QTRY_VERIFY(!lastStatus(*r).roaming);
    }

    void wrongPinCountsDownThenPukThenUnlocks()
    {
        auto r = makeRig(false);
        r->mm->modem[QStringLiteral("UnlockRequired")] = uint(2);
        r->mm->modem[QStringLiteral("State")] = 2;
        r->mm->registerService();
        waitAvailable(*r);
        QCOMPARE(lastStatus(*r).lock, QStringLiteral("pin"));
        QCOMPARE(lastStatus(*r).pinRetries, 3);

        auto step = [&](quint64 id, const QString &pin, bool ok, const QString &lock, int retries) {
            r->unlock->clear();
            r->be->unlock(id, false, pin, QString());
            QTRY_COMPARE(r->unlock->count(), 1);
            const QList<QVariant> a = r->unlock->takeFirst();
            QCOMPARE(a.at(0).toULongLong(), id);
            QCOMPARE(a.at(1).toBool(), ok);
            QCOMPARE(a.at(2).toString(), lock);
            QCOMPARE(a.at(3).toInt(), retries);
        };
        step(1, QStringLiteral("0000"), false, QStringLiteral("pin"), 2);
        step(2, QStringLiteral("1111"), false, QStringLiteral("pin"), 1);
        QCOMPARE(lastStatus(*r).pinRetries, 1);
        step(3, QStringLiteral("2222"), false, QStringLiteral("puk"), 10);   // PUK now
        QCOMPARE(lastStatus(*r).lock, QStringLiteral("puk"));

        r->unlock->clear();
        r->be->unlock(4, true, QStringLiteral("87654321"), QStringLiteral("4321"));
        QTRY_COMPARE(r->unlock->count(), 1);
        QVERIFY(r->unlock->first().at(1).toBool());
        QTRY_COMPARE(lastStatus(*r).lock, QStringLiteral("none"));
    }

    void incomingCallAcceptHangupDelete()
    {
        auto r = makeRig();
        waitAvailable(*r);
        const QString p = QStringLiteral("/org/freedesktop/ModemManager1/Call/7");
        r->mm->addCall(p, {{QStringLiteral("State"), uint(3)}, {QStringLiteral("Direction"), uint(1)},
                           {QStringLiteral("Number"), QStringLiteral("+49151555")}});
        QTRY_COMPARE(r->call->count(), 1);
        CallInfo c = r->call->last().at(0).value<CallInfo>();
        QCOMPARE(c.id, p);
        QCOMPARE(c.state, QStringLiteral("ringing"));
        QCOMPARE(c.direction, QStringLiteral("incoming"));
        QCOMPARE(c.number, QStringLiteral("+49151555"));

        r->be->accept(p);
        QTRY_COMPARE(r->call->last().at(0).value<CallInfo>().state, QStringLiteral("active"));
        r->be->sendDtmf(p, QStringLiteral("5"));
        QTRY_VERIFY(r->mm->log.contains(QStringLiteral("SendDtmf:5")));

        r->be->hangup(p);
        QTRY_COMPARE(r->ended->count(), 1);
        QCOMPARE(r->ended->first().at(0).toString(), p);
        // Terminated calls are deleted from the bus.
        QTRY_VERIFY(r->mm->log.contains(QStringLiteral("DeleteCall:/org/freedesktop/ModemManager1/Call/7")));
        QVERIFY(!r->mm->calls.contains(p));
    }

    void dialCreatesStartsAndReports()
    {
        auto r = makeRig();
        waitAvailable(*r);
        r->be->dial(QStringLiteral("0301234"));
        QTRY_VERIFY(r->call->count() >= 1);
        QTRY_COMPARE(r->call->last().at(0).value<CallInfo>().state, QStringLiteral("dialing"));
        const CallInfo c = r->call->last().at(0).value<CallInfo>();
        QCOMPARE(c.number, QStringLiteral("0301234"));
        QCOMPARE(c.direction, QStringLiteral("outgoing"));
        QVERIFY(r->mm->log.contains(QStringLiteral("Start:")));
        // MM cannot hold a single call.
        QVERIFY(!r->be->hold(c.id, true));
    }

    void smsReceiveSendDelete()
    {
        auto r = makeRig(false);
        // A stored message from before: not fresh.
        r->mm->smss[QStringLiteral("/org/freedesktop/ModemManager1/SMS/9")] = {
            {QStringLiteral("State"), uint(3)}, {QStringLiteral("PduType"), uint(1)},
            {QStringLiteral("Number"), QStringLiteral("+49151555")}, {QStringLiteral("Text"), QStringLiteral("old")}};
        r->mm->registerService();
        QTRY_COMPARE(r->sms->count(), 1);
        QVERIFY(!r->sms->last().at(0).value<SmsInfo>().fresh);
        QVERIFY(r->sms->last().at(0).value<SmsInfo>().incoming);

        r->sms->clear();
        r->mm->addSms(QStringLiteral("/org/freedesktop/ModemManager1/SMS/10"),
                      {{QStringLiteral("State"), uint(3)}, {QStringLiteral("PduType"), uint(1)},
                       {QStringLiteral("Number"), QStringLiteral("+49151555")}, {QStringLiteral("Text"), QStringLiteral("new")},
                       {QStringLiteral("Timestamp"), QStringLiteral("2026-06-01T10:30:00+02:00")}});
        QTRY_COMPARE(r->sms->count(), 1);
        const SmsInfo in = r->sms->first().at(0).value<SmsInfo>();
        QVERIFY(in.fresh);
        QCOMPARE(in.text, QStringLiteral("new"));
        QCOMPARE(in.time.toUTC(), QDateTime(QDate(2026, 6, 1), QTime(8, 30), QTimeZone::UTC));

        r->sms->clear();
        r->be->sendSms(QStringLiteral("+49170777"), QStringLiteral("hello"));
        QTRY_VERIFY(r->sms->count() >= 2);
        QTRY_COMPARE(r->sms->last().at(0).value<SmsInfo>().state, QStringLiteral("sent"));
        const SmsInfo out = r->sms->last().at(0).value<SmsInfo>();
        QVERIFY(!out.incoming);
        QCOMPARE(out.text, QStringLiteral("hello"));
        QCOMPARE(out.number, QStringLiteral("+49170777"));

        r->be->deleteSms(in.id);
        QTRY_VERIFY(r->mm->log.contains(QStringLiteral("Delete:/org/freedesktop/ModemManager1/SMS/10")));
        QTRY_COMPARE(r->smsGone->count(), 1);
    }

    void callsEndWhenServiceVanishes()
    {
        auto r = makeRig();
        waitAvailable(*r);
        const QString p = QStringLiteral("/org/freedesktop/ModemManager1/Call/3");
        r->mm->addCall(p, {{QStringLiteral("State"), uint(4)}, {QStringLiteral("Direction"), uint(2)},
                           {QStringLiteral("Number"), QStringLiteral("1")}});
        QTRY_COMPARE(r->call->count(), 1);
        r->mm->unregisterService();
        QTRY_COMPARE(r->ended->count(), 1);
    }

    // The whole facade on the real backend: ring, answer, hang up; SIM unlock.
    void facadeOnModemManager()
    {
        auto mm = std::make_unique<FakeModemManager>(m_address);
        mm->registerService();
        Telephony *t = Telephony::instance();
        auto *be = new MmTelephony(m_address);
        t->setBackend(be);
        QCOMPARE(t->backend(), QStringLiteral("modemmanager"));
        QTRY_VERIFY(t->available());
        QCOMPARE(t->operatorName(), QStringLiteral("Testnet"));
        QCOMPARE(t->signalBars(), 3);
        QVERIFY(t->roaming());
        QVERIFY(!t->simulateIncomingCall(QStringLiteral("1")));   // mock-only helpers refuse

        QSignalSpy ring(t, &Telephony::incomingCall);
        const QString p = QStringLiteral("/org/freedesktop/ModemManager1/Call/1");
        mm->addCall(p, {{QStringLiteral("State"), uint(3)}, {QStringLiteral("Direction"), uint(1)},
                        {QStringLiteral("Number"), QStringLiteral("+49151555")}});
        QTRY_COMPARE(t->callState(), QStringLiteral("ringing"));
        QCOMPARE(ring.count(), 1);
        t->accept();
        QTRY_COMPARE(t->callState(), QStringLiteral("active"));
        QSignalSpy ended(t, &Telephony::callEnded);
        t->hangup();
        QTRY_COMPARE(t->callState(), QStringLiteral("idle"));
        QCOMPARE(ended.count(), 1);
        QVERIFY(ended.first().at(3).toBool());   // answered

        // SMS arrives -> thread + unread.
        mm->addSms(QStringLiteral("/org/freedesktop/ModemManager1/SMS/1"),
                   {{QStringLiteral("State"), uint(3)}, {QStringLiteral("PduType"), uint(1)},
                    {QStringLiteral("Number"), QStringLiteral("+49151555")}, {QStringLiteral("Text"), QStringLiteral("yo")}});
        QTRY_COMPARE(t->unreadMessages(), 1);
        QCOMPARE(t->threads()->rowCount(), 1);

        // PIN: wrong then right, through the callback-less API and the signal.
        mm->change(kModem, kIModem, {{QStringLiteral("UnlockRequired"), uint(2)}});
        QTRY_VERIFY(t->simLocked());
        QSignalSpy unlocked(t, &Telephony::unlockFinished);
        t->unlockPin(QStringLiteral("9999"));
        QTRY_COMPARE(unlocked.count(), 1);
        QCOMPARE(unlocked.first().at(0).toMap().value(QStringLiteral("retries")).toInt(), 2);
        t->unlockPin(QStringLiteral("1234"));
        QTRY_COMPARE(unlocked.count(), 2);
        QVERIFY(unlocked.last().at(0).toMap().value(QStringLiteral("ok")).toBool());
        QTRY_VERIFY(!t->simLocked());

        // Back to the mock for whoever runs next in this process.
        mm.reset();
    }
};

QTEST_MAIN(TestTelephony)
#include "tst_telephonybackend.moc"
