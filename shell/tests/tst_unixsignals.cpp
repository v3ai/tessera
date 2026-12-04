// SPDX-License-Identifier: GPL-3.0-or-later
// SIGTERM ends the event loop normally: aboutToQuit runs and the deferred settings are on disk.
#include <QCoreApplication>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>

#include <csignal>

#include "settingsstore.h"
#include "unixsignals.h"

class TestUnixSignals : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void sigtermQuitsAndFlushesSettings()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        auto *store = SettingsStore::instance();
        const QString path = dir.filePath(QStringLiteral("settings.json"));
        store->setPath(path);
        UnixSignals::quitOnTermination();
        QSignalSpy quitting(QCoreApplication::instance(), &QCoreApplication::aboutToQuit);

        // Deferred: the 2 s timer has not fired, nothing is on disk yet.
        store->setValue(QStringLiteral("test.sigterm"), 42, true);
        QVERIFY(!QFile::exists(path));
        QTimer::singleShot(0, [] { ::raise(SIGTERM); });
        QTimer::singleShot(1500, [] { QCoreApplication::exit(99); }); // watchdog, before the 2 s timer
        const int code = QCoreApplication::exec();
        QCOMPARE(code, 0);
        QCOMPARE(quitting.count(), 1);

        QFile f(path);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QVERIFY2(f.readAll().contains("\"sigterm\""), "deferred value flushed on quit");
        store->setPath(QString());
    }
};

QTEST_MAIN(TestUnixSignals)
#include "tst_unixsignals.moc"
