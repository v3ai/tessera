// SPDX-License-Identifier: GPL-3.0-or-later
#include <QCamera>
#include <QImage>
#include <QImageReader>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "camerasources.h"
#include "mediastore.h"

// Which camera devices the app may open (never a raw camera-subsystem node), front / back picking,
// rotation and the processed photo rotation.
class TestCameraSources : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void classify_data()
    {
        QTest::addColumn<QString>("description");
        QTest::addColumn<QList<QSize>>("sizes");
        QTest::addColumn<QString>("gstKind");
        QTest::addColumn<QString>("driver");
        QTest::addColumn<bool>("libcamera");
        QTest::addColumn<QString>("expected");
        const QList<QSize> none;
        const QList<QSize> webcam { QSize(640, 480), QSize(1280, 720) };
        const QList<QSize> isp { QSize(1, 1), QSize(8191, 8191) };
        // Seen on the Fairphone 4: the v4l2 nodes of qcom-camss and the libcamera cameras.
        QTest::newRow("camss node") << "Qualcomm Camera Subsystem" << isp << "" << "" << false << "raw";
        QTest::newRow("camss by driver") << "msm_vfe0_rdi0" << webcam << "v4l2" << "qcom-camss" << true << "raw";
        QTest::newRow("isp sizes") << "Some Capture" << isp << "" << "" << false << "raw";
        QTest::newRow("libcamera id") << "/base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a" << none << "" << "" << false << "libcamera";
        QTest::newRow("libcamera camera@") << "/base/soc@0/cci@ac4b000/i2c-bus@0/camera@10" << none << "" << "" << false
                                           << "libcamera";
        QTest::newRow("libcamera by gst") << "imx582" << none << "libcamera" << "" << true << "libcamera";
        QTest::newRow("pipewire by gst") << "Built-in Back Camera" << none << "pipewire" << "" << true << "pipewire";
        QTest::newRow("uvc webcam") << "Integrated Camera: Integrated C" << webcam << "v4l2" << "uvcvideo" << true << "v4l2";
        QTest::newRow("plain webcam") << "USB Camera" << webcam << "" << "" << false << "v4l2";
        QTest::newRow("unknown driver beside libcamera") << "capture" << webcam << "v4l2" << "sun6i-csi" << true << "raw";
        QTest::newRow("other driver beside libcamera") << "capture" << webcam << "v4l2" << "foo-csi" << true << "raw";
        QTest::newRow("other driver alone") << "capture" << webcam << "v4l2" << "foo-csi" << false << "v4l2";
    }
    void classify()
    {
        QFETCH(QString, description);
        QFETCH(QList<QSize>, sizes);
        QFETCH(QString, gstKind);
        QFETCH(QString, driver);
        QFETCH(bool, libcamera);
        QFETCH(QString, expected);
        QCOMPARE(CameraSources::classify(description, sizes, gstKind, driver, libcamera), expected);
    }

    void positionHint()
    {
        QCOMPARE(CameraSources::positionHint(QStringLiteral("Built-in Front Camera"), QString()), 2);
        QCOMPARE(CameraSources::positionHint(QStringLiteral("Built-in Back Camera"), QString()), 1);
        QCOMPARE(CameraSources::positionHint(QStringLiteral("/base/soc@0/cci@ac4b000/i2c-bus@0/camera@10"), QStringLiteral("front")), 2);
        QCOMPARE(CameraSources::positionHint(QStringLiteral("x"), QStringLiteral("back")), 1);
        QCOMPARE(CameraSources::positionHint(QStringLiteral("/base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a"), QString()), 0);
    }

    // Forced choices never touch real devices; "none" leaves nothing to open.
    void forcedNone()
    {
        qputenv("TESSERA_CAMERA_PIPELINE", "none");
        CameraSources s;
        QSignalSpy changed(&s, &CameraSources::changed);
        s.probe();
        QCOMPARE(changed.count(), 1);
        QVERIFY(s.probed());
        QCOMPARE(s.backend(), QStringLiteral("none"));
        QCOMPARE(s.qtDeviceCount(), 0);
        QVERIFY(s.qtDevice(false).isNull());
        QCOMPARE(s.pipelineDevice(true), QString());
        QCOMPARE(s.rotationFor(false), 0);
        qunsetenv("TESSERA_CAMERA_PIPELINE");
    }

    void rotationOverride()
    {
        qputenv("TESSERA_CAMERA_ROTATION", "-90");
        CameraSources s;
        QCOMPARE(s.rotationFor(false), 270);
        qputenv("TESSERA_CAMERA_ROTATION", "450");
        QCOMPARE(s.rotationFor(true), 90);
        qunsetenv("TESSERA_CAMERA_ROTATION");
    }

    void customFocusFlag()
    {
        QVERIFY(CameraSources::hasCustomFocus(int(QCamera::Feature::CustomFocusPoint)));
        QVERIFY(!CameraSources::hasCustomFocus(int(QCamera::Feature::ColorTemperature)));
        QVERIFY(!CameraSources::cameraHasCustomFocus(nullptr));
    }

    // A sideways sensor frame comes out upright: 90 degrees clockwise turns landscape into portrait
    // with the left edge on top.
    void photoRotation()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("IMG.png"));
        QImage img(40, 20, QImage::Format_RGB32);
        img.fill(Qt::black);
        for (int y = 0; y < 20; ++y)
            for (int x = 0; x < 4; ++x)
                img.setPixel(x, y, qRgb(255, 0, 0));        // red band on the left
        QVERIFY(img.save(path, "PNG"));
        MediaStore store;
        QSignalSpy done(&store, &MediaStore::captureProcessed);
        store.processCapture(path, false, 1.0, 0, 90);
        QVERIFY(done.wait(5000));
        QVERIFY(done.at(0).at(1).toBool());
        const QImage out(path);
        QCOMPARE(out.size(), QSize(20, 40));
        QCOMPARE(QColor(out.pixel(10, 1)).red(), 255);      // the left band is now on top
        QCOMPARE(QColor(out.pixel(10, 38)).red(), 0);
    }
};

QTEST_GUILESS_MAIN(TestCameraSources)
#include "tst_camerasources.moc"
