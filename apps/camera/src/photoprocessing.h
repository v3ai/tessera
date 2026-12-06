// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QImage>
#include <QRect>
#include <QSize>

class QIODevice;

// What happens to a photo between the camera frame and the file: turned upright, digital zoom
// (centred crop by 1/zoom), frame shape crop, then one JPEG encode. Shared by the own pipeline
// (which does it all before its single encode) and MediaStore::processCapture (for backends that
// hand over a finished file). Crops only: no pixel is resampled.
namespace PhotoProcessing {

// JPEG quality of every photo the app writes (was 92). Qt's encoder keeps full-resolution chroma
// (4:4:4) at this quality; 95 scales libjpeg's quantisation tables to 10 % instead of 16 % (steps
// 5/8 as coarse) for the fine detail of a 9 MP soft ISP frame, at the cost of larger files. Huffman tables are optimised, which makes
// the file smaller at no cost in quality.
inline constexpr int kJpegQuality = 95;

// 0 / 90 / 180 / 270 (clockwise) for any multiple of 90, negative ones included; other values
// are rounded down to the multiple of 90 below them.
int normalizedRotation(int degrees);

// The part of an (already upright) image of `size` that is kept: centred, 1/zoom of each side when
// zoom > 1.01, then trimmed to the portrait frame shape `aspect` (height / width, 0 = keep);
// square forces aspect 1.
QRect cropRect(const QSize &size, qreal zoom, qreal aspect, bool square = false);

// The finished photo: rotated clockwise by `rotation`, then cropped by cropRect.
QImage process(const QImage &image, qreal zoom, qreal aspect, int rotation, bool square = false);

// Writes `image` as JPEG at `quality` with optimised Huffman tables. False on failure.
bool writeJpeg(const QImage &image, QIODevice *device, int quality = kJpegQuality);

} // namespace PhotoProcessing
