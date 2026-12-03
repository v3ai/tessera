// SPDX-License-Identifier: GPL-3.0-or-later
#include <QCamera>
#include <QImage>
#include <QImageReader>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTransform>

#include "camerasources.h"
#include "gstruntime.h"
#include "pipelinecamera.h"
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

    // Why there is no camera, in words for the screen: nothing there, no permission, software
    // missing, or (a phone whose sensors the kernel cannot drive yet) hardware without a driver.
    void diagnose()
    {
        CameraSources::Facts f;
        QVERIFY(CameraSources::diagnose(f).contains(QLatin1String("No camera was found")));
        f.cameraService = true;     // a PipeWire camera node may still appear: no verdict
        QCOMPARE(CameraSources::diagnose(f), QString());

        // Fairphone 4 without sensor drivers: qcom-camss capture nodes and a media controller,
        // all accessible, the software installed, and no libcamera camera.
        f = {};
        f.deviceNodes = 14;
        f.accessibleNodes = 14;
        f.rawNodes = 12;
        f.mediaController = true;
        f.gstreamer = f.libcameraSource = true;
        f.cameraService = true;
        const QString unsupported = CameraSources::diagnose(f);
        QVERIFY2(unsupported.contains(QLatin1String("kernel")), qPrintable(unsupported));
        QVERIFY(unsupported.contains(QLatin1String("libcamera finds no supported sensor")));

        // The same without access to the nodes (user not in the video group).
        f.accessibleNodes = 0;
        QVERIFY(CameraSources::diagnose(f).contains(QLatin1String("video")));
        QVERIFY(CameraSources::diagnose(f).contains(QLatin1String("not allowed")));

        // ... and with access but without the libcamera GStreamer element.
        f.accessibleNodes = 14;
        f.libcameraSource = false;
        QVERIFY(CameraSources::diagnose(f).contains(QLatin1String("not installed")));
        f.gstreamer = false;
        QVERIFY(CameraSources::diagnose(f).contains(QLatin1String("not installed")));

        // A webcam node that just did not work: nothing particular to say.
        f = {};
        f.deviceNodes = f.accessibleNodes = 2;
        f.gstreamer = f.libcameraSource = true;
        QCOMPARE(CameraSources::diagnose(f), QString());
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

    // The own pipeline's attempts: the sizes the device lists (within maxSize, three at most), then
    // "fit", the fixed ladder (without duplicates) and "any", per candidate source in order.
    void ladder()
    {
        const QVariantList candidates {
            QVariantMap { { QStringLiteral("source"), QStringLiteral("libcamera") },
                          { QStringLiteral("device"), QStringLiteral("/base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a") },
                          { QStringLiteral("sizes"), QVariantList { QSize(4000, 3000), QSize(1920, 1080), QSize(1280, 720),
                                                                    QSize(1600, 1200), QSize(800, 600) } } },
            QVariantMap { { QStringLiteral("source"), QStringLiteral("pipewire") }, { QStringLiteral("device"), QString() } },
        };
        const auto list = PipelineCamera::ladder(candidates, 1920);
        QStringList labels;
        for (const auto &a : list)
            labels << a.source + QLatin1Char(' ') + a.label;
        QCOMPARE(labels, (QStringList { QStringLiteral("libcamera 1920x1080"), QStringLiteral("libcamera 1280x720"),
                                        QStringLiteral("libcamera 1600x1200"), QStringLiteral("libcamera fit"),
                                        QStringLiteral("libcamera 640x480"), QStringLiteral("libcamera any"),
                                        QStringLiteral("pipewire fit"), QStringLiteral("pipewire 1280x720"),
                                        QStringLiteral("pipewire 640x480"), QStringLiteral("pipewire any") }));
        QCOMPARE(list.first().device, QStringLiteral("/base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a"));
        QCOMPARE(list.first().head, QStringLiteral("capsfilter caps=\"video/x-raw,width=(int)1920,height=(int)1080\""));
        QVERIFY(list.at(3).head.contains(QStringLiteral("[16,1920]")));
        // "any" converts and scales to square pixels within the limit.
        QVERIFY(list.at(5).head.startsWith(QStringLiteral("videoconvert")));
        QVERIFY(list.at(5).head.contains(QStringLiteral("pixel-aspect-ratio=(fraction)1/1")));
        // A small limit drops the ladder sizes that do not fit.
        QStringList small;
        for (const auto &a : PipelineCamera::ladder({ candidates.at(1) }, 640))
            small << a.label;
        QCOMPARE(small, (QStringList { QStringLiteral("fit"), QStringLiteral("640x480"), QStringLiteral("any") }));
        QVERIFY(PipelineCamera::ladder({}, 1920).isEmpty());
    }

    void busyErrors()
    {
        const QString res = QStringLiteral("gst-resource-error-quark");
        QVERIFY(PipelineCamera::isBusyError(res, 4, QStringLiteral("x"), QString()));
        QVERIFY(PipelineCamera::isBusyError(QString(), 0, QStringLiteral("Camera '/base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a' is already in use."), QString()));
        QVERIFY(PipelineCamera::isBusyError(QStringLiteral("gst-stream-error-quark"), 1, QStringLiteral("Internal data stream error."),
                                            QStringLiteral("Call to S_FMT failed for YUYV @ 8191x8191: Resource busy")));
        QVERIFY(!PipelineCamera::isBusyError(QStringLiteral("gst-stream-error-quark"), 1, QStringLiteral("Internal data stream error."),
                                             QStringLiteral("streaming stopped, reason not-negotiated (-4)")));
        QVERIFY(!PipelineCamera::isBusyError(res, 3, QStringLiteral("Could not open resource for reading."), QString()));
    }

    void sizesInCaps()
    {
        const QString caps = QStringLiteral(
            "video/x-raw, format=(string)NV12, width=(int)1280, height=(int)720; "
            "video/x-raw, format=(string)BGRx, width=(int)[ 16, 4000, 2 ], height=(int)[ 16, 2256, 2 ]; "
            "video/x-raw, format=(string)NV12, width=(int)4000, height=(int)2256; "
            "video/x-raw, format=(string)BGRx, width=(int)1280, height=(int)720");
        QCOMPARE(gstrt::sizesInCaps(caps), (QList<QSize> { QSize(4000, 2256), QSize(1280, 720) }));
        QVERIFY(gstrt::sizesInCaps(QString()).isEmpty());
    }

    // Forced test source: one candidate, the test pattern.
    void forcedTestCandidates()
    {
        qputenv("TESSERA_CAMERA_PIPELINE", "test");
        CameraSources s;
        s.probe();
        if (s.backend() == QLatin1String("none")) {
            qunsetenv("TESSERA_CAMERA_PIPELINE");
            QSKIP("GStreamer with videotestsrc is not installed");
        }
        QCOMPARE(s.backend(), QStringLiteral("test"));
        const QVariantList c = s.pipelineCandidates(false);
        QCOMPARE(c.size(), 1);
        QCOMPARE(c.first().toMap().value(QStringLiteral("source")).toString(), QStringLiteral("test"));
        QCOMPARE(s.fallback(), QString());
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

    // libcamera's Rotation is a counter-clockwise correction: the FP4 front imx576 reports 90, the
    // back imx582 270 (the same as the fallback for unknown phone sensors: front 270, back 90).
    void sensorRotationIsCounterClockwise()
    {
        QCOMPARE(CameraSources::clockwiseFromSensorRotation(90), 270);
        QCOMPARE(CameraSources::clockwiseFromSensorRotation(270), 90);
        QCOMPARE(CameraSources::clockwiseFromSensorRotation(180), 180);
        QCOMPARE(CameraSources::clockwiseFromSensorRotation(0), 0);
        QCOMPARE(CameraSources::clockwiseFromSensorRotation(-90), 90);

        // A front sensor mounted like the FP4's delivers the scene turned 90 degrees clockwise (a
        // band at the top of the scene arrives on the right); the photo comes out upright again.
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("IMG.png"));
        QImage scene(20, 40, QImage::Format_RGB32);
        scene.fill(Qt::black);
        for (int y = 0; y < 4; ++y)
            for (int x = 0; x < 20; ++x)
                scene.setPixel(x, y, qRgb(255, 0, 0));       // red band along the top
        const QImage captured = scene.transformed(QTransform().rotate(90));
        QCOMPARE(QColor(captured.pixel(38, 10)).red(), 255); // arrives on the right
        QVERIFY(captured.save(path, "PNG"));
        MediaStore store;
        QSignalSpy done(&store, &MediaStore::captureProcessed);
        store.processCapture(path, false, 1.0, 0, CameraSources::clockwiseFromSensorRotation(90));
        QVERIFY(done.wait(5000));
        const QImage out(path);
        QCOMPARE(out.size(), QSize(20, 40));
        QCOMPARE(QColor(out.pixel(10, 1)).red(), 255);
        QCOMPARE(QColor(out.pixel(10, 38)).red(), 0);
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
