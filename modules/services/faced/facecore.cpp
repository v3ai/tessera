// SPDX-License-Identifier: GPL-3.0-or-later
#include "facecore.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QtEndian>

#include <algorithm>
#include <cmath>
#include <cstring>

#include <sys/stat.h>
#include <unistd.h>

namespace FaceCore {

// ---------------------------------------------------------------- matching

void normalize(Vec &v)
{
    double sum = 0;
    for (float x : std::as_const(v))
        sum += double(x) * x;
    const double n = std::sqrt(sum);
    if (n < 1e-12)
        return;
    for (float &x : v)
        x = float(x / n);
}

double cosine(const Vec &a, const Vec &b)
{
    if (a.size() != b.size() || a.isEmpty())
        return 0.0;
    double dot = 0;
    for (qsizetype i = 0; i < a.size(); ++i)
        dot += double(a[i]) * b[i];
    return dot;
}

Best best(const Vec &probe, const QList<Vec> &templates)
{
    Best b;
    for (qsizetype i = 0; i < templates.size(); ++i) {
        const double s = cosine(probe, templates[i]);
        if (s > b.score) {
            b.score = s;
            b.index = int(i);
        }
    }
    return b;
}

double clampThreshold(double t)
{
    if (!std::isfinite(t) || t <= 0)
        return kDefaultThreshold;
    return std::clamp(t, kMinThreshold, kMaxThreshold);
}

double iou(const QRectF &a, const QRectF &b)
{
    const QRectF i = a.intersected(b);
    if (i.isEmpty())
        return 0.0;
    const double inter = i.width() * i.height();
    const double uni = a.width() * a.height() + b.width() * b.height() - inter;
    return uni > 0 ? inter / uni : 0.0;
}

bool MatchTracker::feed(const QRectF &box, double score)
{
    if (!m_lastBox.isNull() && iou(m_lastBox, box) <= 0.3)
        m_scores.clear(); // another face (or the same one jumped): a new track
    m_lastBox = box;
    m_scores.append(score);
    while (m_scores.size() > 3)
        m_scores.removeFirst();
    m_best = std::max(m_best, score);
    int hits = 0;
    for (double s : std::as_const(m_scores))
        hits += s >= m_t;
    return hits >= 2;
}

void MatchTracker::reset()
{
    m_scores.clear();
    m_lastBox = QRectF();
}

// ---------------------------------------------------------------- pose + coverage

double rollDegrees(const Landmarks &l)
{
    // The subject's right eye is on the image left of an unmirrored camera frame.
    const QPointF d = l.leftEye - l.rightEye;
    return std::atan2(d.y(), d.x()) * 180.0 / M_PI;
}

static double median(QList<double> v)
{
    if (v.isEmpty())
        return 0;
    std::sort(v.begin(), v.end());
    const qsizetype n = v.size();
    return n % 2 ? v[n / 2] : (v[n / 2 - 1] + v[n / 2]) / 2.0;
}

double PoseEstimator::p0() const
{
    return m_frontal.isEmpty() ? 0.55 : median(m_frontal); // 0.55: typical nose/mouth ratio (est.)
}

void PoseEstimator::reset()
{
    m_frontal.clear();
}

Pose PoseEstimator::estimate(const Landmarks &l)
{
    Pose p;
    const QPointF e = (l.rightEye + l.leftEye) / 2.0;
    const QPointF m = (l.mouthRight + l.mouthLeft) / 2.0;
    const double d = std::hypot(l.leftEye.x() - l.rightEye.x(), l.leftEye.y() - l.rightEye.y());
    if (d < 1e-6)
        return p;
    // Mirrored like the preview: a head turned to the user's left moves the nose to the image
    // right of the camera frame, which is the left of the screen.
    p.yaw = -(l.nose.x() - e.x()) / d;
    const double span = m.y() - e.y();
    const double ratio = std::abs(span) > 1e-6 ? (l.nose.y() - e.y()) / span : 0.55;
    if (std::abs(p.yaw) < 0.05 && m_frontal.size() < 10)
        m_frontal.append(ratio);
    p.pitch = 1.5 * (ratio - p0());
    double th = std::atan2(-p.pitch, p.yaw) * 180.0 / M_PI;
    if (th < 0)
        th += 360.0;
    p.theta = th;
    p.r = std::hypot(p.yaw, p.pitch);
    return p;
}

int CoverageRing::markFor(double theta)
{
    double t = std::fmod(theta, 360.0);
    if (t < 0)
        t += 360.0;
    return int(t / 5.0) % kMarks;
}

int CoverageRing::octantFor(double theta)
{
    double t = std::fmod(theta + 22.5, 360.0);
    if (t < 0)
        t += 360.0;
    return int(t / 45.0) % kOctants;
}

bool CoverageRing::add(const Pose &p, qint64 tMs)
{
    bool fresh = false;
    if (p.r < 0.05) {
        fresh = !m_centre;
        m_centre = true;
    } else if (p.r >= 0.10) {
        const int m = markFor(p.theta);
        for (int k = -2; k <= 2; ++k) {
            bool &mark = m_marks[size_t((m + k + kMarks) % kMarks)];
            fresh = fresh || !mark;
            mark = true;
        }
        if (p.r <= 0.30)
            m_octant[size_t(octantFor(p.theta))] = true;
    }
    if (fresh)
        m_lastNew = tMs;
    return fresh;
}

QByteArray CoverageRing::ticks() const
{
    QByteArray t(kMarks, '\0');
    for (int i = 0; i < kMarks; ++i)
        t[i] = m_marks[size_t(i)] ? 1 : 0;
    return t;
}

int CoverageRing::lit() const
{
    return int(std::count(m_marks.begin(), m_marks.end(), true));
}

bool CoverageRing::allOctants() const
{
    return std::all_of(m_octant.begin(), m_octant.end(), [](bool b) { return b; });
}

bool CoverageRing::complete(qint64 elapsedMs) const
{
    if (!m_centre || !allOctants())
        return false;
    return lit() >= 65 || (elapsedMs >= 20000 && lit() >= 54);
}

int CoverageRing::emptiestOctant() const
{
    int bestOct = 0;
    int bestEmpty = -1;
    for (int o = 0; o < kOctants; ++o) {
        int empty = 0;
        for (int m = 0; m < kMarks; ++m)
            if (octantFor(m * 5.0 + 2.5) == o && !m_marks[size_t(m)])
                ++empty;
        if (empty > bestEmpty) {
            bestEmpty = empty;
            bestOct = o;
        }
    }
    return bestOct;
}

void CoverageRing::reset()
{
    m_marks.fill(false);
    m_octant.fill(false);
    m_centre = false;
    m_lastNew = -1;
}

QString guidance(const FrameStats &s)
{
    if (s.faces == 0)
        return s.noFaceMs >= 1500 ? QStringLiteral("noFace") : QStringLiteral("ok");
    if (s.widthFraction < 0.18)
        return QStringLiteral("closer");
    if (s.widthFraction > 0.55)
        return QStringLiteral("farther");
    if (s.luma < 35)
        return QStringLiteral("dark");
    if (std::abs(s.rollDeg) > 20)
        return QStringLiteral("level");
    if (s.faces > 1)
        return QStringLiteral("oneFace");
    if (s.sinceNewMarkMs >= 4000)
        return QStringLiteral("stall:%1").arg(s.emptiestOctant);
    return QStringLiteral("ok");
}

bool qualityOk(double widthFraction, double rollDeg, bool eyesInside)
{
    return widthFraction >= 0.18 && std::abs(rollDeg) <= 20 && eyesInside;
}

// ---------------------------------------------------------------- blink

void normalizePatch(QList<float> &p)
{
    if (p.isEmpty())
        return;
    double mean = 0;
    for (float x : std::as_const(p))
        mean += x;
    mean /= double(p.size());
    double var = 0;
    for (float x : std::as_const(p))
        var += (x - mean) * (x - mean);
    const double sd = std::sqrt(var / double(p.size()));
    for (float &x : p)
        x = sd < 1e-6 ? 0.0f : float((x - mean) / sd);
}

double ncc(const QList<float> &a, const QList<float> &b)
{
    if (a.size() != b.size() || a.isEmpty())
        return 0.0;
    double s = 0;
    for (qsizetype i = 0; i < a.size(); ++i)
        s += double(a[i]) * b[i];
    return s / double(a.size());
}

void EyeReference::add(const QList<float> &patch)
{
    if (m_patches.size() < 3)
        m_patches.append(patch);
}

QList<float> EyeReference::reference() const
{
    if (m_patches.isEmpty())
        return {};
    const qsizetype n = m_patches.first().size();
    QList<float> out(n);
    for (qsizetype i = 0; i < n; ++i) {
        QList<double> v;
        for (const QList<float> &p : m_patches)
            if (p.size() == n)
                v.append(p[i]);
        out[i] = float(median(v));
    }
    return out;
}

bool BlinkDetector::feed(double oLeft, double oRight, qint64 t)
{
    const bool closed = oLeft < 0.55 && oRight < 0.55; // both eyes: a wink never counts
    const bool open = oLeft > 0.75 && oRight > 0.75;
    auto blink = [this] {
        m_seen = true;
        m_phase = Open;
        return true;
    };
    switch (m_phase) {
    case Open:
        if (closed) {
            m_phase = Closed;
            m_closedFrames = 1;
            m_closedSince = t;
        }
        return false;
    case Closed:
        if (closed) {
            ++m_closedFrames;
            if (m_closedFrames > 12 || t - m_closedSince > 400)
                m_phase = TooLong; // slow close or eyes shut: not a blink
            return false;
        }
        m_closedUntil = t;
        if (open)
            return blink();
        m_phase = Reopening;
        return false;
    case Reopening:
        if (t - m_closedUntil > 600) {
            m_phase = Open;
            return feed(oLeft, oRight, t);
        }
        if (open)
            return blink();
        if (closed) {
            m_phase = Closed;
            m_closedFrames = 1;
            m_closedSince = t;
        }
        return false;
    case TooLong:
        if (open)
            m_phase = Open;
        return false;
    }
    return false;
}

void BlinkDetector::reset()
{
    m_phase = Open;
    m_closedFrames = 0;
    m_seen = false;
}

// ---------------------------------------------------------------- scan state machine

ScanMachine::ScanMachine(const ScanOptions &o)
    : m_opt(o), m_tracker(clampThreshold(o.threshold))
{
}

QString ScanMachine::name(State s)
{
    static const char *const names[] = {"starting", "searching", "faceFound", "awaitingBlink", "matched",
                                        "failed", "noFace", "tooDark", "cameraBusy", "cameraError",
                                        "noModels", "cancelled"};
    return QString::fromLatin1(names[int(s)]);
}

void ScanMachine::start(qint64 t)
{
    m_start = t;
    m_state = Starting;
}

void ScanMachine::finish(State s)
{
    if (!finished())
        m_state = s;
}

void ScanMachine::cameraFailed(bool busy)
{
    finish(busy ? CameraBusy : CameraError);
}

void ScanMachine::noModels()
{
    finish(NoModels);
}

void ScanMachine::cancel()
{
    finish(Cancelled);
}

void ScanMachine::timeoutResult()
{
    if (m_lastFrame < 0)
        finish(CameraError); // the camera never delivered a frame
    else
        finish(m_faceMs >= 500 ? Failed : NoFace); // 5.4: an attempt needs a face for 500 ms
}

void ScanMachine::frame(qint64 t, const FrameObservation &o)
{
    if (finished())
        return;
    if (m_state == Starting)
        m_state = Searching;
    if (m_settled < 0) {
        if ((o.luma >= 40 && o.luma <= 220) || t - m_start >= 300)
            m_settled = t;
        else
            return; // auto exposure still settling
    }
    if (o.luma < 35) {
        if (m_darkSince < 0)
            m_darkSince = t;
        if (t - m_darkSince >= 1000) {
            finish(TooDark);
            return;
        }
    } else {
        m_darkSince = -1;
    }
    if (o.face) {
        if (m_firstFace < 0)
            m_firstFace = t;
        if (m_lastHadFace && m_lastFrame >= 0)
            m_faceMs += t - m_lastFrame;
        if (m_state == Searching)
            m_state = FaceFound;
    } else {
        m_tracker.reset();
    }
    m_lastHadFace = o.face;
    m_lastFrame = t;

    if (m_state == AwaitingBlink) {
        if (o.blink) {
            m_blinkSeen = true;
            finish(Matched);
            return;
        }
    } else if (m_state == FaceFound && o.face && o.score >= 0) {
        if (m_tracker.feed(o.box, o.score)) {
            if (m_opt.requireBlink) {
                m_state = AwaitingBlink;
                m_matchedAt = t;
            } else {
                finish(Matched);
                return;
            }
        }
    }
    tick(t);
}

void ScanMachine::tick(qint64 t)
{
    if (finished())
        return;
    if (t - m_start >= m_opt.maxCameraMs) {
        timeoutResult();
        return;
    }
    if (m_state == AwaitingBlink) {
        if (t - m_matchedAt >= m_opt.blinkWindowMs)
            finish(Failed);
        return;
    }
    if (m_firstFace >= 0 && t - m_firstFace >= m_opt.timeoutMs) {
        timeoutResult();
        return;
    }
    if (m_firstFace < 0 && m_settled >= 0 && t - m_settled >= m_opt.noFaceLimitMs)
        finish(NoFace);
}

double meanLuma(const uchar *rgb, int width, int height, int stride)
{
    if (!rgb || width <= 0 || height <= 0)
        return 0;
    double sum = 0;
    qint64 n = 0;
    for (int y = 0; y < height; y += 4) {
        const uchar *row = rgb + qint64(y) * stride;
        for (int x = 0; x < width; x += 4) {
            const uchar *p = row + x * 3;
            sum += 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2];
            ++n;
        }
    }
    return n ? sum / double(n) : 0;
}

// ---------------------------------------------------------------- templates

QByteArray encodeVec(const Vec &v)
{
    QByteArray raw(v.size() * 4, '\0');
    for (qsizetype i = 0; i < v.size(); ++i) {
        quint32 bits;
        std::memcpy(&bits, &v[i], 4);
        qToLittleEndian<quint32>(bits, raw.data() + i * 4);
    }
    const QByteArray out = raw.toBase64();
    raw.fill('\0');
    return out;
}

Vec decodeVec(const QByteArray &b64)
{
    QByteArray raw = QByteArray::fromBase64(b64);
    if (raw.size() != kDim * 4)
        return {};
    Vec v(kDim);
    for (int i = 0; i < kDim; ++i) {
        const quint32 bits = qFromLittleEndian<quint32>(raw.constData() + i * 4);
        std::memcpy(&v[i], &bits, 4);
    }
    raw.fill('\0');
    return v;
}

QByteArray TemplateFile::toJson() const
{
    QJsonArray t;
    for (const Template &x : templates)
        t.append(QJsonObject{{QStringLiteral("scan"), x.scan},
                             {QStringLiteral("pose"), x.pose},
                             {QStringLiteral("set"), x.set},
                             {QStringLiteral("vec"), QString::fromLatin1(encodeVec(x.vec))}});
    QJsonArray a;
    for (const Vec &v : adaptive)
        a.append(QJsonObject{{QStringLiteral("vec"), QString::fromLatin1(encodeVec(v))}});
    QJsonObject o{{QStringLiteral("version"), version},
                  {QStringLiteral("model"), model},
                  {QStringLiteral("modelSha256"), modelSha256},
                  {QStringLiteral("detector"), detector},
                  {QStringLiteral("frames"), frames},
                  {QStringLiteral("created"), created},
                  {QStringLiteral("templates"), t},
                  {QStringLiteral("adaptive"), a}};
    return QJsonDocument(o).toJson(QJsonDocument::Compact);
}

bool TemplateFile::fromJson(const QByteArray &json, TemplateFile *out, QString *error)
{
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(json, &pe);
    if (!doc.isObject()) {
        if (error)
            *error = QStringLiteral("not a JSON object: %1").arg(pe.errorString());
        return false;
    }
    const QJsonObject o = doc.object();
    TemplateFile f;
    f.version = o.value(QStringLiteral("version")).toInt();
    if (f.version != 1) {
        if (error)
            *error = QStringLiteral("unsupported version %1").arg(f.version);
        return false;
    }
    f.model = o.value(QStringLiteral("model")).toString();
    f.modelSha256 = o.value(QStringLiteral("modelSha256")).toString();
    f.detector = o.value(QStringLiteral("detector")).toString();
    f.frames = o.value(QStringLiteral("frames")).toString();
    f.created = o.value(QStringLiteral("created")).toString();
    const QJsonArray t = o.value(QStringLiteral("templates")).toArray();
    for (const QJsonValue &v : t) {
        const QJsonObject x = v.toObject();
        Template tp;
        tp.scan = x.value(QStringLiteral("scan")).toInt(1);
        tp.pose = x.value(QStringLiteral("pose")).toString();
        tp.set = x.value(QStringLiteral("set")).toInt(0);
        tp.vec = decodeVec(x.value(QStringLiteral("vec")).toString().toLatin1());
        if (tp.vec.isEmpty()) {
            if (error)
                *error = QStringLiteral("bad template vector");
            return false;
        }
        f.templates.append(tp);
    }
    const QJsonArray a = o.value(QStringLiteral("adaptive")).toArray();
    for (const QJsonValue &v : a) {
        const Vec vec = decodeVec(v.toObject().value(QStringLiteral("vec")).toString().toLatin1());
        if (!vec.isEmpty())
            f.adaptive.append(vec);
    }
    *out = f;
    return true;
}

TemplateFile::LoadResult TemplateFile::load(const QString &path, const QString &expectedSha256, TemplateFile *out)
{
    struct stat st;
    const QByteArray p = QFile::encodeName(path);
    if (::lstat(p.constData(), &st) != 0)
        return Missing;
    if (!S_ISREG(st.st_mode) || (st.st_mode & 0777) != 0600 || st.st_uid != ::getuid())
        return BadPermissions;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return BadPermissions;
    QByteArray json = f.read(4 * 1024 * 1024);
    TemplateFile tf;
    const bool ok = fromJson(json, &tf);
    json.fill('\0');
    if (!ok)
        return Corrupt;
    *out = tf;
    if (!expectedSha256.isEmpty() && tf.modelSha256 != expectedSha256)
        return ModelMismatch;
    if (tf.frames != QLatin1String(kUprightFrames))
        return Outdated;
    return Loaded;
}

bool TemplateFile::save(const QString &path) const
{
    const QString dir = QFileInfo(path).absolutePath();
    if (!QDir().mkpath(dir))
        return false;
    QFile::setPermissions(dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    QByteArray json = toJson();
    f.write(json);
    json.fill('\0');
    return f.commit();
}

void TemplateFile::wipe()
{
    for (Template &t : templates)
        std::fill(t.vec.begin(), t.vec.end(), 0.0f);
    for (Vec &v : adaptive)
        std::fill(v.begin(), v.end(), 0.0f);
    templates.clear();
    adaptive.clear();
}

bool TemplateFile::remove(const QString &path)
{
    return !QFile::exists(path) || QFile::remove(path);
}

QList<Vec> TemplateFile::centreTemplates() const
{
    QList<Vec> out;
    for (const Template &t : templates)
        if (t.pose == QLatin1String("centre"))
            out.append(t.vec);
    return out;
}

QList<Vec> TemplateFile::matchSet() const
{
    QList<Vec> out;
    for (const Template &t : templates)
        out.append(t.vec);
    const QList<Vec> centre = centreTemplates();
    for (const Vec &v : adaptive)
        if (best(v, centre).score >= kAdaptiveGuard)
            out.append(v);
    return out;
}

bool TemplateFile::addAdaptive(const Vec &v)
{
    if (v.size() != kDim || best(v, centreTemplates()).score < kAdaptiveGuard)
        return false; // stops a slow drift toward another person
    adaptive.append(v);
    while (adaptive.size() > kAdaptiveMax) {
        std::fill(adaptive.first().begin(), adaptive.first().end(), 0.0f);
        adaptive.removeFirst();
    }
    return true;
}

void TemplateFile::replaceSet(int set, const QList<Template> &t)
{
    for (qsizetype i = templates.size() - 1; i >= 0; --i) {
        if (templates[i].set == set) {
            std::fill(templates[i].vec.begin(), templates[i].vec.end(), 0.0f);
            templates.removeAt(i);
        }
    }
    int n = 0;
    for (Template x : t) {
        if (n++ >= kTemplatesPerSet)
            break;
        x.set = set;
        templates.append(x);
    }
    if (created.isEmpty() || set == 0)
        created = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
}

int TemplateFile::setCount() const
{
    bool sets[2] = {false, false};
    for (const Template &t : templates)
        if (t.set == 0 || t.set == 1)
            sets[t.set] = true;
    return int(sets[0]) + int(sets[1]);
}

// ---------------------------------------------------------------- enrolment scan

void EnrolScan::start(qint64 t)
{
    m_start = t;
    m_lastFace = -1;
    m_pose.reset();
    m_ring.reset();
    m_centre.clear();
    m_octants = {};
    m_guidance = QStringLiteral("ok");
}

void EnrolScan::feed(const EnrolFrame &f, qint64 t)
{
    FrameStats s;
    s.faces = f.faces;
    s.widthFraction = f.widthFraction;
    s.luma = f.luma;
    if (f.faces > 0) {
        m_lastFace = t;
        s.rollDeg = rollDegrees(f.landmarks);
    }
    s.noFaceMs = f.faces > 0 ? 0 : t - (m_lastFace < 0 ? m_start : m_lastFace);

    if (f.faces == 1 && f.luma >= 35 && qualityOk(f.widthFraction, s.rollDeg, f.eyesInside)) {
        const Pose p = m_pose.estimate(f.landmarks);
        m_ring.add(p, t);
        if (!f.embedding.isEmpty()) {
            if (p.r < 0.05) {
                m_centre.append({f.quality, f.embedding});
                std::sort(m_centre.begin(), m_centre.end(),
                          [](const Candidate &a, const Candidate &b) { return a.quality > b.quality; });
                while (m_centre.size() > 3)
                    m_centre.removeLast();
            } else if (p.r >= 0.10 && p.r <= 0.30) {
                Candidate &c = m_octants[size_t(CoverageRing::octantFor(p.theta))];
                if (f.quality > c.quality)
                    c = {f.quality, f.embedding};
            }
        }
    }
    const qint64 lastNew = m_ring.lastNewMarkMs();
    s.sinceNewMarkMs = t - (lastNew < 0 ? m_start : lastNew);
    s.emptiestOctant = m_ring.emptiestOctant();
    m_guidance = FaceCore::guidance(s);
}

bool EnrolScan::complete(qint64 t) const
{
    if (m_centre.isEmpty())
        return false;
    for (const Candidate &c : m_octants)
        if (c.vec.isEmpty())
            return false;
    const qint64 elapsed = t - m_start;
    return m_ring.lit() >= 65 || (elapsed >= 20000 && m_ring.lit() >= 54);
}

QList<Template> EnrolScan::templates() const
{
    QList<Template> out;
    for (const Candidate &c : m_centre)
        out.append({m_scan, QStringLiteral("centre"), m_set, c.vec});
    for (int o = 0; o < kOctants; ++o)
        if (!m_octants[size_t(o)].vec.isEmpty())
            out.append({m_scan, QStringLiteral("o%1").arg(o), m_set, m_octants[size_t(o)].vec});
    return out;
}

bool EnrolScan::consistent(const QList<Template> &scan2, const QList<Vec> &scan1Centre, double min)
{
    if (scan1Centre.isEmpty() || scan2.isEmpty())
        return false;
    for (const Template &t : scan2)
        if (best(t.vec, scan1Centre).score < min)
            return false;
    return true;
}

} // namespace FaceCore
