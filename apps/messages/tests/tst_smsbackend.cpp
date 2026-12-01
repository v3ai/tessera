// ModemSmsBackend against a fake org.freedesktop.ModemManager1 on a private dbus-daemon:
// discovery, stored / incoming / multipart messages, sending with delivery reports, and the
// D-Bus subscriptions themselves (the phone logged "Could not connect ... onPropertiesChanged").
#include "smsbackend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTest>
#include <QTimeZone>
#include <memory>

namespace {
const QString kSvc = QStringLiteral("org.freedesktop.ModemManager1");
const QString kRoot = QStringLiteral("/org/freedesktop/ModemManager1");
const QString kModem = QStringLiteral("/org/freedesktop/ModemManager1/Modem/0");
const QString kIModem = QStringLiteral("org.freedesktop.ModemManager1.Modem");
const QString kIMsg = QStringLiteral("org.freedesktop.ModemManager1.Modem.Messaging");
const QString kISms = QStringLiteral("org.freedesktop.ModemManager1.Sms");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kIObjMgr = QStringLiteral("org.freedesktop.DBus.ObjectManager");
using IfaceMap = QMap<QString, QVariantMap>;
using ObjectMap = QMap<QDBusObjectPath, IfaceMap>;

QString smsPath(int n) { return QStringLiteral("/org/freedesktop/ModemManager1/SMS/%1").arg(n); }

QVariantMap rx(const QString &number, const QString &text, uint state = 3)
{
    return {{QStringLiteral("State"), state}, {QStringLiteral("PduType"), uint(1)},
            {QStringLiteral("Number"), number}, {QStringLiteral("Text"), text},
            {QStringLiteral("Timestamp"), QStringLiteral("2026-11-30T09:41:00+01")}};
}
} // namespace

// Just enough ModemManager for the Messages backend.
class FakeMm : public QDBusVirtualObject
{
public:
    explicit FakeMm(const QString &address)
        : m_name(QStringLiteral("fake-mm-%1").arg(quintptr(this)))
        , m_bus(QDBusConnection::connectToBus(address, m_name))
    {
        m_bus.registerVirtualObject(kRoot, this, QDBusConnection::SubPath);
    }
    ~FakeMm() override
    {
        m_bus.unregisterObject(kRoot);
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_name);
    }

    bool messaging = true;                  // the modem exports Messaging
    bool failSend = false;
    QMap<QString, QVariantMap> smss;
    QStringList log;                        // "Member:arg"
    int nextSms = 100;

    bool registerService() { return m_bus.registerService(kSvc); }
    void unregisterService() { m_bus.unregisterService(kSvc); }

    void addSms(const QString &path, const QVariantMap &props, bool received = true)
    {
        smss[path] = props;
        signal(kModem, kIMsg, QStringLiteral("Added"), {QVariant::fromValue(QDBusObjectPath(path)), received});
    }
    void change(const QString &path, const QVariantMap &props)
    {
        for (auto it = props.begin(); it != props.end(); ++it)
            smss[path][it.key()] = it.value();
        signal(path, kIProps, QStringLiteral("PropertiesChanged"), {kISms, props, QStringList()});
    }
    void enableMessaging()
    {
        messaging = true;
        IfaceMap added{{kIMsg, {}}};
        signal(kRoot, kIObjMgr, QStringLiteral("InterfacesAdded"),
               {QVariant::fromValue(QDBusObjectPath(kModem)), QVariant::fromValue(added)});
    }
    void disableMessaging()
    {
        messaging = false;
        signal(kRoot, kIObjMgr, QStringLiteral("InterfacesRemoved"),
               {QVariant::fromValue(QDBusObjectPath(kModem)), QStringList{kIMsg}});
    }

    QString introspect(const QString &) const override { return QString(); }
    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &) override
    {
        const QString path = msg.path(), iface = msg.interface(), member = msg.member();
        const QList<QVariant> a = msg.arguments();
        QString first = a.isEmpty() ? QString() : a.first().toString();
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
        if (iface == kIObjMgr && member == QLatin1String("GetManagedObjects")) {
            IfaceMap ifaces{{kIModem, {}}};
            if (messaging)
                ifaces.insert(kIMsg, {});
            return reply({QVariant::fromValue(ObjectMap{{QDBusObjectPath(kModem), ifaces}})});
        }
        if (iface == kIProps && member == QLatin1String("GetAll") && a.value(0).toString() == kISms) {
            if (!smss.contains(path))
                return error(QStringLiteral("org.freedesktop.DBus.Error.UnknownObject"));
            return reply({smss[path]});
        }
        if (iface == kIMsg && member == QLatin1String("List")) {
            QList<QDBusObjectPath> l;
            for (auto it = smss.cbegin(); it != smss.cend(); ++it)
                l << QDBusObjectPath(it.key());
            return reply({QVariant::fromValue(l)});
        }
        if (iface == kIMsg && member == QLatin1String("Create")) {
            const QString p = smsPath(nextSms++);
            const QVariantMap in = qdbus_cast<QVariantMap>(a.value(0).value<QDBusArgument>());
            log << QStringLiteral("CreateProps:%1|%2|%3").arg(in.value(QStringLiteral("number")).toString(),
                                                              in.value(QStringLiteral("text")).toString(),
                                                              in.value(QStringLiteral("delivery-report-request")).toString());
            addSms(p, {{QStringLiteral("State"), uint(1)}, {QStringLiteral("PduType"), uint(2)},
                       {QStringLiteral("Number"), in.value(QStringLiteral("number"))},
                       {QStringLiteral("Text"), in.value(QStringLiteral("text"))}}, false);
            return reply({QVariant::fromValue(QDBusObjectPath(p))});
        }
        if (iface == kISms && member == QLatin1String("Send") && smss.contains(path)) {
            if (failSend)
                return error(QStringLiteral("org.freedesktop.ModemManager1.Error.MobileEquipment.NetworkNotAllowed"));
            change(path, {{QStringLiteral("State"), uint(5)}});
            return reply();
        }
        if (iface == kIMsg && member == QLatin1String("Delete")) {
            const QString p = a.value(0).value<QDBusObjectPath>().path();
            smss.remove(p);
            signal(kModem, kIMsg, QStringLiteral("Deleted"), {QVariant::fromValue(QDBusObjectPath(p))});
            return reply();
        }
        return false;
    }

private:
    void signal(const QString &path, const QString &iface, const QString &name, const QList<QVariant> &args)
    {
        QDBusMessage s = QDBusMessage::createSignal(path, iface, name);
        s.setArguments(args);
        m_bus.send(s);
    }
    QString m_name;
    QDBusConnection m_bus;
};

class TstSmsBackend : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;

    struct Rig {
        std::unique_ptr<FakeMm> mm;
        std::unique_ptr<ModemSmsBackend> be;
        std::unique_ptr<QSignalSpy> received, finished, delivered;
    };
    std::unique_ptr<Rig> rig(bool registered = true)
    {
        auto r = std::make_unique<Rig>();
        r->mm = std::make_unique<FakeMm>(m_address);
        if (registered)
            r->mm->registerService();
        r->be = std::make_unique<ModemSmsBackend>(m_address);
        r->received = std::make_unique<QSignalSpy>(r->be.get(), &SmsBackend::received);
        r->finished = std::make_unique<QSignalSpy>(r->be.get(), &SmsBackend::sendFinished);
        r->delivered = std::make_unique<QSignalSpy>(r->be.get(), &SmsBackend::delivered);
        r->be->start();
        return r;
    }

private Q_SLOTS:
    void initTestCase()
    {
        qDBusRegisterMetaType<IfaceMap>();
        qDBusRegisterMetaType<ObjectMap>();
        qDBusRegisterMetaType<QList<QDBusObjectPath>>();
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(m_address.startsWith(QLatin1String("unix:")));
    }
    void init()
    {
        // The device log line this backend replaces ("Could not connect ... onPropertiesChanged"),
        // or our own subscription check: either fails the test.
        QTest::failOnWarning(QRegularExpression(QStringLiteral("(?i)could not (connect|subscribe)")));
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void timestamps()
    {
        const QDateTime want(QDate(2026, 11, 30), QTime(8, 41), QTimeZone::UTC);
        QCOMPARE(ModemSmsBackend::parseTimestamp(QStringLiteral("2026-11-30T09:41:00+01")).toUTC(), want);
        QCOMPARE(ModemSmsBackend::parseTimestamp(QStringLiteral("2026-11-30T09:41:00+01:00")).toUTC(), want);
        QCOMPARE(ModemSmsBackend::parseTimestamp(QStringLiteral("2026-11-30T10:11:00+0230")).toUTC(), want.addSecs(-60 * 60));   // 10:11 at +02:30 is 07:41 UTC
        QCOMPARE(ModemSmsBackend::parseTimestamp(QStringLiteral("2026-11-30T06:41:00-02")).toUTC(), want);
        QVERIFY(!ModemSmsBackend::parseTimestamp(QString()).isValid());
        QVERIFY(!ModemSmsBackend::parseTimestamp(QStringLiteral("garbage")).isValid());
    }

    void subscribesAndFindsTheModem()
    {
        auto r = rig();
        QVERIFY(r->be->signalsConnected());
        QTRY_VERIFY(r->be->available());
        QCOMPARE(r->be->modems(), QStringList{kModem});
    }

    void noServiceThenAppearsThenVanishes()
    {
        auto r = rig(false);
        QSignalSpy avail(r->be.get(), &SmsBackend::availableChanged);
        QVERIFY(r->be->signalsConnected());
        QTest::qWait(100);
        QVERIFY(!r->be->available());
        r->mm->registerService();
        QTRY_VERIFY(r->be->available());
        r->mm->unregisterService();
        QTRY_VERIFY(!r->be->available());
        QCOMPARE(avail.count(), 2);
    }

    void messagingAppearsAfterUnlock()
    {
        auto r = rig(false);
        r->mm->messaging = false;
        r->mm->registerService();
        QTest::qWait(150);
        QVERIFY(!r->be->available());
        r->mm->enableMessaging();
        QTRY_VERIFY(r->be->available());
        r->mm->disableMessaging();
        QTRY_VERIFY(!r->be->available());
    }

    void storedMessagesAtStart()
    {
        auto mm = std::make_unique<FakeMm>(m_address);
        mm->smss[smsPath(1)] = rx(QStringLiteral("+15550001"), QStringLiteral("while you were away"));
        QVariantMap sent = rx(QStringLiteral("+15550002"), QStringLiteral("old outgoing"), 5);
        mm->smss[smsPath(2)] = sent;
        QVariantMap report = rx(QStringLiteral("+15550003"), QString());
        report[QStringLiteral("PduType")] = uint(3);
        mm->smss[smsPath(3)] = report;
        mm->registerService();
        ModemSmsBackend be(m_address);
        QSignalSpy received(&be, &SmsBackend::received);
        be.start();
        QTRY_COMPARE(received.count(), 1);
        QCOMPARE(received.at(0).at(0).toString(), QStringLiteral("+15550001"));
        QCOMPARE(received.at(0).at(1).toString(), QStringLiteral("while you were away"));
        QCOMPARE(received.at(0).at(2).toLongLong(),
                 QDateTime(QDate(2026, 11, 30), QTime(8, 41), QTimeZone::UTC).toMSecsSinceEpoch());
        QCOMPARE(received.at(0).at(3).toString(), smsPath(1));
        // A sent leftover of an earlier session and a delivery report free their slots.
        QTRY_VERIFY(!mm->smss.contains(smsPath(2)));
        QTRY_VERIFY(!mm->smss.contains(smsPath(3)));
        QVERIFY(mm->smss.contains(smsPath(1)));
        QTest::qWait(100);
        QCOMPARE(received.count(), 1);
    }

    void incomingAndRemove()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        r->mm->addSms(smsPath(7), rx(QStringLiteral("+15557777"), QStringLiteral("hello")));
        QTRY_COMPARE(r->received->count(), 1);
        QCOMPARE(r->received->at(0).at(1).toString(), QStringLiteral("hello"));
        // The same path announced again (e.g. a duplicate Added) is not a second message.
        r->mm->addSms(smsPath(7), rx(QStringLiteral("+15557777"), QStringLiteral("hello")));
        QTest::qWait(150);
        QCOMPARE(r->received->count(), 1);
        // Unknown paths (an earlier ModemManager session) are never deleted; known ones are.
        r->be->remove(smsPath(99));
        r->be->remove(smsPath(7));
        QTRY_VERIFY(!r->mm->smss.contains(smsPath(7)));
        QVERIFY(!r->mm->log.contains(QStringLiteral("Delete:") + smsPath(99)));
    }

    void multipartArrivesOnce()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        r->mm->addSms(smsPath(8), rx(QStringLiteral("+15558888"), QStringLiteral("part one"), 2));
        QTest::qWait(150);
        QCOMPARE(r->received->count(), 0);
        r->mm->smss[smsPath(8)][QStringLiteral("Text")] = QStringLiteral("part one and part two");
        r->mm->change(smsPath(8), {{QStringLiteral("State"), uint(3)}});
        QTRY_COMPARE(r->received->count(), 1);
        QCOMPARE(r->received->at(0).at(1).toString(), QStringLiteral("part one and part two"));
        r->mm->change(smsPath(8), {{QStringLiteral("State"), uint(3)}});
        QTest::qWait(150);
        QCOMPARE(r->received->count(), 1);
    }

    void binaryPayloadGetsAPlaceholder()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        QVariantMap p = rx(QStringLiteral("+15559999"), QString());
        p[QStringLiteral("Data")] = QByteArray("\x01\x02", 2);
        r->mm->addSms(smsPath(9), p);
        QTRY_COMPARE(r->received->count(), 1);
        QVERIFY(r->received->at(0).at(1).toString().startsWith(QLatin1Char('[')));
    }

    void sendThenDeliveryReport()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        r->be->send(QStringLiteral("local-1"), QStringLiteral("+15551234"), QStringLiteral("on my way"));
        QTRY_COMPARE(r->finished->count(), 1);
        QCOMPARE(r->finished->at(0).at(0).toString(), QStringLiteral("local-1"));
        QVERIFY(r->finished->at(0).at(1).toBool());
        const QString path = r->finished->at(0).at(2).toString();
        QCOMPARE(path, smsPath(100));
        QVERIFY(r->mm->log.contains(QStringLiteral("CreateProps:+15551234|on my way|true")));
        QVERIFY(r->mm->log.contains(QStringLiteral("Send:")));
        // Our own message never comes back as received.
        QCOMPARE(r->received->count(), 0);
        r->mm->change(path, {{QStringLiteral("DeliveryState"), uint(0)}});
        QTRY_COMPARE(r->delivered->count(), 1);
        QCOMPARE(r->delivered->at(0).at(0).toString(), QStringLiteral("local-1"));
        QTRY_VERIFY(!r->mm->smss.contains(path));   // the final report frees the slot
    }

    void temporaryReportKeepsTheMessage()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        r->be->send(QStringLiteral("local-2"), QStringLiteral("+15551234"), QStringLiteral("x"));
        QTRY_COMPARE(r->finished->count(), 1);
        const QString path = r->finished->at(0).at(2).toString();
        r->mm->change(path, {{QStringLiteral("DeliveryState"), uint(0x20)}});   // temporary error, still trying
        QTest::qWait(150);
        QVERIFY(r->mm->smss.contains(path));
        QCOMPARE(r->delivered->count(), 0);
        r->mm->change(path, {{QStringLiteral("DeliveryState"), uint(0x41)}});   // permanent error
        QTRY_VERIFY(!r->mm->smss.contains(path));
        QCOMPARE(r->delivered->count(), 0);
    }

    void failedSendIsReportedAndCleanedUp()
    {
        auto r = rig();
        QTRY_VERIFY(r->be->available());
        r->mm->failSend = true;
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("^messages: sending failed")));
        r->be->send(QStringLiteral("local-3"), QStringLiteral("+15551234"), QStringLiteral("nope"));
        QTRY_COMPARE(r->finished->count(), 1);
        QVERIFY(!r->finished->at(0).at(1).toBool());
        QTRY_VERIFY(r->mm->smss.isEmpty());
    }

    void sendWithoutModemFailsAtOnce()
    {
        auto r = rig(false);
        r->be->send(QStringLiteral("local-4"), QStringLiteral("+15551234"), QStringLiteral("x"));
        QTRY_COMPARE(r->finished->count(), 1);
        QVERIFY(!r->finished->at(0).at(1).toBool());
    }
};

QTEST_GUILESS_MAIN(TstSmsBackend)
#include "tst_smsbackend.moc"
