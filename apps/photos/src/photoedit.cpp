// SPDX-License-Identifier: GPL-3.0-or-later
#include "photoedit.h"

#include <QStringList>
#include <QTransform>
#include <algorithm>
#include <array>
#include <cmath>

bool PhotoEdit::hasCrop() const
{
    return crop.x() > 0.0001 || crop.y() > 0.0001 || crop.width() < 0.9999 || crop.height() < 0.9999;
}

bool PhotoEdit::isIdentity() const
{
    return rotation == 0 && !enhance && !hasCrop();
}

QString PhotoEdit::toSpec() const
{
    if (isIdentity())
        return QStringLiteral("n");
    QStringList parts;
    if (rotation != 0)
        parts << QStringLiteral("r%1").arg(rotation);
    if (hasCrop())
        parts << QStringLiteral("c%1,%2,%3,%4").arg(crop.x(), 0, 'f', 4).arg(crop.y(), 0, 'f', 4).arg(crop.width(), 0, 'f', 4).arg(crop.height(), 0, 'f', 4);
    if (enhance)
        parts << QStringLiteral("e");
    return parts.join(QLatin1Char('_'));
}

PhotoEdit PhotoEdit::fromSpec(const QString &spec)
{
    PhotoEdit e;
    const QStringList parts = spec.split(QLatin1Char('_'), Qt::SkipEmptyParts);
    for (const QString &p : parts) {
        if (p.startsWith(QLatin1Char('r'))) {
            e.rotation = ((p.mid(1).toInt() % 4) + 4) % 4;
        } else if (p.startsWith(QLatin1Char('c'))) {
            const QStringList v = p.mid(1).split(QLatin1Char(','));
            if (v.size() == 4) {
                QRectF r(v[0].toDouble(), v[1].toDouble(), v[2].toDouble(), v[3].toDouble());
                r = r.intersected(QRectF(0, 0, 1, 1));
                if (r.width() > 0.01 && r.height() > 0.01)
                    e.crop = r;
            }
        } else if (p == QLatin1String("e")) {
            e.enhance = true;
        }
    }
    return e;
}

PhotoEdit PhotoEdit::withoutCrop() const
{
    PhotoEdit e = *this;
    e.crop = QRectF(0, 0, 1, 1);
    return e;
}

QSize PhotoEdit::resultSize(const QSize &native) const
{
    const QSize s = (rotation % 2) ? QSize(native.height(), native.width()) : native;
    return QSize(std::max(1, int(std::lround(s.width() * crop.width()))), std::max(1, int(std::lround(s.height() * crop.height()))));
}

namespace PhotoOps {

QImage rotate(const QImage &img, int quarterTurns)
{
    const int q = ((quarterTurns % 4) + 4) % 4;
    if (q == 0 || img.isNull())
        return img;
    return img.transformed(QTransform().rotate(90.0 * q));
}

QImage cropNormalized(const QImage &img, const QRectF &crop)
{
    if (img.isNull())
        return img;
    QRect r(int(std::lround(crop.x() * img.width())), int(std::lround(crop.y() * img.height())),
            int(std::lround(crop.width() * img.width())), int(std::lround(crop.height() * img.height())));
    r = r.intersected(img.rect());
    if (r.width() < 1 || r.height() < 1)
        return img;
    return img.copy(r);
}

QImage autoEnhance(const QImage &src)
{
    if (src.isNull())
        return src;
    QImage img = src.convertToFormat(QImage::Format_RGB32);
    std::array<quint32, 256> hist{};
    const int step = std::max(1, std::min(img.width(), img.height()) / 96);
    quint64 total = 0;
    for (int y = 0; y < img.height(); y += step) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); x += step) {
            hist[qGray(line[x])]++;
            ++total;
        }
    }
    if (total == 0)
        return img;
    int lo = 0, hi = 255;
    quint64 acc = 0;
    for (int i = 0; i < 256; ++i) {
        acc += hist[i];
        if (acc >= total / 100) {
            lo = i;
            break;
        }
    }
    acc = 0;
    for (int i = 255; i >= 0; --i) {
        acc += hist[i];
        if (acc >= total / 100) {
            hi = i;
            break;
        }
    }
    if (hi - lo < 16) {
        lo = std::max(0, lo - 8);
        hi = std::min(255, hi + 8);
    }
    std::array<quint8, 256> lut{};
    for (int i = 0; i < 256; ++i) {
        const double t = std::clamp((i - lo) / double(hi - lo), 0.0, 1.0);
        lut[i] = quint8(std::lround(255.0 * std::pow(t, 0.94)));
    }
    constexpr double sat = 1.14;
    const auto cl = [](double v) { return int(std::clamp(v, 0.0, 255.0) + 0.5); };
    for (int y = 0; y < img.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            const double r = lut[qRed(line[x])], g = lut[qGreen(line[x])], b = lut[qBlue(line[x])];
            const double l = 0.299 * r + 0.587 * g + 0.114 * b;
            line[x] = qRgb(cl(l + (r - l) * sat), cl(l + (g - l) * sat), cl(l + (b - l) * sat));
        }
    }
    return img;
}

QImage apply(const QImage &img, const PhotoEdit &edit)
{
    QImage out = rotate(img, edit.rotation);
    if (edit.hasCrop())
        out = cropNormalized(out, edit.crop);
    if (edit.enhance)
        out = autoEnhance(out);
    return out;
}

} // namespace PhotoOps
