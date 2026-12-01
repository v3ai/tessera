// SPDX-License-Identifier: GPL-3.0-or-later
#include "artpalette.h"

#include <QImageReader>
#include <algorithm>
#include <array>
#include <cmath>

QColor ArtPalette::clampForBackground(const QColor &c)
{
    float h = 0, s = 0, l = 0, a = 1;
    c.toHsl().getHslF(&h, &s, &l, &a);
    if (h < 0)
        h = 0;          // achromatic
    s = std::min<float>(s, kMaxSaturation);
    l = std::clamp<float>(l, kMinLightness, kMaxLightness);
    return QColor::fromHslF(h, s, l, 1.0f).toRgb();
}

QList<QColor> ArtPalette::fromSeed(qreal hue)
{
    hue = hue - std::floor(hue);
    // The same two stops the generated cover gradient uses, darkened for the card.
    const QColor a = QColor::fromHslF(float(hue), 0.58f, 0.46f);
    const QColor b = QColor::fromHslF(float(std::fmod(hue + 0.08, 1.0)), 0.66f, 0.27f);
    return {clampForBackground(a), clampForBackground(b)};
}

QList<QColor> ArtPalette::fromImage(const QImage &source)
{
    if (source.isNull())
        return {};
    const QImage img = source.width() > 48 || source.height() > 48
        ? source.scaled(48, 48, Qt::IgnoreAspectRatio, Qt::FastTransformation).convertToFormat(QImage::Format_RGB32)
        : source.convertToFormat(QImage::Format_RGB32);

    // Hue histogram in 24 buckets over the coloured pixels; each bucket remembers its mean colour.
    constexpr int kBuckets = 24;
    struct Bucket { double weight = 0, r = 0, g = 0, b = 0; };
    std::array<Bucket, kBuckets> buckets{};
    double gr = 0, gg = 0, gb = 0;
    int all = 0;
    for (int y = 0; y < img.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            const QColor c = QColor::fromRgb(line[x]);
            gr += c.redF(); gg += c.greenF(); gb += c.blueF();
            ++all;
            float h, s, l;
            c.getHslF(&h, &s, &l);
            if (h < 0 || s < 0.15f || l < 0.08f || l > 0.94f)
                continue;           // greys, near black and near white say nothing about the hue
            Bucket &bk = buckets[std::min(kBuckets - 1, int(h * kBuckets))];
            const double w = s;     // saturated pixels count more
            bk.weight += w;
            bk.r += c.redF() * w;
            bk.g += c.greenF() * w;
            bk.b += c.blueF() * w;
        }
    }
    auto meanOf = [](const Bucket &b) {
        return QColor::fromRgbF(float(b.r / b.weight), float(b.g / b.weight), float(b.b / b.weight));
    };
    int first = -1;
    for (int i = 0; i < kBuckets; ++i)
        if (buckets[i].weight > 0 && (first < 0 || buckets[i].weight > buckets[first].weight))
            first = i;
    if (first < 0 || buckets[first].weight < all * 0.02) {
        // A grey picture: its mean colour, darkened; a slightly darker second tone.
        const QColor mean = QColor::fromRgbF(float(gr / qMax(1, all)), float(gg / qMax(1, all)), float(gb / qMax(1, all)));
        const QColor p = clampForBackground(mean);
        return {p, clampForBackground(p.darker(130))};
    }
    // The second colour: the heaviest bucket at least two buckets (30 degrees) away from the first.
    int second = -1;
    for (int i = 0; i < kBuckets; ++i) {
        const int d = std::abs(i - first);
        if (std::min(d, kBuckets - d) < 2 || buckets[i].weight <= 0)
            continue;
        if (second < 0 || buckets[i].weight > buckets[second].weight)
            second = i;
    }
    const QColor primary = clampForBackground(meanOf(buckets[first]));
    if (second < 0 || buckets[second].weight < buckets[first].weight * 0.05) {
        // One-colour art: a darker, slightly shifted shade of the same hue.
        float h, s, l;
        primary.getHslF(&h, &s, &l);
        return {primary, clampForBackground(QColor::fromHslF(std::fmod(h + 0.04f, 1.0f), s, kMinLightness))};
    }
    return {primary, clampForBackground(meanOf(buckets[second]))};
}

QVariantList ArtPalette::colors(const QUrl &art, qreal seedHue)
{
    QList<QColor> out;
    if (!art.isEmpty()) {
        auto it = m_cache.constFind(art);
        if (it != m_cache.constEnd()) {
            out = *it;
        } else {
            QImageReader reader(art.isLocalFile() ? art.toLocalFile()
                                                  : (art.scheme() == QLatin1String("qrc") ? QLatin1Char(':') + art.path() : art.toString()));
            reader.setAutoTransform(true);
            const QSize sz = reader.size();
            if (sz.isValid() && (sz.width() > 96 || sz.height() > 96))
                reader.setScaledSize(sz.scaled(96, 96, Qt::KeepAspectRatio));
            out = fromImage(reader.read());
            if (!out.isEmpty())
                m_cache.insert(art, out);
        }
    }
    if (out.isEmpty())
        out = fromSeed(seedHue);
    return {QVariant::fromValue(out.value(0)), QVariant::fromValue(out.value(1))};
}
