// SPDX-License-Identifier: GPL-3.0-or-later
#include "model_opencv.h"

#include "cputopology.h"

#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QFile>

#include <opencv2/core.hpp>
#include <opencv2/imgproc.hpp>
#include <opencv2/objdetect.hpp>

#include <sched.h>
#include <unistd.h>

namespace {
constexpr int kDetectWidth = 320;

cv::Mat faceRow(const Detection &d)
{
    const FaceCore::Landmarks &l = d.landmarks;
    cv::Mat row(1, 15, CV_32F);
    float *p = row.ptr<float>(0);
    p[0] = float(d.box.x());
    p[1] = float(d.box.y());
    p[2] = float(d.box.width());
    p[3] = float(d.box.height());
    const QPointF pts[5] = {l.rightEye, l.leftEye, l.nose, l.mouthRight, l.mouthLeft};
    for (int i = 0; i < 5; ++i) {
        p[4 + 2 * i] = float(pts[i].x());
        p[5 + 2 * i] = float(pts[i].y());
    }
    p[14] = d.score;
    return row;
}

cv::Mat bgrOf(const QImage &frame)
{
    const cv::Mat rgb(frame.height(), frame.width(), CV_8UC3, const_cast<uchar *>(frame.constBits()),
                      size_t(frame.bytesPerLine()));
    cv::Mat bgr;
    cv::cvtColor(rgb, bgr, cv::COLOR_RGB2BGR);
    return bgr;
}

QList<float> patch(const cv::Mat &grey, const cv::Rect &r)
{
    QList<float> out;
    const cv::Rect clipped = r & cv::Rect(0, 0, grey.cols, grey.rows);
    if (clipped.area() != r.area())
        return out;
    out.reserve(r.area());
    for (int y = r.y; y < r.y + r.height; ++y)
        for (int x = r.x; x < r.x + r.width; ++x)
            out.append(float(grey.at<uchar>(y, x)));
    FaceCore::normalizePatch(out);
    return out;
}

void pinToBigCores()
{
    // The faster clusters from cpufreq (core CpuTopology, the same probe as the shell's
    // DeviceCapabilities). One cluster, or no cpufreq: leave scheduling to the kernel.
    const QList<int> big = CpuTopology::bigCores(CpuTopology::probe());
    if (big.isEmpty())
        return;
    cpu_set_t set;
    CPU_ZERO(&set);
    for (int cpu : big)
        if (cpu >= 0 && cpu < CPU_SETSIZE)
            CPU_SET(cpu, &set);
    sched_setaffinity(0, sizeof(set), &set);
}
} // namespace

struct OpenCvFaceModel::Nets {
    cv::Ptr<cv::FaceDetectorYN> det;
    cv::Ptr<cv::FaceRecognizerSF> rec;
    // alignCrop of the last (frame, face): embed, eye patches and sharpness share it.
    qint64 cacheKey = -1;
    QRectF cacheBox;
    cv::Mat aligned;
    cv::Mat alignedGrey;

    const cv::Mat &align(const QImage &frame, const Detection &d)
    {
        if (frame.cacheKey() != cacheKey || d.box != cacheBox) {
            cacheKey = frame.cacheKey();
            cacheBox = d.box;
            rec->alignCrop(bgrOf(frame), faceRow(d), aligned);
            cv::cvtColor(aligned, alignedGrey, cv::COLOR_BGR2GRAY);
        }
        return aligned;
    }
};

OpenCvFaceModel::OpenCvFaceModel(const QString &dir)
    : m_dir(dir)
{
}

OpenCvFaceModel::~OpenCvFaceModel() = default;

bool OpenCvFaceModel::modelsFound() const
{
    return QFile::exists(m_dir + QLatin1Char('/') + detectorFile())
        && QFile::exists(m_dir + QLatin1Char('/') + recognizerFile());
}

QString OpenCvFaceModel::modelSha256() const
{
    if (m_sha.isEmpty()) {
        QFile f(m_dir + QLatin1Char('/') + recognizerFile());
        if (f.open(QIODevice::ReadOnly)) {
            QCryptographicHash h(QCryptographicHash::Sha256);
            h.addData(&f);
            m_sha = QString::fromLatin1(h.result().toHex());
        }
    }
    return m_sha;
}

bool OpenCvFaceModel::load(QString *error)
{
    if (m_nets)
        return true;
    if (!modelsFound()) {
        if (error)
            *error = QStringLiteral("models not found in %1").arg(m_dir);
        return false;
    }
    pinToBigCores();
    cv::setNumThreads(2);
    try {
        auto nets = std::make_unique<Nets>();
        // Score threshold 0.80 (est.), NMS 0.3, top-k 5 (6.2 step 3).
        nets->det = cv::FaceDetectorYN::create((m_dir + QLatin1Char('/') + detectorFile()).toStdString(), "",
                                               cv::Size(kDetectWidth, kDetectWidth * 3 / 4), 0.80f, 0.3f, 5);
        nets->rec = cv::FaceRecognizerSF::create((m_dir + QLatin1Char('/') + recognizerFile()).toStdString(), "");
        if (!nets->det || !nets->rec) {
            if (error)
                *error = QStringLiteral("could not create the networks");
            return false;
        }
        m_nets = std::move(nets);
    } catch (const cv::Exception &e) {
        if (error)
            *error = QString::fromStdString(e.what());
        return false;
    }
    return true;
}

void OpenCvFaceModel::unload()
{
    m_nets.reset();
}

bool OpenCvFaceModel::loaded() const
{
    return m_nets != nullptr;
}

QList<Detection> OpenCvFaceModel::detect(const QImage &frame)
{
    QList<Detection> out;
    if (!m_nets || frame.isNull())
        return out;
    QElapsedTimer t;
    t.start();
    try {
        const double scale = double(kDetectWidth) / frame.width();
        cv::Mat small;
        cv::resize(bgrOf(frame), small, cv::Size(kDetectWidth, qMax(1, int(frame.height() * scale))), 0, 0,
                   cv::INTER_AREA);
        m_nets->det->setInputSize(small.size());
        cv::Mat faces;
        m_nets->det->detect(small, faces);
        for (int i = 0; i < faces.rows; ++i) {
            const float *p = faces.ptr<float>(i);
            Detection d;
            d.box = QRectF(p[0] / scale, p[1] / scale, p[2] / scale, p[3] / scale);
            QPointF pts[5];
            for (int k = 0; k < 5; ++k)
                pts[k] = QPointF(p[4 + 2 * k] / scale, p[5 + 2 * k] / scale);
            d.landmarks = {pts[0], pts[1], pts[2], pts[3], pts[4]};
            d.score = p[14];
            out.append(d);
        }
    } catch (const cv::Exception &e) {
        qWarning("faced: detection failed: %s", e.what());
    }
    m_detectMs = t.nsecsElapsed() / 1e6;
    return out;
}

FaceCore::Vec OpenCvFaceModel::embed(const QImage &frame, const Detection &d)
{
    FaceCore::Vec v;
    if (!m_nets)
        return v;
    QElapsedTimer t;
    t.start();
    try {
        const cv::Mat &aligned = m_nets->align(frame, d);
        cv::Mat feat;
        m_nets->rec->feature(aligned, feat);
        const cv::Mat f = feat.reshape(1, 1);
        if (f.cols == FaceCore::kDim && f.type() == CV_32F) {
            v.resize(FaceCore::kDim);
            for (int i = 0; i < FaceCore::kDim; ++i)
                v[i] = f.at<float>(0, i);
            FaceCore::normalize(v);
        }
    } catch (const cv::Exception &e) {
        qWarning("faced: feature extraction failed: %s", e.what());
    }
    m_embedMs = t.nsecsElapsed() / 1e6;
    return v;
}

bool OpenCvFaceModel::eyePatches(const QImage &frame, const Detection &d, QList<float> *left, QList<float> *right)
{
    if (!m_nets)
        return false;
    try {
        m_nets->align(frame, d);
        // In the 112 x 112 aligned crop the eyes sit at about (38, 52) and (74, 52) (6.6).
        *left = patch(m_nets->alignedGrey, cv::Rect(38 - 12, 52 - 7, 24, 14));
        *right = patch(m_nets->alignedGrey, cv::Rect(74 - 12, 52 - 7, 24, 14));
    } catch (const cv::Exception &) {
        return false;
    }
    return !left->isEmpty() && !right->isEmpty();
}

double OpenCvFaceModel::sharpness(const QImage &frame, const Detection &d)
{
    if (!m_nets)
        return 0;
    try {
        m_nets->align(frame, d);
        cv::Mat lap;
        cv::Laplacian(m_nets->alignedGrey, lap, CV_64F);
        cv::Scalar mean, sd;
        cv::meanStdDev(lap, mean, sd);
        return sd[0] * sd[0];
    } catch (const cv::Exception &) {
        return 0;
    }
}
