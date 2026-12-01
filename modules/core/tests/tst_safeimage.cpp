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

    // Module assets are Qt resources (":/qt/qml/Tessera/<M>/assets/x.svg"); POSIX open() cannot read
    // them, so the resolver and the provider go through QFile for those (foundations spec 8).
    void resourceIconsRender_data()
    {
        QTest::addColumn<QString>("name");
        QTest::newRow("colon") << QStringLiteral(":/qt/qml/Tessera/Core/assets/glyphs/dot.svg");
        QTest::newRow("qrc") << QStringLiteral("qrc:/qt/qml/Tessera/Core/assets/glyphs/dot.svg");
        QTest::newRow("qrc-triple") << QStringLiteral("qrc:///qt/qml/Tessera/Core/assets/glyphs/dot.svg");
    }
    void resourceIconsRender()
    {
        QFETCH(QString, name);
        QCOMPARE(IconResolver::instance()->find(name), QStringLiteral(":/qt/qml/Tessera/Core/assets/glyphs/dot.svg"));
        QSize sz;
        const QImage img = TesseraImageProvider().requestImage(QStringLiteral("icon/") + name + QStringLiteral("?color=ffffff"),
                                                               &sz, QSize(48, 48));
        QVERIFY(!img.isNull());
        QCOMPARE(img.size(), QSize(48, 48));
        const QColor centre = img.pixelColor(24, 24);
        QCOMPARE(centre.alpha(), 255);
        QCOMPARE(centre.red(), 255);   // recoloured to the requested white
        QCOMPARE(img.pixelColor(1, 1).alpha(), 0);
    }

    void missingResourceIsRejected()
    {
        QVERIFY(IconResolver::instance()->find(QStringLiteral(":/qt/qml/Tessera/Core/assets/glyphs/nope.svg")).isEmpty());
    }

    // Unknown names draw a faint rounded-square outline instead of nothing.
    void unknownIconDrawsPlaceholder()
    {
        const QImage img = TesseraImageProvider::renderSymbolic(QStringLiteral("tessera-no-such-icon-xyz"), Qt::white, QSize(48, 48));
        QCOMPARE(img.size(), QSize(48, 48));
        int opaque = 0;
        for (int y = 0; y < img.height(); ++y)
            for (int x = 0; x < img.width(); ++x)
                opaque += img.pixelColor(x, y).alpha() > 0 ? 1 : 0;
        QVERIFY(opaque > 40);                               // an outline is drawn
        QCOMPARE(img.pixelColor(24, 24).alpha(), 0);        // hollow
        QVERIFY(img.pixelColor(24, 8).alpha() < 255 * 0.4); // faint (tertiary-label alpha)
    }
};

QTEST_MAIN(TestSafeImage)
#include "tst_safeimage.moc"
