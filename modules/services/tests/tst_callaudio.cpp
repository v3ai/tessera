// SPDX-License-Identifier: GPL-3.0-or-later
// CallAudio must activate callaudiod (a D-Bus-activated service nothing else
// starts) so SelectMode reaches it. Uses a private dbus-daemon whose servicedir
// holds a fake org.mobian_project.CallAudio activation entry.
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QTemporaryDir>
#include <QTest>

#include "callaudio.h"

class TestCallAudio : public QObject
{
    Q_OBJECT
    QTemporaryDir m_dir;
    QProcess m_daemon;
    QString m_address;

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        const QString base = m_dir.path();
        QVERIFY(QDir().mkpath(base + QStringLiteral("/services")));
        auto write = [](const QString &path, const QByteArray &data) {
            QFile f(path);
            if (!f.open(QIODevice::WriteOnly))
                return false;
            f.write(data);
            return true;
        };
        QVERIFY(write(base + QStringLiteral("/services/callaudio.service"),
            ("[D-BUS Service]\nName=org.mobian_project.CallAudio\nExec=/bin/sh -c 'echo started > "
             + base + "/activated; sleep 5'\n").toUtf8()));
        QVERIFY(write(base + QStringLiteral("/bus.conf"),
            ("<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>"
             "<servicedir>" + base + "/services</servicedir>"
             "<policy context=\"default\"><allow send_destination=\"*\" eavesdrop=\"true\"/>"
             "<allow eavesdrop=\"true\"/><allow own=\"*\"/></policy></busconfig>").toUtf8()));
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--config-file=") + base + QStringLiteral("/bus.conf"),
                        QStringLiteral("--nofork"), QStringLiteral("--print-address=1")});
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

    void startsCallaudiodWhenAbsent()
    {
        const QString marker = m_dir.path() + QStringLiteral("/activated");
        QFile::remove(marker);
        CallAudio a(false, m_address);
        // Activation must happen without anyone else touching the service.
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(marker), 5000);
    }
};

QTEST_MAIN(TestCallAudio)
#include "tst_callaudio.moc"
