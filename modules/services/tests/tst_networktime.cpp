// SPDX-License-Identifier: GPL-3.0-or-later
// NetworkTime (device bug P2): the system clock from the cellular network time when NTP is not
// synchronized. A fake ModemManager (Modem.Time) and a fake timedated on a private dbus-daemon:
// SetTime with the network time, nothing while NTP is synchronized or the clock is close, the
// AutomaticTimeSyncEnabled dance (NTP off, SetTime, NTP on), polkit refusal, NetworkTimeChanged and
// a modem whose Time interface appears later; the mock path.
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTest>

#include "mmtelephony.h"
#include "networktime.h"

namespace {
const QString kModemPath = QStringLiteral("/org/freedesktop/ModemManager1/Modem/3");
const QString kTimeIface = QStringLiteral("org.freedesktop.ModemManager1.Modem.Time");
} // namespace

// ModemManager (one modem with a Time interface) and timedated on one connection.
class FakeSystem : public QDBusVirtualObject
{
public:
    explicit FakeSystem(const QString &address)
        : m_bus(QDBusConnection::connectToBus(address, QStringLiteral("fake-system")))
    {
        qDBusRegisterMetaType<MmIfaceMap>();
        qDBusRegisterMetaType<MmObjectMap>();
        m_bus.registerVirtualObject(QStringLiteral("/org/freedesktop"), this, QDBusConnection::SubPath);
    }
    ~FakeSystem() override
    {
        m_bus.unregisterObject(QStringLiteral("/org/freedesktop"));
        QDBusConnection::disconnectFromBus(QStringLiteral("fake-system"));
    }
    bool claim()
    {
        return m_bus.registerService(QStringLiteral("org.freedesktop.timedate1"))
            && m_bus.registerService(QStringLiteral("org.freedesktop.ModemManager1"));
    }

    // state the test pokes
    bool hasTime = true;
    QString networkTime = QStringLiteral("2031-03-04T05:06:07+01:00");
    bool ntpSynced = false;
    bool ntpOn = false;
    bool deny = false;
    QList<qint64> setTimes;   // usec
    QList<bool> setNtps;

    void announce(const QString &time)
    {
        QDBusMessage s = QDBusMessage::createSignal(kModemPath, kTimeIface, QStringLiteral("NetworkTimeChanged"));
        s << time;
        m_bus.send(s);
    }
    void addTimeInterface()
    {
        hasTime = true;
        QDBusMessage s = QDBusMessage::createSignal(QStringLiteral("/org/freedesktop/ModemManager1"),
                                                    QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                                                    QStringLiteral("InterfacesAdded"));
        s << QVariant::fromValue(QDBusObjectPath(kModemPath)) << QVariant::fromValue(MmIfaceMap{{kTimeIface, {}}});
        m_bus.send(s);
    }

    QString introspect(const QString &) const override { return QString(); }

    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &) override
    {
        const QString member = msg.member(), iface = msg.interface();
        if (member == QLatin1String("GetManagedObjects")) {
            MmIfaceMap ifaces{{QStringLiteral("org.freedesktop.ModemManager1.Modem"), {}}};
            if (hasTime)
                ifaces.insert(kTimeIface, {});
            reply(msg, {QVariant::fromValue(MmObjectMap{{QDBusObjectPath(kModemPath), ifaces}})});
            return true;
        }
        if (iface == kTimeIface && member == QLatin1String("GetNetworkTime")) {
            if (!hasTime || networkTime.isEmpty())
                m_bus.send(msg.createErrorReply(QStringLiteral("org.freedesktop.ModemManager1.Error.Core.WrongState"),
                                                QStringLiteral("not registered")));
            else
                reply(msg, {networkTime});
            return true;
        }
        if (member == QLatin1String("Get") && msg.path() == QLatin1String("/org/freedesktop/timedate1")) {
            reply(msg, {QVariant::fromValue(QDBusVariant(ntpSynced))});
            return true;
        }
        if (member == QLatin1String("SetTime")) {
            if (deny)
                m_bus.send(msg.createErrorReply(QStringLiteral("org.freedesktop.DBus.Error.InteractiveAuthorizationRequired"),
                                                QStringLiteral("polkit")));
            else if (ntpOn)
                m_bus.send(msg.createErrorReply(QStringLiteral("org.freedesktop.timedate1.AutomaticTimeSyncEnabled"),
                                                QStringLiteral("Automatic time synchronization is enabled")));
            else {
                setTimes << msg.arguments().value(0).toLongLong();
                reply(msg, {});
            }
            return true;
        }
        if (member == QLatin1String("SetNTP")) {
            setNtps << msg.arguments().value(0).toBool();
            ntpOn = msg.arguments().value(0).toBool();
            reply(msg, {});
            return true;
        }
        return false;
    }

private:
    void reply(const QDBusMessage &msg, const QVariantList &args) { m_bus.send(msg.createReply(args)); }
    QDBusConnection m_bus;
};

class TestNetworkTime : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    int m_n = 0;

    QDBusConnection client() { return QDBusConnection::connectToBus(m_address, QStringLiteral("nt-client%1").arg(++m_n)); }

    static qint64 usec(const QString &iso)
    {
        return QDateTime::fromString(iso, Qt::ISODate).toMSecsSinceEpoch() * 1000;
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void parsesModemManagerTimes()
    {
        QCOMPARE(NetworkTime::parse(QStringLiteral("2026-12-01T10:23:45+01:00")),
                 QDateTime(QDate(2026, 12, 1), QTime(9, 23, 45), QTimeZone::UTC));
        QCOMPARE(NetworkTime::parse(QStringLiteral("2026-12-01T10:23:45+01")),
                 QDateTime(QDate(2026, 12, 1), QTime(9, 23, 45), QTimeZone::UTC));
        QCOMPARE(NetworkTime::parse(QStringLiteral("2026-12-01T10:23:45-0530")),
                 QDateTime(QDate(2026, 12, 1), QTime(15, 53, 45), QTimeZone::UTC));
        QCOMPARE(NetworkTime::parse(QStringLiteral("2026-12-01T10:23:45Z")),
                 QDateTime(QDate(2026, 12, 1), QTime(10, 23, 45), QTimeZone::UTC));
        QCOMPARE(NetworkTime::parse(QStringLiteral("2026-12-01T10:23:45")), // no zone: UTC
                 QDateTime(QDate(2026, 12, 1), QTime(10, 23, 45), QTimeZone::UTC));
        QVERIFY(!NetworkTime::parse(QString()).isValid());
        QVERIFY(!NetworkTime::parse(QStringLiteral("garbage")).isValid());
        QVERIFY(!NetworkTime::parse(QStringLiteral("1970-01-01T00:00:10Z")).isValid()); // a modem without NITZ
    }

    void decides()
    {
        QCOMPARE(NetworkTime::decide(true, 7 * 86400000LL), QStringLiteral("ntp"));
        QCOMPARE(NetworkTime::decide(false, 9000), QStringLiteral("inSync"));
        QCOMPARE(NetworkTime::decide(false, -9000), QStringLiteral("inSync"));
        QCOMPARE(NetworkTime::decide(false, 7 * 86400000LL), QStringLiteral("set"));
        QCOMPARE(NetworkTime::decide(false, -60000), QStringLiteral("set"));
    }

    void setsTheClockWhenNtpIsNotSynchronized()
    {
        FakeSystem sys(m_address);
        QVERIFY(sys.claim());
        NetworkTime nt(client());
        QCOMPARE(nt.backend(), QStringLiteral("modem"));
        QSignalSpy set(&nt, &NetworkTime::timeSet);
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("set"));
        QCOMPARE(sys.setTimes.size(), 1);
        // The network time plus the few ms the round trip took.
        const qint64 want = usec(QStringLiteral("2031-03-04T04:06:07Z"));
        QVERIFY(sys.setTimes.first() >= want && sys.setTimes.first() < want + 2000000);
        QCOMPARE(set.size(), 1);
        QVERIFY(nt.lastOffsetSeconds() > 86400);
        QVERIFY(sys.setNtps.isEmpty());

        // Later announcements: set again.
        sys.announce(QStringLiteral("2031-03-04T06:00:00+01:00"));
        QTRY_COMPARE(sys.setTimes.size(), 2);
    }

    void leavesASynchronizedOrCloseClockAlone()
    {
        FakeSystem sys(m_address);
        sys.ntpSynced = true;
        QVERIFY(sys.claim());
        NetworkTime nt(client());
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("ntp"));
        QVERIFY(sys.setTimes.isEmpty());

        sys.ntpSynced = false;
        sys.announce(QDateTime::currentDateTimeUtc().addSecs(3).toString(Qt::ISODate));
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("inSync"));
        QVERIFY(sys.setTimes.isEmpty());
    }

    void turnsNtpOffAndOnWhenTimedatedInsists()
    {
        FakeSystem sys(m_address);
        sys.ntpOn = true; // NTP service on but not synchronized (no network)
        QVERIFY(sys.claim());
        NetworkTime nt(client());
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("set"));
        QCOMPARE(sys.setTimes.size(), 1);
        QCOMPARE(sys.setNtps, (QList<bool>{false, true}));
        QVERIFY(sys.ntpOn);
    }

    void reportsAPolkitRefusalOnce()
    {
        FakeSystem sys(m_address);
        sys.deny = true;
        QVERIFY(sys.claim());
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("could not set the clock.*set-time")));
        NetworkTime nt(client());
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("denied"));
        sys.announce(QStringLiteral("2031-03-04T07:00:00Z"));
        QTest::qWait(200); // no second warning (the test fails on an unexpected one)
        QCOMPARE(nt.lastResult(), QStringLiteral("denied"));
        QVERIFY(sys.setTimes.isEmpty());
    }

    void modemWithoutTimeYet()
    {
        FakeSystem sys(m_address);
        sys.hasTime = false;
        QVERIFY(sys.claim());
        NetworkTime nt(client());
        QTest::qWait(200);
        QCOMPARE(nt.lastResult(), QString());
        sys.addTimeInterface(); // modem enabled and registered
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("set"));
        QCOMPARE(sys.setTimes.size(), 1);
    }

    void modemManagerStartsLater()
    {
        QDBusConnection c = client();
        NetworkTime nt(c);
        QTest::qWait(100);
        QCOMPARE(nt.lastResult(), QString());
        FakeSystem sys(m_address);
        QVERIFY(sys.claim());
        QTRY_COMPARE(nt.lastResult(), QStringLiteral("set"));
    }

    void mockPathTouchesNothing()
    {
        NetworkTime *nt = NetworkTime::instance();
        QCOMPARE(nt->backend(), QStringLiteral("mock"));
        QSignalSpy set(nt, &NetworkTime::timeSet);
        QCOMPARE(nt->simulateNetworkTime(QStringLiteral("2031-03-04T05:06:07+01:00")), QStringLiteral("set"));
        QCOMPARE(set.size(), 1);
        QCOMPARE(nt->networkTime(), QDateTime(QDate(2031, 3, 4), QTime(4, 6, 7), QTimeZone::UTC));
        QCOMPARE(nt->simulateNetworkTime(QDateTime::currentDateTimeUtc().toString(Qt::ISODate)), QStringLiteral("inSync"));
        QCOMPARE(nt->simulateNetworkTime(QStringLiteral("2031-03-04T05:06:07Z"), true), QStringLiteral("ntp"));
        QCOMPARE(nt->simulateNetworkTime(QStringLiteral("nonsense")), QStringLiteral("invalid"));
        QCOMPARE(set.size(), 1);
    }
};

QTEST_GUILESS_MAIN(TestNetworkTime)
#include "tst_networktime.moc"
