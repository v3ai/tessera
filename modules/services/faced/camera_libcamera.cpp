// SPDX-License-Identifier: GPL-3.0-or-later
#include "camera_libcamera.h"

#include <libcamera/libcamera.h>

#include <QTransform>

#include <array>
#include <cerrno>
#include <span>

#include <sys/mman.h>

using namespace libcamera;

namespace {
// Smallest size of at least 640 x 480 (6.1); the largest one if none is that big.
Size pickSize(const StreamFormats &formats, const PixelFormat &pf, const Size &fallback)
{
    Size best;
    Size largest;
    for (const Size &s : formats.sizes(pf)) {
        if (s.width * s.height > largest.width * largest.height)
            largest = s;
        if (s.width >= 640 && s.height >= 480
            && (best.isNull() || s.width * s.height < best.width * best.height))
            best = s;
    }
    if (!best.isNull())
        return best;
    return largest.isNull() ? fallback : largest;
}

// libcamera (DRM fourcc) -> QImage formats with the same byte order in memory.
QImage::Format qtFormat(const PixelFormat &pf)
{
    if (pf == formats::BGR888)
        return QImage::Format_RGB888;  // bytes R G B
    if (pf == formats::RGB888)
        return QImage::Format_BGR888;  // bytes B G R
    if (pf == formats::XRGB8888 || pf == formats::ARGB8888)
        return QImage::Format_RGB32;   // bytes B G R X
    if (pf == formats::XBGR8888 || pf == formats::ABGR8888)
        return QImage::Format_RGBX8888; // bytes R G B X
    return QImage::Format_Invalid;
}
} // namespace

LibcameraSource::LibcameraSource(const CameraSettings &s, QObject *parent)
    : FrameSource(parent), m_settings(s)
{
    m_clock.start();
}

LibcameraSource::~LibcameraSource()
{
    stop();
}

void LibcameraSource::probe()
{
    auto cm = std::make_unique<CameraManager>();
    if (cm->start() != 0) {
        qWarning("faced: libcamera camera manager did not start");
        return;
    }
    std::shared_ptr<Camera> chosen;
    for (const std::shared_ptr<Camera> &cam : cm->cameras()) {
        const QString id = QString::fromStdString(cam->id());
        if (!m_settings.id.isEmpty()) {
            if (id == m_settings.id)
                chosen = cam;
            continue;
        }
        const auto loc = cam->properties().get(properties::Location);
        if (loc && *loc == properties::LocationFront) {
            chosen = cam;
            break;
        }
    }
    if (!chosen && m_settings.id.isEmpty()) {
        // The FP4's legacy sensor driver reports no location: the front sensor is the imx576.
        for (const std::shared_ptr<Camera> &cam : cm->cameras()) {
            const auto model = cam->properties().get(properties::Model);
            const QString id = QString::fromStdString(cam->id());
            if ((model && QString::fromUtf8(model->data(), qsizetype(model->size())).contains(QLatin1String("imx576")))
                || id.contains(QLatin1String("imx576"))) {
                chosen = cam;
                break;
            }
        }
    }
    if (chosen) {
        m_cameraId = QString::fromStdString(chosen->id());
        const auto model = chosen->properties().get(properties::Model);
        m_model = model ? QString::fromUtf8(model->data(), qsizetype(model->size())) : QString();
        const auto rot = chosen->properties().get(properties::Rotation);
        m_rotation = m_settings.rotation >= 0 ? m_settings.rotation : (rot ? int(*rot) : 270);
    }
    chosen.reset();
    cm->stop();
}

QVariantMap LibcameraSource::info() const
{
    return {{QStringLiteral("cameraId"), m_cameraId},
            {QStringLiteral("model"), m_model},
            {QStringLiteral("rotation"), m_rotation},
            {QStringLiteral("format"), m_format},
            {QStringLiteral("width"), m_size.width()},
            {QStringLiteral("height"), m_size.height()}};
}

FrameSource::OpenResult LibcameraSource::start()
{
    if (m_running)
        return Opened;
    if (m_cameraId.isEmpty())
        return NoCamera;
    m_manager = std::make_unique<CameraManager>();
    if (m_manager->start() != 0) {
        m_manager.reset();
        return Failed;
    }
    m_camera = m_manager->get(m_cameraId.toStdString());
    if (!m_camera) {
        stop();
        return NoCamera;
    }
    const int acq = m_camera->acquire();
    if (acq != 0) {
        m_camera.reset();
        stop();
        return acq == -EBUSY ? Busy : Failed;
    }
    std::unique_ptr<CameraConfiguration> config = m_camera->generateConfiguration({StreamRole::Viewfinder});
    if (!config || config->empty()) {
        stop();
        return Failed;
    }
    StreamConfiguration &sc = config->at(0);
    const std::array<PixelFormat, 6> wanted = {formats::BGR888, formats::RGB888, formats::XRGB8888,
                                               formats::XBGR8888, formats::ARGB8888, formats::ABGR8888};
    const std::vector<PixelFormat> offered = sc.formats().pixelformats();
    for (const PixelFormat &pf : wanted) {
        if (std::find(offered.begin(), offered.end(), pf) != offered.end()) {
            sc.pixelFormat = pf;
            break;
        }
    }
    sc.size = pickSize(sc.formats(), sc.pixelFormat, sc.size);
    sc.bufferCount = 4;
    if (config->validate() == CameraConfiguration::Invalid || qtFormat(sc.pixelFormat) == QImage::Format_Invalid) {
        qWarning("faced: no usable RGB stream configuration");
        stop();
        return Failed;
    }
    int rc = m_camera->configure(config.get());
    if (rc != 0) {
        stop();
        return rc == -EBUSY ? Busy : Failed;
    }
    m_stream = sc.stream();
    m_fourcc = sc.pixelFormat.fourcc();
    m_format = QString::fromStdString(sc.pixelFormat.toString());
    m_size = QSize(int(sc.size.width), int(sc.size.height));
    m_stride = int(sc.stride);

    m_allocator = std::make_unique<FrameBufferAllocator>(m_camera);
    if (m_allocator->allocate(m_stream) < 0) {
        stop();
        return Failed;
    }
    for (const std::unique_ptr<FrameBuffer> &buf : m_allocator->buffers(m_stream)) {
        std::vector<Mapping> maps;
        for (const FrameBuffer::Plane &p : buf->planes()) {
            const size_t len = size_t(p.offset) + p.length;
            void *addr = mmap(nullptr, len, PROT_READ, MAP_SHARED, p.fd.get(), 0);
            maps.push_back({addr == MAP_FAILED ? nullptr : addr, len});
        }
        m_maps[buf.get()] = maps;
        std::unique_ptr<Request> req = m_camera->createRequest();
        if (!req || req->addBuffer(m_stream, buf.get()) != 0) {
            stop();
            return Failed;
        }
        m_requests.push_back(std::move(req));
    }
    m_camera->requestCompleted.connect(this, &LibcameraSource::requestComplete);

    ControlList controls;
    controls.set(controls::AeEnable, true);
    const std::array<int64_t, 2> limits = {33333, 33333}; // 33 ms frames (6.1)
    controls.set(controls::FrameDurationLimits, std::span<const int64_t, 2>(limits));
    rc = m_camera->start(&controls);
    if (rc != 0) {
        stop();
        return rc == -EBUSY ? Busy : Failed;
    }
    m_running = true;
    for (std::unique_ptr<Request> &r : m_requests) {
        if (m_camera->queueRequest(r.get()) != 0) {
            stop();
            return Failed;
        }
    }
    return Opened;
}

void LibcameraSource::stop()
{
    const bool wasRunning = m_running.exchange(false);
    if (m_camera) {
        if (wasRunning)
            m_camera->stop();
        m_camera->requestCompleted.disconnect(this);
    }
    m_requests.clear();
    for (auto &entry : m_maps)
        for (const Mapping &m : entry.second)
            if (m.addr)
                munmap(m.addr, m.length);
    m_maps.clear();
    if (m_allocator && m_stream)
        m_allocator->free(m_stream);
    m_allocator.reset();
    m_stream = nullptr;
    if (m_camera) {
        m_camera->release();
        m_camera.reset();
    }
    if (m_manager) {
        m_manager->stop();
        m_manager.reset();
    }
}

QImage LibcameraSource::toImage(const FrameBuffer *buffer) const
{
    const auto it = m_maps.find(buffer);
    if (it == m_maps.end() || it->second.empty() || !it->second.front().addr)
        return {};
    const FrameBuffer::Plane &plane = buffer->planes().front();
    const uchar *data = static_cast<const uchar *>(it->second.front().addr) + plane.offset;
    const QImage::Format fmt = qtFormat(PixelFormat(m_fourcc));
    if (fmt == QImage::Format_Invalid || m_size.isEmpty())
        return {};
    // Wraps the mapped buffer; the conversions below copy it before the request is reused.
    const QImage wrapped(data, m_size.width(), m_size.height(), m_stride, fmt);
    QImage img = wrapped.width() > m_settings.maxWidth
        ? wrapped.scaledToWidth(m_settings.maxWidth, Qt::FastTransformation)
        : wrapped.copy();
    if (m_rotation % 360 != 0)
        img = img.transformed(QTransform().rotate(m_rotation));
    return img.convertToFormat(QImage::Format_RGB888);
}

void LibcameraSource::requestComplete(Request *request)
{
    if (request->status() == Request::RequestCancelled || !m_running)
        return;
    // Converting a frame costs a copy; the engine works on at most ~15 fps anyway.
    const qint64 t = m_clock.elapsed();
    if (t - m_lastEmit >= 66) {
        const auto &buffers = request->buffers();
        if (!buffers.empty()) {
            const QImage img = toImage(buffers.begin()->second);
            if (!img.isNull()) {
                m_lastEmit = t;
                Q_EMIT frameReady(img, t);
            }
        }
    }
    request->reuse(Request::ReuseBuffers);
    if (m_running && m_camera)
        m_camera->queueRequest(request);
}
