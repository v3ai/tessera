// SPDX-License-Identifier: GPL-3.0-or-later
#include "photoprocessing.h"

#include <QImageWriter>
#include <QTransform>

namespace PhotoProcessing {

int normalizedRotation(int degrees)
{
    return ((degrees % 360) + 360) % 360 / 90 * 90;
}

QRect cropRect(const QSize &size, qreal zoom, qreal aspect, bool square)
{
    QRect r(QPoint(0, 0), size);
    if (size.isEmpty())
        return r;
    if (zoom > 1.01) {
        const int w = qMax(1, qRound(r.width() / zoom)), h = qMax(1, qRound(r.height() / zoom));
        r = QRect(r.x() + (r.width() - w) / 2, r.y() + (r.height() - h) / 2, w, h);
    }
    if (square) {
        const int s = qMin(r.width(), r.height());
        return QRect(r.x() + (r.width() - s) / 2, r.y() + (r.height() - s) / 2, s, s);
    }
    if (aspect > 0) {
        // Portrait frame shape h / w: trim whichever side is too long, centred.
        const qreal hw = qreal(r.height()) / qMax(1, r.width());
        if (hw < aspect - 0.01) {
            const int w = qMax(1, qRound(r.height() / aspect));
            r = QRect(r.x() + (r.width() - w) / 2, r.y(), w, r.height());
        } else if (hw > aspect + 0.01) {
            const int h = qMax(1, qRound(r.width() * aspect));
            r = QRect(r.x(), r.y() + (r.height() - h) / 2, r.width(), h);
        }
    }
    return r;
}

QImage process(const QImage &image, qreal zoom, qreal aspect, int rotation, bool square)
{
    if (image.isNull())
        return image;
    rotation = normalizedRotation(rotation);
    // Multiples of 90 degrees are exact pixel moves in QImage (no filtering).
    const QImage upright = rotation != 0 ? image.transformed(QTransform().rotate(rotation)) : image;
    const QRect r = cropRect(upright.size(), zoom, aspect, square);
    return r.size() == upright.size() ? upright : upright.copy(r);
}

bool writeJpeg(const QImage &image, QIODevice *device, int quality)
{
    if (image.isNull() || !device)
        return false;
    QImageWriter writer(device, "jpeg");
    writer.setQuality(quality);
    writer.setOptimizedWrite(true);
    return writer.write(image);
}

} // namespace PhotoProcessing
