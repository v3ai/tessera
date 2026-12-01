// SPDX-License-Identifier: GPL-3.0-or-later
// Device bug M1: every D-Bus signal connection in the services module must reach a real slot.
// The first device run logged
//   qt.dbus.integration: Could not connect "org.freedesktop.DBus.Properties" to
//   onPropertiesChanged(QString, QVariantMap, QStringList) :
// so PropWatcher (Battery, Display, Rotation, Media) never heard a property change. Every receiver now
// takes a QDBusMessage; this test connects each production slot on a private bus and checks that the
// facades started against fake services recorded no failed connect.
#include <QDBusConnection>
#include <QDBusMessage>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTest>

#include "callaudio.h"
#include "dbuscheck.h"
#include "faceauth.h"
#include "media.h"
#include "mmtelephony.h"
#include "propwatcher.h"

#include "fakemodemmanager.h"

namespace {
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");
}

// A receiver with a plain method (not a slot) and a slot QtDBus cannot demarshal into.
class BadReceiver : public QObject
{
    Q_OBJECT
public:
    Q_INVOKABLE void notASlot(const QDBusMessage &) {}
public Q_SLOTS:
    void pointerArg(QObject *) {}
    void good(const QDBusMessage &) {}
};

class TestDBusSignal : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QDBusConnection m_bus = QDBusConnection(QStringLiteral("dbussignal-test"));

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        qputenv("TESSERA_SESSION_BUS", m_address.toUtf8());
        qputenv("TESSERA_SYSTEM_BUS", m_address.toUtf8());
        m_bus = QDBusConnection::connectToBus(m_address, QStringLiteral("dbussignal-test"));
        QVERIFY(m_bus.isConnected());
        DBusSignal::clearFailures();
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void slotCheckRejectsWhatQtDBusRejects()
    {
        BadReceiver r;
        QVERIFY(DBusSignal::slotUsable(&r, SLOT(good(QDBusMessage))));
        QVERIFY(DBusSignal::slotUsable(&r, "good(const QDBusMessage &)"));
        QVERIFY(!DBusSignal::slotUsable(&r, SLOT(notASlot(QDBusMessage))));
        QVERIFY(!DBusSignal::slotUsable(&r, SLOT(pointerArg(QObject*))));
        QVERIFY(!DBusSignal::slotUsable(&r, SLOT(missing(QDBusMessage))));
    }

    void failedConnectIsRecorded()
    {
        BadReceiver r;
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("Could not connect")));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("D-Bus signal not connected: BadReceiver::missing")));
        QVERIFY(!DBusSignal::connect(m_bus, QString(), QStringLiteral("/x"), kProps, QStringLiteral("PropertiesChanged"),
                                     &r, SLOT(missing(QDBusMessage))));
        QCOMPARE(DBusSignal::failures().size(), 1);
        DBusSignal::clearFailures();
        // A bus that is not connected is not a programming error.
        QVERIFY(!DBusSignal::connect(QDBusConnection(QStringLiteral("nowhere")), QString(), QStringLiteral("/x"), kProps,
                                     QStringLiteral("PropertiesChanged"), &r, SLOT(good(QDBusMessage))));
        QVERIFY(DBusSignal::failures().isEmpty());
    }

    // Every slot string the services module hands to QDBusConnection::connect.
    void productionSlotsAreAccepted()
    {
        PropWatcher pw(m_bus, QStringLiteral("org.example.None"), QStringLiteral("/a"), QStringLiteral("org.example.A"));
        QVERIFY_DBUS_CONNECT(m_bus, QString(), QStringLiteral("/a"), kProps, QStringLiteral("PropertiesChanged"), &pw,
                             SLOT(onPropertiesChanged(QDBusMessage)));

        MmTelephony mm(m_address);
        const char *mmSlots[] = {SLOT(onPropertiesChanged(QDBusMessage)), SLOT(onInterfacesAdded(QDBusMessage)),
                                 SLOT(onInterfacesRemoved(QDBusMessage)), SLOT(onCallAdded(QDBusMessage)),
                                 SLOT(onCallDeleted(QDBusMessage)), SLOT(onSmsAdded(QDBusMessage)),
                                 SLOT(onSmsDeleted(QDBusMessage))};
        for (const char *s : mmSlots)
            QVERIFY_DBUS_CONNECT(m_bus, QString(), QString(), kProps, QStringLiteral("PropertiesChanged"), &mm, s);

        CallAudio ca(true, QString());
        QVERIFY_DBUS_CONNECT(m_bus, QString(), QStringLiteral("/b"), kProps, QStringLiteral("PropertiesChanged"), &ca,
                             SLOT(onPropertiesChanged(QDBusMessage)));

        Media *media = Media::instance();
        QVERIFY_DBUS_CONNECT(m_bus, QString(), QStringLiteral("/org/mpris/MediaPlayer2"),
                             QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Seeked"), media,
                             SLOT(onSeeked()));
        QVERIFY_DBUS_CONNECT(m_bus, QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                             QStringLiteral("org.freedesktop.DBus"), QStringLiteral("NameOwnerChanged"), media,
                             SLOT(onNameOwner(QDBusMessage)));

        // FaceAuth's engine client (unicast FaceEngine1 signals).
        FaceAuth *face = FaceAuth::instance();
        const char *faceSlots[] = {SLOT(onEngineScanState(QDBusMessage)), SLOT(onEngineScanResult(QDBusMessage)),
                                   SLOT(onEnginePrepared(QDBusMessage)), SLOT(onEngineEnrolProgress(QDBusMessage)),
                                   SLOT(onEngineEnrolPreview(QDBusMessage)), SLOT(onEngineEnrolFinished(QDBusMessage))};
        for (const char *s : faceSlots)
            QVERIFY_DBUS_CONNECT(m_bus, QString(), QStringLiteral("/org/tessera/FaceEngine1"),
                                 QStringLiteral("org.tessera.FaceEngine1"), QStringLiteral("ScanResult"), face, s);
    }

    // PropWatcher hears PropertiesChanged (the signal it missed on the device).
    void propWatcherReceivesChanges()
    {
        const QString svc = m_bus.baseService();
        PropWatcher pw(m_bus, svc, QStringLiteral("/obj"), QStringLiteral("org.example.Thing"));
        QSignalSpy changed(&pw, &PropWatcher::changed);
        QDBusMessage s = QDBusMessage::createSignal(QStringLiteral("/obj"), kProps, QStringLiteral("PropertiesChanged"));
        s << QStringLiteral("org.example.Other") << QVariantMap{{QStringLiteral("x"), 1}} << QStringList();
        m_bus.send(s); // another interface: ignored
        QDBusMessage s2 = QDBusMessage::createSignal(QStringLiteral("/obj"), kProps, QStringLiteral("PropertiesChanged"));
        s2 << QStringLiteral("org.example.Thing") << QVariantMap{{QStringLiteral("Level"), 0.5}}
           << QStringList{QStringLiteral("Gone")};
        m_bus.send(s2);
        QTRY_COMPARE(changed.size(), 1);
        QCOMPARE(changed.at(0).at(0).toMap().value(QStringLiteral("Level")).toDouble(), 0.5);
        QCOMPARE(pw.value(QStringLiteral("Level")).toDouble(), 0.5);
        QVERIFY(pw.available());
    }

    // The facades started against a bus record no failed connect.
    void facadesConnectCleanly()
    {
        qDBusRegisterMetaType<MmIfaceMap>();
        qDBusRegisterMetaType<MmObjectMap>();
        FakeModemManager fake(m_address);
        fake.registerService();
        MmTelephony mm(m_address);
        mm.start();
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("callaudiod activation failed")));
        CallAudio ca(false, m_address);
        Media::instance()->startReal();
        Media::instance()->startReal(); // restarting must not stack (or refuse) connections
        QTest::qWait(100);
        QVERIFY_NO_DBUS_CONNECT_FAILURES();
    }
};

QTEST_GUILESS_MAIN(TestDBusSignal)
#include "tst_dbussignal.moc"
