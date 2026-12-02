// SPDX-License-Identifier: GPL-3.0-or-later
// Face unlock maths without OpenCV or a camera (docs/specs/biometrics.md 6, task SV-2):
// matcher, 2-of-3 rule with track IoU, threshold clamp, head pose -> 72-mark coverage ring,
// enrolment guidance, blink detector, scan state machine and the template file.
// Shared by tessera-faced and the host tests; Qt Core only.
#pragma once

#include <QByteArray>
#include <QList>
#include <QPointF>
#include <QRectF>
#include <QString>

#include <array>

namespace FaceCore {

using Vec = QList<float>;
constexpr int kDim = 128;

// ---------------------------------------------------------------- matching (6.4)

constexpr double kDefaultThreshold = 0.50;
constexpr double kMinThreshold = 0.40;
constexpr double kMaxThreshold = 0.70;
constexpr double kScan2Consistency = 0.55;  // every scan-2 template vs scan-1 centre (est.)
constexpr double kAdaptiveMin = 0.35;       // adaptive candidates: 0.35 <= best < T (6.9)
constexpr double kAdaptiveGuard = 0.40;     // adaptive template vs an enrolled centre template
constexpr int kAdaptiveMax = 6;
constexpr int kTemplatesPerSet = 22;        // 2 scans x (3 centre + 8 directions)

void normalize(Vec &v);
// Dot product of two L2-normalised vectors (cosine similarity); 0 for mismatched sizes.
double cosine(const Vec &a, const Vec &b);
struct Best {
    double score = -1.0;
    int index = -1;
};
Best best(const Vec &probe, const QList<Vec> &templates);
// T from faced.conf [match] threshold=, clamped to 0.40..0.70 (default 0.50 for nonsense).
double clampThreshold(double t);
double iou(const QRectF &a, const QRectF &b);

// "Match when the score is >= T in 2 of the last 3 processed frames of the same face track
// (box IoU > 0.3 between frames)."
class MatchTracker
{
public:
    explicit MatchTracker(double threshold = kDefaultThreshold) : m_t(threshold) {}
    // Returns true when this frame completes a match.
    bool feed(const QRectF &box, double score);
    void reset();
    double bestScore() const { return m_best; }
    int trackLength() const { return int(m_scores.size()); }

private:
    double m_t;
    QRectF m_lastBox;
    QList<double> m_scores; // last 3 of the current track
    double m_best = -1.0;
};

// ---------------------------------------------------------------- pose + coverage (6.8)

// YuNet's five landmarks, upright camera image (not mirrored), pixels.
struct Landmarks {
    QPointF rightEye, leftEye, nose, mouthRight, mouthLeft;
};
double rollDegrees(const Landmarks &l);

struct Pose {
    double yaw = 0;   // mirrored like the preview: turning to the user's left is negative x on screen
    double pitch = 0; // scaled by 1.5, positive = head down
    double theta = 0; // degrees 0..360, counter-clockwise from screen right (y up)
    double r = 0;     // hypot(yaw, pitch)
};

class PoseEstimator
{
public:
    Pose estimate(const Landmarks &l);
    void reset();
    double p0() const;

private:
    QList<double> m_frontal; // raw pitch ratios of the first frontal frames
};

constexpr int kMarks = 72;
constexpr int kOctants = 8;

class CoverageRing
{
public:
    // A frame that passed the quality gate. Returns true when it lit a new mark.
    bool add(const Pose &p, qint64 tMs);
    QByteArray ticks() const;           // kMarks bytes, 0 or 1
    int lit() const;
    bool centre() const { return m_centre; }
    bool octant(int i) const { return m_octant[size_t(i)]; }
    bool allOctants() const;
    // >= 65 marks + centre + all 8 octants; after 20 s >= 54 marks + centre + all octants.
    bool complete(qint64 elapsedMs) const;
    // Octant (0 = right, 2 = up, 4 = left, 6 = down) with the fewest lit marks.
    int emptiestOctant() const;
    qint64 lastNewMarkMs() const { return m_lastNew; }
    static int markFor(double theta);
    static int octantFor(double theta);
    void reset();

private:
    std::array<bool, kMarks> m_marks{};
    std::array<bool, kOctants> m_octant{};
    bool m_centre = false;
    qint64 m_lastNew = -1;
};

// Inputs of one enrolment frame for the guidance text.
struct FrameStats {
    int faces = 0;
    double widthFraction = 0; // face box width / frame width
    double luma = 128;
    double rollDeg = 0;
    qint64 noFaceMs = 0;      // how long no face has been seen
    qint64 sinceNewMarkMs = 0;
    int emptiestOctant = 0;
};
// "noFace", "closer", "farther", "dark", "level", "oneFace", "stall:<octant>" or "ok" (6.8 table).
QString guidance(const FrameStats &s);

// Quality gate (6.2 step 4).
bool qualityOk(double widthFraction, double rollDeg, bool eyesInside);

// ---------------------------------------------------------------- blink (6.6)

void normalizePatch(QList<float> &p);
// Normalised cross-correlation of two zero-mean unit-variance patches.
double ncc(const QList<float> &a, const QList<float> &b);

class EyeReference
{
public:
    void add(const QList<float> &patch); // first 3 patches only
    bool ready() const { return m_patches.size() >= 3; }
    QList<float> reference() const;      // per-pixel median
    void reset() { m_patches.clear(); }

private:
    QList<QList<float>> m_patches;
};

class BlinkDetector
{
public:
    // Per camera frame: both eyes' NCC against the open reference. True on the frame a blink completes.
    bool feed(double oLeft, double oRight, qint64 tMs);
    void reset();
    bool seen() const { return m_seen; }

private:
    enum Phase { Open, Closed, Reopening, TooLong };
    Phase m_phase = Open;
    int m_closedFrames = 0;
    qint64 m_closedSince = 0;
    qint64 m_closedUntil = 0;
    bool m_seen = false;
};

// ---------------------------------------------------------------- scan state machine (6.3)

struct ScanOptions {
    int timeoutMs = 4000;
    int noFaceLimitMs = 2500;
    int maxCameraMs = 6000;
    bool requireBlink = false;
    double threshold = kDefaultThreshold;
    int blinkWindowMs = 3000;
};

struct FrameObservation {
    double luma = 128;
    bool face = false;
    QRectF box;
    double score = -1;   // < 0: no embedding this frame (SFace runs at most at 10 fps)
    bool blink = false;  // the blink detector fired on this frame
};

class ScanMachine
{
public:
    enum State {
        Starting, Searching, FaceFound, AwaitingBlink,
        Matched, Failed, NoFace, TooDark, CameraBusy, CameraError, NoModels, Cancelled
    };
    explicit ScanMachine(const ScanOptions &o = {});
    void start(qint64 tMs);
    void cameraFailed(bool busy);
    void noModels();
    void frame(qint64 tMs, const FrameObservation &o);
    void tick(qint64 tMs); // timeouts; call regularly
    void cancel();
    State state() const { return m_state; }
    bool finished() const { return m_state >= Matched; }
    double bestScore() const { return m_tracker.bestScore(); }
    bool blinkSeen() const { return m_blinkSeen; }
    // Whether the blink detector should run (after the first match while blink is required).
    bool wantsBlink() const { return m_state == AwaitingBlink; }
    static QString name(State s);
    const ScanOptions &options() const { return m_opt; }

private:
    void finish(State s);
    void timeoutResult();

    ScanOptions m_opt;
    State m_state = Starting;
    MatchTracker m_tracker;
    qint64 m_start = 0;
    qint64 m_settled = -1;     // first settled frame
    qint64 m_firstFace = -1;
    qint64 m_lastFrame = -1;
    qint64 m_faceMs = 0;       // time a face was in view
    qint64 m_darkSince = -1;
    qint64 m_matchedAt = -1;
    bool m_lastHadFace = false;
    bool m_blinkSeen = false;
};

// Mean luma of an RGB888 buffer (every 4th pixel of every 4th row).
double meanLuma(const uchar *rgb, int width, int height, int stride);

// ---------------------------------------------------------------- templates (6.7)

struct Template {
    int scan = 1;
    QString pose;        // "centre" or "o0".."o7"
    int set = 0;         // 0 = main appearance, 1 = alternate appearance (SV-4)
    Vec vec;
};

struct TemplateFile {
    int version = 1;
    QString model = QStringLiteral("sface-2021dec");
    QString modelSha256;
    QString detector = QStringLiteral("yunet-2023mar");
    // How the frames behind the templates were oriented. Files without it were made before the
    // engine turned front-camera frames upright by libcamera's rotation (on the Fairphone 4 they
    // were upside down): load() reports them as Outdated, they need a new enrolment.
    static constexpr const char *kUprightFrames = "upright";
    QString frames = QString::fromLatin1(kUprightFrames);
    QString created;     // ISO 8601 UTC
    QList<Template> templates;
    QList<Vec> adaptive;

    enum LoadResult { Loaded, Missing, BadPermissions, Corrupt, ModelMismatch, Outdated };
    QByteArray toJson() const;
    static bool fromJson(const QByteArray &json, TemplateFile *out, QString *error = nullptr);
    // Refuses files that are not 0600 and owned by the user (needsReenrol), templates made with
    // another model (ModelMismatch) and templates made from frames that were not upright (Outdated).
    static LoadResult load(const QString &path, const QString &expectedSha256, TemplateFile *out);
    // Atomic, file 0600, directory 0700.
    bool save(const QString &path) const;
    // Overwrite every vector with zeros (before dropping the object / after deleting the file).
    void wipe();
    // Deletes the file. Vectors in memory are the caller's (wipe()).
    static bool remove(const QString &path);

    bool enrolled() const { return !templates.isEmpty(); }
    QList<Vec> centreTemplates() const;
    // Templates used for matching: every set + adaptive ones that pass the drift guard.
    QList<Vec> matchSet() const;
    // 6.9: FIFO, max 6; refused (false) unless it scores >= 0.40 against an enrolled centre template.
    bool addAdaptive(const Vec &v);
    // Replace one appearance set (enrolment commit).
    void replaceSet(int set, const QList<Template> &t);
    int setCount() const;
};

QByteArray encodeVec(const Vec &v);  // base64 of little-endian float32
Vec decodeVec(const QByteArray &b64);

// ---------------------------------------------------------------- enrolment scan (6.8)

struct EnrolFrame {
    int faces = 0;
    double widthFraction = 0;
    double luma = 128;
    bool eyesInside = true;
    Landmarks landmarks;     // of the largest face
    double quality = 0;      // YuNet score x sharpness
    Vec embedding;           // empty when not computed for this frame
};

class EnrolScan
{
public:
    explicit EnrolScan(int scanNumber = 1, int set = 0) : m_scan(scanNumber), m_set(set) {}
    void start(qint64 tMs);
    void feed(const EnrolFrame &f, qint64 tMs);
    QByteArray ticks() const { return m_ring.ticks(); }
    QString guidance() const { return m_guidance; }
    bool complete(qint64 tMs) const;
    const CoverageRing &ring() const { return m_ring; }
    // Best 3 centre frames (r < 0.05) and the best frame per octant (0.10 <= r <= 0.30).
    QList<Template> templates() const;
    int scanNumber() const { return m_scan; }
    // Every template of `scan2` scores >= 0.55 against (the best of) `scan1Centre`.
    static bool consistent(const QList<Template> &scan2, const QList<Vec> &scan1Centre,
                           double min = kScan2Consistency);

private:
    struct Candidate {
        double quality = -1;
        Vec vec;
    };
    int m_scan;
    int m_set;
    qint64 m_start = 0;
    qint64 m_lastFace = -1;
    PoseEstimator m_pose;
    CoverageRing m_ring;
    QList<Candidate> m_centre; // sorted best first, max 3
    std::array<Candidate, kOctants> m_octants;
    QString m_guidance = QStringLiteral("noFace");
};

} // namespace FaceCore
