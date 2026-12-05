// SPDX-License-Identifier: GPL-3.0-or-later
#include "camera_libcamera.h"

#include <libcamera/libcamera.h>

#include <QStringList>

#include <array>
#include <cerrno>
#include <cmath>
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

// libcamera (DRM fourcc) -> QImage formats with the same byte order in memory. The software ISP
// writes full-range RGB, so no YUV range conversion is involved.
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

QString locationName(std::optional<int32_t> loc)
{
    if (!loc)
        return QStringLiteral("unknown");
    switch (*loc) {
    case properties::LocationFront: return QStringLiteral("front");
    case properties::LocationBack: return QStringLiteral("back");
    case properties::LocationExternal: return QStringLiteral("external");
    default: return QString::number(*loc);
    }
}

QString aeStateName(std::optional<int32_t> s)
{
    if (!s)
        return QStringLiteral("n/a");
    switch (*s) {
    case controls::AeStateIdle: return QStringLiteral("idle");
    case controls::AeStateSearching: return QStringLiteral("searching");
    case controls::AeStateConverged: return QStringLiteral("converged");
    default: return QString::number(*s);
    }
}

template<typename T>
bool supports(const ControlInfoMap &info, const Control<T> &ctrl)
{
    return info.count(ctrl.id()) > 0;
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
    if (m_manager) {
        m_manager->stop();
        m_manager.reset();
    }
}

// One CameraManager for the daemon's life: starting it enumerates every sensor (and logs the
// driver warnings of each), so it is done once, not on every probe and every scan.
bool LibcameraSource::ensureManager()
{
    if (m_manager)
        return true;
    auto cm = std::make_unique<CameraManager>();
    if (cm->start() != 0)
        return false;
    m_manager = std::move(cm);
    return true;
}

void LibcameraSource::probe()
{
    if (!ensureManager()) {
        qWarning("faced: libcamera camera manager did not start");
        return;
    }
    CameraManager *cm = m_manager.get();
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
        // No camera says it faces the user (some sensor drivers report no location, e.g. the FP4's):
        // take the smallest pixel array among the cameras that do not face the back. Front sensors
        // are the small ones on every phone we know; settings.id overrides a wrong guess.
        quint64 best = 0;
        for (const std::shared_ptr<Camera> &cam : cm->cameras()) {
            const auto loc = cam->properties().get(properties::Location);
            if (loc && *loc == properties::LocationBack)
                continue;
            // libcamera 0.8 describes the array as a Rectangle (PixelArrayArea); there is no
            // PixelArraySize any more.
            const auto px = cam->properties().get(properties::PixelArrayArea);
            const quint64 area = px ? quint64(px->width) * px->height : 0;
            if (area > 0 && (best == 0 || area < best)) {
                best = area;
                chosen = cam;
            }
        }
    }
    if (chosen) {
        m_cameraId = QString::fromStdString(chosen->id());
        const auto model = chosen->properties().get(properties::Model);
        m_model = model ? QString::fromUtf8(model->data(), qsizetype(model->size())) : QString();
        m_location = locationName(chosen->properties().get(properties::Location));
        const auto rot = chosen->properties().get(properties::Rotation);
        m_sensorRotation = rot ? int(*rot) : 0;
        // Until a stream is configured: what the mounting alone says (libcamera's meaning, 6.1).
        m_orientation = m_settings.rotation >= 0 ? FramePrep::fromRotation(m_settings.rotation)
                                                 : FramePrep::fromRotation(m_sensorRotation);
    }
    chosen.reset();
}

QVariantMap LibcameraSource::info() const
{
    QString ae;
    {
        QMutexLocker lock(&m_aeLock);
        ae = m_ae;
    }
    return {{QStringLiteral("cameraId"), m_cameraId},
            {QStringLiteral("model"), m_model},
            {QStringLiteral("location"), m_location},
            {QStringLiteral("rotation"), m_sensorRotation},
            {QStringLiteral("orientation"), FramePrep::describe(m_orientation)},
            {QStringLiteral("format"), m_format},
            {QStringLiteral("width"), m_size.width()},
            {QStringLiteral("height"), m_size.height()},
            {QStringLiteral("controls"), m_controls},
            {QStringLiteral("ae"), ae}};
}

FrameSource::OpenResult LibcameraSource::start()
{
    if (m_running)
        return Opened;
    if (m_cameraId.isEmpty())
        return NoCamera;
    if (!ensureManager())
        return Failed;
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
    // Ask for upright frames: the pipeline does what its sensor flips allow (a 180 degree mount) and
    // validate() leaves in `orientation` what is left for us (a quarter turn needs a transpose,
    // which no sensor does: the FP4 front camera stays Rotate90, i.e. turn 90 degrees ccw).
    config->orientation = Orientation::Rotate0;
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
    m_format = QString::fromStdString(sc.toString());
    if (sc.colorSpace)
        m_format += QLatin1Char(' ') + QString::fromStdString(sc.colorSpace->toString());
    m_size = QSize(int(sc.size.width), int(sc.size.height));
    m_stride = int(sc.stride);
    m_orientation = m_settings.rotation >= 0 ? FramePrep::fromRotation(m_settings.rotation)
                                             : FramePrep::fromExif(int(config->orientation));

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

    // Auto exposure and gain on, where the pipeline offers them (6.1). The software ISP's AGC only
    // reaches its target if the frame time leaves room for the exposure: allow 15 fps indoors.
    const ControlInfoMap &ci = m_camera->controls();
    m_aeControls = std::make_unique<ControlList>();
    QStringList offeredControls;
    if (supports(ci, controls::AeEnable)) {
        m_aeControls->set(controls::AeEnable, true);
        offeredControls << QStringLiteral("AeEnable");
    }
    if (supports(ci, controls::ExposureTimeMode))
        m_aeControls->set(controls::ExposureTimeMode, int32_t(controls::ExposureTimeModeAuto));
    if (supports(ci, controls::AnalogueGainMode))
        m_aeControls->set(controls::AnalogueGainMode, int32_t(controls::AnalogueGainModeAuto));
    for (const ControlId *id : {static_cast<const ControlId *>(&controls::ExposureTime),
                                static_cast<const ControlId *>(&controls::AnalogueGain),
                                static_cast<const ControlId *>(&controls::ExposureValue),
                                static_cast<const ControlId *>(&controls::AeState)}) {
        const auto it = ci.find(id->id());
        if (it != ci.end())
            offeredControls << QString::fromStdString(id->name()) + QString::fromStdString(it->second.toString());
    }
    if (const auto it = ci.find(controls::FrameDurationLimits.id()); it != ci.end()) {
        const int64_t lo = std::max<int64_t>(it->second.min().get<int64_t>(), 33333);
        const int64_t hiMax = it->second.max().get<int64_t>();
        const int64_t hi = std::max<int64_t>(lo, hiMax > 0 ? std::min<int64_t>(hiMax, 66666) : 66666);
        const std::array<int64_t, 2> limits = {lo, hi};
        m_aeControls->set(controls::FrameDurationLimits, std::span<const int64_t, 2>(limits));
        offeredControls << QStringLiteral("FrameDurationLimits[%1..%2 us]").arg(lo).arg(hi);
    }
    m_controls = offeredControls.isEmpty() ? QStringLiteral("none") : offeredControls.join(QLatin1Char(' '));
    {
        QMutexLocker lock(&m_aeLock);
        m_frames = 0;
        m_firstFrameMs = -1;
        m_settled = false;
        m_steady = 0;
        m_lastEv = -1;
        m_ae = QStringLiteral("starting");
    }
    qInfo().noquote() << "faced: camera" << m_cameraId << "model" << m_model << "location" << m_location
                      << "rotation" << m_sensorRotation << "-> frames" << FramePrep::describe(m_orientation)
                      << (m_settings.rotation >= 0 ? "(faced.conf)" : "(libcamera)") << "format" << m_format
                      << "stride" << m_stride << "controls" << m_controls;

    rc = m_camera->start(m_aeControls.get());
    if (rc != 0) {
        stop();
        return rc == -EBUSY ? Busy : Failed;
    }
    m_running = true;
    for (std::unique_ptr<Request> &r : m_requests) {
        // Pipelines that ignore start controls take them from the first requests.
        for (const auto &[id, value] : *m_aeControls)
            r->controls().set(id, value);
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
    m_aeControls.reset();
    m_stream = nullptr;
    if (m_camera) {
        m_camera->release();
        m_camera.reset();
    }
    // m_manager stays: see ensureManager().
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
    // Wraps the mapped buffer; the conversions below copy it before the request is reused. The
    // engine turns the frame upright (orientation()) on its worker thread.
    const QImage wrapped(data, m_size.width(), m_size.height(), m_stride, fmt);
    const QImage img = wrapped.width() > m_settings.maxWidth
        ? wrapped.scaledToWidth(m_settings.maxWidth, Qt::FastTransformation)
        : wrapped.copy();
    return img.convertToFormat(QImage::Format_RGB888);
}

bool LibcameraSource::aeSettled(const ControlList &metadata, qint64 tMs)
{
    QMutexLocker lock(&m_aeLock);
    if (m_settled)
        return true;
    ++m_frames;
    if (m_firstFrameMs < 0)
        m_firstFrameMs = tMs;
    const auto exposure = metadata.get(controls::ExposureTime);
    const auto gain = metadata.get(controls::AnalogueGain);
    const auto state = metadata.get(controls::AeState);
    QString why;
    if (m_frames > kSkipFrames) {
        if (state && *state == controls::AeStateConverged) {
            why = QStringLiteral("converged");
        } else if (exposure && gain) {
            const double ev = double(*exposure) * double(*gain);
            m_steady = (m_lastEv > 0 && std::abs(ev - m_lastEv) <= 0.04 * m_lastEv) ? m_steady + 1 : 0;
            m_lastEv = ev;
            if (m_steady >= kSteadyFrames)
                why = QStringLiteral("steady");
        } else if (!state) {
            why = QStringLiteral("no exposure metadata");
        }
        if (why.isEmpty() && tMs - m_firstFrameMs >= kSettleCapMs)
            why = QStringLiteral("still moving at the %1 ms cap").arg(kSettleCapMs);
    } else if (exposure && gain) {
        m_lastEv = double(*exposure) * double(*gain);
    }
    if (why.isEmpty())
        return false;
    m_settled = true;
    m_ae = QStringLiteral("%1 after %2 frames / %3 ms: exposure %4 us, gain %5, AeState %6")
               .arg(why)
               .arg(m_frames)
               .arg(tMs - m_firstFrameMs)
               .arg(exposure ? QString::number(*exposure) : QStringLiteral("n/a"),
                    gain ? QString::number(double(*gain), 'f', 2) : QStringLiteral("n/a"), aeStateName(state));
    qInfo().noquote() << "faced: auto exposure" << m_ae;
    return true;
}

void LibcameraSource::requestComplete(Request *request)
{
    if (request->status() == Request::RequestCancelled || !m_running)
        return;
    const qint64 t = m_clock.elapsed();
    // Frames before auto exposure settles are dark (or flashing) and are dropped (6.2).
    if (aeSettled(request->metadata(), t) && t - m_lastEmit >= 66) {
        // Converting a frame costs a copy; the engine works on at most ~15 fps anyway.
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
