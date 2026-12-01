// SPDX-License-Identifier: GPL-3.0-or-later
#include <QBuffer>
#include <QFile>
#include <QImageReader>
#include <QImageWriter>
#include <QImage>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "mediastore.h"

class TestMediaStore : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void paths_data()
    {
        QTest::addColumn<bool>("video");
        QTest::newRow("photo") << false;
        QTest::newRow("video") << true;
    }

    void paths()
    {
        QFETCH(bool, video);
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        MediaStore s;
        s.setRootDir(dir.path());
        const QString p = video ? s.newVideoPath() : s.newPhotoPath();
        QVERIFY(p.startsWith(video ? dir.path() + "/Videos/Camera/VID_" : dir.path() + "/Pictures/Camera/IMG_"));
        QVERIFY(p.endsWith(video ? ".mp4" : ".jpg"));
        QVERIFY(QFileInfo(p).dir().exists());
        // A path that is already taken is never handed out again.
        QVERIFY(QFile(p).open(QIODevice::WriteOnly));
        QVERIFY(p != (video ? s.newVideoPath() : s.newPhotoPath()));
    }

    void namesAreReservedUntilWritten()
    {
        QTemporaryDir dir;
        MediaStore s;
        s.setRootDir(dir.path());
        // Nothing is written between the two calls (the backend saves later): still two names.
        const QString a = s.newPhotoPath();
        const QString b = s.newPhotoPath();
        QVERIFY(a != b);
        QVERIFY(!QFileInfo::exists(a));
        s.release(a);
        QCOMPARE(s.newPhotoPath(), a); // a failed capture gives its name back
    }

    void emptyFilesAreNotTheLatestCapture()
    {
        QTemporaryDir dir;
        MediaStore s;
        s.setRootDir(dir.path());
        const QString p = s.newPhotoPath();
        QVERIFY(QFile(p).open(QIODevice::WriteOnly)); // 0 bytes: still being written
        s.refresh();
        QVERIFY(s.latest().isEmpty());
    }

    void processCaptureCropsZoomsAndRotatesAtomically()
    {
        QTemporaryDir dir;
        MediaStore s;
        s.setRootDir(dir.path());
        QSignalSpy done(&s, &MediaStore::captureProcessed);

        const QString sq = s.newPhotoPath();
        QImage img(80, 60, QImage::Format_RGB32);
        img.fill(Qt::blue);
        QVERIFY(img.save(sq, "JPEG"));
        s.processCapture(sq, true, 1.0);
        QTRY_COMPARE(done.count(), 1);
        QCOMPARE(done.last().at(1).toBool(), true);
        QCOMPARE(QImage(sq).size(), QSize(60, 60));

        const QString zm = s.newPhotoPath();
        QVERIFY(img.save(zm, "JPEG"));
        s.processCapture(zm, false, 2.0);
        QTRY_COMPARE(done.count(), 2);
        QCOMPARE(QImage(zm).size(), QSize(40, 30));

        const QString both = s.newPhotoPath();
        QVERIFY(img.save(both, "JPEG"));
        s.processCapture(both, true, 2.0);
        QTRY_COMPARE(done.count(), 3);
        QCOMPARE(QImage(both).size(), QSize(30, 30));

        const QString plain = s.newPhotoPath();
        QVERIFY(img.save(plain, "JPEG"));
        QFile rf(plain);
        QVERIFY(rf.open(QIODevice::ReadOnly));
        const QByteArray before = rf.readAll();
        rf.close();
        s.processCapture(plain, false, 1.0); // nothing to do: bytes untouched
        QTRY_COMPARE(done.count(), 4);
        QFile f(plain);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), before);

        // No temp files are left behind.
        QCOMPARE(QDir(s.photoDir()).entryList(QDir::Files).size(), 4);

        s.processCapture(dir.path() + "/missing.jpg", true, 1.0);
        QTRY_COMPARE(done.count(), 5);
        QCOMPARE(done.last().at(1).toBool(), false);
    }

    void latestTracksNewestCapture()
    {
        QTemporaryDir dir;
        MediaStore s;
        s.setRootDir(dir.path());
        QVERIFY(s.latest().isEmpty());
        QSignalSpy spy(&s, &MediaStore::latestChanged);

        const QString photo = s.newPhotoPath();
        QImage img(8, 8, QImage::Format_RGB32);
        img.fill(Qt::red);
        QVERIFY(img.save(photo));
        s.refresh();
        QCOMPARE(s.latest(), QUrl::fromLocalFile(photo));
        QVERIFY(!s.latestIsVideo());
        QCOMPARE(spy.count(), 1);

        QTest::qSleep(30);
        const QString vid = s.newVideoPath();
        QVERIFY(s.writePlaceholder(vid));
        QCOMPARE(s.latest(), QUrl::fromLocalFile(vid));
        QVERIFY(s.latestIsVideo());

        s.refresh(); // nothing changed: no extra signal
        QCOMPARE(spy.count(), 2);
    }

    void cropToSquareCentres()
    {
        QTemporaryDir dir;
        MediaStore s;
        s.setRootDir(dir.path());
        const QString p = s.newPhotoPath(QStringLiteral("png"));
        QImage img(40, 30, QImage::Format_RGB32);
        img.fill(Qt::black);
        QVERIFY(img.save(p));
        QVERIFY(s.cropToSquare(p));
        const QImage out(p);
        QCOMPARE(out.width(), 30);
        QCOMPARE(out.height(), 30);
        QVERIFY(s.cropToSquare(p)); // already square: untouched, still ok
        QVERIFY(!s.cropToSquare(dir.path() + "/missing.png"));
    }

    void openInPhotosIsRecordedInMock()
    {
        qputenv("TESSERA_MOCK", "1");
        QTemporaryDir dir;
        MediaStore s;
        QVERIFY(s.mock());
        s.setRootDir(dir.path());
        QSignalSpy spy(&s, &MediaStore::lastOpenedChanged);
        s.openInPhotos(); // empty library: the folder
        QCOMPARE(s.lastOpened(), QUrl::fromLocalFile(s.photoDir()));
        const QUrl f = QUrl::fromLocalFile(dir.path() + "/x.jpg");
        s.openInPhotos(f);
        QCOMPARE(s.lastOpened(), f);
        QCOMPARE(spy.count(), 2);
    }

    void formatDuration()
    {
        MediaStore s;
        QCOMPARE(s.formatDuration(0), QStringLiteral("0:00"));
        QCOMPARE(s.formatDuration(7), QStringLiteral("0:07"));
        QCOMPARE(s.formatDuration(65), QStringLiteral("1:05"));
        QCOMPARE(s.formatDuration(3723), QStringLiteral("1:02:03"));
        QCOMPARE(s.formatDuration(-4), QStringLiteral("0:00"));
    }
};

QTEST_GUILESS_MAIN(TestMediaStore)
#include "tst_mediastore.moc"
