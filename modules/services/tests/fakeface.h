// SPDX-License-Identifier: GPL-3.0-or-later
// A fake front camera and a fake face model for FaceEngine tests (tst_faceengine, tst_authservice).
// The model reads who is in a frame (and the head turn) from the frame's "face" text:
// "<person>,<yaw>,<pitch>"; person "near" embeds at cosine 0.45 to person 0.
// CardModel instead looks at pixels: it finds the drawn test card's face only upright and lit, the
// desktop stand-in for the phone's dark, sideways front camera (tst_frameprep, tst_faceengine).
#pragma once

#include <QColor>
#include <QImage>
#include <QPainter>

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
    FramePrep::Orientation orient; // how the pushed frames sit (libcamera's meaning)
    bool found() const override { return present; }
    QVariantMap info() const override
    {
        return {{QStringLiteral("cameraId"), QStringLiteral("fake-front")},
                {QStringLiteral("orientation"), FramePrep::describe(orient)}};
    }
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
    FramePrep::Orientation orientation() const override { return orient; }
    void push(const QImage &img) { Q_EMIT frameReady(img, 0); }

private:
    bool m_running = false;
};

// ------------------------------------------------------------------ pixel-level stand-ins

// An upright 480 x 640 test card that plays a face (original drawing, no photo): a skin-tone oval with
// two dark eyes and a mouth on a grey wall, a red marker at the wearer's left of the picture (image
// left) and a blue one at image right, both inside the centre square the preview shows.
namespace Card {
constexpr int kW = 480, kH = 640;
const QRect kRed(10, 100, 40, 40), kBlue(430, 100, 40, 40);
const QPoint kRightEye(195, 300), kLeftEye(285, 300), kFace(240, 360);
const QRectF kBox(130, 195, 220, 290);
} // namespace Card

inline QImage testCard()
{
    QImage img(Card::kW, Card::kH, QImage::Format_RGB888);
    img.fill(QColor(140, 140, 140));
    QPainter p(&img);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(205, 165, 135));
    p.drawEllipse(Card::kBox);
    p.setBrush(QColor(25, 25, 25));
    p.drawEllipse(Card::kRightEye, 14, 14);
    p.drawEllipse(Card::kLeftEye, 14, 14);
    p.setBrush(QColor(120, 40, 40));
    p.drawRect(200, 410, 80, 16);
    p.fillRect(Card::kRed, QColor(220, 30, 30));
    p.fillRect(Card::kBlue, QColor(30, 30, 220));
    p.end();
    return img;
}

// The card as a sensor mounted with properties::Rotation `rotation` delivers it, built without
// FramePrep: the picture turned `rotation` degrees clockwise (libcamera: "turn it back that much
// counter-clockwise"), at `light` times the brightness.
inline QImage asCaptured(const QImage &upright, int rotation, double light)
{
    QImage raw = upright.transformed(QTransform().rotate(rotation)).convertToFormat(QImage::Format_RGB888);
    for (int y = 0; y < raw.height(); ++y) {
        uchar *s = raw.scanLine(y);
        for (int i = 0; i < raw.width() * 3; ++i)
            s[i] = uchar(qRound(s[i] * light));
    }
    return raw;
}

inline int lumaAt(const QImage &img, int x, int y)
{
    return qGray(img.pixel(x, y));
}
inline bool reddish(QRgb c) { return qRed(c) > qGreen(c) + 40 && qRed(c) > qBlue(c) + 40; }
inline bool bluish(QRgb c) { return qBlue(c) > qRed(c) + 40 && qBlue(c) > qGreen(c) + 40; }

// Finds the card's face like a real detector would: only upright (red marker image left, blue
// right, eyes above the middle) and only with enough light on the face (YuNet misses dim faces).
class CardModel : public FaceModel
{
public:
    std::atomic<int> frames{0};
    std::atomic<int> found{0};
    bool modelsFound() const override { return true; }
    bool load(QString *) override
    {
        m_loaded = true;
        return true;
    }
    void unload() override { m_loaded = false; }
    bool loaded() const override { return m_loaded; }
    QString modelSha256() const override { return QStringLiteral("fakesha"); }
    static bool isFace(const QImage &f)
    {
        if (f.size() != QSize(Card::kW, Card::kH))
            return false;
        const bool upright = reddish(f.pixel(Card::kRed.center())) && bluish(f.pixel(Card::kBlue.center()));
        const int face = lumaAt(f, Card::kFace.x(), Card::kFace.y());
        const int eye = lumaAt(f, Card::kRightEye.x(), Card::kRightEye.y());
        return upright && face >= 60 && face - eye >= 40;
    }
    QList<Detection> detect(const QImage &f) override
    {
        ++frames;
        if (!isFace(f))
            return {};
        ++found;
        Detection d;
        d.box = Card::kBox;
        d.score = 0.95f;
        d.landmarks = {Card::kRightEye, Card::kLeftEye, QPointF(240, 335), QPointF(205, 418), QPointF(275, 418)};
        return {d};
    }
    Vec embed(const QImage &, const Detection &) override { return unit(0); }
    bool eyePatches(const QImage &, const Detection &, QList<float> *l, QList<float> *r) override
    {
        QList<float> open{1, 2, 3, 4, 5, 6};
        normalizePatch(open);
        *l = open;
        *r = open;
        return true;
    }
    double sharpness(const QImage &, const Detection &) override { return 100; }

private:
    std::atomic<bool> m_loaded{false};
};
} // namespace FakeFace
