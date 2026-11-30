// SPDX-License-Identifier: GPL-3.0-or-later
// Client-supplied image paths (notification app_icon / image-path, MPRIS artUrl)
// must never block on a FIFO or read an unbounded device.
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

#include "iconresolver.h"
#include "imageprovider.h"

#include <sys/stat.h>

class TestSafeImage : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void fifoIsRejectedWithoutBlocking()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString fifo = dir.filePath(QStringLiteral("icon.png"));
        QVERIFY(::mkfifo(QFile::encodeName(fifo).constData(), 0600) == 0);
        QElapsedTimer t;
        t.start();
        QVERIFY(IconResolver::instance()->find(fifo).isEmpty());
        const QImage tile = TesseraImageProvider::renderAppIcon(fifo, QColor(), QString(), QStringLiteral("X"), 64);
        QVERIFY(!tile.isNull());
        QSize sz;
        const QImage art = TesseraImageProvider().requestImage(
            QStringLiteral("file/art?path=") + QString::fromLatin1(QUrl::toPercentEncoding(fifo)), &sz, QSize(88, 88));
        QVERIFY(art.isNull());
        QVERIFY(t.elapsed() < 2000);
    }

    void devicesAndOversizeAreRejected()
    {
        QVERIFY(IconResolver::instance()->find(QStringLiteral("/dev/zero")).isEmpty());
        QVERIFY(IconResolver::instance()->find(QStringLiteral("/dev/null")).isEmpty());
        QTemporaryDir dir;
        const QString big = dir.filePath(QStringLiteral("big.png"));
        QFile f(big);
        QVERIFY(f.open(QIODevice::WriteOnly));
        QVERIFY(f.resize(9 * 1024 * 1024));
        f.close();
        QVERIFY(IconResolver::instance()->find(big).isEmpty());
    }

    void regularImageStillLoads()
    {
        QTemporaryDir dir;
        const QString p = dir.filePath(QStringLiteral("ok.png"));
        QImage img(32, 32, QImage::Format_ARGB32);
        img.fill(Qt::red);
        QVERIFY(img.save(p));
        QCOMPARE(IconResolver::instance()->find(p), p);
        QSize sz;
        const QImage art = TesseraImageProvider().requestImage(
            QStringLiteral("file/art?path=") + QString::fromLatin1(QUrl::toPercentEncoding(p)), &sz, QSize(16, 16));
        QCOMPARE(art.size(), QSize(16, 16));
    }
};

QTEST_MAIN(TestSafeImage)
#include "tst_safeimage.moc"
