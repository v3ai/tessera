// SPDX-License-Identifier: GPL-3.0-or-later
#include <QElapsedTimer>
#include <QFile>
#include <QRegularExpression>
#include <QImage>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QTest>
#include <QVideoFrame>
#include <QVideoSink>

#include "cameralog.h"
#include "cameramemory.h"
#include "framesettle.h"
#include "pipelinecamera.h"

using framesettle::Detector;
using framesettle::FrameStats;

namespace {

FrameStats stats(double r, double g, double b)
{
    FrameStats s;
    s.valid = true;
    s.r = r;
    s.g = g;
    s.b = b;
    s.luma = 0.299 * r + 0.587 * g + 0.114 * b;
    return s;
}

// The test picture of "test-3a": dark green until the test turns it neutral.
constexpr const char *kNeutral = "4286611584";      // 0xff808080

bool waitFor(const std::function<bool()> &ok, int ms = 10000)
{
    QElapsedTimer t;
    t.start();
    while (!ok() && t.elapsed() < ms)
        QTest::qWait(20);
    return ok();
}

} // namespace

// Start-up of the Camera: the phases are timed and logged, the attempt ladder skips what keeps
// failing, the exposure seed is saved and applied, the settle detector and the snapshot cover.
class TestCameraStartup : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // ---- settle detector (synthetic frame sequences) ----

    void detector_darkToNormal()
    {
        Detector d;
        // Auto exposure walking up from the sensor default: every step is a big change.
        const double luma[] = { 0.02, 0.04, 0.08, 0.16, 0.26, 0.34, 0.38, 0.40, 0.405, 0.40, 0.402, 0.40 };
        int settledAt = -1;
        for (int i = 0; i < 12; ++i) {
            if (d.feed(stats(luma[i], luma[i], luma[i])) && settledAt < 0)
                settledAt = i;
        }
        QVERIFY2(settledAt >= 8, qPrintable(QStringLiteral("settled too early, at frame %1").arg(settledAt)));
        QVERIFY(d.settled());
    }

    void detector_greenToNeutral()
    {
        Detector d;
        // Brightness is fine from the start, the colour walks from green to neutral (AWB).
        const double rg[] = { 0.40, 0.55, 0.70, 0.84, 0.94, 0.99, 1.00, 1.00, 1.00, 1.00 };
        int settledAt = -1;
        for (int i = 0; i < 10; ++i) {
            if (d.feed(stats(0.4 * rg[i], 0.4, 0.4 * rg[i])) && settledAt < 0)
                settledAt = i;
        }
        QVERIFY2(settledAt >= 6, qPrintable(QStringLiteral("settled too early, at frame %1").arg(settledAt)));
    }

    void detector_neverSettlesWhileDarkOrFlickering()
    {
        Detector dark;
        for (int i = 0; i < 40; ++i)
            QVERIFY(!dark.feed(stats(0.02, 0.03, 0.02)));            // steady but still dark
        Detector flicker;
        for (int i = 0; i < 40; ++i)
            QVERIFY(!flicker.feed(stats(i % 2 ? 0.2 : 0.4, 0.3, 0.3)));
        Detector reset;
        for (int i = 0; i < 8; ++i)
            reset.feed(stats(0.4, 0.4, 0.4));
        QVERIFY(reset.settled());
        reset.reset();
        QVERIFY(!reset.settled());
        QCOMPARE(reset.frames(), 0);
    }

    void sample_readsRealFrames()
    {
        QImage image(64, 36, QImage::Format_RGBX8888);
        image.fill(QColor(200, 100, 50));
        const FrameStats s = framesettle::sample(QVideoFrame(image));
        QVERIFY(s.valid);
        QVERIFY2(qAbs(s.r - 200 / 255.0) < 0.02 && qAbs(s.g - 100 / 255.0) < 0.02 && qAbs(s.b - 50 / 255.0) < 0.02,
                 qPrintable(QStringLiteral("%1 %2 %3").arg(s.r).arg(s.g).arg(s.b)));
        QVERIFY(!framesettle::sample(QVideoFrame()).valid);
    }

    // ---- remembered attempts ----

    void arrange_movesFailedToTheEnd()
    {
        const auto mk = [](const char *label) {
            PipelineCamera::Attempt a;
            a.source = QStringLiteral("libcamera");
            a.device = QStringLiteral("cam");
            a.label = QString::fromLatin1(label);
            return a;
        };
        const QList<PipelineCamera::Attempt> list { mk("full 4000x2256"), mk("1280x720"), mk("fit"), mk("any") };
        const auto out = PipelineCamera::arrange(list, { list.at(0).id(), list.at(2).id() });
        QCOMPARE(out.size(), 4);
        QCOMPARE(out.at(0).label, QStringLiteral("1280x720"));
        QCOMPARE(out.at(1).label, QStringLiteral("any"));
        QCOMPARE(out.at(2).label, QStringLiteral("full 4000x2256"));
        QCOMPARE(out.at(3).label, QStringLiteral("fit"));
        QCOMPARE(PipelineCamera::arrange(list, {}).at(0).label, QStringLiteral("full 4000x2256"));
    }

    void adaptiveTimeout_isBounded()
    {
        QCOMPARE(PipelineCamera::adaptiveTimeout(300, 6000), 2500);      // fast camera: not below 2.5 s
        QCOMPARE(PipelineCamera::adaptiveTimeout(1000, 6000), 4000);
        QCOMPARE(PipelineCamera::adaptiveTimeout(5000, 6000), 6000);     // never above the limit
        QCOMPARE(PipelineCamera::adaptiveTimeout(100, 1000), 1000);
    }

    void memory_failuresNeedTwoStartsAndForgive()
    {
        QTemporaryDir dir;
        CameraMemory m(dir.filePath(QStringLiteral("c.conf")));
        m.noteFailed(QStringLiteral("back"), QStringLiteral("a"));
        QVERIFY(m.failedAttempts(QStringLiteral("back")).isEmpty());      // once is not enough
        m.noteFailed(QStringLiteral("back"), QStringLiteral("a"));
        QCOMPARE(m.failedAttempts(QStringLiteral("back")), QStringList { QStringLiteral("a") });
        QVERIFY(m.failedAttempts(QStringLiteral("front")).isEmpty());
        // Old failures are forgotten.
        QVERIFY(m.failedAttempts(QStringLiteral("back"), 2, QDateTime::currentSecsSinceEpoch() + CameraMemory::kFailureMaxAgeSecs + 100).isEmpty());
        m.noteGood(QStringLiteral("back"), QStringLiteral("a"), 700);
        QVERIFY(m.failedAttempts(QStringLiteral("back")).isEmpty());
        QCOMPARE(m.goodAttempt(QStringLiteral("back")), QStringLiteral("a"));
        QCOMPARE(m.goodFirstFrameMs(QStringLiteral("back")), 700);
        CameraMemory::Seed s { 5000, 2.5, 1.7, 1.4 };
        m.saveSeed(QStringLiteral("back.libcamera./base/soc@0/cam"), s);
        QVERIFY(m.seed(QStringLiteral("back.libcamera./base/soc@0/cam")) == s);
        QVERIFY(!m.seed(QStringLiteral("front")).valid());
    }

    // test-large only streams 2592x1944: "fit", "1280x720" and "640x480" fail at once, "any" works.
    // After two starts that went that way the ladder starts with what works.
    void ladder_skipsAttemptsThatKeepFailing()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-large")))
            QSKIP("GStreamer with videotestsrc is not installed");
        QTemporaryDir dir;
        const QString file = dir.filePath(QStringLiteral("camera.conf"));
        int logged[3] = {};
        for (int run = 0; run < 3; ++run) {
            PipelineCamera cam;
            cam.setSource(QStringLiteral("test-large"));
            cam.setMemoryKey(QStringLiteral("back"));
            cam.setMemoryFile(file);
            QVideoSink sink;
            cam.setVideoSink(&sink);
            cam.setActive(true);
            QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
            QVERIFY(cam.attempt().contains(QLatin1String("any")));
            logged[run] = int(cam.attemptLog().size());
            cam.setActive(false);
        }
        QVERIFY2(logged[0] >= 3, "the first start walks the whole ladder");
        QVERIFY2(logged[1] >= 3, "one failure is not yet held against a rung");
        QCOMPARE(logged[2], 0);                      // the third goes straight to the one that works
        CameraMemory m(file);
        QVERIFY(m.goodAttempt(QStringLiteral("back")).endsWith(QLatin1String("|any")));
        QVERIFY(m.goodFirstFrameMs(QStringLiteral("back")) > 0);
    }

    // ---- preview paths ----

    void ladder_previewPaths()
    {
        const QVariantList candidates { QVariantMap { { QStringLiteral("source"), QStringLiteral("libcamera") },
                                                      { QStringLiteral("device"), QStringLiteral("cam") },
                                                      { QStringLiteral("largest"), QSize(4000, 2256) } } };
        const auto cpu = PipelineCamera::ladder(candidates, 1280, QStringLiteral("cpu"));
        const auto fast = PipelineCamera::ladder(candidates, 1280, QStringLiteral("cpu-fast"));
        const auto gpu = PipelineCamera::ladder(candidates, 1280, QStringLiteral("gpu"));
        QCOMPARE(cpu.first().label, QStringLiteral("full 4000x2256"));
        QVERIFY(cpu.first().head.contains(QStringLiteral("videoscale name=fscale add-borders=false !")));
        QVERIFY(cpu.first().recordHead.isEmpty());
        QVERIFY(fast.first().head.contains(QStringLiteral("method=nearest-neighbour")));
        // The gpu path hands the whole frame on (the scene graph scales it), still to the still sink,
        // but a recording is encoded from the scaled copy.
        QVERIFY(!gpu.first().head.contains(QStringLiteral("videoscale")));
        QVERIFY(gpu.first().head.contains(QStringLiteral("appsink name=still")));
        QVERIFY(gpu.first().recordHead.contains(QStringLiteral("videoscale")));
        QCOMPARE(gpu.first().id(), cpu.first().id());
        QCOMPARE(gpu.size(), cpu.size());
    }

    void gpuPath_streamsTheWholeFrameAndStillsWork()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-sensor")))
            QSKIP("GStreamer with videotestsrc, tee and queue is not installed");
        PipelineCamera cam;
        cam.setSource(QStringLiteral("test-sensor"));
        cam.setMaxSize(640);
        cam.setPreviewPath(QStringLiteral("gpu"));
        QVideoSink sink;
        cam.setVideoSink(&sink);
        cam.setActive(true);
        QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
        QVERIFY(cam.attempt().contains(QStringLiteral("full 2592x1944")));
        QVERIFY(cam.fullSizeStills());
        QCOMPARE(cam.frameSize(), QSize(2592, 1944));                  // not scaled on the CPU
        QTemporaryDir dir;
        QSignalSpy saved(&cam, &PipelineCamera::photoSaved);
        cam.capturePhoto(dir.filePath(QStringLiteral("p.jpg")));
        QVERIFY(saved.wait(10000));
        QCOMPARE(QImage(dir.filePath(QStringLiteral("p.jpg"))).size(), QSize(2592, 1944));
        cam.setActive(false);
    }

    // Host measurement, not a check: TESSERA_CAMERA_BENCH=1 prints the CPU cost per frame of each
    // preview path on a 4000x2256 sensor (the Fairphone 4 main camera size) for 5 s each.
    void bench_previewPaths()
    {
        if (qEnvironmentVariable("TESSERA_CAMERA_BENCH") != QLatin1String("1"))
            QSKIP("set TESSERA_CAMERA_BENCH=1 to run the preview path benchmark");
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-sensor-large")))
            QSKIP("GStreamer with videotestsrc is not installed");
        for (const QString &path : { QStringLiteral("cpu"), QStringLiteral("cpu-fast"), QStringLiteral("gpu") }) {
            PipelineCamera cam;
            cam.setSource(QStringLiteral("test-sensor-large"));
            cam.setPreviewPath(path);
            QVideoSink sink;
            cam.setVideoSink(&sink);
            cam.setActive(true);
            QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
            QVERIFY(waitFor([&] { return !cam.phases().filter(QStringLiteral("phase fps-5s")).isEmpty(); }, 9000));
            qInfo().noquote() << "BENCH" << path << cam.frameSize() << cam.phases().filter(QStringLiteral("phase fps-5s")).first();
            cam.setActive(false);
        }
    }

    // ---- timing lines ----

    void phases_areLoggedForEveryStep()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test")))
            QSKIP("GStreamer with videotestsrc is not installed");
        PipelineCamera cam;
        cam.setSource(QStringLiteral("test"));
        QVideoSink sink;
        cam.setVideoSink(&sink);
        cam.setActive(true);
        QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
        QVERIFY(waitFor([&] { return cam.phases().filter(QStringLiteral("phase fps-5s")).size() == 1; }, 9000));
        const QStringList phases = cam.phases();
        qInfo().noquote() << phases.join('\n');
        const QStringList want { "ladder", "attempt-begin", "attempt-linked", "attempt-playing", "first-buffer", "first-frame",
                                 "fps", "fps-5s" };
        int at = -1;
        for (const QString &name : want) {
            const int i = phases.indexOf(QRegularExpression(QStringLiteral("^phase %1 .*").arg(name)));
            QVERIFY2(i > at, qPrintable(QStringLiteral("phase %1 missing or out of order in:\n%2").arg(name, phases.join('\n'))));
            at = i;
        }
        QVERIFY(phases.join(' ').contains(QLatin1String("since start")));
        QVERIFY(phases.join(' ').contains(QLatin1String("CPU")));
        // Five one-second ticks.
        QCOMPARE(phases.filter(QRegularExpression(QStringLiteral("^phase fps \\+"))).size(), 5);
        cam.setActive(false);
    }

    void cameralog_phaseLine()
    {
        const QString line = cameralog::phase(QStringLiteral("probe-begin"), QStringLiteral("(x)"));
        QVERIFY(line.startsWith(QLatin1String("phase probe-begin +")));
        QVERIFY(line.endsWith(QLatin1String("ms since start (x)")));
        QVERIFY(cameralog::sinceStartMs() >= 0);
    }

    // ---- seeded exposure / gain / colour gains ----

    void seed_savedWhenSettledAndAppliedNextTime()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-3a")))
            QSKIP("GStreamer with videotestsrc is not installed");
        QTemporaryDir dir;
        const QString file = dir.filePath(QStringLiteral("camera.conf"));
        {
            PipelineCamera cam;
            cam.setSource(QStringLiteral("test-3a"));
            cam.setMemoryKey(QStringLiteral("back"));
            cam.setMemoryFile(file);
            QVideoSink sink;
            cam.setVideoSink(&sink);
            cam.setActive(true);
            QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
            QCOMPARE(cam.seedState(), QStringLiteral("none"));              // nothing saved yet
            // What the automatic controls reached, then the picture is neutral and steady.
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("xoffset"), QStringLiteral("7777")));
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("yoffset"), QStringLiteral("3")));
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("kt"), QStringLiteral("2")));
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("kx"), QStringLiteral("5")));
            QVERIFY(!cam.settled());
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("foreground-color"), QString::fromLatin1(kNeutral)));
            QVERIFY2(waitFor([&] { return cam.settled(); }), "the neutral picture never settled");
            QVERIFY(cam.phases().join('\n').contains(QLatin1String("phase seed-saved")));
            cam.setActive(false);
        }
        const CameraMemory::Seed saved = CameraMemory(file).seed(QStringLiteral("back.test-3a."));
        QVERIFY(saved.valid());
        QCOMPARE(saved.exposureUs, 7777.0);
        QCOMPARE(saved.gain, 3.0);
        QCOMPARE(saved.redGain, 2.0);
        QCOMPARE(saved.blueGain, 5.0);

        // The next start holds them first (manual), then lets the automatic controls take over.
        PipelineCamera cam;
        cam.setSource(QStringLiteral("test-3a"));
        cam.setMemoryKey(QStringLiteral("back"));
        cam.setMemoryFile(file);
        cam.setSeedFrames(6);
        QVideoSink sink;
        cam.setVideoSink(&sink);
        cam.setActive(true);
        QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
        // (set before the first frame: the element has them from the start)
        QCOMPARE(cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("xoffset")), QStringLiteral("7777"));
        QCOMPARE(cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("yoffset")), QStringLiteral("3"));
        QCOMPARE(cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("kt")), QStringLiteral("2"));
        QCOMPARE(cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("kx")), QStringLiteral("5"));
        QVERIFY(cam.phases().join('\n').contains(QLatin1String("phase seed-applied")));
        const QString manual = cam.seedState() == QLatin1String("applied")
                                   ? cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("animation-mode"))
                                   : QString();
        QVERIFY2(waitFor([&] { return cam.seedState() == QLatin1String("released"); }), "the seed was never released");
        const QString automatic = cam.elementProperty(QStringLiteral("vsrc"), QStringLiteral("animation-mode"));
        QVERIFY(manual.isEmpty() || manual != automatic);
        QCOMPARE(automatic, QStringLiteral("frames"));
        QVERIFY(cam.phases().join('\n').contains(QLatin1String("phase seed-released")));
        cam.setActive(false);
        // The held seed was not saved over the real one (the picture never settled this time).
        QCOMPARE(CameraMemory(file).seed(QStringLiteral("back.test-3a.")).exposureUs, 7777.0);
    }

    // ---- snapshot cover ----

    void cover_snapshotShownUntilSettledThenReleased()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-3a")))
            QSKIP("GStreamer with videotestsrc is not installed");
        QTemporaryDir dir;
        const QString file = dir.filePath(QStringLiteral("camera.conf"));
        const QString snaps = dir.filePath(QStringLiteral("snapshots"));
        const auto make = [&](PipelineCamera &cam, QVideoSink &live, QVideoSink &cover) {
            cam.setSource(QStringLiteral("test-3a"));
            cam.setMemoryKey(QStringLiteral("back"));
            cam.setMemoryFile(file);
            cam.setSnapshotDir(snaps);
            cam.setVideoSink(&live);
            cam.setCoverSink(&cover);
            cam.setSettleTimeout(60000);
        };
        {
            PipelineCamera cam;
            QVideoSink live, cover;
            make(cam, live, cover);
            QVERIFY(!cam.coverVisible());
            cam.setActive(true);
            QVERIFY(cam.coverVisible());                   // from the moment it is switched on
            QVERIFY(!cam.hasSnapshot());                   // the first run has none
            QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
            QTest::qWait(400);
            QVERIFY2(cam.coverVisible(), "the dark green picture must stay covered");
            QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("foreground-color"), QString::fromLatin1(kNeutral)));
            QVERIFY2(waitFor([&] { return !cam.coverVisible(); }), "the cover never went away");
            QVERIFY(cam.settled());
            cam.setActive(false);
            QVERIFY(!cam.coverVisible());
        }
        const QString file0 = snaps + QStringLiteral("/snapshot-back.jpg");
        QVERIFY2(waitFor([&] { return QFile::exists(file0); }, 5000), "no snapshot was saved");
        const QImage saved(file0);
        QVERIFY(!saved.isNull());
        QVERIFY(qMax(saved.width(), saved.height()) <= 480);
        const QColor mid = saved.pixelColor(saved.width() / 2, saved.height() / 2);
        QVERIFY2(qAbs(mid.red() - 128) < 12 && qAbs(mid.green() - 128) < 12, qPrintable(mid.name()));   // the neutral picture

        // Next session: the snapshot is under the cover at once and the cover stays until settled.
        PipelineCamera cam;
        QVideoSink live, cover;
        make(cam, live, cover);
        cam.setActive(true);
        QVERIFY(cam.coverVisible());
        QVERIFY(cam.hasSnapshot());
        QVERIFY(cover.videoFrame().isValid());
        QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
        QTest::qWait(300);
        QVERIFY(cam.coverVisible());
        QVERIFY(cam.setElementProperty(QStringLiteral("vsrc"), QStringLiteral("foreground-color"), QString::fromLatin1(kNeutral)));
        QVERIFY(waitFor([&] { return !cam.coverVisible(); }));
        QVERIFY(cam.phases().join('\n').contains(QLatin1String("phase cover-released")));
        // Stopping a settled camera saves its snapshot on the thread pool. Let that finish before
        // `dir` is removed: a QSaveFile appearing mid-removal makes QTemporaryDir warn ("Unable
        // to remove ...") and the warning fails the test (seen on the arm64 package build).
        cam.setActive(false);
        QThreadPool::globalInstance()->waitForDone(10000);
    }

    void cover_giveUpAfterTheTimeoutWhenThePictureKeepsChanging()
    {
        if (!PipelineCamera::sourceAvailable(QStringLiteral("test-3a")))
            QSKIP("GStreamer with videotestsrc is not installed");
        PipelineCamera cam;
        QVideoSink live, cover;
        cam.setSource(QStringLiteral("test-3a"));
        cam.setVideoSink(&live);
        cam.setCoverSink(&cover);
        cam.setSettleTimeout(300);
        cam.setActive(true);
        QVERIFY(cam.coverVisible());
        QVERIFY2(waitFor([&] { return cam.streaming(); }), qPrintable(cam.errorString()));
        QElapsedTimer t;
        t.start();
        QVERIFY2(waitFor([&] { return !cam.coverVisible(); }, 5000), "the cover must give up");
        QVERIFY(t.elapsed() < 1500);
        QVERIFY(!cam.settled());                           // still dark: only the timeout released it
        QVERIFY(cam.phases().join('\n').contains(QLatin1String("timeout")));
    }
};

QTEST_GUILESS_MAIN(TestCameraStartup)
#include "tst_camerastartup.moc"
