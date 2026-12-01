// SPDX-License-Identifier: GPL-3.0-or-later
// LiveActivityStore (lockscreen spec 13.1, SV-1): the D-Bus round trip on a
// private bus, limits and the lifetime rules with a fake clock.
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QGuiApplication>
#include <QProcess>
#include <QSignalSpy>
#include <QTest>

#include "liveactivitystore.h"
#include "shellstate.h"

// Listens to the store's signals as an app would: on its own bus connection.
class Listener : public QObject
{
    Q_OBJECT
public:
    QList<uint> dismissed;
    QStringList actions;
    bool listen(const QString &address)
    {
        QDBusConnection c = QDBusConnection::connectToBus(address, QStringLiteral("la-client"));
        const QString path = QStringLiteral("/org/tessera/LiveActivities"), iface = QStringLiteral("org.tessera.LiveActivities1");
        return c.connect(QString(), path, iface, QStringLiteral("Dismissed"), this, SLOT(onDismissed(uint)))
            && c.connect(QString(), path, iface, QStringLiteral("ActionInvoked"), this, SLOT(onAction(uint, QString)));
    }
public Q_SLOTS:
    void onDismissed(uint id) { dismissed << id; }
    void onAction(uint, const QString &key) { actions << key; }
};

class TestLiveActivities : public QObject
{
    Q_OBJECT

    QProcess m_daemon;
    QString m_address;
    static constexpr qint64 kHour = 3600LL * 1000;
    static LiveActivityStore *store() { return LiveActivityStore::instance(); }

    // A method call from a separate client connection. Not QDBusInterface: its
    // constructor introspects with a blocking call the in-process server could
    // only answer after a timeout.
    struct Client
    {
        QDBusConnection conn;
        QDBusMessage call(const QString &method, const QVariantList &args) const
        {
            QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.LiveActivities1"),
                                                            QStringLiteral("/org/tessera/LiveActivities"),
                                                            QStringLiteral("org.tessera.LiveActivities1"), method);
            m.setArguments(args);
            return conn.call(m, QDBus::BlockWithGui, 5000);
        }
    };
    Client client() const { return {QDBusConnection::connectToBus(m_address, QStringLiteral("la-client"))}; }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QDBusConnection server = QDBusConnection::connectToBus(m_address, QStringLiteral("la-server"));
        QVERIFY(server.isConnected());
        QVERIFY(store()->registerOnBus(server));
        QVERIFY(store()->onBus());
    }
    void cleanupTestCase()
    {
        QDBusConnection::disconnectFromBus(QStringLiteral("la-client"));
        QDBusConnection::disconnectFromBus(QStringLiteral("la-server"));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }
    void init()
    {
        store()->clear();
        store()->setNow(0);
        ShellState::instance()->reset();
    }

    void roundTripOverDBus()
    {
        const Client iface = client();
        QVERIFY(iface.conn.isConnected());
        QDBusReply<uint> id = iface.call(QStringLiteral("Start"), {QStringLiteral("org.example.timer"),
                                          QStringLiteral("timer"), QVariantMap{{QStringLiteral("title"), QStringLiteral("Tea")}},
                                          QVariantMap{{QStringLiteral("endTime"), qlonglong(123)}}, 0.7, qlonglong(0)});
        QVERIFY2(id.isValid(), qPrintable(id.error().message()));
        QVERIFY(id.value() > 0);
        QCOMPARE(store()->count(), 1);
        QVariantMap a = store()->get(id.value());
        QCOMPARE(a.value(QStringLiteral("template")).toString(), QStringLiteral("timer"));
        QCOMPARE(a.value(QStringLiteral("attributes")).toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Tea"));
        QCOMPARE(a.value(QStringLiteral("phase")).toString(), QStringLiteral("active"));

        QDBusMessage upd = iface.call(QStringLiteral("Update"), {id.value(),
                                       QVariantMap{{QStringLiteral("paused"), true}}, false, qlonglong(0)});
        QCOMPARE(upd.type(), QDBusMessage::ReplyMessage);
        a = store()->get(id.value());
        QCOMPARE(a.value(QStringLiteral("activityState")).toMap().value(QStringLiteral("paused")).toBool(), true);
        QCOMPARE(a.value(QStringLiteral("activityState")).toMap().value(QStringLiteral("endTime")).toLongLong(), 123);

        QDBusMessage end = iface.call(QStringLiteral("End"), {id.value(), QVariantMap{}, qlonglong(0)});
        QCOMPARE(end.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(store()->get(id.value()).value(QStringLiteral("phase")).toString(), QStringLiteral("ended"));

        // the user swipes it away: Dismissed reaches the app
        Listener l;
        QVERIFY(l.listen(m_address));
        store()->dismiss(id.value());
        QTRY_COMPARE(l.dismissed.size(), 1);
        QCOMPARE(l.dismissed.first(), id.value());
        QCOMPARE(store()->count(), 0);
    }
    void actionReachesTheApp()
    {
        Listener l;
        QVERIFY(l.listen(m_address));
        const uint id = store()->start(QStringLiteral("org.example.timer"), QStringLiteral("timer"), {}, {});
        store()->invokeAction(id, QStringLiteral("pause"));
        QTRY_COMPARE(l.actions, QStringList{QStringLiteral("pause")});
    }
    void rejectsOversizedPayload()
    {
        const Client iface = client();
        const QString big(5000, QLatin1Char('x'));
        QDBusMessage r = iface.call(QStringLiteral("Start"), {QStringLiteral("org.example.big"),
                                     QStringLiteral("generic"), QVariantMap{{QStringLiteral("blob"), big}}, QVariantMap{},
                                     0.5, qlonglong(0)});
        QCOMPARE(r.type(), QDBusMessage::ErrorMessage);
        QCOMPARE(r.errorName(), QStringLiteral("org.freedesktop.DBus.Error.InvalidArgs"));
        QCOMPARE(store()->count(), 0);
        // an update that grows past the limit is refused too
        const uint id = store()->start(QStringLiteral("org.example.big"), QStringLiteral("generic"), {}, {});
        QVERIFY(id > 0);
        QVERIFY(!store()->update(id, {{QStringLiteral("blob"), big}}));
        QVERIFY(store()->lastError().contains(QStringLiteral("4096")));
    }
    void rejectsUnknownTemplateAndSixthPerApp()
    {
        QCOMPARE(store()->start(QStringLiteral("a"), QStringLiteral("weather"), {}, {}), 0u);
        for (int i = 0; i < LiveActivityStore::kMaxPerApp; ++i)
            QVERIFY(store()->start(QStringLiteral("org.example.many"), QStringLiteral("generic"), {}, {}) > 0);
        QCOMPARE(store()->start(QStringLiteral("org.example.many"), QStringLiteral("generic"), {}, {}), 0u);
        QVERIFY(store()->start(QStringLiteral("org.example.other"), QStringLiteral("generic"), {}, {}) > 0);
    }
    void staleAndAutoEndWithFakeClock()
    {
        const qint64 t0 = 1'800'000'000'000LL;
        store()->setNow(t0);
        const uint id = store()->start(QStringLiteral("org.example.delivery"), QStringLiteral("progress"), {},
                                       {{QStringLiteral("progress"), 0.1}}, 0.5, 30 * 60 * 1000);
        store()->advanceClock(31 * 60 * 1000);
        QCOMPARE(store()->get(id).value(QStringLiteral("phase")).toString(), QStringLiteral("stale"));
        QVERIFY(store()->get(id).value(QStringLiteral("stale")).toBool());
        // fresh data makes it active again
        QVERIFY(store()->update(id, {{QStringLiteral("progress"), 0.5}}, false, 60 * 60 * 1000));
        QCOMPARE(store()->get(id).value(QStringLiteral("phase")).toString(), QStringLiteral("active"));
        // 8 h after start it ends by itself ...
        store()->setNow(t0 + 8 * kHour);
        QCOMPARE(store()->get(id).value(QStringLiteral("phase")).toString(), QStringLiteral("ended"));
        QVERIFY(!store()->update(id, {{QStringLiteral("progress"), 0.9}}));
        // ... stays for at most 4 h, never past 12 h after start
        store()->setNow(t0 + 12 * kHour - 1);
        QCOMPARE(store()->count(), 1);
        store()->setNow(t0 + 12 * kHour);
        QCOMPARE(store()->count(), 0);
    }
    void endDismissTimes()
    {
        const qint64 t0 = 1'800'000'000'000LL;
        store()->setNow(t0);
        const uint a = store()->start(QStringLiteral("x"), QStringLiteral("generic"), {}, {});
        const uint b = store()->start(QStringLiteral("x"), QStringLiteral("generic"), {}, {});
        const uint c = store()->start(QStringLiteral("x"), QStringLiteral("generic"), {}, {});
        QVERIFY(store()->end(a, {}, -1));                      // immediately
        QVERIFY(store()->get(a).isEmpty());
        QVERIFY(store()->end(b, {}, 10 * 60 * 1000));          // 10 min
        QVERIFY(store()->end(c, {}, 0));                       // default 4 h
        store()->advanceClock(10 * 60 * 1000);
        QVERIFY(store()->get(b).isEmpty());
        QVERIFY(!store()->get(c).isEmpty());
        store()->advanceClock(4 * kHour);
        QVERIFY(store()->get(c).isEmpty());
    }
    void alertWakesALockedScreen()
    {
        const uint id = store()->start(QStringLiteral("org.example.timer"), QStringLiteral("timer"), {}, {});
        QSignalSpy alerted(store(), &LiveActivityStore::alerted);
        QSignalSpy wake(ShellState::instance(), &ShellState::wakeRequested);
        ShellState::instance()->setProperty("locked", false);
        QVERIFY(store()->update(id, {{QStringLiteral("n"), 1}}, true));
        QCOMPARE(alerted.count(), 1);
        QCOMPARE(wake.count(), 0);                       // unlocked: a banner, no wake
        ShellState::instance()->setProperty("locked", true);
        QVERIFY(store()->update(id, {{QStringLiteral("n"), 2}}, true));
        QCOMPARE(wake.count(), 1);
        QCOMPARE(wake.first().at(0).toString(), QStringLiteral("activity"));
        QVERIFY(store()->update(id, {{QStringLiteral("n"), 3}}, false));
        QCOMPARE(wake.count(), 1);                       // quiet updates never wake
        ShellState::instance()->reset();
    }
};

QTEST_MAIN(TestLiveActivities)
#include "tst_liveactivities.moc"
