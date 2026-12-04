// SPDX-License-Identifier: GPL-3.0-or-later
// Issue 11: the shell keeps the time zone it started with. TimeZoneWatcher follows timedate1
// PropertiesChanged(Timezone) (fake timedated on a private bus) and /etc/localtime (a temp link):
// TZ and tzset, Date.timeZoneUpdated() in the QML engine, and Core's Clock shows the new local time.
#include <QDBusConnection>
#include <QFile>
#include <QProcess>
#include <QQmlEngine>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "fakedbusobject.h"
#include "session.h"
#include "timezonewatcher.h"

namespace {
// 2027-01-15 12:00:00 UTC (winter in both New York and Berlin)
constexpr qint64 kInstantMs = 1800014400000LL;
}

class TestTimeZoneWatcher : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QByteArray m_oldTz;
    QString m_oldFake;

    static int offsetMinutes() { return QDateTime::fromMSecsSinceEpoch(kInstantMs).offsetFromUtc() / 60; }

private Q_SLOTS:
    void initTestCase()
    {
        m_oldTz = qgetenv("TZ");
        m_oldFake = Session::instance()->fakeTime();
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        if (!QFile::exists(QStringLiteral("/usr/share/zoneinfo/America/New_York")))
            QSKIP("no zoneinfo database");
    }
    void cleanupTestCase()
    {
        Session::instance()->setFakeTime(m_oldFake);
        if (m_oldTz.isNull())
            qunsetenv("TZ");
        else
            qputenv("TZ", m_oldTz);
        tzset();
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void zoneFromLink()
    {
        QTemporaryDir dir;
        QFile::link(QStringLiteral("/usr/share/zoneinfo/Europe/Berlin"), dir.filePath(QStringLiteral("localtime")));
        QCOMPARE(TimeZoneWatcher::zoneFromLink(dir.filePath(QStringLiteral("localtime"))), QStringLiteral("Europe/Berlin"));
        QCOMPARE(TimeZoneWatcher::zoneFromLink(dir.filePath(QStringLiteral("nothing"))), QString());
        QCOMPARE(TimeZoneWatcher::zoneFromLink(QString()), QString());
    }

    // main() gives the process a TZ entry before any thread exists (never touched when set).
    void primeEnvironmentSetsTzOnlyWhenUnset()
    {
        QTemporaryDir dir;
        const QString link = dir.filePath(QStringLiteral("localtime"));
        QFile::link(QStringLiteral("/usr/share/zoneinfo/Europe/Berlin"), link);
        const QByteArray old = qgetenv("TZ");
        const bool wasSet = qEnvironmentVariableIsSet("TZ");
        qunsetenv("TZ");
        QVERIFY(TimeZoneWatcher::primeEnvironment(link));
        QCOMPARE(qgetenv("TZ"), QByteArray(":Europe/Berlin"));
        QVERIFY(!TimeZoneWatcher::primeEnvironment(link)); // already set
        qunsetenv("TZ");
        QVERIFY(!TimeZoneWatcher::primeEnvironment(dir.filePath(QStringLiteral("missing"))));
        QVERIFY(!qEnvironmentVariableIsSet("TZ")); // unresolvable: left unset
        if (wasSet)
            qputenv("TZ", old);
        tzset();
    }

    // The process-wide offset and the JS engine's Date follow, same zone again does nothing.
    void applyChangesProcessAndEngine()
    {
        TimeZoneWatcher w{QDBusConnection(QString()), QString()};
        QQmlEngine engine;
        w.addEngine(&engine);
        QSignalSpy spy(&w, &TimeZoneWatcher::zoneChanged);
        QVERIFY(w.apply(QStringLiteral("UTC")));
        QCOMPARE(offsetMinutes(), 0);
        const QString js = QStringLiteral("new Date(%1).getTimezoneOffset()").arg(kInstantMs);
        QCOMPARE(engine.evaluate(js).toInt(), 0);
        QVERIFY(w.apply(QStringLiteral("America/New_York")));
        QCOMPARE(offsetMinutes(), -300);
        QCOMPARE(engine.evaluate(js).toInt(), 300);
        QVERIFY(!w.apply(QStringLiteral("America/New_York")));
        QVERIFY(!w.apply(QString()));
        QCOMPARE(spy.count(), 2);
        QCOMPARE(qgetenv("TZ"), QByteArray(":America/New_York"));
        QVERIFY(w.apply(QStringLiteral("UTC")));
    }

    // The signal timedated emits when the zone is set.
    void followsTimedatePropertiesChanged()
    {
        FakeObject td(QStringLiteral("org.freedesktop.timedate1"), QStringLiteral("/org/freedesktop/timedate1"),
                      m_address);
        QVERIFY(td.start());
        QDBusConnection bus = QDBusConnection::connectToBus(m_address, QStringLiteral("tz-client"));
        TimeZoneWatcher w{bus, QString()};
        QVERIFY(w.apply(QStringLiteral("UTC")));
        QSignalSpy spy(&w, &TimeZoneWatcher::zoneChanged);
        td.setProps(QStringLiteral("org.freedesktop.timedate1"), {{QStringLiteral("Timezone"), QStringLiteral("Europe/Berlin")}});
        QTRY_COMPARE(spy.count(), 1);
        QCOMPARE(w.zone(), QStringLiteral("Europe/Berlin"));
        QCOMPARE(offsetMinutes(), 60);
        QDBusConnection::disconnectFromBus(QStringLiteral("tz-client"));
    }

    // Fallback: /etc/localtime replaced by another link.
    void followsLocaltimeLink()
    {
        QTemporaryDir dir;
        const QString link = dir.filePath(QStringLiteral("localtime"));
        QVERIFY(QFile::link(QStringLiteral("/usr/share/zoneinfo/UTC"), link));
        TimeZoneWatcher w{QDBusConnection(QString()), link};
        QCOMPARE(w.zone(), QStringLiteral("UTC"));
        QSignalSpy spy(&w, &TimeZoneWatcher::zoneChanged);
        QVERIFY(QFile::remove(link));
        QVERIFY(QFile::link(QStringLiteral("/usr/share/zoneinfo/America/New_York"), link));
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 3000);
        QCOMPARE(w.zone(), QStringLiteral("America/New_York"));
        QCOMPARE(offsetMinutes(), -300);
        QVERIFY(w.apply(QStringLiteral("UTC")));
    }

    // End to end: the status bar clock text (Core's Clock, frozen at an instant) follows the zone at once.
    void clockFollowsTheZone()
    {
        QQmlEngine engine;
        engine.addImportPath(qEnvironmentVariable("QML_IMPORT_PATH"));
        for (const QString &p : qEnvironmentVariable("QML_IMPORT_PATH").split(QLatin1Char(':'), Qt::SkipEmptyParts))
            engine.addImportPath(p);
        Session::instance()->setFakeTime(QStringLiteral("2027-01-15T12:00:00Z"));
        TimeZoneWatcher w{QDBusConnection(QString()), QString()};
        w.addEngine(&engine);
        QVERIFY(w.apply(QStringLiteral("UTC")));
        QObject *clock = engine.singletonInstance<QObject *>(QStringLiteral("Tessera.Core"), QStringLiteral("Clock"));
        if (!clock)
            QSKIP("Tessera.Core is not importable from here");
        QVERIFY(clock->property("frozen").toBool());
        QVERIFY(w.apply(QStringLiteral("UTC")) == false);
        QMetaObject::invokeMethod(clock, "refresh");
        QCOMPARE(clock->property("time").toString(), QStringLiteral("12:00"));
        QVERIFY(w.apply(QStringLiteral("America/New_York")));
        QCOMPARE(clock->property("time").toString(), QStringLiteral("7:00"));
        QVERIFY(w.apply(QStringLiteral("Europe/Berlin")));
        QVERIFY2(clock->property("time").toString() == QLatin1String("13:00") || clock->property("time").toString() == QLatin1String("1:00"),
                 qPrintable(clock->property("time").toString()));
        QVERIFY(w.apply(QStringLiteral("UTC")));
    }
};

QTEST_MAIN(TestTimeZoneWatcher)
#include "tst_timezonewatcher.moc"
