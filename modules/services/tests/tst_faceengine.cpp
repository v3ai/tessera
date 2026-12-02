// SPDX-License-Identifier: GPL-3.0-or-later
// FaceEngine (tessera-faced without OpenCV/libcamera, docs/specs/biometrics.md 3.4, 6, 10.2): a fake
// camera and a fake model drive scans and enrolments; the D-Bus surface (caller check, unicast signals)
// runs on a private dbus-daemon. Checks that the camera is closed after every outcome, templates are
// written 0600 and nothing but the template file is ever written.
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QMutex>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include <cmath>

#include <sys/stat.h>

#include "faceengine.h"
#include "fakeface.h"

using namespace FaceCore;

using namespace FakeFace;

class SignalSink : public QObject
{
    Q_OBJECT
public:
    QStringList got;
public Q_SLOTS:
    void onMessage(const QDBusMessage &m) { got << m.arguments().value(1).toString(); }
};

class TestFaceEngine : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;
    QProcess m_daemon;
    QString m_address;
    int m_n = 0;

    QString freshDir() { return m_tmp.filePath(QStringLiteral("d%1").arg(++m_n)); }

    static void writeEnrolled(const QString &path)
    {
        TemplateFile f;
        f.modelSha256 = QStringLiteral("fakesha");
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}});
        QVERIFY(f.save(path));
    }

    struct Rig {
        FakeCamera camera;
        FakeModel *model = nullptr;
        std::unique_ptr<FaceEngine> engine;
        QString path;
        Rig(const QString &templates, std::function<void(FakeModel &)> setup = {})
        {
            auto m = std::make_unique<FakeModel>();
            model = m.get();
            if (setup)
                setup(*m);
            EngineConfig cfg;
            cfg.templatesPath = templates;
            cfg.idleExitMs = 0;
            cfg.embedIntervalMs = 0;
            path = templates;
            engine = std::make_unique<FaceEngine>(&camera, std::move(m), cfg);
        }
        // Pushes one frame and waits until the worker has analysed it.
        bool feed(const QImage &img)
        {
            QSignalSpy done(engine.get(), &FaceEngine::frameAnalyzed);
            camera.push(img);
            return done.wait(2000);
        }
        bool prepare()
        {
            QSignalSpy prepared(engine.get(), &FaceEngine::Prepared);
            engine->Prepare(); // answers at once when the models are already loaded
            return (!prepared.isEmpty() || prepared.wait(2000)) && prepared.first().at(0).toBool();
        }
        // One enrolment scan: 10 frontal frames, then poses round the circle at r = 0.2 until the
        // engine closes the camera (scan complete) or the circle is done.
        void sweep(const QString &who)
        {
            for (int i = 0; i < 10; ++i)
                QVERIFY(feed(frame(who)));
            for (int k = 0; k < 16 && camera.running(); ++k) {
                const double a = k * 22.5 * M_PI / 180;
                QVERIFY(feed(frame(who, 0.2 * std::cos(a), -0.2 * std::sin(a))));
            }
        }
    };

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (m_daemon.waitForStarted() && m_daemon.waitForReadyRead(5000))
            m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
    }
    void cleanupTestCase()
    {
        QDBusConnection::disconnectFromBus(QStringLiteral("fe-engine"));
        QDBusConnection::disconnectFromBus(QStringLiteral("fe-client"));
        QDBusConnection::disconnectFromBus(QStringLiteral("fe-other"));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void infoReportsState()
    {
        const QString dir = freshDir();
        Rig r(dir + QStringLiteral("/templates.json"));
        QVariantMap info = r.engine->GetInfo();
        QCOMPARE(info.value(QStringLiteral("cameraFound")).toBool(), true);
        QCOMPARE(info.value(QStringLiteral("cameraId")).toString(), QStringLiteral("fake-front"));
        QCOMPARE(info.value(QStringLiteral("modelsFound")).toBool(), true);
        QCOMPARE(info.value(QStringLiteral("enrolled")).toBool(), false);
        QCOMPARE(info.value(QStringLiteral("modelId")).toString(), QStringLiteral("sface-2021dec"));
        QVERIFY(r.prepare());
        QVERIFY(r.prepare()); // idempotent
        QCOMPARE(r.model->loads.load(), 1);
        QVERIFY(!r.camera.running()); // Prepare never opens the camera
        r.engine->Release();
        QTRY_VERIFY(!r.model->loaded());
    }

    void scanMatchesAndClosesTheCamera()
    {
        const QString dir = freshDir();
        writeEnrolled(dir + QStringLiteral("/templates.json"));
        Rig r(dir + QStringLiteral("/templates.json"));
        QVERIFY(r.engine->GetInfo().value(QStringLiteral("enrolled")).toBool());
        QVERIFY(r.prepare());
        QSignalSpy states(r.engine.get(), &FaceEngine::ScanState);
        QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
        const uint id = r.engine->Scan({});
        QVERIFY(id > 0);
        QVERIFY(r.camera.running());
        QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(0).toUInt(), id);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("matched"));
        QVERIFY(result.first().at(2).toDouble() > 0.99);
        QVERIFY(!r.camera.running());
        QStringList seen;
        for (const QList<QVariant> &s : states)
            seen << s.at(1).toString();
        QVERIFY(seen.contains(QStringLiteral("faceFound")));
        QCOMPARE(seen.last(), QStringLiteral("matched"));
        QVERIFY(!r.engine->scanning());
    }

    void strangerFailsAndAdaptiveNeedsTheBand()
    {
        const QString dir = freshDir();
        const QString path = dir + QStringLiteral("/templates.json");
        writeEnrolled(path);
        Rig r(path);
        QVERIFY(r.prepare());
        QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
        uint id = r.engine->Scan({{QStringLiteral("timeoutMs"), 600}});
        for (int i = 0; i < 40 && result.isEmpty(); ++i) {
            QVERIFY(r.feed(frame(QStringLiteral("near"))));
            QTest::qWait(25);
        }
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("failed"));
        QVERIFY(std::abs(result.first().at(2).toDouble() - 0.45) < 1e-3);
        QVERIFY(!r.camera.running());
        QVERIFY(!r.engine->AddAdaptive(id + 1)); // another scan
        QVERIFY(r.engine->AddAdaptive(id));
        QVERIFY(!r.engine->AddAdaptive(id)); // used up
        QCOMPARE(r.engine->templates().adaptive.size(), 1);
        TemplateFile onDisk;
        QCOMPARE(TemplateFile::load(path, QStringLiteral("fakesha"), &onDisk), TemplateFile::Loaded);
        QCOMPARE(onDisk.adaptive.size(), 1);

        // A clear stranger (score 0) is never learned.
        result.clear();
        id = r.engine->Scan({{QStringLiteral("timeoutMs"), 600}});
        for (int i = 0; i < 40 && result.isEmpty(); ++i) {
            QVERIFY(r.feed(frame(QStringLiteral("7"))));
            QTest::qWait(25);
        }
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("failed"));
        QVERIFY(!r.engine->AddAdaptive(id));
    }

    void scanOutcomesWithoutAFace()
    {
        const QString dir = freshDir();
        const QString path = dir + QStringLiteral("/templates.json");
        { // not enrolled: noModels at once, the camera never opens
            Rig r(path);
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({});
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("noModels"));
            QCOMPARE(r.camera.starts, 0);
        }
        writeEnrolled(path);
        { // camera held by another app
            Rig r(path);
            r.camera.next = FrameSource::Busy;
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({});
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("cameraBusy"));
        }
        { // models missing on disk
            Rig r(path, [](FakeModel &m) { m.found = false; });
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({});
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("noModels"));
        }
        { // models fail to load
            Rig r(path, [](FakeModel &m) { m.failLoad = true; });
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            QTest::ignoreMessage(QtWarningMsg, "faced: could not load models: broken");
            r.engine->Scan({});
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("noModels"));
            QVERIFY(!r.camera.running());
        }
        { // nobody there
            Rig r(path);
            QVERIFY(r.prepare());
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({{QStringLiteral("noFaceLimitMs"), 500}});
            for (int i = 0; i < 40 && result.isEmpty(); ++i) {
                QVERIFY(r.feed(frame()));
                QTest::qWait(25);
            }
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("noFace"));
            QVERIFY(!r.camera.running());
        }
        { // dark room
            Rig r(path);
            QVERIFY(r.prepare());
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({});
            for (int i = 0; i < 60 && result.isEmpty(); ++i) {
                QVERIFY(r.feed(frame(QString(), 0, 0, 10)));
                QTest::qWait(25);
            }
            QTRY_COMPARE(result.size(), 1);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("tooDark"));
        }
        { // a camera that never delivers: the hard cap closes it
            Rig r(path);
            QVERIFY(r.prepare());
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            r.engine->Scan({{QStringLiteral("maxCameraMs"), 500}});
            QVERIFY(r.camera.running());
            QTRY_COMPARE_WITH_TIMEOUT(result.size(), 1, 3000);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("cameraError"));
            QVERIFY(!r.camera.running());
        }
        { // cancel, and a new Scan cancels the running one
            Rig r(path);
            QVERIFY(r.prepare());
            QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
            const uint a = r.engine->Scan({});
            const uint b = r.engine->Scan({});
            QCOMPARE(result.size(), 1);
            QCOMPARE(result.first().at(0).toUInt(), a);
            QCOMPARE(result.first().at(1).toString(), QStringLiteral("cancelled"));
            r.engine->CancelScan(a); // stale id: ignored
            QVERIFY(r.engine->scanning());
            r.engine->CancelScan(b);
            QCOMPARE(result.size(), 2);
            QCOMPARE(result.last().at(1).toString(), QStringLiteral("cancelled"));
            QVERIFY(!r.camera.running());
        }
    }

    void blinkIsRequiredWhenAsked()
    {
        const QString dir = freshDir();
        writeEnrolled(dir + QStringLiteral("/templates.json"));
        Rig r(dir + QStringLiteral("/templates.json"));
        QVERIFY(r.prepare());
        QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
        QSignalSpy states(r.engine.get(), &FaceEngine::ScanState);
        r.engine->Scan({{QStringLiteral("requireBlink"), true}});
        QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QVERIFY(result.isEmpty());
        QCOMPARE(states.last().at(1).toString(), QStringLiteral("awaitingBlink"));
        for (int i = 0; i < 4; ++i) // reference patches (open eyes)
            QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QImage shut = frame(QStringLiteral("0"));
        shut.setText(QStringLiteral("eyes"), QStringLiteral("closed"));
        QVERIFY(r.feed(shut));
        QTest::qWait(60);
        QVERIFY(r.feed(shut));
        QTest::qWait(60);
        QVERIFY(r.feed(frame(QStringLiteral("0"))));
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("matched"));
        QCOMPARE(result.first().at(3).toBool(), true);
    }

    void enrolmentWritesOnlyTheTemplateFile()
    {
        const QString dir = freshDir();
        const QString path = dir + QStringLiteral("/face/templates.json");
        Rig r(path);
        QSignalSpy progress(r.engine.get(), &FaceEngine::enrolProgressSent);
        QSignalSpy finished(r.engine.get(), &FaceEngine::enrolFinishedSent);
        QSignalSpy previews(r.engine.get(), &FaceEngine::previewSent);
        QCOMPARE(r.engine->EnrolBeginAlternate(QString()), 0u); // nothing to extend yet
        const uint session = r.engine->EnrolBegin(QString());
        QVERIFY(session > 0);
        QVERIFY(r.camera.running());
        QTRY_VERIFY(r.model->loaded());
        r.sweep(QStringLiteral("0"));
        QCOMPARE(progress.last().at(3).toString(), QStringLiteral("scanComplete"));
        QCOMPARE(progress.last().at(1).toUInt(), 1u);
        QCOMPARE(progress.last().at(2).toByteArray().size(), kMarks);
        QVERIFY(progress.last().at(2).toByteArray().count('\x01') >= 65);
        QVERIFY(!r.camera.running()); // closed between the scans
        r.engine->EnrolNextScan(session);
        QVERIFY(r.camera.running());
        r.sweep(QStringLiteral("0"));
        QCOMPARE(progress.last().at(3).toString(), QStringLiteral("scanComplete"));
        QCOMPARE(progress.last().at(1).toUInt(), 2u);
        QVERIFY(!r.camera.running());
        QVERIFY(!QFile::exists(path)); // nothing written before the commit
        r.engine->EnrolCommit(session);
        QCOMPARE(finished.size(), 1);
        QCOMPARE(finished.first().at(1).toBool(), true);
        QVERIFY(r.engine->GetInfo().value(QStringLiteral("enrolled")).toBool());
        QCOMPARE(r.engine->GetInfo().value(QStringLiteral("templates")).toInt(), 22); // 2 x (3 centre + 8)

        struct stat st;
        QCOMPARE(::stat(QFile::encodeName(path).constData(), &st), 0);
        QCOMPARE(int(st.st_mode & 0777), 0600);
        QCOMPARE(QDir(dir).entryList(QDir::AllEntries | QDir::NoDotAndDotDot), QStringList{"face"});
        QCOMPARE(QDir(dir + QStringLiteral("/face")).entryList(QDir::AllEntries | QDir::NoDotAndDotDot),
                 QStringList{"templates.json"});
        QVERIFY(!previews.isEmpty());
        QVERIFY(previews.first().at(1).toInt() > 100); // a JPEG in memory, sent, never stored

        // SV-4: an alternate appearance adds set 1 and leaves set 0 alone.
        const uint alt = r.engine->EnrolBeginAlternate(QString());
        QVERIFY(alt > 0);
        r.sweep(QStringLiteral("3"));
        r.engine->EnrolNextScan(alt);
        r.sweep(QStringLiteral("3"));
        r.engine->EnrolCommit(alt);
        QCOMPARE(finished.last().at(1).toBool(), true);
        QVERIFY(r.engine->GetInfo().value(QStringLiteral("alternate")).toBool());
        QCOMPARE(r.engine->templates().templates.size(), 44);
        QCOMPARE(best(unit(0), r.engine->templates().matchSet()).score, 1.0);
        QCOMPARE(best(unit(3), r.engine->templates().matchSet()).score, 1.0);

        r.engine->DeleteTemplates();
        QVERIFY(!QFile::exists(path));
        QVERIFY(!r.engine->GetInfo().value(QStringLiteral("enrolled")).toBool());
    }

    void inconsistentSecondScanRestarts()
    {
        const QString dir = freshDir();
        Rig r(dir + QStringLiteral("/templates.json"));
        QSignalSpy progress(r.engine.get(), &FaceEngine::enrolProgressSent);
        QSignalSpy finished(r.engine.get(), &FaceEngine::enrolFinishedSent);
        const uint session = r.engine->EnrolBegin(QString());
        QTRY_VERIFY(r.model->loaded());
        r.sweep(QStringLiteral("0"));
        r.engine->EnrolNextScan(session);
        r.sweep(QStringLiteral("5")); // somebody else
        QStringList guidance;
        for (const QList<QVariant> &p : progress)
            guidance << p.at(3).toString();
        QCOMPARE(guidance.count(QStringLiteral("scanComplete")), 1);
        QVERIFY(guidance.contains(QStringLiteral("inconsistent")));
        QVERIFY(r.camera.running()); // scan 2 starts over
        r.engine->EnrolCommit(session); // not done: the session ends
        QCOMPARE(finished.size(), 1);
        QCOMPARE(finished.first().at(1).toBool(), false);
        QCOMPARE(finished.first().at(2).toString(), QStringLiteral("incomplete"));
        QVERIFY(!r.camera.running());
        QVERIFY(!QFile::exists(dir + QStringLiteral("/templates.json")));
    }

    void enrolCameraBusyAndCancel()
    {
        const QString dir = freshDir();
        Rig r(dir + QStringLiteral("/templates.json"));
        QSignalSpy finished(r.engine.get(), &FaceEngine::enrolFinishedSent);
        r.camera.next = FrameSource::Busy;
        r.engine->EnrolBegin(QString());
        QTRY_COMPARE(finished.size(), 1);
        QCOMPARE(finished.first().at(2).toString(), QStringLiteral("cameraBusy"));
        r.camera.next = FrameSource::Opened;
        const uint s = r.engine->EnrolBegin(QString());
        r.engine->EnrolCancel(s);
        QCOMPARE(finished.size(), 2);
        QCOMPARE(finished.last().at(2).toString(), QStringLiteral("cancelled"));
        QVERIFY(!r.camera.running());
        QVERIFY(!r.engine->enrolling());
    }

    void templatesOfAnotherModelNeedReenrolment()
    {
        const QString dir = freshDir();
        const QString path = dir + QStringLiteral("/templates.json");
        TemplateFile f;
        f.modelSha256 = QStringLiteral("othermodel");
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}});
        QVERIFY(f.save(path));
        QTest::ignoreMessage(QtWarningMsg, "faced: templates were made with another model; set up face unlock again");
        Rig r(path);
        const QVariantMap info = r.engine->GetInfo();
        QCOMPARE(info.value(QStringLiteral("needsReenrol")).toBool(), true);
        QCOMPARE(info.value(QStringLiteral("enrolled")).toBool(), false);
        QSignalSpy result(r.engine.get(), &FaceEngine::ScanResult);
        r.engine->Scan({});
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("noModels"));

        QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup);
        QTest::ignoreMessage(QtWarningMsg, "faced: refusing templates file with wrong owner or permissions (must be 0600)");
        Rig loose(path);
        QVERIFY(loose.engine->needsReenrol());
    }

    // Templates from before frames were turned upright (no "frames" field) came from upside-down
    // faces on the phone: they need a new enrolment.
    void templatesFromTurnedFramesNeedReenrolment()
    {
        const QString path = freshDir() + QStringLiteral("/templates.json");
        TemplateFile f;
        f.modelSha256 = QStringLiteral("fakesha");
        f.frames.clear();
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}});
        QVERIFY(f.save(path));
        QFile raw(path);
        QVERIFY(raw.open(QIODevice::ReadOnly));
        QVERIFY(raw.readAll().contains("\"frames\":\"\""));
        QTest::ignoreMessage(QtWarningMsg,
                             "faced: templates were made from camera frames that were not upright; set up face unlock again");
        Rig r(path);
        QCOMPARE(r.engine->GetInfo().value(QStringLiteral("needsReenrol")).toBool(), true);
        QCOMPARE(r.engine->GetInfo().value(QStringLiteral("enrolled")).toBool(), false);
    }

    // Desktop reproduction of "the face preview is dark and upside down": a drawn face card delivered
    // the way the FP4 front camera delivers it (sideways by its Rotation of 90, or upside down) and
    // at a fifth of the light. The detector must get it upright and lit, the preview must be upright,
    // mirrored once and bright.
    void darkTurnedFramesAreUprightAndLifted_data()
    {
        QTest::addColumn<int>("rotation");
        QTest::newRow("FP4 front: Rotation 90") << 90;
        QTest::newRow("upside down: Rotation 180") << 180;
        QTest::newRow("upright") << 0;
    }
    void darkTurnedFramesAreUprightAndLifted()
    {
        QFETCH(int, rotation);
        FakeCamera camera;
        camera.orient = FramePrep::fromRotation(rotation);
        auto m = std::make_unique<CardModel>();
        CardModel *model = m.get();
        EngineConfig cfg;
        cfg.templatesPath = freshDir() + QStringLiteral("/templates.json");
        cfg.idleExitMs = 0;
        cfg.embedIntervalMs = 0;
        FaceEngine engine(&camera, std::move(m), cfg);
        QSignalSpy previews(&engine, &FaceEngine::previewSent);
        QSignalSpy progress(&engine, &FaceEngine::enrolProgressSent);
        QSignalSpy analysed(&engine, &FaceEngine::frameAnalyzed);

        const QImage card = testCard();
        const QImage raw = asCaptured(card, rotation, 0.2);
        QVERIFY(!CardModel::isFace(raw));                               // as captured: no face to find
        QVERIFY(!CardModel::isFace(FramePrep::upright(raw, camera.orient))); // upright but too dark

        const uint session = engine.EnrolBegin(QString());
        QVERIFY(session > 0);
        QVERIFY(camera.running());
        QTRY_VERIFY(model->loaded());
        for (int i = 0; i < 4; ++i) {
            const int before = int(analysed.size());
            camera.push(raw);
            QTRY_VERIFY(analysed.size() > before);
        }
        QCOMPARE(model->frames.load(), 4);
        QCOMPARE(model->found.load(), 4); // every frame reached the detector upright and lit
        QVERIFY(!progress.isEmpty());
        QCOMPARE(progress.last().at(3).toString(), QStringLiteral("ok"));

        QVERIFY(!previews.isEmpty());
        QImage p;
        QVERIFY(p.loadFromData(previews.last().at(2).toByteArray(), "JPEG"));
        QCOMPARE(p.size(), QSize(240, 240));
        QVERIFY(reddish(p.pixel(240 - 15, 20))); // image-left marker on the right: mirrored once
        QVERIFY(bluish(p.pixel(15, 20)));
        QVERIFY(lumaAt(p, 120, 140) > lumaAt(p, 120 - 22, 110) + 40); // face lighter than an eye
        const double previewLuma = FramePrep::lumaStats(p.convertToFormat(QImage::Format_RGB888)).mean;
        const double rawLuma = FramePrep::lumaStats(raw).mean;
        QVERIFY2(rawLuma < 35 && previewLuma > 85, qPrintable(QStringLiteral("%1 -> %2").arg(rawLuma).arg(previewLuma)));
        engine.EnrolCancel(session);
        QVERIFY(!camera.running());
    }

    // The unlock scan runs on the same corrected frames: a dark sideways face still matches.
    void scanMatchesDarkSidewaysFrames()
    {
        const QString path = freshDir() + QStringLiteral("/templates.json");
        writeEnrolled(path);
        FakeCamera camera;
        camera.orient = FramePrep::fromRotation(90);
        auto m = std::make_unique<CardModel>();
        CardModel *model = m.get();
        EngineConfig cfg;
        cfg.templatesPath = path;
        cfg.idleExitMs = 0;
        cfg.embedIntervalMs = 0;
        FaceEngine engine(&camera, std::move(m), cfg);
        QSignalSpy result(&engine, &FaceEngine::ScanResult);
        QSignalSpy analysed(&engine, &FaceEngine::frameAnalyzed);
        engine.Scan({});
        QVERIFY(camera.running());
        QTRY_VERIFY(model->loaded());
        const QImage raw = asCaptured(testCard(), 90, 0.2);
        for (int i = 0; i < 6 && result.isEmpty(); ++i) {
            const int before = int(analysed.size());
            camera.push(raw);
            QTRY_VERIFY(analysed.size() > before);
        }
        QTRY_COMPARE(result.size(), 1);
        QCOMPARE(result.first().at(1).toString(), QStringLiteral("matched"));
        QVERIFY(model->found.load() >= 2);
        QVERIFY(!camera.running());
    }

    void onlyTheAuthOwnerMayCall()
    {
        if (m_address.isEmpty())
            QSKIP("dbus-daemon not available");
        const QString dir = freshDir();
        Rig r(dir + QStringLiteral("/templates.json"));
        QDBusConnection server = QDBusConnection::connectToBus(m_address, QStringLiteral("fe-engine"));
        QVERIFY(server.isConnected());
        QVERIFY(r.engine->registerOn(server));
        QDBusConnection client = QDBusConnection::connectToBus(m_address, QStringLiteral("fe-client"));
        QDBusConnection other = QDBusConnection::connectToBus(m_address, QStringLiteral("fe-other"));
        auto call = [](QDBusConnection &c, const QString &method, const QVariantList &args = {}) {
            QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.FaceEngine1"),
                                                            QStringLiteral("/org/tessera/FaceEngine1"),
                                                            QStringLiteral("org.tessera.FaceEngine1"), method);
            m.setArguments(args);
            return c.call(m, QDBus::BlockWithGui, 5000);
        };

        QDBusMessage reply = call(client, QStringLiteral("GetInfo"));
        QCOMPARE(reply.type(), QDBusMessage::ErrorMessage);
        QCOMPARE(reply.errorName(), QStringLiteral("org.tessera.FaceEngine1.Error.AccessDenied"));

        QVERIFY(client.registerService(QStringLiteral("org.tessera.Auth1")));
        reply = call(client, QStringLiteral("GetInfo"));
        QCOMPARE(reply.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(qdbus_cast<QVariantMap>(reply.arguments().first()).value(QStringLiteral("cameraId")).toString(),
                 QStringLiteral("fake-front"));
        // Another client stays locked out, also for the destructive calls.
        QCOMPARE(call(other, QStringLiteral("DeleteTemplates")).errorName(),
                 QStringLiteral("org.tessera.FaceEngine1.Error.AccessDenied"));
        QCOMPARE(call(other, QStringLiteral("EnrolBegin"), {other.baseService()}).type(), QDBusMessage::ErrorMessage);
        QVERIFY(!r.engine->enrolling());

        // Scan results go to the caller only (unicast signals).
        SignalSink mine, theirs;
        for (auto [c, rx] : {std::pair{&client, &mine}, std::pair{&other, &theirs}})
            QVERIFY(c->connect(QString(), QStringLiteral("/org/tessera/FaceEngine1"),
                               QStringLiteral("org.tessera.FaceEngine1"), QStringLiteral("ScanResult"), rx,
                               SLOT(onMessage(QDBusMessage))));
        QSignalSpy engineSide(r.engine.get(), &FaceEngine::ScanResult);
        QDBusMessage scan = call(client, QStringLiteral("Scan"), {QVariant::fromValue(QVariantMap())});
        QCOMPARE(scan.type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(engineSide.size(), 1);
        QCOMPARE(engineSide.first().at(1).toString(), QStringLiteral("noModels"));
        QTRY_COMPARE(mine.got, QStringList{QStringLiteral("noModels")});
        QTest::qWait(100);
        QVERIFY(theirs.got.isEmpty());
        r.engine.reset();
        server.unregisterObject(QStringLiteral("/org/tessera/FaceEngine1"));
        client.unregisterService(QStringLiteral("org.tessera.Auth1"));
    }
};

QTEST_GUILESS_MAIN(TestFaceEngine)
#include "tst_faceengine.moc"
