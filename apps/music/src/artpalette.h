// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QColor>
#include <QHash>
#include <QImage>
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Background colours of the always-dark Now Playing card, derived from the cover art:
// the dominant hue and the second most frequent (different) hue, converted to HSL with the
// lightness clamped to 0.18..0.32 and the saturation to <= 0.55, so white text always reads.
// Generated covers (no picture) derive both colours from the album seed's hue instead.
//   ArtPalette.colors(Player.current.art, Art.hue(Player.current.seed))  ->  [primary, secondary]
// Results are cached per picture URL (covers are shared per album).
class ArtPalette : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit ArtPalette(QObject *parent = nullptr) : QObject(parent) {}

    // [primary, secondary] as colours. `seedHue` (0..1) is used when there is no readable picture.
    Q_INVOKABLE QVariantList colors(const QUrl &art, qreal seedHue);

    // The pure parts, for tests.
    static QList<QColor> fromImage(const QImage &image);           // empty when the image is null
    static QList<QColor> fromSeed(qreal hue);
    static QColor clampForBackground(const QColor &c);

    static constexpr qreal kMinLightness = 0.18;
    static constexpr qreal kMaxLightness = 0.32;
    static constexpr qreal kMaxSaturation = 0.55;

private:
    QHash<QUrl, QList<QColor>> m_cache;
};
