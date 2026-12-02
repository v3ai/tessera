// SPDX-License-Identifier: GPL-3.0-or-later
#include "frameprep.h"

#include <QtMath>

#include <array>
#include <cmath>

namespace FramePrep {

Orientation fromRotation(int degrees)
{
    const int d = ((degrees % 360) + 360) % 360;
    return {d % 90 == 0 ? d : 0, false};
}

Orientation fromExif(int exif)
{
    switch (exif) {
    case 2: return {0, true};    // Rotate0Mirror
    case 3: return {180, false}; // Rotate180
    case 4: return {180, true};  // Rotate180Mirror
    case 5: return {90, true};   // Rotate90Mirror
    case 6: return {270, false}; // Rotate270
    case 7: return {270, true};  // Rotate270Mirror
    case 8: return {90, false};  // Rotate90
    default: return {};          // Rotate0
    }
}

int clockwiseDegrees(const Orientation &o)
{
    return (360 - o.rotation % 360) % 360;
}

QTransform uprightTransform(const Orientation &o)
{
    QTransform rot;
    rot.rotate(clockwiseDegrees(o));
    if (!o.mirrored)
        return rot;
    // Row-vector convention: flip * rot flips first, then turns.
    return QTransform(-1, 0, 0, 1, 0, 0) * rot;
}

QString describe(const Orientation &o)
{
    if (o.rotation == 0 && !o.mirrored)
        return QStringLiteral("upright");
    QString s = o.mirrored ? QStringLiteral("mirror") : QString();
    if (o.rotation != 0) {
        if (!s.isEmpty())
            s += QStringLiteral(" + ");
        s += QStringLiteral("rotate %1 ccw").arg(o.rotation);
    }
    return s;
}

QImage upright(const QImage &frame, const Orientation &o)
{
    if (frame.isNull())
        return {};
    QImage img = frame.format() == QImage::Format_RGB888 ? frame : frame.convertToFormat(QImage::Format_RGB888);
    if (o.rotation % 360 == 0 && !o.mirrored)
        return img;
    // Two exact steps (Qt's mirror and quarter-turn fast paths) rather than one combined matrix.
    QImage out = o.mirrored ? img.transformed(QTransform::fromScale(-1, 1), Qt::FastTransformation) : img;
    if (clockwiseDegrees(o) != 0)
        out = out.transformed(QTransform().rotate(clockwiseDegrees(o)), Qt::FastTransformation);
    for (const QString &key : frame.textKeys())
        out.setText(key, frame.text(key));
    return out.format() == QImage::Format_RGB888 ? out : out.convertToFormat(QImage::Format_RGB888);
}

LumaStats lumaStats(const QImage &rgb888)
{
    LumaStats s;
    if (rgb888.isNull() || rgb888.format() != QImage::Format_RGB888)
        return s;
    std::array<quint32, 256> hist{};
    quint64 sum = 0;
    quint32 n = 0;
    // Every 2nd pixel of every 2nd row: plenty for a mean and two percentiles.
    for (int y = 0; y < rgb888.height(); y += 2) {
        const uchar *p = rgb888.constScanLine(y);
        for (int x = 0; x < rgb888.width(); x += 2) {
            const uchar *px = p + 3 * x;
            const int l = (77 * px[0] + 150 * px[1] + 29 * px[2] + 128) >> 8;
            ++hist[size_t(l)];
            sum += quint64(l);
            ++n;
        }
    }
    if (n == 0)
        return s;
    s.mean = double(sum) / n;
    const quint32 lowCount = n / 100, highCount = n - n / 100;
    quint32 acc = 0;
    bool lowSet = false;
    for (int i = 0; i < 256; ++i) {
        acc += hist[size_t(i)];
        if (!lowSet && acc > lowCount) {
            s.low = i;
            lowSet = true;
        }
        if (acc >= highCount) {
            s.high = i;
            break;
        }
    }
    return s;
}

Normalised normalise(QImage &rgb888)
{
    Normalised r;
    const LumaStats s = lumaStats(rgb888);
    r.before = r.after = s.mean;
    if (rgb888.isNull() || rgb888.format() != QImage::Format_RGB888 || s.mean >= kBrightEnough)
        return r;
    // Black point: the darkest percent, but never more than half the mean (a flat frame stays a
    // flat grey instead of being clipped to black).
    const double black = std::min({double(s.low), s.mean / 2, 32.0});
    const double white = std::max(double(s.high), black + 32);
    const double gain = std::min(255.0 / (white - black), kMaxGain);
    const double stretched = std::max(1.0, (s.mean - black) * gain);
    double gamma = 1.0;
    if (stretched < kTargetLuma)
        gamma = std::clamp(std::log(kTargetLuma / 255.0) / std::log(stretched / 255.0), kMinGamma, 1.0);
    std::array<uchar, 256> lut{};
    for (int v = 0; v < 256; ++v) {
        const double x = std::clamp((v - black) * gain / 255.0, 0.0, 1.0);
        lut[size_t(v)] = uchar(std::lround(255.0 * std::pow(x, gamma)));
    }
    // Every channel through the same curve: cheap, and it keeps the hue.
    const int bytes = rgb888.width() * 3;
    for (int y = 0; y < rgb888.height(); ++y) {
        uchar *p = rgb888.scanLine(y);
        for (int i = 0; i < bytes; ++i)
            p[i] = lut[p[i]];
    }
    r.applied = true;
    r.after = lumaStats(rgb888).mean;
    return r;
}

double judgedLuma(const Normalised &n)
{
    return n.before < kTooDarkRaw ? n.before : n.after;
}

QImage previewImage(const QImage &upright, int side)
{
    const int sq = qMin(upright.width(), upright.height());
    if (sq <= 0 || side <= 0)
        return {};
    return upright.copy((upright.width() - sq) / 2, (upright.height() - sq) / 2, sq, sq)
        .scaled(side, side, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
        .transformed(QTransform().scale(-1, 1));
}

} // namespace FramePrep
