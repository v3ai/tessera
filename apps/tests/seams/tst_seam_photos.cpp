// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: Camera saves pictures, Photos shows them.
//
// Both resolve their folders on their own (XDG pictures directory, "Camera" below it): the test
// gives them a private HOME and lets each find the directory by itself, like on a device. A photo
// "taken" through Camera's MediaStore (newPhotoPath -> write -> processCapture, the capture path)
// must show up in Photos' Library flagged as a camera shot, also while Photos is already running
// and also when the Camera folder did not exist when Photos started (first photo ever).
#include <QImage>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "library.h"
#include "mediastore.h"

class TstSeamPhotos : public QObject
{
    Q_OBJECT
    QTemporaryDir m_home;

    // What Camera does for a capture: a fresh path from the store, the encoded image, then the
    // store's own post-processing.
    QString takePhoto(MediaStore &camera, const QColor &c = Qt::darkCyan)
    {
        const QString path = camera.newPhotoPath(QStringLiteral("jpg"));
        QImage img(64, 48, QImage::Format_RGB32);
        img.fill(c);
        if (path.isEmpty() || !img.save(path, "JPG"))
            return {};
        camera.processCapture(path, false);
        return path;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_home.isValid());
        qputenv("HOME", m_home.path().toUtf8());
        qputenv("XDG_DATA_HOME", (m_home.path() + QStringLiteral("/.local/share")).toUtf8());
        qputenv("XDG_CONFIG_HOME", (m_home.path() + QStringLiteral("/.config")).toUtf8());
        qunsetenv("XDG_PICTURES_DIR");
        qunsetenv("TESSERA_PHOTOS_DIRS");
        qunsetenv("TESSERA_CAMERA_ROOT");
        QVERIFY(!qEnvironmentVariableIsSet("TESSERA_MOCK"));
    }

    void bothAppsAgreeOnTheFolder()
    {
        MediaStore camera;
        QVERIFY(!camera.mock());
        Library *photos = Library::make(this);
        photos->start();
        QVERIFY2(!photos->mock(), "Photos is in mock mode");
        QCOMPARE(QDir::cleanPath(photos->cameraDir()), QDir::cleanPath(camera.photoDir()));
        photos->deleteLater();
    }

    void firstPhotoWhilePhotosIsAlreadyOpenAppearsAndSoDoTheNext()
    {
        // Photos starts first: nothing exists yet on this "fresh install".
        QVERIFY(!QDir(QStringLiteral("%1/Pictures").arg(m_home.path())).exists());
        MediaStore camera;
        Library *photos = Library::make(this);
        QDir().mkpath(QFileInfo(camera.photoDir()).absolutePath());   // ~/Pictures exists (the XDG folder is made at first login)
        photos->start();
        QTRY_VERIFY_WITH_TIMEOUT(photos->ready(), 5000);
        QCOMPARE(photos->count(), 0);

        const QString first = takePhoto(camera);
        QVERIFY(!first.isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(photos->count(), 1, 8000);
        QCOMPARE(photos->cameraCount(), 1);
        QCOMPARE(QFileInfo(photos->photos().first().path).fileName(), QFileInfo(first).fileName());
        QVERIFY(photos->photos().first().camera);

        QTest::qWait(1100);   // distinct file names (one per second)
        const QString second = takePhoto(camera, Qt::darkYellow);
        QVERIFY(!second.isEmpty() && second != first);
        QTRY_COMPARE_WITH_TIMEOUT(photos->count(), 2, 8000);   // the Camera folder is watched from now on
        QCOMPARE(photos->cameraCount(), 2);
        photos->deleteLater();
    }

    void photosOpenedLaterShowsEverythingCameraSaved()
    {
        MediaStore camera;
        Library *photos = Library::make(this);
        photos->start();
        QTRY_VERIFY_WITH_TIMEOUT(photos->ready() && photos->count() == 2, 8000);
        for (const Photo &p : photos->photos()) {
            QVERIFY(p.camera);
            QCOMPARE(p.size, QSize(64, 48));   // the picture itself is readable, not a half-written file
        }
        // The newest Camera shot is what Camera's own thumbnail shows.
        camera.refresh();
        QCOMPARE(QFileInfo(camera.latest().toLocalFile()).canonicalFilePath(), photos->photos().last().path);
        photos->deleteLater();
    }
};

QTEST_MAIN(TstSeamPhotos)
#include "tst_seam_photos.moc"
