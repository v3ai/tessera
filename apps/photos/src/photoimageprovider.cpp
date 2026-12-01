// SPDX-License-Identifier: GPL-3.0-or-later
#include "photoimageprovider.h"

#include "mockdata.h"
#include "photoedit.h"

#include <QCache>
#include <QFileInfo>
#include <QImageReader>
#include <QMutex>
#include <QMutexLocker>
#include <QPointer>
#include <QQuickTextureFactory>
#include <QRunnable>
#include <QThreadPool>
#include <atomic>
#include <cmath>

namespace {

QMutex &cacheMutex()
{
    static QMutex m;
    return m;
}
QCache<QString, QImage> &cache()
{
    static QCache<QString, QImage> c(48 * 1024); // KiB
    return c;
}
QThreadPool &pool()
{
    static QThreadPool *p = [] {
        auto *tp = new QThreadPool;
        tp->setMaxThreadCount(3);
        return tp;
    }();
    return *p;
}
std::atomic<int> g_seq{0};

struct ParsedId {
    QString kind;
    PhotoEdit edit;
    QString path;
    bool ok = false;
};

ParsedId parse(const QString &id)
{
    ParsedId r;
    const QStringList parts = id.split(QLatin1Char('/'));
    if (parts.size() < 3)
        return r;
    r.kind = parts[0];
    r.edit = PhotoEdit::fromSpec(parts[1]);
    r.path = QString::fromUtf8(QByteArray::fromBase64(parts[2].toLatin1(), QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
    r.ok = !r.path.isEmpty() && (r.kind == QLatin1String("t") || r.kind == QLatin1String("f"));
    return r;
}

// Scale factor (<= 1) the decoder has to apply to the rotated + cropped image.
double scaleFor(const QString &kind, const QSizeF &result, const QSize &req)
{
    double k = 1.0;
    if (kind == QLatin1String("t")) {
        if (req.width() > 0)
            k = req.width() / std::min(result.width(), result.height());
    } else {
        if (req.width() > 0)
            k = std::min(k, req.width() / result.width());
        if (req.height() > 0)
            k = std::min(k, req.height() / result.height());
    }
    return std::min(1.0, k);
}

class Response : public QQuickImageResponse
{
public:
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(m_image); }
    void cancel() override { m_cancelled = true; }
    bool cancelled() const { return m_cancelled; }
    void deliver(const QImage &img)
    {
        m_image = img;
        emit finished();
    }

private:
    QImage m_image;
    std::atomic<bool> m_cancelled{false};
};

// The runnable never touches the response directly: the result goes back through a queued call
// bound to the response as context, which is dropped when the engine has already deleted it.
class Task : public QRunnable
{
public:
    Task(Response *r, const QString &id, const QSize &size) : m_resp(r), m_id(id), m_size(size) {}
    void run() override
    {
        QImage img;
        if (m_resp && !m_resp->cancelled())
            img = PhotoImageProvider::load(m_id, m_size);
        if (!m_resp)
            return;
        Response *r = m_resp.data();
        QMetaObject::invokeMethod(r, [r, img] { r->deliver(img); }, Qt::QueuedConnection);
    }

private:
    QPointer<Response> m_resp;
    QString m_id;
    QSize m_size;
};

} // namespace

PhotoImageProvider::PhotoImageProvider() = default;

QString PhotoImageProvider::makeId(const QString &kind, const QString &spec, const QString &path)
{
    return kind + QLatin1Char('/') + spec + QLatin1Char('/')
        + QString::fromLatin1(path.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
}

QQuickImageResponse *PhotoImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *r = new Response;
    pool().start(new Task(r, id, requestedSize), ++g_seq); // higher priority first: the newest request wins
    return r;
}

void PhotoImageProvider::clearCache()
{
    QMutexLocker l(&cacheMutex());
    cache().clear();
}

int PhotoImageProvider::cacheEntries()
{
    QMutexLocker l(&cacheMutex());
    return cache().count();
}

QImage PhotoImageProvider::load(const QString &id, const QSize &req)
{
    const ParsedId pid = parse(id);
    if (!pid.ok)
        return {};
    const bool mock = MockData::isMockPath(pid.path);
    const bool thumb = pid.kind == QLatin1String("t");
    QString key;
    if (thumb) {
        const qint64 stamp = mock ? 0 : QFileInfo(pid.path).lastModified().toMSecsSinceEpoch();
        key = id + QLatin1Char('|') + QString::number(req.width()) + QLatin1Char('|') + QString::number(stamp);
        QMutexLocker l(&cacheMutex());
        if (const QImage *hit = cache().object(key))
            return *hit;
    }

    QImage out;
    const PhotoEdit &e = pid.edit;
    if (mock) {
        const int mid = MockData::idOf(pid.path);
        const QSize native = MockData::nativeSize(mid);
        const QSizeF result = e.resultSize(native);
        const double k = scaleFor(pid.kind, result, req);
        // The painter is resolution independent; render the rotated frame at the needed scale.
        const QSize rot = (e.rotation % 2) ? QSize(native.height(), native.width()) : native;
        QSize want(std::max(1, int(std::lround(rot.width() * k / std::max(0.01, e.crop.width())))),
                   std::max(1, int(std::lround(rot.height() * k / std::max(0.01, e.crop.height())))));
        want = want.boundedTo(rot);
        const QSize unrot = (e.rotation % 2) ? QSize(want.height(), want.width()) : want;
        out = PhotoOps::apply(MockData::render(mid, unrot), e);
    } else {
        QImageReader reader(pid.path);
        reader.setAutoTransform(true);
        QSize native = reader.size();
        if (!native.isValid()) {
            QImage whole = reader.read();
            if (whole.isNull())
                return {};
            out = PhotoOps::apply(whole, e);
        } else {
            // size() is the stored orientation; the displayed one differs for EXIF-rotated files.
            const bool swapped = reader.transformation().testFlag(QImageIOHandler::TransformationRotate90);
            const QSize oriented = swapped ? native.transposed() : native;
            const QSizeF result = e.resultSize(oriented);
            const double k = scaleFor(pid.kind, result, req);
            if (k < 0.999) {
                // Decode the full frame at k / crop so the cropped part still has enough pixels.
                const double kk = std::min(1.0, k / std::max(0.05, std::min(e.crop.width(), e.crop.height())));
                QSize scaled(std::max(1, int(std::lround(native.width() * kk))), std::max(1, int(std::lround(native.height() * kk))));
                reader.setScaledSize(scaled);
            }
            QImage whole = reader.read();
            if (whole.isNull())
                return {};
            out = PhotoOps::apply(whole, e);
        }
    }
    if (out.isNull())
        return {};
    // Final pass for odd sizes (formats that ignore the scaled size, tiny crops).
    if (thumb && req.width() > 0 && std::min(out.width(), out.height()) > req.width() * 3 / 2) {
        out = out.scaled(out.width() > out.height() ? QSize(10000, req.width()) : QSize(req.width(), 10000), Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    } else if (!thumb && ((req.width() > 0 && out.width() > req.width() * 3 / 2) || (req.height() > 0 && out.height() > req.height() * 3 / 2))) {
        out = out.scaled(req.width() > 0 ? req.width() : 100000, req.height() > 0 ? req.height() : 100000, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    if (thumb) {
        QMutexLocker l(&cacheMutex());
        cache().insert(key, new QImage(out), int(out.sizeInBytes() / 1024));
    }
    return out;
}
