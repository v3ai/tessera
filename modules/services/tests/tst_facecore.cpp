// SPDX-License-Identifier: GPL-3.0-or-later
// Face unlock maths without OpenCV (docs/specs/biometrics.md 6, 10.2 tst_facecore): matcher, 2-of-3
// rule and track IoU, threshold clamp, pose -> 72-mark coverage from synthetic landmark streams,
// guidance, blink detector, scan state machine, template file (round trip, 0600, model mismatch),
// adaptive templates (FIFO + drift guard) and the alternate appearance set (SV-4).
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

#include <cmath>

#include <sys/stat.h>

#include "facecore.h"

using namespace FaceCore;

namespace {
Vec unit(int axis, float wobble = 0, int wobbleAxis = -1)
{
    Vec v(kDim, 0.0f);
    v[axis] = 1.0f;
    if (wobbleAxis >= 0)
        v[wobbleAxis] = wobble;
    normalize(v);
    return v;
}

// Landmarks of a synthetic face turned by (yaw, pitch) in the units of PoseEstimator (mirrored yaw,
// pitch scaled by 1.5), with the frontal nose ratio 0.55.
Landmarks face(double yaw, double pitch, double roll = 0)
{
    const QPointF re(70, 100), le(130, 100), mr(80, 160), ml(120, 160);
    const QPointF e = (re + le) / 2;
    const double d = 60;
    const double ratio = 0.55 + pitch / 1.5;
    Landmarks l{re, le, QPointF(e.x() - yaw * d, e.y() + ratio * 60), mr, ml};
    if (roll != 0) {
        const double a = roll * M_PI / 180;
        auto rot = [&](QPointF p) {
            const QPointF q = p - e;
            return e + QPointF(q.x() * std::cos(a) - q.y() * std::sin(a), q.x() * std::sin(a) + q.y() * std::cos(a));
        };
        l = {rot(l.rightEye), rot(l.leftEye), rot(l.nose), rot(l.mouthRight), rot(l.mouthLeft)};
    }
    return l;
}

EnrolFrame enrolFrame(double yaw, double pitch, const Vec &emb = {})
{
    EnrolFrame f;
    f.faces = 1;
    f.widthFraction = 0.3;
    f.luma = 120;
    f.landmarks = face(yaw, pitch);
    f.quality = 1.0;
    f.embedding = emb;
    return f;
}
} // namespace

class TestFaceCore : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;

private Q_SLOTS:
    void cosineAndArgmax()
    {
        const Vec a = unit(0), b = unit(1), c = unit(0, 0.5f, 2);
        QCOMPARE(cosine(a, a), 1.0);
        QCOMPARE(cosine(a, b), 0.0);
        QVERIFY(std::abs(cosine(a, c) - 1 / std::sqrt(1.25)) < 1e-6);
        QCOMPARE(cosine(a, Vec(3, 1.0f)), 0.0); // size mismatch
        const Best bst = best(c, {b, a, unit(5)});
        QCOMPARE(bst.index, 1);
        QVERIFY(bst.score > 0.89);
        QCOMPARE(best(a, {}).index, -1);
    }

    void thresholdClamp()
    {
        QCOMPARE(clampThreshold(0.5), 0.5);
        QCOMPARE(clampThreshold(0.2), 0.40);
        QCOMPARE(clampThreshold(0.9), 0.70);
        QCOMPARE(clampThreshold(0.363), 0.40);
        QCOMPARE(clampThreshold(std::nan("")), kDefaultThreshold);
        QCOMPARE(clampThreshold(-1), kDefaultThreshold);
    }

    void twoOfThreeOnOneTrack()
    {
        MatchTracker m(0.5);
        const QRectF a(100, 100, 80, 80), a2(104, 102, 80, 80), far(400, 100, 80, 80);
        QVERIFY(iou(a, a2) > 0.3);
        QVERIFY(iou(a, far) == 0);
        QVERIFY(!m.feed(a, 0.62));
        QVERIFY(!m.feed(a2, 0.31));
        QVERIFY(m.feed(a, 0.55)); // 2 of the last 3
        m.reset();
        QVERIFY(!m.feed(a, 0.7));
        QVERIFY(!m.feed(far, 0.7)); // another face: the track restarts
        QVERIFY(m.feed(far, 0.7));
        MatchTracker n(0.5);
        QVERIFY(!n.feed(a, 0.6));
        QVERIFY(!n.feed(a, 0.2));
        QVERIFY(!n.feed(a, 0.2));
        QVERIFY(!n.feed(a, 0.6)); // only 1 of the last 3
        QVERIFY(n.feed(a, 0.6));
        QCOMPARE(n.bestScore(), 0.6);
    }

    void poseOfSyntheticFaces()
    {
        PoseEstimator pe;
        for (int i = 0; i < 10; ++i)
            pe.estimate(face(0, 0));
        QVERIFY(std::abs(pe.p0() - 0.55) < 1e-9);
        Pose p = pe.estimate(face(0.2, 0));
        QVERIFY(std::abs(p.theta - 0) < 1e-6 || std::abs(p.theta - 360) < 1e-6);
        QVERIFY(std::abs(p.r - 0.2) < 1e-6);
        p = pe.estimate(face(0, -0.2)); // head up
        QVERIFY(std::abs(p.theta - 90) < 1e-6);
        p = pe.estimate(face(-0.2, 0));
        QVERIFY(std::abs(p.theta - 180) < 1e-6);
        p = pe.estimate(face(0, 0.2)); // head down
        QVERIFY(std::abs(p.theta - 270) < 1e-6);
        QVERIFY(std::abs(rollDegrees(face(0, 0, 15)) - 15) < 1e-6);
        QCOMPARE(CoverageRing::markFor(0), 0);
        QCOMPARE(CoverageRing::markFor(359.9), 71);
        QCOMPARE(CoverageRing::octantFor(10), 0);
        QCOMPARE(CoverageRing::octantFor(350), 0);
        QCOMPARE(CoverageRing::octantFor(90), 2);
        QCOMPARE(CoverageRing::octantFor(200), 4);
    }

    void fullCircleCompletesTheRing()
    {
        EnrolScan scan(1);
        scan.start(0);
        qint64 t = 0;
        for (int i = 0; i < 10; ++i)
            scan.feed(enrolFrame(0, 0, unit(0)), t += 33);
        for (int a = 0; a < 360; a += 3) {
            const double r = 0.2, rad = a * M_PI / 180;
            scan.feed(enrolFrame(r * std::cos(rad), -r * std::sin(rad), unit(1)), t += 33);
        }
        QCOMPARE(scan.ring().lit(), kMarks);
        QVERIFY(scan.ring().centre());
        QVERIFY(scan.ring().allOctants());
        QVERIFY(scan.complete(t));
        const QList<Template> tp = scan.templates();
        QCOMPARE(tp.size(), 3 + 8);
        QCOMPARE(tp.first().pose, QStringLiteral("centre"));
        QCOMPARE(scan.guidance(), QStringLiteral("ok"));
        QCOMPARE(scan.ticks().size(), kMarks);
    }

    void missingOctantStalls()
    {
        EnrolScan scan(1);
        scan.start(0);
        qint64 t = 0;
        for (int i = 0; i < 10; ++i)
            scan.feed(enrolFrame(0, 0, unit(0)), t += 33);
        for (int a = 0; a < 360; a += 3) {
            if (a > 150 && a < 210)
                continue; // never turns to the left
            const double rad = a * M_PI / 180;
            scan.feed(enrolFrame(0.2 * std::cos(rad), -0.2 * std::sin(rad), unit(1)), t += 33);
        }
        QVERIFY(!scan.complete(t));
        QVERIFY(!scan.ring().octant(4));
        QCOMPARE(scan.ring().emptiestOctant(), 4);
        for (int i = 0; i < 130; ++i) // 4.3 s more of the same pose: no new mark
            scan.feed(enrolFrame(0.2, 0, unit(1)), t += 33);
        QCOMPARE(scan.guidance(), QStringLiteral("stall:4"));
        QVERIFY(!scan.complete(t)); // not even after 20 s: an octant is missing
    }

    void guidanceOrder()
    {
        FrameStats s;
        s.faces = 0;
        s.noFaceMs = 1000;
        QCOMPARE(guidance(s), QStringLiteral("ok"));
        s.noFaceMs = 1600;
        QCOMPARE(guidance(s), QStringLiteral("noFace"));
        s = FrameStats{1, 0.1, 20, 30, 0, 9000, 2};
        QCOMPARE(guidance(s), QStringLiteral("closer"));
        s.widthFraction = 0.6;
        QCOMPARE(guidance(s), QStringLiteral("farther"));
        s.widthFraction = 0.3;
        QCOMPARE(guidance(s), QStringLiteral("dark"));
        s.luma = 100;
        QCOMPARE(guidance(s), QStringLiteral("level"));
        s.rollDeg = 5;
        s.faces = 2;
        QCOMPARE(guidance(s), QStringLiteral("oneFace"));
        s.faces = 1;
        QCOMPARE(guidance(s), QStringLiteral("stall:2"));
        s.sinceNewMarkMs = 100;
        QCOMPARE(guidance(s), QStringLiteral("ok"));
        QVERIFY(qualityOk(0.2, 10, true));
        QVERIFY(!qualityOk(0.17, 10, true));
        QVERIFY(!qualityOk(0.2, 21, true));
        QVERIFY(!qualityOk(0.2, 0, false));
    }

    void secondScanConsistency()
    {
        const QList<Vec> scan1Centre{unit(0), unit(0, 0.1f, 1)};
        QList<Template> same{{2, QStringLiteral("centre"), 0, unit(0, 0.2f, 3)}};
        QList<Template> other{{2, QStringLiteral("centre"), 0, unit(0, 0.2f, 3)},
                              {2, QStringLiteral("o1"), 0, unit(7)}};
        QVERIFY(EnrolScan::consistent(same, scan1Centre));
        QVERIFY(!EnrolScan::consistent(other, scan1Centre));
        QVERIFY(!EnrolScan::consistent(same, {}));
    }

    void blinkDetector()
    {
        auto run = [](const QList<QPair<double, double>> &series) {
            BlinkDetector b;
            qint64 t = 0;
            bool any = false;
            for (const auto &p : series)
                any = b.feed(p.first, p.second, t += 33) || any;
            return any;
        };
        QList<QPair<double, double>> blink, wink, slow, none;
        for (int i = 0; i < 5; ++i)
            blink << qMakePair(0.95, 0.93);
        for (int i = 0; i < 4; ++i)
            blink << qMakePair(0.30, 0.35); // 130 ms closed
        blink << qMakePair(0.6, 0.65) << qMakePair(0.9, 0.92);
        for (int i = 0; i < 5; ++i)
            wink << qMakePair(0.95, 0.93);
        for (int i = 0; i < 4; ++i)
            wink << qMakePair(0.30, 0.90); // one eye only
        wink << qMakePair(0.9, 0.92);
        for (int i = 0; i < 5; ++i)
            slow << qMakePair(0.95, 0.93);
        for (int i = 0; i < 20; ++i)
            slow << qMakePair(0.2, 0.2); // 660 ms closed: eyes shut, not a blink
        slow << qMakePair(0.9, 0.92);
        for (int i = 0; i < 40; ++i)
            none << qMakePair(0.9 - (i % 3) * 0.05, 0.92);
        QVERIFY(run(blink));
        QVERIFY(!run(wink));
        QVERIFY(!run(slow));
        QVERIFY(!run(none));

        // Reopening too slowly (> 600 ms) does not count either.
        QList<QPair<double, double>> lazy;
        lazy << qMakePair(0.9, 0.9) << qMakePair(0.3, 0.3) << qMakePair(0.3, 0.3);
        for (int i = 0; i < 25; ++i)
            lazy << qMakePair(0.65, 0.65);
        lazy << qMakePair(0.9, 0.9);
        QVERIFY(!run(lazy));
    }

    void eyePatchesAndNcc()
    {
        QList<float> a{1, 2, 3, 4, 5, 6}, b{2, 4, 6, 8, 10, 12}, c{6, 5, 4, 3, 2, 1};
        normalizePatch(a);
        normalizePatch(b);
        normalizePatch(c);
        QVERIFY(std::abs(ncc(a, b) - 1.0) < 1e-6);
        QVERIFY(std::abs(ncc(a, c) + 1.0) < 1e-6);
        EyeReference ref;
        ref.add(a);
        ref.add(b);
        QVERIFY(!ref.ready());
        ref.add(c);
        ref.add(c); // only the first three count
        QVERIFY(ref.ready());
        QCOMPARE(ref.reference().size(), 6);
    }

    void scanMachineMatches()
    {
        ScanMachine m;
        m.start(0);
        const QRectF box(100, 100, 120, 120);
        m.frame(33, {120, false, {}, -1, false});
        QCOMPARE(m.state(), ScanMachine::Searching);
        m.frame(66, {120, true, box, 0.62, false});
        QCOMPARE(m.state(), ScanMachine::FaceFound);
        m.frame(99, {120, true, box, 0.4, false});
        QVERIFY(!m.finished());
        m.frame(132, {120, true, box, 0.58, false});
        QCOMPARE(m.state(), ScanMachine::Matched);
        QCOMPARE(m.bestScore(), 0.62);
    }

    void scanMachineTimeouts()
    {
        { // nobody in front of the camera
            ScanMachine m;
            m.start(0);
            for (qint64 t = 33; t < 3000 && !m.finished(); t += 33)
                m.frame(t, {120, false, {}, -1, false});
            QCOMPARE(m.state(), ScanMachine::NoFace);
        }
        { // a stranger for 4 s: a failed attempt
            ScanMachine m;
            m.start(0);
            for (qint64 t = 33; t < 6000 && !m.finished(); t += 33)
                m.frame(t, {120, true, QRectF(100, 100, 120, 120), (t % 99) ? -1.0 : 0.2, false});
            QCOMPARE(m.state(), ScanMachine::Failed);
        }
        { // a face for less than 500 ms is not an attempt (5.4)
            ScanMachine m;
            m.start(0);
            qint64 t = 33;
            for (; t < 300; t += 33)
                m.frame(t, {120, true, QRectF(100, 100, 120, 120), -1, false});
            for (; t < 7000 && !m.finished(); t += 33)
                m.frame(t, {120, false, {}, -1, false});
            QCOMPARE(m.state(), ScanMachine::NoFace);
        }
        { // too dark for a second
            ScanMachine m;
            m.start(0);
            for (qint64 t = 33; t < 3000 && !m.finished(); t += 33)
                m.frame(t, {20, false, {}, -1, false});
            QCOMPARE(m.state(), ScanMachine::TooDark);
        }
        { // the camera never delivers: the hard cap ends it as a camera error
            ScanMachine m;
            m.start(0);
            m.tick(6001);
            QCOMPARE(m.state(), ScanMachine::CameraError);
        }
        {
            ScanMachine m;
            m.start(0);
            m.cameraFailed(true);
            QCOMPARE(m.state(), ScanMachine::CameraBusy);
            m.cancel(); // a result is final
            QCOMPARE(m.state(), ScanMachine::CameraBusy);
        }
    }

    void scanMachineBlink()
    {
        ScanOptions o;
        o.requireBlink = true;
        const QRectF box(100, 100, 120, 120);
        {
            ScanMachine m(o);
            m.start(0);
            m.frame(33, {120, true, box, 0.7, false});
            m.frame(66, {120, true, box, 0.7, false});
            QCOMPARE(m.state(), ScanMachine::AwaitingBlink);
            QVERIFY(m.wantsBlink());
            m.frame(99, {120, true, box, -1, false});
            m.frame(500, {120, true, box, -1, true});
            QCOMPARE(m.state(), ScanMachine::Matched);
            QVERIFY(m.blinkSeen());
        }
        { // a photo never blinks
            ScanMachine m(o);
            m.start(0);
            m.frame(33, {120, true, box, 0.7, false});
            m.frame(66, {120, true, box, 0.7, false});
            for (qint64 t = 99; t < 5000 && !m.finished(); t += 33)
                m.frame(t, {120, true, box, -1, false});
            QCOMPARE(m.state(), ScanMachine::Failed);
        }
    }

    void meanLumaOfABuffer()
    {
        QByteArray px(16 * 16 * 3, char(100));
        QCOMPARE(int(meanLuma(reinterpret_cast<const uchar *>(px.constData()), 16, 16, 48)), 100);
        QCOMPARE(meanLuma(nullptr, 1, 1, 3), 0.0);
    }

    void templateFileRoundTrip()
    {
        TemplateFile f;
        f.modelSha256 = QStringLiteral("0ba9fbfa");
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}, {1, QStringLiteral("o3"), 0, unit(0, 0.3f, 4)}});
        QVERIFY(f.addAdaptive(unit(0, 0.4f, 9)));
        const QString path = m_tmp.filePath(QStringLiteral("face/templates.json"));
        QVERIFY(f.save(path));
        struct stat st;
        QCOMPARE(::stat(QFile::encodeName(path).constData(), &st), 0);
        QCOMPARE(int(st.st_mode & 0777), 0600);
        QCOMPARE(::stat(QFile::encodeName(m_tmp.filePath(QStringLiteral("face"))).constData(), &st), 0);
        QCOMPARE(int(st.st_mode & 0777), 0700);
        // Only vectors: no image, crop or landmark is ever written.
        QFile raw(path);
        QVERIFY(raw.open(QIODevice::ReadOnly));
        const QByteArray json = raw.readAll();
        QVERIFY(!json.contains("landmark"));
        QVERIFY(!json.contains("image"));
        QCOMPARE(QDir(m_tmp.filePath(QStringLiteral("face"))).entryList(QDir::Files), QStringList{"templates.json"});

        TemplateFile g;
        QCOMPARE(TemplateFile::load(path, QStringLiteral("0ba9fbfa"), &g), TemplateFile::Loaded);
        QCOMPARE(g.templates.size(), 2);
        QCOMPARE(g.templates[1].pose, QStringLiteral("o3"));
        QVERIFY(std::abs(cosine(g.templates[1].vec, f.templates[1].vec) - 1.0) < 1e-6);
        QCOMPARE(g.adaptive.size(), 1);
        QVERIFY(!g.created.isEmpty());

        // Another model: unusable (needs re-enrolment).
        QCOMPARE(TemplateFile::load(path, QStringLiteral("deadbeef"), &g), TemplateFile::ModelMismatch);
        // Readable by others: refused.
        QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadOther);
        QCOMPARE(TemplateFile::load(path, QString(), &g), TemplateFile::BadPermissions);
        QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner);
        QCOMPARE(TemplateFile::load(m_tmp.filePath(QStringLiteral("nope.json")), QString(), &g), TemplateFile::Missing);

        TemplateFile c;
        QVERIFY(!TemplateFile::fromJson("{\"version\":2}", &c));
        QVERIFY(!TemplateFile::fromJson("[]", &c));
        QVERIFY(!TemplateFile::fromJson("{\"version\":1,\"templates\":[{\"vec\":\"AAAA\"}]}", &c));

        QVERIFY(TemplateFile::remove(path));
        QVERIFY(!QFile::exists(path));
        g.wipe();
        QVERIFY(g.templates.isEmpty());
    }

    void adaptiveTemplates()
    {
        TemplateFile f;
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}});
        QVERIFY(!f.addAdaptive(unit(5)));         // a stranger: the drift guard refuses it
        QVERIFY(!f.addAdaptive(Vec(10, 0.1f)));   // wrong size
        for (int i = 0; i < 8; ++i)
            QVERIFY(f.addAdaptive(unit(0, 0.1f * (i + 1), 10 + i)));
        QCOMPARE(f.adaptive.size(), kAdaptiveMax); // FIFO: the oldest went first
        QVERIFY(std::abs(f.adaptive.first()[12]) > 0);
        QCOMPARE(f.matchSet().size(), 1 + kAdaptiveMax);
        // A file edited by hand cannot smuggle in a template that fails the guard.
        f.adaptive.append(unit(6));
        QCOMPARE(f.matchSet().size(), 1 + kAdaptiveMax);
    }

    void alternateAppearance()
    {
        TemplateFile f;
        f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}, {2, QStringLiteral("centre"), 0, unit(1)}});
        f.replaceSet(1, {{1, QStringLiteral("centre"), 1, unit(2)}});
        QCOMPARE(f.setCount(), 2);
        QCOMPARE(f.templates.size(), 3);
        f.replaceSet(1, {{1, QStringLiteral("centre"), 1, unit(3)}, {1, QStringLiteral("o0"), 1, unit(4)}});
        QCOMPARE(f.templates.size(), 4);
        QCOMPARE(best(unit(3), f.matchSet()).score, 1.0);
        QCOMPARE(best(unit(2), f.matchSet()).score, 0.0); // the old alternate set is gone
        QList<Template> many;
        for (int i = 0; i < 30; ++i)
            many.append({1, QStringLiteral("o0"), 0, unit(i)});
        f.replaceSet(0, many);
        int set0 = 0;
        for (const Template &t : f.templates)
            set0 += t.set == 0;
        QCOMPARE(set0, kTemplatesPerSet);
    }
};

QTEST_GUILESS_MAIN(TestFaceCore)
#include "tst_facecore.moc"
