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
#include <QVideoFrameFormat>
#include <memory>

Q_LOGGING_CATEGORY(lcPipeline, "tessera.camera.pipeline", QtWarningMsg)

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

QString sinkCaps()
{
    QStringList names;
    for (const FormatMap &f : kFormats)
        names << QString::fromLatin1(f.gst);
    return QStringLiteral("capsfilter caps=\"video/x-raw,format=(string){%1}\"").arg(names.join(QLatin1Char(',')));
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
    const QVideoFrameFormat format(QSize(w, h), pf);
    return QVideoFrame(std::make_unique<SampleBuffer>(sample, format, layoutFor(pf, w, h)));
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
    stop();
}

void PipelineCamera::setSource(const QString &s)
{
    if (s == m_source)
        return;
    m_source = s;
    emit sourceChanged();
    if (!m_recording) {
        stop();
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
        stop();
        sync();
    }
}

void PipelineCamera::setActive(bool on)
{
    if (on == m_active)
        return;
    m_active = on;
    emit activeChanged();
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
    if (!m_recording && m_pipeline) {
        stop();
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

bool PipelineCamera::sourceAvailable(const QString &source)
{
    if (!api() || !hasElement("appsink") || !hasElement("videoconvert"))
        return false;
    if (source == QLatin1String("test"))
        return hasElement("videotestsrc");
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

bool PipelineCamera::available() const
{
    return !m_source.isEmpty() && sourceAvailable(m_source);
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

// Brings the pipeline in line with `active` (never touches a recording in progress).
void PipelineCamera::sync()
{
    if (m_recording)
        return;
    if (m_active && !m_pipeline && available())
        start(false);
    else if (!m_active && m_pipeline)
        stop();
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

Element *PipelineCamera::makeSource()
{
    const Api *a = api();
    Element *src = nullptr;
    if (m_source == QLatin1String("test")) {
        // A 16:9 landscape pattern, like a sensor, within maxSize.
        const int w = qMin(1280, m_maxSize) / 16 * 16;
        const QString desc = QStringLiteral("videotestsrc is-live=true pattern=smpte"
                                            " ! capsfilter caps=\"video/x-raw,width=%1,height=%2,framerate=30/1\"")
                                 .arg(w)
                                 .arg(w * 9 / 16);
        GErrorMirror *err = nullptr;
        src = a->parseBinFromDescription(desc.toUtf8().constData(), 1, &err);
        if (!src)
            setError(takeError(err));
        else if (err)
            takeError(err);
        return src;
    }
    for (const DeviceInfo &d : videoDevices()) {
        if (d.kind == m_source && (m_device.isEmpty() || d.name == m_device))
            return a->deviceCreateElement(d.device, "vsrc");
    }
    if (m_source == QLatin1String("libcamera"))
        src = a->elementFactoryMake("libcamerasrc", "vsrc");
    return src;
}

bool PipelineCamera::start(bool record)
{
    const Api *a = api();
    if (!a || m_pipeline)
        return false;
    setError(QString());
    m_errorFrom.clear();

    QString branch;
    if (record) {
        QString ext;
        branch = recordBranch(&ext);
        if (branch.isEmpty()) {
            setError(QStringLiteral("No video encoder is installed"));
            return false;
        }
    }
    const QString limit = QStringLiteral("capsfilter caps=\"video/x-raw,width=(int)[16,%1],height=(int)[16,%1]\"")
                              .arg(m_maxSize);
    const QString preview = QStringLiteral("videoconvert name=pconv ! %1 ! appsink name=sink max-buffers=2 drop=true sync=false")
                                .arg(sinkCaps());

    // First ask the source itself for a stream within maxSize; a source that cannot give one is
    // scaled down instead.
    for (const bool scale : { false, true }) {
        Element *src = makeSource();
        if (!src) {
            if (m_error.isEmpty())
                setError(QStringLiteral("No %1 camera").arg(m_source));
            return false;
        }
        const QString head = scale ? QStringLiteral("videoscale name=pscale ! %1").arg(limit) : limit;
        const QString desc = record ? QStringLiteral("%1 ! tee name=t t. ! queue leaky=downstream max-size-buffers=2 ! %2%3")
                                          .arg(head, preview, branch)
                                    : QStringLiteral("%1 ! %2").arg(head, preview);
        qCDebug(lcPipeline, "pipeline: %s ! %s", qPrintable(m_source), qPrintable(desc));
        GErrorMirror *err = nullptr;
        Element *bin = a->parseBinFromDescription(desc.toUtf8().constData(), 1, &err);
        if (!bin) {
            a->objectUnref(src);
            setError(takeError(err));
            return false;
        }
        if (err)
            takeError(err);                      // a warning (e.g. an unknown property): not fatal
        m_pipeline = a->pipelineNew("tessera-camera");
        a->binAdd(m_pipeline, src);
        a->binAdd(m_pipeline, bin);
        if (a->elementLink(src, bin))
            break;
        a->objectUnref(m_pipeline);
        m_pipeline = nullptr;
        if (scale) {
            setError(QStringLiteral("Could not link the camera source"));
            return false;
        }
    }
    m_sink = a->binGetByName(m_pipeline, "sink");
    m_bus = a->elementGetBus(m_pipeline);
    m_run = true;
    m_framePending = false;
    m_worker = std::thread([this] { pullLoop(); });
    m_busTimer.start();
    if (a->elementSetState(m_pipeline, StatePlaying) == ChangeFailure) {
        const QString why = drainError();
        setError(why.isEmpty() ? QStringLiteral("The camera could not be started") : why);
        stop();
        return false;
    }
    return true;
}

void PipelineCamera::stop()
{
    const Api *a = api();
    m_busTimer.stop();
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
    if (m_bus)
        a->objectUnref(m_bus);
    a->objectUnref(m_pipeline);
    m_sink = nullptr;
    m_bus = nullptr;
    m_pipeline = nullptr;
    {
        QMutexLocker lock(&m_lastLock);
        m_last = QVideoFrame();
    }
    setStreaming(false);
}

void PipelineCamera::pullLoop()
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
            QMetaObject::invokeMethod(this, [this, frame] { deliver(frame); }, Qt::QueuedConnection);
    }
}

void PipelineCamera::deliver(const QVideoFrame &frame)
{
    m_framePending = false;
    if (!m_pipeline)
        return;
    if (m_videoSink)
        m_videoSink->setVideoFrame(frame);
    if (frame.size() != m_frameSize) {
        m_frameSize = frame.size();
        emit frameSizeChanged();
    }
    ++m_frameCount;
    emit frameCountChanged();
    setStreaming(true);
}

// First error waiting on the bus (the rest is dropped): its text, and in m_errorFrom the name of
// the element that posted it.
QString PipelineCamera::drainError()
{
    const Api *a = api();
    QString text;
    m_errorFrom.clear();
    while (Message *msg = m_bus ? a->busPopFiltered(m_bus, MessageError) : nullptr) {
        GErrorMirror *err = nullptr;
        char *debug = nullptr;
        a->messageParseError(msg, &err, &debug);
        const QString t = takeError(err);
        if (text.isEmpty()) {
            text = t;
            m_errorFrom = messageSourceName(msg);
            qCDebug(lcPipeline, "error from %s: %s (%s)", qPrintable(m_errorFrom), qPrintable(text), debug ? debug : "");
        }
        a->gFree(debug);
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
        qCDebug(lcPipeline, "recording failed to start (%s): %s", qPrintable(m_errorFrom), qPrintable(m_error));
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
        QString text;
        if (type & MessageError) {
            GErrorMirror *err = nullptr;
            char *debug = nullptr;
            a->messageParseError(msg, &err, &debug);
            text = takeError(err);
            m_errorFrom = messageSourceName(msg);
            qCDebug(lcPipeline, "error from %s: %s (%s)", qPrintable(m_errorFrom), qPrintable(text), debug ? debug : "");
            a->gFree(debug);
        }
        a->miniObjectUnref(msg);
        if (type & MessageEos) {
            if (m_recording) {
                finishRecording(true);
            } else {
                stop();
                emit failed(QStringLiteral("The camera stopped"));
            }
            return;
        }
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
        setError(text);
        stop();
        emit failed(text.isEmpty() ? QStringLiteral("The camera stopped") : text);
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
    QThreadPool::globalInstance()->start([self, path, frame] {
        const QImage image = frameToImage(frame);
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
