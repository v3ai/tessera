// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QImage>
#include <QMap>
#include <QRectF>
#include <QString>
#include <QStringList>

// Non-destructive edit of one photo: quarter turns, flip, straighten, a crop (normalised to the
// rotated image), colour adjustments, a filter and the old one-tap enhancement. Stored as a short
// spec string that is also part of the image URL, so every thumbnail and cache entry follows the
// edit by itself. Tokens, joined by '_' (unknown ones are ignored on read):
//   r<quarter turns>  c<x>,<y>,<w>,<h>  e  s<degrees>  fh  a<key><+/-value>  f<filter>,<intensity>
// e.g. "r1_c0.1000,0.1000,0.8000,0.8000_s-3.5_fh_aex+30_aco-10_fmono,80".
struct PhotoEdit {
    int rotation = 0; // quarter turns clockwise, 0..3
    QRectF crop = QRectF(0, 0, 1, 1);
    bool enhance = false;   // the old auto enhance (same as Auto at 100)
    double straighten = 0;  // degrees, -45 .. 45, around the centre, scaled to cover the frame
    bool flipH = false;     // mirrored left to right (before straighten and crop)
    QMap<QString, int> adjust; // key -> -100 .. 100 (Sharpness, Vignette, Auto: 0 .. 100); zeros are dropped
    QString filter;         // "" or one of filterNames()
    int filterAmount = 100; // 0 .. 100

    // Adjustment keys in tool order: Auto, Exposure, Highlights, Shadows, Contrast, Brightness,
    // Black point, Saturation, Vibrance, Warmth, Tint, Sharpness, Vignette.
    static const QStringList &adjustKeys();
    static const QStringList &filterNames(); // vivid warm cool dramatic faded mono ink sepia
    static bool isPositiveOnly(const QString &key); // au, sp, vg

    bool isIdentity() const;
    bool hasCrop() const;
    // "n" for no edit, else e.g. "r1_c0.1000,0.1000,0.8000,0.8000_e".
    QString toSpec() const;
    static PhotoEdit fromSpec(const QString &spec);
    // The same edit without its crop (the editor previews the crop with an overlay).
    PhotoEdit withoutCrop() const;
    // Size after rotation + crop for an untouched size.
    QSize resultSize(const QSize &native) const;
};

namespace PhotoOps {
QImage rotate(const QImage &img, int quarterTurns);
QImage cropNormalized(const QImage &img, const QRectF &crop);
// Stretches the luminance range (1% / 99% percentiles), a touch of gamma and saturation.
QImage autoEnhance(const QImage &img);
// Colour adjustments (PhotoEdit::adjust); keys missing or 0 do nothing.
QImage adjust(const QImage &img, const QMap<QString, int> &values);
// A named filter blended with the original by amount / 100.
QImage filter(const QImage &img, const QString &name, int amount);
// Rotates by `degrees` around the centre, scaled up just enough that no empty corner shows.
QImage straighten(const QImage &img, double degrees);
QImage apply(const QImage &img, const PhotoEdit &edit);
} // namespace PhotoOps
