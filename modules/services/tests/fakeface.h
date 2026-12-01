// SPDX-License-Identifier: GPL-3.0-or-later
// A fake front camera and a fake face model for FaceEngine tests (tst_faceengine, tst_authservice).
// The model reads who is in a frame (and the head turn) from the frame's "face" text:
// "<person>,<yaw>,<pitch>"; person "near" embeds at cosine 0.45 to person 0.
#pragma once

#include <QColor>
#include <QImage>

#include <atomic>
#include <cmath>

#include "faceengine.h"

namespace FakeFace {
using namespace FaceCore;
inline Vec unit(int axis)
{
    Vec v(kDim, 0.0f);
    v[axis % kDim] = 1.0f;
    return v;
}

// cos(near, unit(0)) = 0.45: under the threshold, inside the adaptive band (6.9).
inline Vec nearVec()
{
    Vec v(kDim, 0.0f);
    v[0] = 0.45f;
    v[1] = float(std::sqrt(1 - 0.45 * 0.45));
    return v;
}

// A 640 x 480 grey frame; the fake model reads who is in it (and how the head is turned) from its text.
inline QImage frame(const QString &who = QString(), double yaw = 0, double pitch = 0, int grey = 120)
{
    QImage img(640, 480, QImage::Format_RGB888);
    img.fill(QColor(grey, grey, grey));
    if (!who.isEmpty())
        img.setText(QStringLiteral("face"), QStringLiteral("%1,%2,%3").arg(who).arg(yaw).arg(pitch));
    return img;
}

class FakeModel : public FaceModel
{
public:
    bool found = true;
    bool failLoad = false;
    std::atomic<int> loads{0};
    std::atomic<int> embeds{0};
    bool modelsFound() const override { return found; }
    bool load(QString *error) override
    {
        ++loads;
        if (failLoad) {
            *error = QStringLiteral("broken");
            return false;
        }
        m_loaded = true;
        return true;
    }
    void unload() override { m_loaded = false; }
    bool loaded() const override { return m_loaded; }
    QString modelSha256() const override { return QStringLiteral("fakesha"); }
    QList<Detection> detect(const QImage &f) override
    {
        const QStringList p = f.text(QStringLiteral("face")).split(QLatin1Char(','));
        if (p.size() != 3)
            return {};
        const double yaw = p[1].toDouble(), pitch = p[2].toDouble();
        // Eyes 60 px apart, mouth 60 px below them; the nose shows the turn (PoseEstimator's model).
        const QPointF re(290, 220), le(350, 220), e(320, 220);
        Detection d;
        d.box = QRectF(224, 150, 192, 192);
        d.score = 0.95f;
        d.landmarks = {re, le, QPointF(e.x() - yaw * 60, e.y() + (0.55 + pitch / 1.5) * 60), QPointF(295, 280),
                       QPointF(345, 280)};
        return {d};
    }
    Vec embed(const QImage &f, const Detection &) override
    {
        ++embeds;
        const QString who = f.text(QStringLiteral("face")).section(QLatin1Char(','), 0, 0);
        return who == QLatin1String("near") ? nearVec() : unit(who.toInt());
    }
    bool eyePatches(const QImage &f, const Detection &, QList<float> *l, QList<float> *r) override
    {
        // "closed" frames give anti-correlated patches.
        QList<float> open{1, 2, 3, 4, 5, 6}, closed{6, 5, 4, 3, 2, 1};
        normalizePatch(open);
        normalizePatch(closed);
        const bool shut = f.text(QStringLiteral("eyes")) == QLatin1String("closed");
        *l = shut ? closed : open;
        *r = shut ? closed : open;
        return true;
    }
    double sharpness(const QImage &, const Detection &) override { return 100; }

private:
    std::atomic<bool> m_loaded{false};
};

class FakeCamera : public FrameSource
{
public:
    OpenResult next = Opened;
    bool present = true;
    int starts = 0;
    int stops = 0;
    bool found() const override { return present; }
    QVariantMap info() const override { return {{QStringLiteral("cameraId"), QStringLiteral("fake-front")}}; }
    OpenResult start() override
    {
        ++starts;
        m_running = next == Opened;
        return next;
    }
    void stop() override
    {
        ++stops;
        m_running = false;
    }
    bool running() const override { return m_running; }
    void push(const QImage &img) { Q_EMIT frameReady(img, 0); }

private:
    bool m_running = false;
};
} // namespace FakeFace
