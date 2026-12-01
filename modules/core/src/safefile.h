// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QBuffer>
#include <QByteArray>
#include <QFile>
#include <QImage>
#include <QImageReader>
#include <QString>

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// Helpers for loading files whose path a client controls (notification
// app_icon / image-path, MPRIS artUrl). Such paths may name a FIFO (open()
// blocks forever) or a device like /dev/zero (reads never end), so we open
// non-blocking, require a regular file, and cap the size.
namespace SafeFile {

constexpr qint64 kMaxImageBytes = 8 * 1024 * 1024;
constexpr int kMaxImageDim = 4096;

// Reads a regular file of at most `maxBytes`; empty array otherwise.
inline QByteArray readRegular(const QString &path, qint64 maxBytes = kMaxImageBytes)
{
    const QByteArray p = path.toLocal8Bit();
    const int fd = ::open(p.constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0)
        return {};
    QByteArray out;
    struct stat st;
    if (::fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size <= maxBytes) {
        out.resize(st.st_size);
        qint64 got = 0;
        while (got < st.st_size) {
            const ssize_t n = ::read(fd, out.data() + got, size_t(st.st_size - got));
            if (n <= 0)
                break;
            got += n;
        }
        out.resize(got);
    }
    ::close(fd);
    return out;
}

inline bool isRegular(const QString &path, qint64 maxBytes = kMaxImageBytes)
{
    const QByteArray p = path.toLocal8Bit();
    const int fd = ::open(p.constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0)
        return false;
    struct stat st;
    const bool ok = ::fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size <= maxBytes;
    ::close(fd);
    return ok;
}

// Qt resource paths (":/x" or "qrc:/x") name files compiled into the binary (module assets). POSIX
// open() cannot reach them; they are trusted, but still read through QFile with the same size cap.
inline bool isResourcePath(const QString &path)
{
    return path.startsWith(QLatin1String(":/")) || path.startsWith(QLatin1String("qrc:/"));
}

// "qrc:/a", "qrc:///a" -> ":/a"; anything else unchanged.
inline QString resourceFilePath(const QString &path)
{
    if (!path.startsWith(QLatin1String("qrc:")))
        return path;
    QString rest = path.mid(4);
    while (rest.startsWith(QLatin1String("//")))
        rest.remove(0, 1);
    return QLatin1Char(':') + rest;
}

inline QByteArray readResource(const QString &path, qint64 maxBytes = kMaxImageBytes)
{
    QFile f(resourceFilePath(path));
    if (!f.open(QIODevice::ReadOnly) || f.size() > maxBytes)
        return {};
    return f.read(maxBytes);
}

// A regular file or a Qt resource; empty array otherwise.
inline QByteArray readAny(const QString &path, qint64 maxBytes = kMaxImageBytes)
{
    return isResourcePath(path) ? readResource(path, maxBytes) : readRegular(path, maxBytes);
}

inline QImage decodeImage(QByteArray data)
{
    if (data.isEmpty())
        return {};
    QBuffer buf(&data);
    buf.open(QIODevice::ReadOnly);
    QImageReader r(&buf);
    r.setAllocationLimit(128); // MB
    const QSize s = r.size();
    if (s.isValid() && (s.width() > kMaxImageDim || s.height() > kMaxImageDim))
        return {};
    return r.read();
}

// Decodes a size-capped regular image file with bounded dimensions/memory.
inline QImage loadImage(const QString &path)
{
    return decodeImage(readRegular(path));
}

// Same for icon files, which may also be Qt resources (module assets).
inline QImage loadImageAny(const QString &path)
{
    return decodeImage(readAny(path));
}

} // namespace SafeFile
