// SPDX-License-Identifier: GPL-3.0-or-later
#include "pipelinecamera.h"
#include "gstruntime.h"
#include "cameralog.h"
#include "photoprocessing.h"

#include <QAbstractVideoBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QStandardPaths>
#include <ctime>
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

// The properties of the source element that hold the camera's exposure controls. libcamerasrc has
// one per libcamera control (kebab case); "test-3a" maps the same seed onto videotestsrc ints so the
// seeding can be tested without a camera.
struct Controls {
    const char *element = nullptr;      // name of the element that has them ("" = unsupported)
    const char *exposure = nullptr;     // microseconds
    const char *gain = nullptr;
    const char *gains = nullptr;        // one array property: red, blue
    const char *gainRed = nullptr;      // ... or one property each
    const char *gainBlue = nullptr;
    const char *exposureMode = nullptr; // manual while the seed is held, automatic after
    const char *gainMode = nullptr;
    const char *awbMode = nullptr;
    const char *manual = "1";           // ExposureTimeModeManual / AnalogueGainModeManual
    const char *automatic = "0";
    const char *awbManual = "false";    // AwbEnable
    const char *awbAutomatic = "true";
    bool supported() const { return element && exposure && gain && (gains || (gainRed && gainBlue)); }
};

Controls controlsFor(const QString &source)
{
    Controls k;
    if (source == QLatin1String("libcamera")) {
        k.element = "vsrc";
        k.exposure = "exposure-time";
        k.gain = "analogue-gain";
        k.gains = "colour-gains";
        k.exposureMode = "exposure-time-mode";
        k.gainMode = "analogue-gain-mode";
        k.awbMode = "awb-enable";
    } else if (source == QLatin1String("test-3a")) {
        k.element = "vsrc";
        k.exposure = "xoffset";
        k.gain = "yoffset";
        k.gainRed = "kt";
        k.gainBlue = "kx";
        k.exposureMode = "motion";
        k.gainMode = "motion";
        k.awbMode = "animation-mode";
        k.manual = "2";
        k.awbManual = "2";
        k.awbAutomatic = "0";
    }
    return k;
}

QList<double> numbersIn(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("[-+]?\\d*\\.?\\d+(?:[eE][-+]?\\d+)?"));
    QList<double> out;
    for (auto it = re.globalMatch(text); it.hasNext();)
        out << it.next().captured(0).toDouble();
    return out;
}

qint64 processCpuMs()
{
    timespec ts {};
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return qint64(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
}

QString effectivePreviewPath(const QString &requested)
{
    QString p = requested.isEmpty() ? qEnvironmentVariable("TESSERA_CAMERA_PREVIEW").trimmed().toLower() : requested;
    return p == QLatin1String("gpu") || p == QLatin1String("cpu") ? p : QStringLiteral("cpu-fast");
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

static QImage frameToImage(QVideoFrame frame);

PipelineCamera::PipelineCamera(QObject *parent)
    : QObject(parent)
{
    bool ok = false;
    const int env = qEnvironmentVariableIntValue("TESSERA_CAMERA_MAX_SIZE", &ok);
    if (ok && env >= 160)
        m_maxSize = env;
    m_previewPath = effectivePreviewPath(QString());
    m_busTimer.setInterval(30);
    connect(&m_busTimer, &QTimer::timeout, this, &PipelineCamera::pollBus);
    m_firstFrameTimer.setSingleShot(true);
    connect(&m_firstFrameTimer, &QTimer::timeout, this, [this] {
        if (!m_pipeline || m_gotFrame || m_recording)
            return;
        if (m_shortTimeout) {
            // The attempt that worked last time did not answer within a multiple of how long it
            // took then: one more go with the whole timeout before it counts as failed.
            m_shortTimeout = false;
            m_fullTimeout = true;
            phase(QStringLiteral("first-frame-timeout"), QStringLiteral("(adaptive %1 ms passed, trying again with %2 ms)")
                                                             .arg(adaptiveTimeout(m_goodMs, m_firstFrameTimeout))
                                                             .arg(m_firstFrameTimeout));
            stop();
            setState(QStringLiteral("retrying"));
            m_retryTimer.start(0);
            return;
        }
        BusError e;
        e.message = QStringLiteral("No picture from the camera within %1 s").arg(m_firstFrameTimeout / 1000.0);
        attemptFailed(e);
    });
    m_retryTimer.setSingleShot(true);
    connect(&m_retryTimer, &QTimer::timeout, this, &PipelineCamera::tryAttempt);
    m_settleTimer.setSingleShot(true);
    connect(&m_settleTimer, &QTimer::timeout, this, [this] { markSettled(QStringLiteral("timeout, picture still changing")); });
    m_fpsTimer.setInterval(1000);
    connect(&m_fpsTimer, &QTimer::timeout, this, &PipelineCamera::fpsTick);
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
    if (on) {
        m_needsCover = true;
        armCover();
    } else {
        m_needsCover = false;
        m_settleTimer.stop();
        setCover(false);
    }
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

void PipelineCamera::setMemoryKey(const QString &k)
{
    if (k == m_memoryKey)
        return;
    m_memoryKey = k;
    m_memory.reset();
    emit memoryChanged();
    armCover();
}

void PipelineCamera::setMemoryFile(const QString &f)
{
    if (f == m_memoryFile)
        return;
    m_memoryFile = f;
    m_memory.reset();
    emit memoryChanged();
}

void PipelineCamera::setSnapshotDir(const QString &d)
{
    if (d == m_snapshotDir)
        return;
    m_snapshotDir = d;
    emit memoryChanged();
    armCover();
}

void PipelineCamera::setCoverSink(QVideoSink *sink)
{
    if (sink == m_coverSink)
        return;
    m_coverSink = sink;
    emit coverChanged();
    armCover();
}

void PipelineCamera::setSettleTimeout(int ms)
{
    if (ms == m_settleTimeout || ms < 50)
        return;
    m_settleTimeout = ms;
    emit coverChanged();
}

void PipelineCamera::setSeedFrames(int n)
{
    if (n == m_seedFrames || n < 1)
        return;
    m_seedFrames = n;
    emit memoryChanged();
}

void PipelineCamera::setPreviewPath(const QString &p)
{
    const QString v = effectivePreviewPath(p);
    if (v == m_previewPath)
        return;
    m_previewPath = v;
    emit previewPathChanged();
    if (!m_recording) {
        reset();
        sync();
    }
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
    if (source == QLatin1String("test-sensor") || source == QLatin1String("test-sensor-large"))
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

QList<PipelineCamera::Attempt> PipelineCamera::ladder(const QVariantList &candidates, int maxSize, const QString &previewPath)
{
    const QString path = effectivePreviewPath(previewPath);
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
            const QString method = path == QLatin1String("cpu-fast") ? QStringLiteral(" method=nearest-neighbour") : QString();
            // Full frame to the still sink; the preview is scaled by videoscale (on the CPU) or, with
            // the "gpu" path, handed on whole and scaled by the scene graph.
            const auto head = [&](bool scaled) {
                return QStringLiteral("capsfilter caps=\"video/x-raw,format=(string){%1},width=(int)%2,height=(int)%3\""
                                      " ! tee name=ft"
                                      " ft. ! queue name=sq leaky=downstream %4"
                                      " ! appsink name=still max-buffers=1 drop=true sync=false async=false"
                                      " ft. ! queue name=pq leaky=downstream %4%5")
                    .arg(formatNames())
                    .arg(largest.width())
                    .arg(largest.height())
                    .arg(small)
                    .arg(scaled ? QStringLiteral(" ! videoscale name=fscale add-borders=false%1"
                                                 " ! capsfilter caps=\"video/x-raw,width=(int)%2,height=(int)%3\"")
                                        .arg(method)
                                        .arg(p.width())
                                        .arg(p.height())
                                : QString());
            };
            Attempt full { source, device, head(path != QLatin1String("gpu")),
                           QStringLiteral("full %1x%2").arg(largest.width()).arg(largest.height()) };
            // A recording is encoded from the preview branch: always the scaled one.
            if (path == QLatin1String("gpu"))
                full.recordHead = head(true);
            list << full;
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

QList<PipelineCamera::Attempt> PipelineCamera::arrange(const QList<Attempt> &list, const QStringList &failed)
{
    if (failed.isEmpty())
        return list;
    QList<Attempt> head, tail;
    for (const Attempt &a : list)
        (failed.contains(a.id()) ? tail : head).append(a);
    return head + tail;
}

int PipelineCamera::adaptiveTimeout(int lastFirstFrameMs, int limit)
{
    const int lower = qMin(2500, limit);
    return qBound(lower, lastFirstFrameMs * 4, limit);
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

QList<PipelineCamera::Attempt> PipelineCamera::buildAttempts()
{
    QVariantList candidates = effectiveCandidates();
    // The sizes each device lists, when the caller did not say.
    for (QVariant &v : candidates) {
        QVariantMap c = v.toMap();
        const QString source = c.value(QStringLiteral("source")).toString();
        if (source == QLatin1String("test-sensor") && !c.contains(QStringLiteral("largest")))
            c.insert(QStringLiteral("largest"), QSize(2592, 1944));
        if (source == QLatin1String("test-sensor-large") && !c.contains(QStringLiteral("largest")))
            c.insert(QStringLiteral("largest"), QSize(4000, 2256));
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
    QList<Attempt> list = ladder(candidates, m_maxSize, m_previewPath);
    m_goodId.clear();
    m_goodMs = 0;
    if (CameraMemory *mem = memory()) {
        const QStringList failed = mem->failedAttempts(m_memoryKey);
        if (!failed.isEmpty()) {
            qCInfo(lcCamera, "skipping to the end of the ladder (failed in earlier starts): %s", qPrintable(failed.join(QLatin1String(", "))));
            list = arrange(list, failed);
        }
        m_goodId = mem->goodAttempt(m_memoryKey);
        m_goodMs = mem->goodFirstFrameMs(m_memoryKey);
    }
    return list;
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
    m_runFailed.clear();
    m_fullTimeout = false;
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
    m_phases.clear();
    m_attempts = buildAttempts();
    m_attemptIndex = 0;
    m_busyRetries = 0;
    m_restarts = 0;
    m_attemptLog.clear();
    m_runFailed.clear();
    if (m_attempts.isEmpty())
        return;                                 // not available: nothing to try
    phase(QStringLiteral("ladder"), QStringLiteral("(%1 attempt(s), max size %2, preview path %3%4)")
                                         .arg(m_attempts.size()).arg(m_maxSize).arg(m_previewPath,
                                             m_goodId.isEmpty() ? QString() : QStringLiteral(", worked last time: %1 in %2 ms").arg(m_goodId).arg(m_goodMs)));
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
        int timeout = m_firstFrameTimeout;
        m_shortTimeout = false;
        if (!m_fullTimeout && m_goodMs > 0 && m_attempts.at(m_attemptIndex).id() == m_goodId) {
            timeout = adaptiveTimeout(m_goodMs, m_firstFrameTimeout);
            m_shortTimeout = timeout < m_firstFrameTimeout;
        }
        m_firstFrameTimer.start(timeout);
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
    phase(QStringLiteral("attempt-failed"), QStringLiteral("(+%1 ms in this attempt, busy %2)").arg(m_attemptClock.elapsed()).arg(e.busy() ? "yes" : "no"));
    m_gotFrame = false;
    if (!m_active)
        return;
    if (!e.busy() && !hadFrames && m_attemptIndex >= 0 && m_attemptIndex < m_attempts.size())
        m_runFailed << m_attempts.at(m_attemptIndex).id();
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
        m_fullTimeout = false;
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
    setCover(false);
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
    } else if (at.source == QLatin1String("test-3a")) {
        // A very dark green picture (it counts as not settled) whose "exposure / gain / colour gain" controls are videotestsrc
        // properties (controlsFor): tests turn it neutral with setElementProperty.
        const int w = qMin(1280, m_maxSize) / 16 * 16;
        desc = QStringLiteral("videotestsrc name=vsrc is-live=true pattern=solid-color foreground-color=0xff051005"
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
    } else if (at.source == QLatin1String("test-sensor-large")) {
        // The Fairphone 4 main sensor behind the software ISP: up to 4000x2256 (the host benchmark).
        desc = QStringLiteral("videotestsrc is-live=true pattern=smpte"
                              " ! capsfilter caps=\"video/x-raw,format=BGRx,width=[16,4000],height=[16,2256],framerate=30/1\"");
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
    if (!record) {
        m_attemptClock.start();
        m_pulled = 0;
        m_firstBufferMs = -1;
        m_deliveredInAttempt = 0;
        m_detector.reset();
        m_stable = false;
        m_fpsTimer.stop();
        phase(QStringLiteral("attempt-begin"), attempt());
    }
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
                                      .arg(at.recordHead.isEmpty() ? at.head : at.recordHead, preview, branch)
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
    if (!record)
        phase(QStringLiteral("attempt-linked"), QStringLiteral("(+%1 ms in this attempt)").arg(m_attemptClock.elapsed()));
    m_sink = a->binGetByName(m_pipeline, "sink");
    m_still = a->binGetByName(m_pipeline, "still");     // only "full" attempts have one
    m_ctl = nullptr;
    m_seedCountdown = 0;
    m_seedState = QStringLiteral("none");
    if (!record) {
        const Controls k = controlsFor(at.source);
        if (k.supported())
            m_ctl = a->binGetByName(m_pipeline, k.element);
        applySeed();
    }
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
    if (!record)
        phase(QStringLiteral("attempt-playing"), QStringLiteral("(+%1 ms in this attempt: the source is started)").arg(m_attemptClock.elapsed()));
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
    if (!m_recording)
        finishSession();                          // seed + snapshot, while the source still answers
    m_run = false;
    m_fpsTimer.stop();
    a->elementSetState(m_pipeline, StateNull);    // releases the sensor; unblocks the appsink
    if (m_worker.joinable())
        m_worker.join();
    if (m_sink)
        a->objectUnref(m_sink);
    if (m_still)
        a->objectUnref(m_still);
    m_still = nullptr;
    if (m_ctl)
        a->objectUnref(m_ctl);
    m_ctl = nullptr;
    m_seedCountdown = 0;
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
        if (++m_pulled == 1) {
            const qint64 ms = m_attemptClock.elapsed();
            m_firstBufferMs = ms;
            QMetaObject::invokeMethod(this, [this, ms, generation] {
                if (generation == m_generation)
                    phase(QStringLiteral("first-buffer"), QStringLiteral("(+%1 ms in this attempt)")
                                                              .arg(ms));
            }, Qt::QueuedConnection);
        }
        {
            QMutexLocker lock(&m_lastLock);
            m_last = frame;
        }
        // Keep one frame in flight to the GUI thread at most; drop the rest.
        if (!m_framePending.exchange(true)) {
            const framesettle::FrameStats stats = framesettle::sample(frame);
            QMetaObject::invokeMethod(this, [this, frame, generation, stats] { deliver(frame, generation, stats); },
                                      Qt::QueuedConnection);
        }
    }
}

void PipelineCamera::deliver(const QVideoFrame &frame, int generation, const framesettle::FrameStats &stats)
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
    ++m_deliveredInAttempt;
    emit frameCountChanged();
    if (!m_gotFrame) {
        m_gotFrame = true;
        m_firstFrameTimer.stop();
        m_busyRetries = 0;
        qCInfo(lcCamera, "streaming: %s, %dx%d %s", qPrintable(attempt()), frame.width(), frame.height(),
               qPrintable(QVideoFrameFormat::pixelFormatToString(frame.pixelFormat())));
        const qint64 ms = m_attemptClock.elapsed();
        phase(QStringLiteral("first-frame"), QStringLiteral("(+%1 ms in this attempt, delivered to the video sink, %2x%3 %4)")
                                                 .arg(ms).arg(frame.width()).arg(frame.height())
                                                 .arg(QVideoFrameFormat::pixelFormatToString(frame.pixelFormat())));
        // The first scene-graph frame after this one shows it (an approximation: the swap may
        // belong to an older frame).
        QObject *o = m_videoSink ? m_videoSink->parent() : nullptr;
        while (o && !qobject_cast<QQuickItem *>(o))
            o = o->parent();
        if (auto *item = qobject_cast<QQuickItem *>(o); item && item->window() && !m_recording) {
            const int gen = generation;
            connect(item->window(), &QQuickWindow::frameSwapped, this, [this, gen, ms] {
                if (gen == m_generation)
                    phase(QStringLiteral("first-presented"), QStringLiteral("(first scene graph frame after the first frame; +%1 ms in this attempt at delivery)").arg(ms));
            }, Qt::SingleShotConnection);
        }
        if (!m_recording) {
            m_fpsTicks = 0;
            m_pulledAtTick = 0;
            m_deliveredAtTick = 0;
            m_cpuAtFirstFrame = processCpuMs();
            m_fpsTimer.start();
            if (m_coverVisible && !m_settled)
                m_settleTimer.start(m_settleTimeout);
            if (CameraMemory *mem = memory()) {
                // It worked: remember it, and what failed on the way to it (only now do we know the
                // camera was fine and those rungs were the problem).
                for (const QString &id : std::as_const(m_runFailed))
                    mem->noteFailed(m_memoryKey, id);
                m_runFailed.clear();
                mem->noteGood(m_memoryKey, m_attempts.at(m_attemptIndex).id(), int(ms));
            }
        }
    }
    if (!m_recording && !m_stable && m_detector.feed(stats)) {
        m_stable = true;
        phase(QStringLiteral("stable"), QStringLiteral("(%1 delivered frames; luma %2, r/g %3, b/g %4)")
                                            .arg(m_deliveredInAttempt).arg(stats.luma, 0, 'f', 3)
                                            .arg(stats.r / qMax(stats.g, 0.002), 0, 'f', 2).arg(stats.b / qMax(stats.g, 0.002), 0, 'f', 2));
        finishSession(false);                   // keep the seed even if the app is killed later
        markSettled(QStringLiteral("steady"));
        emit coverChanged();
    }
    if (m_seedCountdown > 0 && --m_seedCountdown == 0)
        releaseSeed();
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

void PipelineCamera::capturePhoto(const QString &path, qreal zoom, qreal aspect, int rotation)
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
    QThreadPool::globalInstance()->start([self, path, frame, still, zoom, aspect, rotation] {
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
        // Upright and cropped here, then encoded once: a second decode / encode in MediaStore
        // (every back-camera photo needs turning on the FP4) would add a generation of JPEG loss.
        const QImage image = PhotoProcessing::process(frameToImage(shot), zoom, aspect, rotation);
        qCInfo(lcCamera, "photo: %dx%d frame%s -> %dx%d, JPEG q%d", shot.width(), shot.height(),
               still ? " (full-size sink)" : "", image.width(), image.height(), PhotoProcessing::kJpegQuality);
        QSaveFile f(path);
        const bool ok = !image.isNull() && f.open(QIODevice::WriteOnly) && PhotoProcessing::writeJpeg(image, &f)
                        && f.commit();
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

// ---- Start-up: timing, seeds, snapshot cover -------------------------------------------------------

void PipelineCamera::phase(const QString &name, const QString &detail)
{
    m_phases << cameralog::phase(name, detail);
    emit diagnosticsChanged();
}

// The remembered state, or null when this camera is not remembered (no key; a test source without
// an explicit file).
CameraMemory *PipelineCamera::memory()
{
    if (m_memoryKey.isEmpty())
        return nullptr;
    if (!m_memory) {
        bool real = false;
        for (const QVariant &v : effectiveCandidates())
            real |= !isTestSource(v.toMap().value(QStringLiteral("source")).toString());
        if (m_memoryFile.isEmpty() && !real)
            return nullptr;
        m_memory = std::make_unique<CameraMemory>(m_memoryFile);
    }
    return m_memory.get();
}

QString PipelineCamera::memoryId() const
{
    if (m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size())
        return m_memoryKey;
    const Attempt &at = m_attempts.at(m_attemptIndex);
    return QStringLiteral("%1.%2.%3").arg(m_memoryKey, at.source, at.device);
}

QString PipelineCamera::snapshotFile() const
{
    if (m_memoryKey.isEmpty())
        return QString();
    QString dir = m_snapshotDir;
    if (dir.isEmpty()) {
        bool real = false;
        for (const QVariant &v : m_candidates.isEmpty() && !m_source.isEmpty()
                                     ? QVariantList { QVariantMap { { QStringLiteral("source"), m_source } } }
                                     : m_candidates)
            real |= !isTestSource(v.toMap().value(QStringLiteral("source")).toString());
        if (!real)
            return QString();
        dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation);
        if (dir.isEmpty())
            dir = QDir::homePath() + QStringLiteral("/.cache");
        dir += QStringLiteral("/tessera/camera");
    }
    return dir + QStringLiteral("/snapshot-") + m_memoryKey + QStringLiteral(".jpg");
}

void PipelineCamera::setCover(bool visible)
{
    if (visible == m_coverVisible)
        return;
    m_coverVisible = visible;
    emit coverChanged();
}

// Shows the cover (the last session's snapshot of this camera, when there is one) from the moment
// the camera is switched on until the picture settles.
void PipelineCamera::armCover()
{
    if (m_needsCover && m_coverSink) {
        m_needsCover = false;
        m_settled = false;
        m_stable = false;
        setCover(true);
        phase(QStringLiteral("cover"), QStringLiteral("(shown until the picture settles, at most %1 ms after its first frame)").arg(m_settleTimeout));
    }
    if (m_coverVisible && !m_hasSnapshot && m_coverSink) {
        const QString file = snapshotFile();
        QImage image;
        if (!file.isEmpty() && image.load(file)) {
            m_coverSink->setVideoFrame(QVideoFrame(image.convertToFormat(QImage::Format_RGBX8888)));
            m_hasSnapshot = true;
            emit coverChanged();
            phase(QStringLiteral("cover-snapshot"), QStringLiteral("(%1x%2 from %3)").arg(image.width()).arg(image.height()).arg(file));
        }
    }
}

void PipelineCamera::markSettled(const QString &why)
{
    m_settleTimer.stop();
    if (m_settled)
        return;
    m_settled = true;
    phase(QStringLiteral("cover-released"), QStringLiteral("(%1)").arg(why));
    setCover(false);
    emit coverChanged();
}

// Held controls from the last session: manual at the remembered values for the first frames, then
// the automatic controls take over from them (libcamera's AGC continues from the exposure and
// gain of the frame it measures).
void PipelineCamera::applySeed()
{
    CameraMemory *mem = memory();
    if (!m_ctl || !mem || m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size()) {
        m_seedState = QStringLiteral("none");
        emit memoryChanged();
        return;
    }
    const Controls k = controlsFor(m_attempts.at(m_attemptIndex).source);
    const CameraMemory::Seed s = mem->seed(memoryId());
    if (!s.valid()) {
        m_seedState = QStringLiteral("none");
        qCInfo(lcCamera, "seed: none saved yet for %s", qPrintable(memoryId()));
        emit memoryChanged();
        return;
    }
    const auto set = [this](const char *name, const QString &value) {
        if (!name)
            return true;
        const bool ok = gstrt::setPropertyText(m_ctl, name, value);
        if (!ok)
            qCInfo(lcCamera, "seed: the source has no property '%s'", name);
        return ok;
    };
    bool ok = set(k.exposureMode, QString::fromLatin1(k.manual)) && set(k.gainMode, QString::fromLatin1(k.manual));
    ok = ok && set(k.awbMode, QString::fromLatin1(k.awbManual));
    ok = ok && set(k.exposure, QString::number(qint64(s.exposureUs + 0.5)));
    ok = ok && set(k.gain, QString::number(s.gain, 'g', 6));
    if (k.gains)
        ok = ok && set(k.gains, QStringLiteral("< %1, %2 >").arg(s.redGain, 0, 'g', 6).arg(s.blueGain, 0, 'g', 6));
    else
        ok = ok && set(k.gainRed, QString::number(s.redGain, 'g', 6)) && set(k.gainBlue, QString::number(s.blueGain, 'g', 6));
    if (!ok) {
        m_seedState = QStringLiteral("none");
        emit memoryChanged();
        return;
    }
    m_seedState = QStringLiteral("applied");
    m_seedCountdown = m_seedFrames;
    phase(QStringLiteral("seed-applied"), QStringLiteral("(exposure %1 us, gain %2, colour gains %3 / %4; held %5 frames)")
                                              .arg(s.exposureUs).arg(s.gain).arg(s.redGain).arg(s.blueGain).arg(m_seedFrames));
    emit memoryChanged();
}

void PipelineCamera::releaseSeed()
{
    if (!m_ctl || m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size() || m_seedState != QLatin1String("applied"))
        return;
    const Controls k = controlsFor(m_attempts.at(m_attemptIndex).source);
    if (k.exposureMode)
        gstrt::setPropertyText(m_ctl, k.exposureMode, QString::fromLatin1(k.automatic));
    if (k.gainMode)
        gstrt::setPropertyText(m_ctl, k.gainMode, QString::fromLatin1(k.automatic));
    if (k.awbMode)
        gstrt::setPropertyText(m_ctl, k.awbMode, QString::fromLatin1(k.awbAutomatic));
    m_seedState = QStringLiteral("released");
    CameraMemory::Seed now;
    readSeed(&now);
    phase(QStringLiteral("seed-released"), QStringLiteral("(automatic controls on after %1 frames; the source reports exposure %2 us, gain %3, colour gains %4 / %5)")
                                               .arg(m_seedFrames).arg(now.exposureUs).arg(now.gain).arg(now.redGain).arg(now.blueGain));
    emit memoryChanged();
}

// The exposure, gain and colour gains the source reports for the latest frame.
bool PipelineCamera::readSeed(CameraMemory::Seed *out) const
{
    if (!m_ctl || m_attemptIndex < 0 || m_attemptIndex >= m_attempts.size())
        return false;
    const Controls k = controlsFor(m_attempts.at(m_attemptIndex).source);
    bool has = false;
    const auto number = [&](const char *name) {
        const QList<double> n = numbersIn(gstrt::propertyText(m_ctl, name, &has));
        return n.isEmpty() ? 0.0 : n.first();
    };
    CameraMemory::Seed s;
    s.exposureUs = number(k.exposure);
    s.gain = number(k.gain);
    if (k.gains) {
        const QList<double> g = numbersIn(gstrt::propertyText(m_ctl, k.gains, &has));
        if (g.size() >= 2) {
            s.redGain = g.at(0);
            s.blueGain = g.at(1);
        }
    } else {
        s.redGain = number(k.gainRed);
        s.blueGain = number(k.gainBlue);
    }
    *out = s;
    return s.valid();
}

// The picture settled (or the stream ends): keep what the next start should begin with, the
// controls the automatic algorithms reached and a small snapshot of the last frame.
void PipelineCamera::finishSession(bool withSnapshot)
{
    if (!m_pipeline || !m_gotFrame || !m_stable || m_recording)
        return;
    CameraMemory *mem = memory();
    if (!mem)
        return;
    CameraMemory::Seed s;
    // A seed that is still being held is not what the automatic controls reached.
    if (m_seedState != QLatin1String("applied") && readSeed(&s) && !(s == mem->seed(memoryId()))) {
        mem->saveSeed(memoryId(), s);
        phase(QStringLiteral("seed-saved"), QStringLiteral("(exposure %1 us, gain %2, colour gains %3 / %4)")
                                                .arg(s.exposureUs).arg(s.gain).arg(s.redGain).arg(s.blueGain));
    }
    const QString file = snapshotFile();
    if (!withSnapshot || file.isEmpty())
        return;
    QVideoFrame frame;
    {
        QMutexLocker lock(&m_lastLock);
        frame = m_last;
    }
    if (!frame.isValid())
        return;
    QThreadPool::globalInstance()->start([frame, file] {
        QImage image = frameToImage(frame);
        if (image.isNull())
            return;
        if (qMax(image.width(), image.height()) > 480)
            image = image.scaled(480, 480, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        QDir().mkpath(QFileInfo(file).absolutePath());
        QSaveFile f(file);
        if (f.open(QIODevice::WriteOnly) && image.convertToFormat(QImage::Format_RGB888).save(&f, "JPEG", 82))
            f.commit();
    });
}

void PipelineCamera::fpsTick()
{
    ++m_fpsTicks;
    const int pulled = m_pulled, delivered = m_deliveredInAttempt;
    phase(QStringLiteral("fps"), QStringLiteral("(t=%1 s: pulled %2 (+%3), delivered %4 (+%5) frames)")
                                     .arg(m_fpsTicks).arg(pulled).arg(pulled - m_pulledAtTick).arg(delivered)
                                     .arg(delivered - m_deliveredAtTick));
    m_pulledAtTick = pulled;
    m_deliveredAtTick = delivered;
    if (m_fpsTicks >= 5) {
        m_fpsTimer.stop();
        const qint64 cpu = processCpuMs() - m_cpuAtFirstFrame;
        phase(QStringLiteral("fps-5s"), QStringLiteral("(first 5 s after the first frame: %1 pulled = %2 fps, %3 delivered = %4 fps; "
                                                       "process CPU %5 ms per pulled frame, all threads, soft ISP included)")
                                            .arg(pulled).arg(pulled / 5.0, 0, 'f', 1).arg(delivered).arg(delivered / 5.0, 0, 'f', 1)
                                            .arg(pulled > 0 ? double(cpu) / pulled : 0.0, 0, 'f', 1));
    }
}

QString PipelineCamera::elementProperty(const QString &element, const QString &property) const
{
    const Api *a = api();
    if (!a || !m_pipeline)
        return QString();
    Element *e = a->binGetByName(m_pipeline, element.toUtf8().constData());
    if (!e)
        return QString();
    const QString v = gstrt::propertyText(e, property.toUtf8().constData());
    a->objectUnref(e);
    return v;
}

bool PipelineCamera::setElementProperty(const QString &element, const QString &property, const QString &value)
{
    const Api *a = api();
    if (!a || !m_pipeline)
        return false;
    Element *e = a->binGetByName(m_pipeline, element.toUtf8().constData());
    if (!e)
        return false;
    const bool ok = gstrt::setPropertyText(e, property.toUtf8().constData(), value);
    a->objectUnref(e);
    return ok;
}

bool PipelineCameraProbe::hasElement(const QString &factory) const
{
    return gstrt::hasElement(factory.toUtf8().constData());
}
