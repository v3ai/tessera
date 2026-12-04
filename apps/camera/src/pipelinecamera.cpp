// SPDX-License-Identifier: GPL-3.0-or-later
#include "pipelinecamera.h"
#include "gstruntime.h"

#include <QAbstractVideoBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QLoggingCategory>
#include <QSaveFile>
#include <QThread>
#include <QThreadPool>
#include <algorithm>
#include <QVideoFrameFormat>
#include <memory>


using namespace gstrt;

namespace {

constexpr int kRecordingSettleMs = 2500;   // errors this soon after a start mean "try another setup"
constexpr int kStopTimeoutMs = 5000;       // how long a recording may take to finalise

struct VideoEncoder {
    const char *factory;
    const char *element;     // with its settings; named "venc"
    const char *parser;      // "" when none is needed
    const char *muxer;       // named "mux"
    const char *extension;
};

// Hardware first; every one is tried in turn when the one before fails to start.
const VideoEncoder kEncoders[] = {
    { "v4l2h264enc", "v4l2h264enc name=venc", "h264parse", "mp4mux name=mux fragment-duration=1000", "mp4" },
    { "x264enc", "x264enc name=venc speed-preset=ultrafast tune=zerolatency bitrate=8000 key-int-max=60", "h264parse",
      "mp4mux name=mux fragment-duration=1000", "mp4" },
    { "openh264enc", "openh264enc name=venc bitrate=8000000", "h264parse", "mp4mux name=mux fragment-duration=1000", "mp4" },
    { "vp8enc", "vp8enc name=venc deadline=1 cpu-used=8 target-bitrate=6000000 keyframe-max-dist=60", "",
      "webmmux name=mux", "webm" },
};

bool encoderInstalled(const VideoEncoder &e)
{
    if (!hasElement(e.factory))
        return false;
    if (e.parser[0] && !hasElement(e.parser))
        return false;
    const QByteArray mux = QByteArray(e.muxer).split(' ').value(0);
    return hasElement(mux.constData());
}

QList<const VideoEncoder *> installedEncoders()
{
    QList<const VideoEncoder *> list;
    for (const VideoEncoder &e : kEncoders)
        if (encoderInstalled(e))
            list.append(&e);
    return list;
}

QString audioEncoder(const QString &extension)
{
    const char *const mp4[] = { "avenc_aac", "fdkaacenc", "voaacenc", "opusenc" };
    const char *const webm[] = { "opusenc", "vorbisenc" };
    if (extension == QLatin1String("webm")) {
        for (const char *f : webm)
            if (hasElement(f))
                return QString::fromLatin1(f);
    } else {
        for (const char *f : mp4)
            if (hasElement(f))
                return QString::fromLatin1(f);
    }
    return QString();
}

QString defaultAudioSource()
{
    // pipewire-pulse gives the default source to pulsesrc; pipewiresrc needs audio caps to pick one.
    if (hasElement("pulsesrc"))
        return QStringLiteral("pulsesrc");
    if (hasElement("pipewiresrc"))
        return QStringLiteral("pipewiresrc ! audio/x-raw");
    if (hasElement("autoaudiosrc"))
        return QStringLiteral("autoaudiosrc");
    return QString();
}

QString quoted(const QString &s)
{
    QString q = s;
    q.replace(QLatin1Char('\\'), QLatin1String("\\\\"));
    q.replace(QLatin1Char('"'), QLatin1String("\\\""));
    return QLatin1Char('"') + q + QLatin1Char('"');
}

// Raw video formats the sink accepts (GStreamer name -> Qt), in order of preference.
struct FormatMap {
    const char *gst;
    QVideoFrameFormat::PixelFormat qt;
};
const FormatMap kFormats[] = {
    { "NV12", QVideoFrameFormat::Format_NV12 },
    { "NV21", QVideoFrameFormat::Format_NV21 },
    { "YUY2", QVideoFrameFormat::Format_YUYV },
    { "UYVY", QVideoFrameFormat::Format_UYVY },
    { "I420", QVideoFrameFormat::Format_YUV420P },
    { "BGRx", QVideoFrameFormat::Format_BGRX8888 },
    { "BGRA", QVideoFrameFormat::Format_BGRA8888 },
    { "RGBx", QVideoFrameFormat::Format_RGBX8888 },
    { "RGBA", QVideoFrameFormat::Format_RGBA8888 },
    { "xRGB", QVideoFrameFormat::Format_XRGB8888 },
    { "ARGB", QVideoFrameFormat::Format_ARGB8888 },
    { "xBGR", QVideoFrameFormat::Format_XBGR8888 },
    { "ABGR", QVideoFrameFormat::Format_ABGR8888 },
};

QString formatNames()
{
    QStringList names;
    for (const FormatMap &f : kFormats)
        names << QString::fromLatin1(f.gst);
    return names.join(QLatin1Char(','));
}

QString sinkCaps()
{
    return QStringLiteral("capsfilter caps=\"video/x-raw,format=(string){%1}\"").arg(formatNames());
}

QString withExtension(const QString &path, const QString &ext)
{
    const QFileInfo fi(path);
    if (fi.suffix() == ext)
        return path;
    return fi.dir().filePath(fi.completeBaseName() + QLatin1Char('.') + ext);
}

constexpr int roundUp(int v, int n) { return (v + n - 1) / n * n; }

// Plane layout of a buffer in GStreamer's default layout (what appsink gets without video meta).
struct Layout {
    int planes = 0;
    int stride[3] = {};
    int offset[3] = {};
    int size[3] = {};
    int total = 0;
};

Layout layoutFor(QVideoFrameFormat::PixelFormat f, int w, int h)
{
    Layout l;
    switch (f) {
    case QVideoFrameFormat::Format_NV12:
    case QVideoFrameFormat::Format_NV21:
        l.planes = 2;
        l.stride[0] = l.stride[1] = roundUp(w, 4);
        l.size[0] = l.stride[0] * roundUp(h, 2);
        l.offset[1] = l.size[0];
        l.size[1] = l.stride[1] * (roundUp(h, 2) / 2);
        break;
    case QVideoFrameFormat::Format_YUV420P:
        l.planes = 3;
        l.stride[0] = roundUp(w, 4);
        l.stride[1] = l.stride[2] = roundUp(roundUp(w, 2) / 2, 4);
        l.size[0] = l.stride[0] * roundUp(h, 2);
        l.size[1] = l.size[2] = l.stride[1] * (roundUp(h, 2) / 2);
        l.offset[1] = l.size[0];
        l.offset[2] = l.offset[1] + l.size[1];
        break;
    case QVideoFrameFormat::Format_YUYV:
    case QVideoFrameFormat::Format_UYVY:
        l.planes = 1;
        l.stride[0] = roundUp(w * 2, 4);
        l.size[0] = l.stride[0] * h;
        break;
    default:
        l.planes = 1;
        l.stride[0] = w * 4;
        l.size[0] = l.stride[0] * h;
        break;
    }
    l.total = l.offset[l.planes - 1] + l.size[l.planes - 1];
    return l;
}

// The buffer's own plane offsets and strides when it carries a GstVideoMeta (libcamera frames can
// have padded lines; the default layout would shear the picture). Keeps `l` when there is none.
void applyVideoMeta(Layout &l, const Buffer *constBuffer)
{
    const Api *a = api();
    Buffer *buffer = const_cast<Buffer *>(constBuffer);
    const VideoMetaMirror *m = a && a->bufferGetVideoMeta && buffer ? a->bufferGetVideoMeta(buffer) : nullptr;
    if (!m || int(m->nPlanes) != l.planes)
        return;
    Layout n = l;
    for (int i = 0; i < l.planes; ++i) {
        if (m->stride[i] < l.stride[i] && i == 0)
            return;                                   // narrower than the picture: not believable
        if (m->stride[i] <= 0)
            return;
        const int rows = l.stride[i] > 0 ? l.size[i] / l.stride[i] : 0;
        n.stride[i] = m->stride[i];
        n.offset[i] = int(m->offset[i]);
        n.size[i] = n.stride[i] * rows;
    }
    n.total = 0;
    for (int i = 0; i < n.planes; ++i)
        n.total = std::max(n.total, n.offset[i] + n.size[i]);
    if (n.stride[0] != l.stride[0] || n.offset[1] != l.offset[1])
        qCInfo(lcCamera, "frame layout from the buffer: stride %d (default %d)", n.stride[0], l.stride[0]);
    l = n;
}

// A frame that maps the GStreamer buffer in place (no copy); holds the sample until it is gone.
class SampleBuffer : public QAbstractVideoBuffer
{
public:
    SampleBuffer(Sample *sample, const QVideoFrameFormat &format, const Layout &layout)
        : m_sample(sample), m_format(format), m_layout(layout) { }
    ~SampleBuffer() override
    {
        unmap();
        if (const Api *a = api())
            a->miniObjectUnref(m_sample);
    }
    MapData map(QVideoFrame::MapMode mode) override
    {
        MapData d;
        const Api *a = api();
        if (!a || mode != QVideoFrame::ReadOnly)
            return d;
        if (!m_mapped) {
            m_buffer = a->sampleGetBuffer(m_sample);
            if (!m_buffer || !a->bufferMap(m_buffer, &m_info, MapRead))
                return d;
            m_mapped = true;
        }
        if (int(m_info.size) < m_layout.total)
            return d;
        d.planeCount = m_layout.planes;
        for (int i = 0; i < m_layout.planes; ++i) {
            d.bytesPerLine[i] = m_layout.stride[i];
            d.data[i] = m_info.data + m_layout.offset[i];
            d.dataSize[i] = m_layout.size[i];
        }
        return d;
    }
    void unmap() override
    {
        if (m_mapped) {
            if (const Api *a = api())
                a->bufferUnmap(m_buffer, &m_info);
            m_mapped = false;
        }
    }
    QVideoFrameFormat format() const override { return m_format; }

private:
    Sample *m_sample;
    Buffer *m_buffer = nullptr;
    MapInfo m_info;
    bool m_mapped = false;
    QVideoFrameFormat m_format;
    Layout m_layout;
};

QVideoFrame frameFromSample(Sample *sample)
{
    const Api *a = api();
    Caps *caps = a->sampleGetCaps(sample);
    Structure *s = caps ? a->capsGetStructure(caps, 0) : nullptr;
    int w = 0, h = 0;
    const char *fmt = s ? a->structureGetString(s, "format") : nullptr;
    if (!s || !fmt || !a->structureGetInt(s, "width", &w) || !a->structureGetInt(s, "height", &h) || w <= 0 || h <= 0) {
        a->miniObjectUnref(sample);
        return QVideoFrame();
    }
    QVideoFrameFormat::PixelFormat pf = QVideoFrameFormat::Format_Invalid;
    for (const FormatMap &f : kFormats)
        if (qstrcmp(f.gst, fmt) == 0)
            pf = f.qt;
    if (pf == QVideoFrameFormat::Format_Invalid) {
        a->miniObjectUnref(sample);
        return QVideoFrame();
    }
    QVideoFrameFormat format(QSize(w, h), pf);
    // The colour matrix the converter used (videoconvert picks BT.709 for HD, BT.601 for SD):
    // Qt would otherwise guess, and a wrong matrix tints the picture.
    if (const char *cm = s ? a->structureGetString(s, "colorimetry") : nullptr) {
        const QByteArray c(cm);
        // Named ("bt709") or numeric "range:matrix:transfer:primaries" (matrix 3 = BT.709, 4 = BT.601, 6 = BT.2020).
        const QList<QByteArray> parts = c.split(':');
        const int matrix = parts.size() == 4 ? parts.at(1).toInt() : 0;
        if (c.startsWith("bt709") || matrix == 3)
            format.setColorSpace(QVideoFrameFormat::ColorSpace_BT709);
        else if (c.startsWith("bt601") || c.startsWith("smpte170m") || matrix == 4)
            format.setColorSpace(QVideoFrameFormat::ColorSpace_BT601);
        else if (c.startsWith("bt2020") || matrix == 6)
            format.setColorSpace(QVideoFrameFormat::ColorSpace_BT2020);
    }
    Layout layout = layoutFor(pf, w, h);
    applyVideoMeta(layout, a->sampleGetBuffer(sample));
    return QVideoFrame(std::make_unique<SampleBuffer>(sample, format, layout));
}

} // namespace

PipelineCamera::PipelineCamera(QObject *parent)
    : QObject(parent)
{
    bool ok = false;
    const int env = qEnvironmentVariableIntValue("TESSERA_CAMERA_MAX_SIZE", &ok);
    if (ok && env >= 160)
        m_maxSize = env;
    m_busTimer.setInterval(30);
    connect(&m_busTimer, &QTimer::timeout, this, &PipelineCamera::pollBus);
    m_firstFrameTimer.setSingleShot(true);
    connect(&m_firstFrameTimer, &QTimer::timeout, this, [this] {
        if (!m_pipeline || m_gotFrame || m_recording)
            return;
        BusError e;
        e.message = QStringLiteral("No picture from the camera within %1 s").arg(m_firstFrameTimeout / 1000.0);
        attemptFailed(e);
    });
    m_retryTimer.setSingleShot(true);
    connect(&m_retryTimer, &QTimer::timeout, this, &PipelineCamera::tryAttempt);
}

PipelineCamera::~PipelineCamera()
{
    // Quit or destroyed while recording: let the file finalise (bounded), then release the sensor.
    if (m_recording && m_pipeline) {
        stopRecording();
        QElapsedTimer t;
        t.start();
        while (m_recording && t.elapsed() < 1500) {
            pollBus();
            QThread::msleep(20);
        }
    }
    m_retryTimer.stop();
    stop();
}

void PipelineCamera::setSource(const QString &s)
{
    if (s == m_source)
        return;
    m_source = s;
    emit sourceChanged();
    if (!m_recording) {
        reset();
        sync();
    }
}

void PipelineCamera::setCandidates(const QVariantList &list)
{
    if (list == m_candidates)
        return;
    m_candidates = list;
    emit sourceChanged();
    if (!m_recording) {
        reset();
        sync();
    }
}

void PipelineCamera::setDevice(const QString &d)
{
    if (d == m_device)
        return;
    m_device = d;
    emit deviceChanged();
    if (!m_recording) {
        reset();
        sync();
    }
}

void PipelineCamera::setActive(bool on)
{
    if (on == m_active)
        return;
    m_active = on;
    emit activeChanged();
    // Back in front after a failure: the camera may be free now, start over.
    if (on && m_state == QLatin1String("failed"))
        reset();
    sync();
}

void PipelineCamera::setVideoSink(QVideoSink *sink)
{
    if (sink == m_videoSink)
        return;
    m_videoSink = sink;
    emit videoSinkChanged();
}

void PipelineCamera::setMaxSize(int px)
{
    if (px == m_maxSize || px < 160)
        return;
    m_maxSize = px;
    emit maxSizeChanged();
    if (!m_recording) {
        reset();
        sync();
    }
}

void PipelineCamera::setAudioSource(const QString &s)
{
    if (s == m_audioSource)
        return;
    m_audioSource = s;
    emit audioSourceChanged();
}

void PipelineCamera::setFirstFrameTimeout(int ms)
{
    if (ms == m_firstFrameTimeout || ms < 100)
        return;
    m_firstFrameTimeout = ms;
    emit diagnosticsChanged();
}

static bool isTestSource(const QString &source)
{
    return source == QLatin1String("test") || source.startsWith(QLatin1String("test-"));
}

bool PipelineCamera::sourceAvailable(const QString &source)
{
    if (!api() || !hasElement("appsink") || !hasElement("videoconvert"))
        return false;
    if (source == QLatin1String("test-unnegotiated"))
        return hasElement("fakesrc");
    if (source == QLatin1String("test-sensor"))
        return hasElement("videotestsrc") && hasElement("videoscale") && hasElement("tee") && hasElement("queue");
    if (isTestSource(source))
        return hasElement("videotestsrc") && hasElement("videoscale");
    if (source == QLatin1String("libcamera"))
        return hasElement("libcamerasrc");
    if (source == QLatin1String("pipewire")) {
        if (!hasElement("pipewiresrc"))
            return false;
        for (const DeviceInfo &d : videoDevices())
            if (d.kind == QLatin1String("pipewire"))
                return true;
        return false;
    }
    return false;
}

QVariantList PipelineCamera::effectiveCandidates() const
{
    QVariantList list;
    const QVariantList in = m_candidates.isEmpty() && !m_source.isEmpty()
                                ? QVariantList { QVariantMap { { QStringLiteral("source"), m_source },
                                                               { QStringLiteral("device"), m_device } } }
                                : m_candidates;
    for (const QVariant &v : in) {
        const QVariantMap c = v.toMap();
        if (sourceAvailable(c.value(QStringLiteral("source")).toString()))
            list << c;
    }
    return list;
}

bool PipelineCamera::available() const
{
    return !effectiveCandidates().isEmpty();
}

QString PipelineCamera::videoExtension() const
{
    const auto list = installedEncoders();
    return list.isEmpty() ? QStringLiteral("mp4") : QString::fromLatin1(list.first()->extension);
}

QString PipelineCamera::encoderDescription()
{
    const auto list = installedEncoders();
    if (list.isEmpty())
        return QString();
    const VideoEncoder *e = list.first();
    return QStringLiteral("%1 %2").arg(QString::fromLatin1(e->factory),
                                       QString::fromLatin1(e->muxer).section(QLatin1Char(' '), 0, 0));
}

QString PipelineCamera::attempt() const
{
    if (m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size())
        return QString();
    const Attempt &at = m_attempts.at(m_attemptIndex);
    return QStringLiteral("%1%2 %3 (%4/%5)")
        .arg(at.source, at.device.isEmpty() ? QString() : QStringLiteral(" '%1'").arg(at.device), at.label)
        .arg(m_attemptIndex + 1)
        .arg(m_attempts.size());
}

static QString sizeCaps(const QSize &s)
{
    return QStringLiteral("capsfilter caps=\"video/x-raw,width=(int)%1,height=(int)%2\"").arg(s.width()).arg(s.height());
}

QList<PipelineCamera::Attempt> PipelineCamera::ladder(const QVariantList &candidates, int maxSize)
{
    const QString limit = QStringLiteral("capsfilter caps=\"video/x-raw,width=(int)[16,%1],height=(int)[16,%1]\"").arg(maxSize);
    QList<Attempt> list;
    for (const QVariant &v : candidates) {
        const QVariantMap c = v.toMap();
        const QString source = c.value(QStringLiteral("source")).toString();
        const QString device = c.value(QStringLiteral("device")).toString();
        if (source.isEmpty())
            continue;
        // The whole sensor area first. When it is larger than the preview may be, the preview is
        // scaled down from it and a second sink ("still") keeps the full frame for photos.
        const QSize largest = c.value(QStringLiteral("largest")).toSize();
        if (!largest.isEmpty() && qint64(largest.width()) * largest.height() <= kMaxFullPixels
            && qEnvironmentVariable("TESSERA_CAMERA_FULL") != QLatin1String("0")
            && qMax(largest.width(), largest.height()) > maxSize) {
            const QSize p = previewSize(largest, maxSize);
            const QString small = QStringLiteral("max-size-buffers=1 max-size-bytes=0 max-size-time=0");
            list << Attempt { source, device,
                              QStringLiteral("capsfilter caps=\"video/x-raw,format=(string){%1},width=(int)%2,height=(int)%3\""
                                             " ! tee name=ft"
                                             " ft. ! queue name=sq leaky=downstream %6"
                                             " ! appsink name=still max-buffers=1 drop=true sync=false async=false"
                                             " ft. ! queue name=pq leaky=downstream %6"
                                             " ! videoscale name=fscale add-borders=false"
                                             " ! capsfilter caps=\"video/x-raw,width=(int)%4,height=(int)%5\"")
                                  .arg(formatNames())
                                  .arg(largest.width())
                                  .arg(largest.height())
                                  .arg(p.width())
                                  .arg(p.height())
                                  .arg(small),
                              QStringLiteral("full %1x%2").arg(largest.width()).arg(largest.height()) };
        }
        QList<QSize> sizes;
        // What the device lists (fixed sizes only), within maxSize, the three largest.
        for (const QVariant &s : c.value(QStringLiteral("sizes")).toList()) {
            const QSize size = s.toSize();
            if (!size.isEmpty() && qMax(size.width(), size.height()) <= maxSize && !sizes.contains(size) && sizes.size() < 3)
                sizes << size;
        }
        for (const QSize &s : std::as_const(sizes))
            list << Attempt { source, device, sizeCaps(s), QStringLiteral("%1x%2").arg(s.width()).arg(s.height()) };
        list << Attempt { source, device, limit, QStringLiteral("fit") };
        for (const QSize &s : { QSize(1280, 720), QSize(640, 480) }) {
            if (qMax(s.width(), s.height()) <= maxSize && !sizes.contains(s))
                list << Attempt { source, device, sizeCaps(s), QStringLiteral("%1x%2").arg(s.width()).arg(s.height()) };
        }
        // Square pixels: without them videoscale meets the limit by squashing (2592x1944 -> 640x640
        // with a 4:3 pixel aspect, which the video sink draws distorted).
        list << Attempt { source, device,
                          QStringLiteral("videoconvert name=hconv ! videoscale name=hscale ! capsfilter caps=\"video/x-raw,"
                                         "width=(int)[16,%1],height=(int)[16,%1],pixel-aspect-ratio=(fraction)1/1\"")
                              .arg(maxSize),
                          QStringLiteral("any") };
    }
    return list;
}

QSize PipelineCamera::previewSize(const QSize &full, int maxSize)
{
    if (full.isEmpty() || maxSize < 16)
        return QSize();
    const int longSide = qMax(full.width(), full.height());
    if (longSide <= maxSize)
        return full;
    const auto even = [](double v) { return qMax(2, int(v / 2 + 0.5) * 2); };
    const double k = double(maxSize) / longSide;
    return QSize(qMin(maxSize / 2 * 2, even(full.width() * k)), qMin(maxSize / 2 * 2, even(full.height() * k)));
}

bool PipelineCamera::isBusyError(const QString &domain, int code, const QString &message, const QString &debug)
{
    // GST_RESOURCE_ERROR_BUSY; libcamerasrc: "Camera '...' is already in use."; V4L2 / media graph:
    // "Device or resource busy", "Resource busy" (EBUSY).
    if (domain == QLatin1String("gst-resource-error-quark") && code == 4)
        return true;
    for (const QString &t : { message, debug }) {
        const QString l = t.toLower();
        if (l.contains(QLatin1String("already in use")) || l.contains(QLatin1String("resource busy"))
            || l.contains(QLatin1String("is busy")) || l.contains(QLatin1String("ebusy")))
            return true;
    }
    return false;
}

QList<PipelineCamera::Attempt> PipelineCamera::buildAttempts() const
{
    QVariantList candidates = effectiveCandidates();
    // The sizes each device lists, when the caller did not say.
    for (QVariant &v : candidates) {
        QVariantMap c = v.toMap();
        const QString source = c.value(QStringLiteral("source")).toString();
        if (source == QLatin1String("test-sensor") && !c.contains(QStringLiteral("largest")))
            c.insert(QStringLiteral("largest"), QSize(2592, 1944));
        if (c.contains(QStringLiteral("sizes")) || isTestSource(source)) {
            v = c;
            continue;
        }
        const QString device = c.value(QStringLiteral("device")).toString();
        for (const DeviceInfo &d : videoDevices()) {
            if (d.kind == source && (device.isEmpty() || d.name == device)) {
                QVariantList sizes;
                for (const QSize &s : d.sizes)
                    sizes << s;
                c.insert(QStringLiteral("sizes"), sizes);
                if (!c.contains(QStringLiteral("largest")))
                    c.insert(QStringLiteral("largest"), d.largest);
                break;
            }
        }
        v = c;
    }
    return ladder(candidates, m_maxSize);
}

void PipelineCamera::setState(const QString &s)
{
    if (s == m_state)
        return;
    m_state = s;
    emit diagnosticsChanged();
}

void PipelineCamera::setStreaming(bool on)
{
    if (on == m_streaming)
        return;
    m_streaming = on;
    emit streamingChanged();
}

void PipelineCamera::setError(const QString &e)
{
    if (e == m_error)
        return;
    m_error = e;
    emit errorStringChanged();
}

void PipelineCamera::setDetail(const BusError &e)
{
    QStringList parts;
    if (!e.element.isEmpty())
        parts << QStringLiteral("from %1").arg(e.element);
    if (!e.domain.isEmpty())
        parts << QStringLiteral("%1 %2").arg(e.domain).arg(e.code);
    if (!e.debug.isEmpty())
        parts << e.debug;
    m_errorDetail = parts.join(QLatin1String("; "));
    emit diagnosticsChanged();
}

// Forgets the ladder and any failure: the next sync() starts from the first attempt.
void PipelineCamera::reset()
{
    m_retryTimer.stop();
    stop();
    m_attempts.clear();
    m_attemptIndex = -1;
    m_busyRetries = 0;
    m_restarts = 0;
    m_attemptLog.clear();
    m_errorDetail.clear();
    setError(QString());
    setState(QStringLiteral("idle"));
    emit diagnosticsChanged();
}

void PipelineCamera::retry()
{
    if (m_recording)
        return;
    qCInfo(lcCamera, "retry: starting over");
    bool real = false;
    for (const QVariant &v : effectiveCandidates())
        real |= !isTestSource(v.toMap().value(QStringLiteral("source")).toString());
    if (real)
        videoDevices(true);                     // a camera that came up since
    reset();
    sync();
}

// Brings the pipeline in line with `active` (never touches a recording in progress).
void PipelineCamera::sync()
{
    if (m_recording)
        return;
    if (!m_active) {
        m_retryTimer.stop();
        if (m_pipeline)
            stop();
        if (m_state != QLatin1String("failed"))
            setState(QStringLiteral("idle"));
        return;
    }
    if (m_pipeline || m_retryTimer.isActive() || m_state == QLatin1String("failed"))
        return;
    if (m_attempts.isEmpty() || m_attemptIndex < 0)
        beginStreaming();
    else
        tryAttempt();                           // the one that worked (after a recording, say)
}

void PipelineCamera::beginStreaming()
{
    m_attempts = buildAttempts();
    m_attemptIndex = 0;
    m_busyRetries = 0;
    m_restarts = 0;
    m_attemptLog.clear();
    if (m_attempts.isEmpty())
        return;                                 // not available: nothing to try
    qCInfo(lcCamera, "starting the camera: %d attempt(s), max size %d", int(m_attempts.size()), m_maxSize);
    tryAttempt();
}

// Starts m_attempts[m_attemptIndex]; on failure attemptFailed() moves on.
void PipelineCamera::tryAttempt()
{
    if (m_recording || !m_active || m_pipeline)
        return;
    if (m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size()) {
        giveUp();
        return;
    }
    setState(QStringLiteral("starting"));
    emit diagnosticsChanged();
    if (start(false)) {
        m_firstFrameTimer.start(m_firstFrameTimeout);
        return;
    }
    BusError e = m_startError;
    e.message = m_error;
    attemptFailed(e);
}

// The attempt in use failed: the same one again shortly when the camera was busy (or it had been
// streaming), otherwise the next one.
void PipelineCamera::attemptFailed(const BusError &e)
{
    m_firstFrameTimer.stop();
    const bool hadFrames = m_gotFrame;
    stop();
    const QString text = e.message.isEmpty() ? QStringLiteral("The camera stopped") : e.message;
    setError(text);
    setDetail(e);
    const QString line = QStringLiteral("%1: %2%3").arg(attempt(), text,
                                                       m_errorDetail.isEmpty() ? QString() : QStringLiteral(" [%1]").arg(m_errorDetail));
    m_attemptLog << line;
    qCInfo(lcCamera, "attempt failed: %s", qPrintable(line));
    m_gotFrame = false;
    if (!m_active)
        return;
    int delay = 0;
    if (e.busy() && m_busyRetries < 4) {
        delay = 500 << m_busyRetries;           // 0.5, 1, 2, 4 s: face unlock (<= 6 s) / PipeWire let go
        ++m_busyRetries;
        qCInfo(lcCamera, "the camera is busy: trying the same again in %d ms", delay);
    } else if (hadFrames && m_restarts < 2) {
        delay = 500;                            // it worked a moment ago: start it again
        ++m_restarts;
        qCInfo(lcCamera, "the stream stopped after it had run: restarting it in %d ms", delay);
    } else {
        ++m_attemptIndex;
        m_busyRetries = 0;
    }
    if (m_attemptIndex >= m_attempts.size()) {
        giveUp();
        return;
    }
    setState(QStringLiteral("retrying"));
    m_retryTimer.start(delay);                  // never from inside a bus poll / state change
}

void PipelineCamera::giveUp()
{
    m_retryTimer.stop();
    m_firstFrameTimer.stop();
    stop();
    if (m_error.isEmpty())
        setError(QStringLiteral("The camera could not be started"));
    setState(QStringLiteral("failed"));
    qCInfo(lcCamera, "every attempt failed (%d); last error: %s [%s]", int(m_attemptLog.size()), qPrintable(m_error),
           qPrintable(m_errorDetail));
    emit streamFailed(m_error);
}

QString PipelineCamera::recordBranch(QString *ext) const
{
    const auto encoders = installedEncoders();
    if (m_encoder >= encoders.size())
        return QString();
    const VideoEncoder *e = encoders.at(m_encoder);
    *ext = QString::fromLatin1(e->extension);
    QString branch = QStringLiteral(" t. ! queue name=vq max-size-buffers=0 max-size-bytes=0 max-size-time=3000000000"
                                    " ! videoconvert name=vconv ! %1").arg(QString::fromLatin1(e->element));
    if (e->parser[0])
        branch += QStringLiteral(" ! %1 name=vparse").arg(QString::fromLatin1(e->parser));
    branch += QStringLiteral(" ! queue ! %1 ! filesink name=fsink async=false location=%2")
                  .arg(QString::fromLatin1(e->muxer), quoted(m_recFile));
    if (m_withAudio) {
        // "element [properties] [! caps]"; the microphone elements are all named a*, so an error
        // from them can be told apart from one of the camera or the encoder.
        const QString src = m_audioSource.isEmpty() ? defaultAudioSource() : m_audioSource;
        const QString enc = audioEncoder(*ext);
        if (!src.isEmpty() && src != QLatin1String("none") && !enc.isEmpty()) {
            const QString element = src.section(QLatin1Char('!'), 0, 0).trimmed();
            const QString caps = src.section(QLatin1Char('!'), 1).trimmed();
            branch += QStringLiteral(" %1 name=asrc%2 ! queue name=aq ! audioconvert name=aconv ! audioresample name=ares"
                                     " ! %3 name=aenc ! queue name=aq2 ! mux.")
                          .arg(element, caps.isEmpty() ? QString() : QStringLiteral(" ! ") + caps, enc);
        }
    }
    return branch;
}

Element *PipelineCamera::makeSource(const Attempt &at, QString *description)
{
    const Api *a = api();
    QString desc;
    if (at.source == QLatin1String("test") || at.source == QLatin1String("test-busy")) {
        // A 16:9 landscape pattern, like a sensor, within maxSize.
        const int w = qMin(1280, m_maxSize) / 16 * 16;
        desc = QStringLiteral("videotestsrc is-live=true pattern=smpte"
                              " ! capsfilter caps=\"video/x-raw,width=%1,height=%2,framerate=30/1\"")
                   .arg(w)
                   .arg(w * 9 / 16);
    } else if (at.source == QLatin1String("test-large")) {
        // Like a sensor that only streams its full size.
        desc = QStringLiteral("videotestsrc is-live=true pattern=smpte"
                              " ! capsfilter caps=\"video/x-raw,format=BGRx,width=2592,height=1944,framerate=10/1\"");
    } else if (at.source == QLatin1String("test-sensor")) {
        // Like a sensor behind the software ISP: any size up to the sensor's.
        desc = QStringLiteral("videotestsrc is-live=true pattern=smpte"
                              " ! capsfilter caps=\"video/x-raw,format=BGRx,width=[16,2592],height=[16,1944],framerate=10/1\"");
    } else if (at.source == QLatin1String("test-unnegotiated")) {
        // Buffers without caps: the first element that needs them stops with not-negotiated.
        desc = QStringLiteral("fakesrc is-live=true sizetype=fixed sizemax=4096 filltype=zero");
    }
    if (!desc.isEmpty()) {
        *description = desc;
        GErrorMirror *err = nullptr;
        Element *src = a->parseBinFromDescription(desc.toUtf8().constData(), 1, &err);
        if (!src)
            setError(takeError(err));
        else if (err)
            takeError(err);
        return src;
    }
    const QString factory = at.source == QLatin1String("libcamera") ? QStringLiteral("libcamerasrc") : QStringLiteral("pipewiresrc");
    for (const DeviceInfo &d : videoDevices()) {
        if (d.kind == at.source && (at.device.isEmpty() || d.name == at.device)) {
            *description = QStringLiteral("%1 (device '%2')").arg(factory, d.name);
            return a->deviceCreateElement(d.device, "vsrc");
        }
    }
    if (at.source == QLatin1String("libcamera")) {
        *description = QStringLiteral("libcamerasrc (first camera)");
        return a->elementFactoryMake("libcamerasrc", "vsrc");
    }
    return nullptr;
}

bool PipelineCamera::start(bool record)
{
    const Api *a = api();
    if (!a || m_pipeline)
        return false;
    if (m_attempts.isEmpty() || m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size()) {
        m_attempts = buildAttempts();
        m_attemptIndex = 0;
    }
    if (m_attempts.isEmpty()) {
        setError(QStringLiteral("No camera source"));
        return false;
    }
    const Attempt at = m_attempts.at(m_attemptIndex);
    setError(QString());
    m_errorFrom.clear();
    m_errorDetail.clear();
    m_startError = BusError();
    m_gotFrame = false;

    QString branch;
    if (record) {
        QString ext;
        branch = recordBranch(&ext);
        if (branch.isEmpty()) {
            setError(QStringLiteral("No video encoder is installed"));
            return false;
        }
    }
    if (at.source == QLatin1String("test-busy") && !record && m_testBusyLeft > 0) {
        --m_testBusyLeft;
        m_startError.element = QStringLiteral("vsrc");
        m_startError.domain = QStringLiteral("gst-resource-error-quark");
        m_startError.code = 4;
        m_startError.message = QStringLiteral("Camera 'test' is already in use.");
        m_startError.debug = QStringLiteral("test: the camera is held elsewhere");
        setError(m_startError.message);
        return false;
    }
    const QString preview = QStringLiteral("videoconvert name=pconv ! %1 ! appsink name=sink max-buffers=2 drop=true sync=false")
                                .arg(sinkCaps());
    QString srcDesc;
    Element *src = makeSource(at, &srcDesc);
    if (!src) {
        if (m_error.isEmpty())
            setError(QStringLiteral("No %1 camera").arg(at.source));
        return false;
    }
    const QString desc = record ? QStringLiteral("%1 ! tee name=t t. ! queue leaky=downstream max-size-buffers=2 ! %2%3")
                                      .arg(at.head, preview, branch)
                                : QStringLiteral("%1 ! %2").arg(at.head, preview);
    m_description = QStringLiteral("%1 ! %2").arg(srcDesc, desc);
    emit diagnosticsChanged();
    qCInfo(lcCamera, "attempt %s%s: %s", qPrintable(attempt()), record ? " (recording)" : "", qPrintable(m_description));
    GErrorMirror *err = nullptr;
    Element *bin = a->parseBinFromDescription(desc.toUtf8().constData(), 1, &err);
    if (!bin) {
        a->objectUnref(src);
        setError(takeError(err));
        return false;
    }
    if (err)
        takeError(err);                          // a warning (e.g. an unknown property): not fatal
    m_pipeline = a->pipelineNew("tessera-camera");
    a->binAdd(m_pipeline, src);
    a->binAdd(m_pipeline, bin);
    if (!a->elementLink(src, bin)) {
        // The source cannot give anything this head accepts (caps do not intersect).
        a->objectUnref(m_pipeline);
        m_pipeline = nullptr;
        setError(QStringLiteral("The camera cannot stream %1")
                     .arg(at.label == QLatin1String("fit") ? QStringLiteral("within %1 px").arg(m_maxSize) : at.label));
        m_startError.debug = QStringLiteral("link failed: %1 ! %2").arg(srcDesc, at.head);
        return false;
    }
    m_sink = a->binGetByName(m_pipeline, "sink");
    m_still = a->binGetByName(m_pipeline, "still");     // only "full" attempts have one
    m_bus = a->elementGetBus(m_pipeline);
    m_run = true;
    m_framePending = false;
    const int generation = ++m_generation;
    m_worker = std::thread([this, generation] { pullLoop(generation); });
    m_busTimer.start();
    if (a->elementSetState(m_pipeline, StatePlaying) == ChangeFailure) {
        const QString why = drainError();          // also fills m_startError
        const QString from = m_errorFrom;
        stop();
        setError(why.isEmpty() ? QStringLiteral("The camera could not be started") : why);
        m_errorFrom = from;
        return false;
    }
    return true;
}

void PipelineCamera::stop()
{
    const Api *a = api();
    m_busTimer.stop();
    m_firstFrameTimer.stop();
    if (!a || !m_pipeline) {
        setStreaming(false);
        return;
    }
    m_run = false;
    a->elementSetState(m_pipeline, StateNull);    // releases the sensor; unblocks the appsink
    if (m_worker.joinable())
        m_worker.join();
    if (m_sink)
        a->objectUnref(m_sink);
    if (m_still)
        a->objectUnref(m_still);
    m_still = nullptr;
    if (m_bus)
        a->objectUnref(m_bus);
    a->objectUnref(m_pipeline);
    m_sink = nullptr;
    m_bus = nullptr;
    m_pipeline = nullptr;
    ++m_generation;                               // frames still queued for the GUI are stale
    {
        QMutexLocker lock(&m_lastLock);
        m_last = QVideoFrame();
    }
    setStreaming(false);
}

void PipelineCamera::pullLoop(int generation)
{
    const Api *a = api();
    while (m_run) {
        Sample *sample = a->appSinkTryPullSample(m_sink, 50 * Millisecond);
        if (!sample) {
            // Timeout, flushing or end of stream: do not spin.
            std::this_thread::sleep_for(std::chrono::milliseconds(5));
            continue;
        }
        const QVideoFrame frame = frameFromSample(sample);   // takes the sample
        if (!frame.isValid())
            continue;
        {
            QMutexLocker lock(&m_lastLock);
            m_last = frame;
        }
        // Keep one frame in flight to the GUI thread at most; drop the rest.
        if (!m_framePending.exchange(true))
            QMetaObject::invokeMethod(this, [this, frame, generation] { deliver(frame, generation); }, Qt::QueuedConnection);
    }
}

void PipelineCamera::deliver(const QVideoFrame &frame, int generation)
{
    m_framePending = false;
    if (!m_pipeline || generation != m_generation)
        return;
    if (m_videoSink)
        m_videoSink->setVideoFrame(frame);
    if (frame.size() != m_frameSize) {
        m_frameSize = frame.size();
        emit frameSizeChanged();
    }
    ++m_frameCount;
    emit frameCountChanged();
    if (!m_gotFrame) {
        m_gotFrame = true;
        m_firstFrameTimer.stop();
        m_busyRetries = 0;
        qCInfo(lcCamera, "streaming: %s, %dx%d %s", qPrintable(attempt()), frame.width(), frame.height(),
               qPrintable(QVideoFrameFormat::pixelFormatToString(frame.pixelFormat())));
    }
    if (!m_recording)
        setState(QStringLiteral("streaming"));
    setStreaming(true);
}

PipelineCamera::BusError PipelineCamera::takeBusError(Message *msg)
{
    const Api *a = api();
    BusError e;
    GErrorMirror *err = nullptr;
    char *debug = nullptr;
    a->messageParseError(msg, &err, &debug);
    const ErrorInfo info = takeErrorInfo(err);
    e.message = info.message;
    e.domain = info.domain;
    e.code = info.code;
    e.debug = QString::fromUtf8(debug ? debug : "");
    e.element = messageSourceName(msg);
    a->gFree(debug);
    qCInfo(lcCamera, "bus error from %s: %s [%s %d] debug: %s", qPrintable(e.element), qPrintable(e.message),
           qPrintable(e.domain), e.code, qPrintable(e.debug));
    return e;
}

// First error waiting on the bus (the rest is logged and dropped): its text; m_errorFrom and
// m_errorDetail say where it came from.
QString PipelineCamera::drainError()
{
    const Api *a = api();
    QString text;
    m_errorFrom.clear();
    while (Message *msg = m_bus ? a->busPopFiltered(m_bus, MessageError) : nullptr) {
        const BusError e = takeBusError(msg);
        if (text.isEmpty()) {
            text = e.message;
            m_errorFrom = e.element;
            m_startError = e;
            setDetail(e);
        }
        a->miniObjectUnref(msg);
    }
    return text;
}

static bool isEncoderElement(const QString &name)
{
    return name == QLatin1String("venc") || name == QLatin1String("vparse") || name == QLatin1String("vconv")
           || name == QLatin1String("mux") || name == QLatin1String("fsink") || name == QLatin1String("vq");
}

// After a recording failed to start (m_errorFrom): drop the microphone or move to the next encoder.
// False when there is nothing left to try.
bool PipelineCamera::nextRecordingSetup()
{
    if (m_withAudio && m_errorFrom.startsWith(QLatin1Char('a'))) {
        m_withAudio = false;
        m_micDropped = true;
        return true;
    }
    const auto encoders = installedEncoders();
    if (isEncoderElement(m_errorFrom) && m_encoder + 1 < encoders.size()) {
        ++m_encoder;
        m_recFile = withExtension(m_recPath, QString::fromLatin1(encoders.at(m_encoder)->extension));
        return true;
    }
    return false;
}

// Starts the recording pipeline, trying again without the microphone / with the next encoder while
// that helps.
bool PipelineCamera::beginRecording()
{
    for (;;) {
        QFile::remove(m_recFile);
        m_recClock.start();
        if (start(true))
            return true;
        qCInfo(lcCamera, "recording failed to start (%s): %s", qPrintable(m_errorFrom), qPrintable(m_error));
        if (!nextRecordingSetup())
            return false;
    }
}

void PipelineCamera::pollBus()
{
    const Api *a = api();
    if (!a || !m_bus)
        return;
    while (Message *msg = a->busPopFiltered(m_bus, MessageError | MessageEos)) {
        const unsigned type = messageType(msg);
        BusError e;
        if (type & MessageError) {
            e = takeBusError(msg);
            m_errorFrom = e.element;
        }
        a->miniObjectUnref(msg);
        if (type & MessageEos) {
            if (m_recording) {
                finishRecording(true);
            } else {
                e.message = QStringLiteral("The camera stopped (end of stream)");
                attemptFailed(e);
            }
            return;
        }
        const QString text = e.message;
        if (m_recording) {
            // An error right after the start: the setup does not work here, try the next one.
            const bool early = m_recClock.isValid() && m_recClock.elapsed() < kRecordingSettleMs && !m_stopping;
            if (early) {
                stop();
                setError(text);
                if (nextRecordingSetup() && beginRecording()) {
                    announceRecording();
                    return;
                }
                finishRecording(false, text);
                return;
            }
            // Whatever was written is kept (fragmented MP4 / WebM play without their end).
            finishRecording(QFileInfo(m_recFile).size() > 0, text);
            return;
        }
        attemptFailed(e);
        return;
    }
    // A stop that never finalises: give up after the timeout, keep whatever was written.
    if (m_recording && m_stopping && m_stopClock.elapsed() > kStopTimeoutMs)
        finishRecording(QFileInfo(m_recFile).size() > 0);
}

// The frame as an RGB image, converted on the CPU (no GPU / RHI needed, any thread).
static QImage frameToImage(QVideoFrame frame)
{
    if (!frame.map(QVideoFrame::ReadOnly))
        return QImage();
    const int w = frame.width(), h = frame.height();
    const QVideoFrameFormat::PixelFormat pf = frame.pixelFormat();
    QImage out;
    const auto clamp = [](int v) { return v < 0 ? 0 : (v > 255 ? 255 : v); };
    // BT.601, limited range (what camera pipelines produce).
    const auto yuv = [&clamp](int y, int u, int v) {
        const int c = (y - 16) * 298, d = u - 128, e = v - 128;
        return qRgb(clamp((c + 409 * e + 128) >> 8), clamp((c - 100 * d - 208 * e + 128) >> 8),
                    clamp((c + 516 * d + 128) >> 8));
    };
    const auto wrap = [&](QImage::Format f) {
        out = QImage(frame.bits(0), w, h, frame.bytesPerLine(0), f).copy();
    };
    switch (pf) {
    case QVideoFrameFormat::Format_BGRX8888:
        wrap(QImage::Format_RGB32);          // B G R X in memory = 0xffRRGGBB on little endian
        break;
    case QVideoFrameFormat::Format_BGRA8888:
        wrap(QImage::Format_ARGB32);
        break;
    case QVideoFrameFormat::Format_RGBX8888:
        wrap(QImage::Format_RGBX8888);
        break;
    case QVideoFrameFormat::Format_RGBA8888:
        wrap(QImage::Format_RGBA8888);
        break;
    case QVideoFrameFormat::Format_XRGB8888:
    case QVideoFrameFormat::Format_ARGB8888:
    case QVideoFrameFormat::Format_XBGR8888:
    case QVideoFrameFormat::Format_ABGR8888: {
        const bool rgb = pf == QVideoFrameFormat::Format_XRGB8888 || pf == QVideoFrameFormat::Format_ARGB8888;
        out = QImage(w, h, QImage::Format_RGB32);
        for (int y = 0; y < h; ++y) {
            const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0);
            auto *o = reinterpret_cast<QRgb *>(out.scanLine(y));
            for (int x = 0; x < w; ++x, p += 4)
                o[x] = rgb ? qRgb(p[1], p[2], p[3]) : qRgb(p[3], p[2], p[1]);
        }
        break;
    }
    case QVideoFrameFormat::Format_NV12:
    case QVideoFrameFormat::Format_NV21:
    case QVideoFrameFormat::Format_YUV420P: {
        out = QImage(w, h, QImage::Format_RGB32);
        for (int y = 0; y < h; ++y) {
            const uchar *py = frame.bits(0) + y * frame.bytesPerLine(0);
            auto *o = reinterpret_cast<QRgb *>(out.scanLine(y));
            for (int x = 0; x < w; ++x) {
                int u, v;
                if (pf == QVideoFrameFormat::Format_YUV420P) {
                    u = frame.bits(1)[(y / 2) * frame.bytesPerLine(1) + x / 2];
                    v = frame.bits(2)[(y / 2) * frame.bytesPerLine(2) + x / 2];
                } else {
                    const uchar *c = frame.bits(1) + (y / 2) * frame.bytesPerLine(1) + (x / 2) * 2;
                    u = pf == QVideoFrameFormat::Format_NV12 ? c[0] : c[1];
                    v = pf == QVideoFrameFormat::Format_NV12 ? c[1] : c[0];
                }
                o[x] = yuv(py[x], u, v);
            }
        }
        break;
    }
    case QVideoFrameFormat::Format_YUYV:
    case QVideoFrameFormat::Format_UYVY: {
        const bool yuyv = pf == QVideoFrameFormat::Format_YUYV;
        out = QImage(w, h, QImage::Format_RGB32);
        for (int y = 0; y < h; ++y) {
            const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0);
            auto *o = reinterpret_cast<QRgb *>(out.scanLine(y));
            for (int x = 0; x < w; ++x) {
                const uchar *q = p + (x / 2) * 4;
                const int yy = yuyv ? q[(x & 1) * 2] : q[1 + (x & 1) * 2];
                const int u = yuyv ? q[1] : q[0];
                const int v = yuyv ? q[3] : q[2];
                o[x] = yuv(yy, u, v);
            }
        }
        break;
    }
    default:
        break;
    }
    frame.unmap();
    return out;
}

void PipelineCamera::capturePhoto(const QString &path)
{
    QVideoFrame frame;
    {
        QMutexLocker lock(&m_lastLock);
        frame = m_last;
    }
    if (!m_pipeline || !frame.isValid()) {
        emit photoFailed(path, QStringLiteral("The camera is not ready"));
        return;
    }
    QPointer<PipelineCamera> self(this);
    // A "full" attempt: the photo is the newest full-size frame, not the scaled preview. The sink
    // is referenced for the worker; when the pipeline stops meanwhile the pull returns nothing
    // and the preview frame is used.
    const Api *a = api();
    Element *still = m_still ? static_cast<Element *>(a->objectRef(m_still)) : nullptr;
    QThreadPool::globalInstance()->start([self, path, frame, still] {
        QVideoFrame shot = frame;
        if (still) {
            const Api *g = api();
            if (Sample *sample = g->appSinkTryPullSample(still, 500 * Millisecond)) {
                const QVideoFrame full = frameFromSample(sample);   // takes the sample
                if (full.isValid())
                    shot = full;
            }
            g->objectUnref(still);
        }
        qCInfo(lcCamera, "photo: %dx%d frame%s", shot.width(), shot.height(), still ? " (full-size sink)" : "");
        const QImage image = frameToImage(shot);
        QSaveFile f(path);
        const bool ok = !image.isNull() && f.open(QIODevice::WriteOnly)
                        && image.convertToFormat(QImage::Format_RGB888).save(&f, "JPEG", 92) && f.commit();
        QMetaObject::invokeMethod(qApp, [self, path, ok] {
            if (!self)
                return;
            if (ok)
                emit self->photoSaved(path);
            else
                emit self->photoFailed(path, QStringLiteral("Could not save the photo"));
        }, Qt::QueuedConnection);
    });
}

void PipelineCamera::startRecording(const QString &path)
{
    if (m_recording || !available()) {
        emit failed(QStringLiteral("The camera is not ready"));
        return;
    }
    m_recPath = path;
    m_encoder = 0;
    m_withAudio = m_audioSource != QLatin1String("none");
    m_micDropped = false;
    m_stopping = false;
    m_recFile = withExtension(path, videoExtension());
    stop();
    m_recording = true;
    if (!beginRecording()) {
        m_recording = false;
        const QString why = m_error.isEmpty() ? QStringLiteral("Could not start the recording") : m_error;
        sync();                                   // back to the preview
        emit failed(why);
        return;
    }
    announceRecording();
}

void PipelineCamera::announceRecording()
{
    emit recordingChanged();
    if (m_micDropped) {
        m_micDropped = false;
        emit notice(QStringLiteral("No microphone available: recording without sound"));
    }
}

void PipelineCamera::stopRecording()
{
    const Api *a = api();
    if (!m_recording || m_stopping || !a || !m_pipeline)
        return;
    m_stopping = true;
    m_stopClock.start();
    // End of stream from every source: the muxer writes its index, the file sink posts EOS.
    a->elementSendEvent(m_pipeline, a->eventNewEos());
}

void PipelineCamera::finishRecording(bool ok, const QString &message)
{
    stop();
    m_recording = false;
    m_stopping = false;
    const QString file = m_recFile;
    emit recordingChanged();
    sync();                                       // the preview comes back (if still active)
    if (ok && QFileInfo(file).size() > 0)
        emit recordingSaved(file);
    else
        emit failed(message.isEmpty() ? QStringLiteral("The video could not be saved") : message);
}

bool PipelineCameraProbe::hasElement(const QString &factory) const
{
    return gstrt::hasElement(factory.toUtf8().constData());
}
