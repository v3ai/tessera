// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QSize>
#include <QString>

// image://photos/<kind>/<edit spec>/<base64url(path)>
//   kind "t": cover thumbnail, the SHORTER side of the result equals requestedSize.width()
//   kind "f": fit inside requestedSize (0 = unbounded)
// Decoding happens on a small thread pool with QImageReader scaled loading (JPEG decodes at a
// reduced size), the newest request first so a fast scroll never waits for stale cells; thumbnails
// go through a byte-bounded in-memory cache on top of the QML pixmap cache.
class PhotoImageProvider : public QQuickAsyncImageProvider
{
public:
    PhotoImageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static QString makeId(const QString &kind, const QString &spec, const QString &path);
    // Synchronous core, also used by tests. Returns a null image when the file cannot be read.
    static QImage load(const QString &id, const QSize &requestedSize);
    static void clearCache();
    static int cacheEntries();
};
