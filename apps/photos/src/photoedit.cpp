// SPDX-License-Identifier: GPL-3.0-or-later
#include "photoedit.h"

#include <QPainter>
#include <QStringList>
#include <QTransform>
#include <algorithm>
#include <array>
#include <cmath>

bool PhotoEdit::hasCrop() const
{
    return crop.x() > 0.0001 || crop.y() > 0.0001 || crop.width() < 0.9999 || crop.height() < 0.9999;
}

const QStringList &PhotoEdit::adjustKeys()
{
    static const QStringList keys = {
        QStringLiteral("au"), QStringLiteral("ex"), QStringLiteral("hi"), QStringLiteral("sh"), QStringLiteral("co"),
        QStringLiteral("br"), QStringLiteral("bp"), QStringLiteral("sa"), QStringLiteral("vi"), QStringLiteral("wa"),
        QStringLiteral("ti"), QStringLiteral("sp"), QStringLiteral("vg"),
    };
    return keys;
}

const QStringList &PhotoEdit::filterNames()
{
    static const QStringList names = {
        QStringLiteral("vivid"), QStringLiteral("warm"), QStringLiteral("cool"), QStringLiteral("dramatic"),
        QStringLiteral("faded"), QStringLiteral("mono"), QStringLiteral("ink"), QStringLiteral("sepia"),
    };
    return names;
}

bool PhotoEdit::isPositiveOnly(const QString &key)
{
    return key == QLatin1String("au") || key == QLatin1String("sp") || key == QLatin1String("vg");
}

bool PhotoEdit::isIdentity() const
{
    return rotation == 0 && !enhance && !hasCrop() && std::abs(straighten) < 0.05 && !flipH && adjust.isEmpty()
        && (filter.isEmpty() || filterAmount <= 0);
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
    if (std::abs(straighten) >= 0.05)
        parts << QStringLiteral("s") + QString::number(std::round(straighten * 10) / 10, 'g', 4);
    if (flipH)
        parts << QStringLiteral("fh");
    for (const QString &k : adjustKeys()) {
        const int v = adjust.value(k);
        if (v != 0)
            parts << QStringLiteral("a%1%2%3").arg(k, v > 0 ? QStringLiteral("+") : QString()).arg(v);
    }
    if (!filter.isEmpty() && filterAmount > 0)
        parts << QStringLiteral("f%1,%2").arg(filter).arg(filterAmount);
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
        } else if (p == QLatin1String("fh")) {
            e.flipH = true;
        } else if (p.startsWith(QLatin1Char('s'))) {
            bool ok = false;
            const double d = p.mid(1).toDouble(&ok);
            if (ok && std::isfinite(d))
                e.straighten = std::clamp(d, -45.0, 45.0);
        } else if (p.startsWith(QLatin1Char('a')) && p.size() >= 4) {
            const QString key = p.mid(1, 2);
            bool ok = false;
            const int v = p.mid(3).toInt(&ok);
            if (ok && adjustKeys().contains(key)) {
                const int c = std::clamp(v, isPositiveOnly(key) ? 0 : -100, 100);
                if (c != 0)
                    e.adjust.insert(key, c);
            }
        } else if (p.startsWith(QLatin1Char('f'))) {
            const QStringList v = p.mid(1).split(QLatin1Char(','));
            bool ok = false;
            const int amount = v.size() == 2 ? v[1].toInt(&ok) : 0;
            if (ok && filterNames().contains(v[0]) && amount > 0) {
                e.filter = v[0];
                e.filterAmount = std::min(100, amount);
            }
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

namespace {
inline double smoothstep(double a, double b, double x)
{
    const double t = std::clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3 - 2 * t);
}
inline double luma(double r, double g, double b) { return 0.299 * r + 0.587 * g + 0.114 * b; }
inline int to8(double v) { return int(std::clamp(v, 0.0, 1.0) * 255.0 + 0.5); }
// a + (b - a) * t for two images of the same size.
QImage blend(const QImage &a, const QImage &b, double t)
{
    if (t >= 0.999)
        return b;
    QImage out = a.convertToFormat(QImage::Format_RGB32);
    const QImage bb = b.convertToFormat(QImage::Format_RGB32);
    const auto mix = [t](int p, int q) { return int(p + (q - p) * t + 0.5); };
    for (int y = 0; y < out.height(); ++y) {
        QRgb *o = reinterpret_cast<QRgb *>(out.scanLine(y));
        const QRgb *q = reinterpret_cast<const QRgb *>(bb.constScanLine(y));
        for (int x = 0; x < out.width(); ++x)
            o[x] = qRgb(mix(qRed(o[x]), qRed(q[x])), mix(qGreen(o[x]), qGreen(q[x])), mix(qBlue(o[x]), qBlue(q[x])));
    }
    return out;
}
} // namespace

QImage adjust(const QImage &src, const QMap<QString, int> &values)
{
    if (src.isNull() || values.isEmpty())
        return src;
    QImage img = src.convertToFormat(QImage::Format_RGB32);
    const auto val = [&](const char *k) { return values.value(QLatin1String(k)) / 100.0; };
    const double au = val("au");
    if (au > 0)
        img = blend(img, autoEnhance(img), au);
    const double ex = val("ex"), hi = val("hi"), sh = val("sh"), co = val("co"), br = val("br"), bp = val("bp");
    const double sa = val("sa"), vi = val("vi"), wa = val("wa"), ti = val("ti"), vg = val("vg");
    const double gain = std::pow(2.0, ex * 1.5);
    const double black = bp * 0.2;
    const bool tone = ex != 0 || hi != 0 || sh != 0 || co != 0 || br != 0 || bp != 0;
    const bool colour = sa != 0 || vi != 0 || wa != 0 || ti != 0;
    const double cxm = img.width() / 2.0, cym = img.height() / 2.0;
    const double rmax = std::sqrt(cxm * cxm + cym * cym);
    if (tone || colour || vg != 0) {
        for (int y = 0; y < img.height(); ++y) {
            QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
            for (int x = 0; x < img.width(); ++x) {
                double c[3] = {qRed(line[x]) / 255.0, qGreen(line[x]) / 255.0, qBlue(line[x]) / 255.0};
                if (tone) {
                    const double l0 = luma(c[0], c[1], c[2]);
                    const double hw = smoothstep(0.45, 1.0, l0), sw = 1.0 - smoothstep(0.0, 0.55, l0);
                    for (double &v : c) {
                        v *= gain;
                        v += (hi * hw + sh * sw) * 0.3;
                        v = br >= 0 ? v + br * 0.3 * (1 - v) : v * (1 + br * 0.3);
                        v = (v - 0.5) * (1 + co) + 0.5;
                        v = (v - black) / std::max(0.05, 1 - black);
                        v = std::clamp(v, 0.0, 1.0);
                    }
                }
                if (colour) {
                    c[0] += wa * 0.10;
                    c[2] -= wa * 0.10;
                    c[1] -= ti * 0.08;
                    const double l = luma(c[0], c[1], c[2]);
                    const double mx = std::max({c[0], c[1], c[2]}), mn = std::min({c[0], c[1], c[2]});
                    const double satNow = mx > 0 ? (mx - mn) / mx : 0;
                    const double k = std::max(0.0, (1 + sa) * (1 + vi * (1 - satNow)));
                    for (double &v : c)
                        v = l + (v - l) * k;
                }
                if (vg > 0) {
                    const double dx = x - cxm, dy = y - cym;
                    const double f = 1 - vg * 0.6 * smoothstep(0.35, 1.0, std::sqrt(dx * dx + dy * dy) / rmax);
                    for (double &v : c)
                        v *= f;
                }
                line[x] = qRgb(to8(c[0]), to8(c[1]), to8(c[2]));
            }
        }
    }
    const double sp = val("sp");
    if (sp > 0 && img.width() > 2 && img.height() > 2) {
        // Unsharp mask against a 3x3 box blur.
        const QImage orig = img;
        for (int y = 1; y < img.height() - 1; ++y) {
            QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
            const QRgb *rows[3] = {reinterpret_cast<const QRgb *>(orig.constScanLine(y - 1)),
                                   reinterpret_cast<const QRgb *>(orig.constScanLine(y)),
                                   reinterpret_cast<const QRgb *>(orig.constScanLine(y + 1))};
            for (int x = 1; x < img.width() - 1; ++x) {
                int sum[3] = {0, 0, 0};
                for (const QRgb *row : rows) {
                    for (int dx = -1; dx <= 1; ++dx) {
                        sum[0] += qRed(row[x + dx]);
                        sum[1] += qGreen(row[x + dx]);
                        sum[2] += qBlue(row[x + dx]);
                    }
                }
                const QRgb o = rows[1][x];
                const auto sharp = [sp](int v, int s) { return std::clamp(int(v + (v - s / 9.0) * sp * 1.5 + 0.5), 0, 255); };
                line[x] = qRgb(sharp(qRed(o), sum[0]), sharp(qGreen(o), sum[1]), sharp(qBlue(o), sum[2]));
            }
        }
    }
    return img;
}

QImage filter(const QImage &src, const QString &name, int amount)
{
    if (src.isNull() || name.isEmpty() || amount <= 0)
        return src;
    QImage img = src.convertToFormat(QImage::Format_RGB32);
    const QImage orig = img;
    for (int y = 0; y < img.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            double r = qRed(line[x]) / 255.0, g = qGreen(line[x]) / 255.0, b = qBlue(line[x]) / 255.0;
            const double l = luma(r, g, b);
            const auto sat = [&](double k) {
                const double ll = luma(r, g, b);
                r = ll + (r - ll) * k;
                g = ll + (g - ll) * k;
                b = ll + (b - ll) * k;
            };
            const auto contrast = [&](double k) {
                r = (r - 0.5) * k + 0.5;
                g = (g - 0.5) * k + 0.5;
                b = (b - 0.5) * k + 0.5;
            };
            if (name == QLatin1String("vivid")) {
                sat(1.35);
                contrast(1.08);
            } else if (name == QLatin1String("warm")) {
                r += 0.06;
                b -= 0.06;
                sat(1.08);
            } else if (name == QLatin1String("cool")) {
                r -= 0.05;
                b += 0.07;
                sat(0.95);
            } else if (name == QLatin1String("dramatic")) {
                sat(0.8);
                contrast(1.35);
                r *= 0.94;
                g *= 0.94;
                b *= 0.94;
            } else if (name == QLatin1String("faded")) {
                sat(0.75);
                contrast(0.78);
                r += 0.04;
                g += 0.04;
                b += 0.03;
            } else if (name == QLatin1String("mono")) {
                r = g = b = l;
            } else if (name == QLatin1String("ink")) {
                r = g = b = std::clamp((l - 0.5) * 1.5 + 0.5, 0.0, 1.0);
            } else if (name == QLatin1String("sepia")) {
                r = l * 1.07 + 0.05;
                g = l * 0.90 + 0.03;
                b = l * 0.70;
            }
            line[x] = qRgb(to8(r), to8(g), to8(b));
        }
    }
    return blend(orig, img, std::min(100, amount) / 100.0);
}

QImage straighten(const QImage &img, double degrees)
{
    if (img.isNull() || std::abs(degrees) < 0.05)
        return img;
    const double a = std::abs(degrees) * M_PI / 180.0;
    const double w = img.width(), h = img.height();
    // Scale so the turned image still covers the whole w x h frame.
    const double k = std::max((w * std::cos(a) + h * std::sin(a)) / w, (w * std::sin(a) + h * std::cos(a)) / h);
    QImage out(img.size(), QImage::Format_RGB32);
    out.fill(Qt::black);
    QPainter p(&out);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.translate(w / 2, h / 2);
    p.rotate(degrees);
    p.scale(k, k);
    p.drawImage(QPointF(-w / 2, -h / 2), img);
    p.end();
    return out;
}

QImage apply(const QImage &img, const PhotoEdit &edit)
{
    QImage out = rotate(img, edit.rotation);
    if (edit.flipH)
        out = out.flipped(Qt::Horizontal);
    out = straighten(out, edit.straighten);
    if (edit.hasCrop())
        out = cropNormalized(out, edit.crop);
    if (edit.enhance)
        out = autoEnhance(out);
    out = adjust(out, edit.adjust);
    out = filter(out, edit.filter, edit.filterAmount);
    return out;
}

} // namespace PhotoOps
