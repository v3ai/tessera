// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QImage>
#include <QRectF>
#include <QString>

// Non-destructive edit of one photo: quarter turns, a crop (normalised to the rotated image) and
// an automatic enhancement. Stored as a short spec string that is also part of the image URL, so
// every thumbnail and cache entry follows the edit by itself.
struct PhotoEdit {
    int rotation = 0; // quarter turns clockwise, 0..3
    QRectF crop = QRectF(0, 0, 1, 1);
    bool enhance = false;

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
QImage apply(const QImage &img, const PhotoEdit &edit);
} // namespace PhotoOps
