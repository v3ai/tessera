// SPDX-License-Identifier: GPL-3.0-or-later
#include "camerasources.h"

#include <QElapsedTimer>
#include "cameralog.h"

#include <QDir>
#include <QFileInfo>
#include "gstruntime.h"
#include "pipelinecamera.h"

#include <QCamera>
#include <QLoggingCategory>
#include <QMediaDevices>
#include <QRegularExpression>
#include <QVariantMap>

#include <unistd.h>

namespace {

// Card / driver names of camera-subsystem and ISP capture nodes that only libcamera can drive.
const char *const kRawMarkers[] = {
    "camss", "camera subsystem", "msm_", "qcom", "rkisp", "rkcif", "rockchip", "sun6i", "sun4i-csi",
    "unicam", "bcm2835-isp", "mxc-isi", "mxc_isi", "imx7-csi", "imx-media", "ipu3", "ipu6", "intel ipu",
    "starfive", "stf_isp", "mtk-", "mediatek", "tegra-video", "vimc",
};

int rank(const QString &kind)
{
    if (kind == QLatin1String("libcamera"))
        return 0;
    if (kind == QLatin1String("pipewire"))
        return 1;
    return 2;
}

} // namespace

CameraSources::CameraSources(QObject *parent)
    : QObject(parent)
{
}

QString CameraSources::classify(const QString &description, const QList<QSize> &sizes, const QString &gstKind,
                                const QString &gstDriver, bool libcameraPresent)
{
    if (gstKind == QLatin1String("libcamera") || gstKind == QLatin1String("pipewire"))
        return gstKind;
    const QString d = description.toLower();
    // libcamera names cameras by their firmware path: /base/soc@0/cci@ac4a000/i2c-bus@0/sensor@1a
    static const QRegularExpression libcameraId(QStringLiteral("^/base/|(^|/)(sensor|camera)@[0-9a-f]+$"));
    if (libcameraId.match(d).hasMatch())
        return QStringLiteral("libcamera");
    for (const char *m : kRawMarkers)
        if (d.contains(QLatin1String(m)))
            return QStringLiteral("raw");
    const QString drv = gstDriver.toLower();
    for (const char *m : kRawMarkers)
        if (!drv.isEmpty() && drv.contains(QLatin1String(m)))
            return QStringLiteral("raw");
    // Raw ISP nodes advertise absurd size ranges (8191 x 8191).
    for (const QSize &s : sizes)
        if (s.width() >= 8000 || s.height() >= 8000)
            return QStringLiteral("raw");
    // With libcamera on the system, only USB (UVC) nodes are plain cameras.
    if (libcameraPresent && !drv.isEmpty() && drv != QLatin1String("uvcvideo"))
        return QStringLiteral("raw");
    return QStringLiteral("v4l2");
}

int CameraSources::positionHint(const QString &description, const QString &location)
{
    const QString l = location.toLower();
    if (l == QLatin1String("front") || l == QLatin1String("user"))
        return 2;
    if (l == QLatin1String("back") || l == QLatin1String("rear") || l == QLatin1String("environment"))
        return 1;
    const QString d = description.toLower();
    if (d.contains(QLatin1String("front")) || d.contains(QLatin1String("selfie")) || d.contains(QLatin1String("user-facing")))
        return 2;
    if (d.contains(QLatin1String("back")) || d.contains(QLatin1String("rear")))
        return 1;
    return 0;
}

QString CameraSources::enableLogFile()
{
    cameralog::enable();
    // The log's own clock starts with the process: this line is "how long until the app asked
    // for the camera" (the QML engine, the window and the first paint come before it).
    cameralog::phase(QStringLiteral("app-start"), QStringLiteral("(camera app is up, about to probe)"));
    return cameralog::displayPath();
}

QString CameraSources::friendlyError(const QString &raw, const QString &detail)
{
    const QString t = (raw + QLatin1Char(' ') + detail).toLower();
    const auto has = [&t](const char *s) { return t.contains(QLatin1String(s)); };
    if (has("already in use") || has("resource busy") || has("busy"))
        return QStringLiteral("The camera is in use by another app. Close it and try again.");
    if (has("permission denied") || has("not allowed"))
        return QStringLiteral("This app is not allowed to open the camera.");
    if (has("internal data stream error") || has("not-negotiated") || has("not negotiated")
        || has("streaming stopped") || has("internal data error")) {
        return QStringLiteral("The camera started, but its picture could not be set up. "
                              "The camera software on this phone may not support this camera fully yet.");
    }
    if (has("no picture from the camera"))
        return QStringLiteral("The camera did not send a picture.");
    if (has("no video encoder"))
        return QStringLiteral("No video encoder is installed, so video cannot be recorded.");
    return raw;
}

void CameraSources::probe()
{
    probeWith(false);
}

void CameraSources::reprobe()
{
    probeWith(true);
}

bool CameraSources::cameraMayAppear() const
{
    if (!QDir(QStringLiteral("/dev")).entryList({QStringLiteral("video*"), QStringLiteral("media*")}, QDir::System | QDir::Files | QDir::NoDotAndDotDot).isEmpty())
        return true;
    const QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    return !run.isEmpty() && QFileInfo::exists(run + QStringLiteral("/pipewire-0"));
}

QString CameraSources::diagnose(const Facts &f)
{
    if (f.deviceNodes == 0) {
        return f.cameraService ? QString()
                               : QStringLiteral("No camera was found on this device.");
    }
    if (f.accessibleNodes == 0) {
        return QStringLiteral("This app is not allowed to use the camera devices. "
                              "The user has to be in the \u201Cvideo\u201D group.");
    }
    const bool subsystem = f.mediaController || f.rawNodes > 0;
    if (subsystem && (!f.gstreamer || !f.libcameraSource)) {
        return QStringLiteral("The camera software is not installed: this camera needs libcamera "
                              "and its GStreamer plugin.");
    }
    if (subsystem) {
        // The capture nodes of a camera subsystem are there, but libcamera lists no camera: it
        // found no sensor it can drive (no sensor driver in this kernel, or no libcamera support
        // for this camera subsystem yet).
        return QStringLiteral("The camera hardware is there, but the system cannot drive it yet: "
                              "libcamera finds no supported sensor. This needs camera support in "
                              "the device\u2019s kernel.");
    }
    return QString();
}

CameraSources::Facts CameraSources::systemFacts(int rawNodes)
{
    Facts f;
    f.rawNodes = rawNodes;
    const QDir dev(QStringLiteral("/dev"));
    const QStringList nodes = dev.entryList({ QStringLiteral("video*"), QStringLiteral("media*") },
                                            QDir::System | QDir::Files | QDir::NoDotAndDotDot);
    f.deviceNodes = int(nodes.size());
    for (const QString &n : nodes) {
        if (n.startsWith(QLatin1String("media")))
            f.mediaController = true;
        if (::access(QFile::encodeName(dev.filePath(n)).constData(), R_OK | W_OK) == 0)
            ++f.accessibleNodes;
    }
    f.gstreamer = gstrt::api() != nullptr;
    f.libcameraSource = f.gstreamer && gstrt::hasElement("libcamerasrc");
    const QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    f.cameraService = !run.isEmpty() && QFileInfo::exists(run + QStringLiteral("/pipewire-0"));
    return f;
}

void CameraSources::probeWith(bool refresh)
{
    QElapsedTimer probeClock;
    probeClock.start();
    cameralog::phase(refresh ? QStringLiteral("reprobe-begin") : QStringLiteral("probe-begin"));
    m_diagnosis.clear();
    int rawNodes = 0;
    m_qt.clear();
    m_pipeline.clear();
    m_report.clear();
    m_fallback.clear();

    const QString forced = qEnvironmentVariable("TESSERA_CAMERA_PIPELINE").trimmed().toLower();
    // "test" and the misbehaving test sources ("test-unnegotiated", ...; see PipelineCamera).
    const bool forcedTest = forced == QLatin1String("test") || forced.startsWith(QLatin1String("test-"));

    // GStreamer's own view (also tells which Qt devices are raw nodes and which are libcamera).
    QList<gstrt::DeviceInfo> gst;
    if (!forcedTest && forced != QLatin1String("none"))
        gst = gstrt::videoDevices(refresh);
    bool libcameraPresent = false;
    for (const gstrt::DeviceInfo &g : gst) {
        if (g.kind == QLatin1String("libcamera") || g.kind == QLatin1String("pipewire"))
            libcameraPresent = true;
        if (g.kind == QLatin1String("libcamera") || g.kind == QLatin1String("pipewire")) {
            Entry e;
            e.name = g.name;
            e.kind = g.kind;
            e.position = positionHint(g.name, g.location);
            e.rotation = g.rotation;
            e.sizes = g.sizes;
            e.largest = g.largest;
            m_pipeline.append(e);
        }
        m_report << QStringLiteral("gstreamer device '%1': %2%3").arg(g.name, g.kind,
                                                                       g.driver.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(g.driver));
    }
    // libcamera devices first (in-process, no extra hop), then PipeWire ones.
    std::stable_sort(m_pipeline.begin(), m_pipeline.end(),
                     [](const Entry &a, const Entry &b) { return rank(a.kind) < rank(b.kind); });

    // Qt Multimedia devices, minus raw nodes.
    if (forced.isEmpty() || forced == QLatin1String("qt")) {
        const QList<QCameraDevice> inputs = QMediaDevices::videoInputs();
        for (const QCameraDevice &dev : inputs) {
            QString gstKind, gstDriver, location;
            int rotation = -1;
            for (const gstrt::DeviceInfo &g : gst) {
                if (g.name == dev.description()) {
                    gstKind = g.kind;
                    gstDriver = g.driver;
                    location = g.location;
                    rotation = g.rotation;
                    break;
                }
            }
            QList<QSize> sizes;
            for (const QCameraFormat &f : dev.videoFormats())
                sizes << f.resolution();
            const QString kind = classify(dev.description(), sizes, gstKind, gstDriver, libcameraPresent);
            m_report << QStringLiteral("qt '%1': %2").arg(dev.description(), kind);
            if (kind == QLatin1String("raw")) {
                ++rawNodes;
                continue;
            }
            Entry e;
            e.device = dev;
            e.name = dev.description();
            e.kind = kind;
            e.position = dev.position() == QCameraDevice::FrontFace ? 2
                         : dev.position() == QCameraDevice::BackFace ? 1
                                                                       : positionHint(dev.description(), location);
            e.rotation = rotation;
            m_qt.append(e);
        }
        std::stable_sort(m_qt.begin(), m_qt.end(),
                         [](const Entry &a, const Entry &b) { return rank(a.kind) < rank(b.kind); });
    }

    // The own pipeline: libcamerasrc when libcamera cameras were seen (or nothing was seen at all:
    // its device provider may be missing), else pipewiresrc when PipeWire offers a camera.
    bool libcameraDevices = false, pipewireDevices = false;
    for (const Entry &e : std::as_const(m_pipeline)) {
        libcameraDevices |= e.kind == QLatin1String("libcamera");
        pipewireDevices |= e.kind == QLatin1String("pipewire");
    }
    QString own;
    if ((libcameraDevices || !pipewireDevices) && PipelineCamera::sourceAvailable(QStringLiteral("libcamera")))
        own = QStringLiteral("libcamera");
    else if (pipewireDevices && PipelineCamera::sourceAvailable(QStringLiteral("pipewire")))
        own = QStringLiteral("pipewire");

    if (forcedTest) {
        m_backend = PipelineCamera::sourceAvailable(forced) ? forced : QStringLiteral("none");
        Entry e;
        e.name = forced;
        e.kind = forced;
        m_pipeline = { e };
    } else if (forced == QLatin1String("none")) {
        m_backend = QStringLiteral("none");
    } else if (forced == QLatin1String("libcamera") || forced == QLatin1String("pipewire")) {
        m_backend = PipelineCamera::sourceAvailable(forced) ? forced : QStringLiteral("none");
    } else if (forced == QLatin1String("qt")) {
        m_backend = m_qt.isEmpty() ? QStringLiteral("none") : QStringLiteral("qt");
        m_fallback = own;
    } else if (!m_qt.isEmpty() && (m_qt.first().kind == QLatin1String("v4l2") || own.isEmpty())) {
        // A webcam (or no own pipeline here): Qt Multimedia first.
        m_backend = QStringLiteral("qt");
        m_fallback = own;
    } else {
        // libcamera / PipeWire cameras: the own pipeline first, Qt Multimedia as the last resort.
        m_backend = own.isEmpty() ? QStringLiteral("none") : own;
        if (!own.isEmpty() && !m_qt.isEmpty())
            m_fallback = QStringLiteral("qt");
    }
    m_allPipeline = m_pipeline;
    if (m_backend == QLatin1String("libcamera") || m_backend == QLatin1String("pipewire")) {
        // Only devices of the chosen kind can be flipped between.
        QList<Entry> same;
        for (const Entry &e : std::as_const(m_pipeline))
            if (e.kind == m_backend)
                same << e;
        m_pipeline = same;
    }
    m_report << QStringLiteral("backend %1%2").arg(m_backend,
                                                   m_fallback.isEmpty() ? QString() : QStringLiteral(" (fallback %1)").arg(m_fallback));
    if (m_backend == QLatin1String("none") && forced.isEmpty()) {
        const Facts f = systemFacts(rawNodes);
        m_diagnosis = diagnose(f);
        m_report << QStringLiteral("no camera: %1 device nodes (%2 accessible, %3 raw, media controller %4), "
                                   "gstreamer %5, libcamerasrc %6, pipewire socket %7: %8")
                        .arg(f.deviceNodes).arg(f.accessibleNodes).arg(f.rawNodes)
                        .arg(f.mediaController ? "yes" : "no", f.gstreamer ? "yes" : "no",
                             f.libcameraSource ? "yes" : "no", f.cameraService ? "yes" : "no",
                             m_diagnosis.isEmpty() ? QStringLiteral("no particular reason found") : m_diagnosis);
    }
    for (const QString &line : std::as_const(m_report))
        qCInfo(lcCamera, "sources: %s", qPrintable(line));
    m_probed = true;
    cameralog::phase(refresh ? QStringLiteral("reprobe-done") : QStringLiteral("probe-done"),
                     QStringLiteral("(%1 ms, backend %2)").arg(probeClock.elapsed()).arg(m_backend));
    emit changed();
}

int CameraSources::pipelineDeviceCount() const
{
    return int(m_pipeline.size());
}

int CameraSources::choose(const QStringList &names, const QList<int> &positions, bool front, const QString &prefer)
{
    const int n = int(qMin(names.size(), positions.size()));
    if (n == 0)
        return -1;
    if (!prefer.isEmpty()) {
        for (int i = 0; i < n; ++i)
            if (names.at(i).contains(prefer, Qt::CaseInsensitive))
                return i;
    }
    // The first by name of those for which `ok` holds.
    const auto first = [&](auto ok) {
        int best = -1;
        for (int i = 0; i < n; ++i)
            if (ok(i) && (best < 0 || names.at(i) < names.at(best)))
                best = i;
        return best;
    };
    const int want = front ? 2 : 1;
    int i = first([&](int k) { return positions.at(k) == want; });
    if (i >= 0)
        return i;
    if (!front) {
        i = first([&](int k) { return positions.at(k) != 2; });
        return i >= 0 ? i : 0;
    }
    // No camera is marked front: the back camera is the first one that is not; any other one
    // stands in for the front camera so flipping still switches.
    const int back = choose(names, positions, false, QString());
    i = first([&](int k) { return k != back && positions.at(k) != 1; });
    if (i >= 0)
        return i;
    i = first([&](int k) { return k != back; });
    return i >= 0 ? i : back;
}

int CameraSources::pick(const QList<Entry> &list, bool front) const
{
    QStringList names;
    QList<int> positions;
    for (const Entry &e : list) {
        names << e.name;
        positions << e.position;
    }
    // TESSERA_CAMERA_BACK / TESSERA_CAMERA_FRONT: part of a camera name, e.g. "i2c-bus@1" for
    // the FP4 ultra-wide camera.
    return choose(names, positions, front, qEnvironmentVariable(front ? "TESSERA_CAMERA_FRONT" : "TESSERA_CAMERA_BACK"));
}

QCameraDevice CameraSources::qtDevice(bool front) const
{
    const int i = pick(m_qt, front);
    return i < 0 ? QCameraDevice() : m_qt.at(i).device;
}

QString CameraSources::pipelineDevice(bool front) const
{
    const int i = pick(m_pipeline, front);
    if (i < 0 || m_pipeline.at(i).kind == QLatin1String("test"))
        return QString();
    return m_pipeline.at(i).name;
}

QVariantList CameraSources::pipelineCandidates(bool front) const
{
    QVariantList list;
    if (m_backend.startsWith(QLatin1String("test")) || m_backend == QLatin1String("none") || m_backend.isEmpty()) {
        if (m_backend.startsWith(QLatin1String("test")))
            list << QVariantMap { { QStringLiteral("source"), m_backend }, { QStringLiteral("device"), QString() } };
        return list;
    }
    // The chosen kind first (libcamera when there is one), then the other.
    QStringList kinds { QStringLiteral("libcamera"), QStringLiteral("pipewire") };
    if (m_backend == QLatin1String("pipewire") || (m_backend == QLatin1String("qt") && m_fallback == QLatin1String("pipewire")))
        kinds = QStringList { QStringLiteral("pipewire"), QStringLiteral("libcamera") };
    for (const QString &kind : std::as_const(kinds)) {
        if (!PipelineCamera::sourceAvailable(kind))
            continue;
        QList<Entry> same;
        for (const Entry &e : std::as_const(m_allPipeline))
            if (e.kind == kind)
                same << e;
        const int i = pick(same, front);
        if (i < 0) {
            // libcamerasrc without a device provider still opens the first camera.
            if (kind == QLatin1String("libcamera") && m_allPipeline.isEmpty())
                list << QVariantMap { { QStringLiteral("source"), kind }, { QStringLiteral("device"), QString() } };
            continue;
        }
        QVariantList sizes;
        for (const QSize &s : same.at(i).sizes)
            sizes << s;
        list << QVariantMap { { QStringLiteral("source"), kind },
                              { QStringLiteral("device"), same.at(i).name },
                              { QStringLiteral("sizes"), sizes },
                              { QStringLiteral("largest"), same.at(i).largest } };
    }
    return list;
}

QString CameraSources::kindFor(bool front) const
{
    const QList<Entry> &list = m_backend == QLatin1String("qt") ? m_qt : m_pipeline;
    const int i = pick(list, front);
    return i < 0 ? QString() : list.at(i).kind;
}

int CameraSources::clockwiseFromSensorRotation(int rotation)
{
    // libcamera's Rotation (and PipeWire's api.libcamera.rotation, which passes it on) is the
    // counter-clockwise turn that makes the image upright: the FP4 reports 90 for the front
    // imx576 and 270 for the back imx582, i.e. 270 and 90 clockwise. Using it as a clockwise angle
    // showed both cameras upside down.
    const int ccw = ((rotation % 360) + 360) % 360 / 90 * 90;
    return (360 - ccw) % 360;
}

int CameraSources::rotationFor(bool front) const
{
    bool ok = false;
    const int forced = qEnvironmentVariableIntValue("TESSERA_CAMERA_ROTATION", &ok);
    if (ok)
        return ((forced % 360) + 360) % 360 / 90 * 90;
    const QList<Entry> &list = m_backend == QLatin1String("qt") ? m_qt : m_pipeline;
    const int i = pick(list, front);
    if (i < 0)
        return 0;
    const Entry &e = list.at(i);
    if (e.rotation >= 0)
        return clockwiseFromSensorRotation(e.rotation);
    // Phone sensors are mounted landscape: the back one needs a quarter turn clockwise, the front
    // one (facing the other way) a quarter turn the other way. Webcams and the test source need none.
    if (e.kind == QLatin1String("libcamera") || e.kind == QLatin1String("pipewire"))
        return front ? 270 : 90;
    return 0;
}

QCameraFormat CameraSources::bestFormat(const QCameraDevice &device, int maxSize) const
{
    QCameraFormat best;
    qint64 bestScore = -1;
    for (const QCameraFormat &f : device.videoFormats()) {
        const QSize r = f.resolution();
        if (r.isEmpty())
            continue;
        const bool fits = qMax(r.width(), r.height()) <= maxSize;
        // Largest that fits, at a usable frame rate; otherwise the smallest.
        qint64 score = fits ? qint64(r.width()) * r.height() : qint64(1) << 40;
        if (!fits)
            score = (qint64(1) << 40) - qint64(r.width()) * r.height();
        if (f.maxFrameRate() >= 24)
            score += qint64(1) << 42;
        if (fits)
            score += qint64(1) << 44;
        if (f.pixelFormat() == QVideoFrameFormat::Format_Jpeg)
            score -= 1;
        if (score > bestScore) {
            bestScore = score;
            best = f;
        }
    }
    return best;
}

void CameraSources::applyBestFormat(QCamera *camera, int maxSize) const
{
    if (!camera)
        return;
    const QCameraFormat f = bestFormat(camera->cameraDevice(), maxSize);
    if (!f.isNull())
        camera->setCameraFormat(f);
}

bool CameraSources::hasCustomFocus(int supportedFeatures)
{
    return (supportedFeatures & int(QCamera::Feature::CustomFocusPoint)) != 0;
}

bool CameraSources::cameraHasCustomFocus(QCamera *camera)
{
    return camera && camera->supportedFeatures().testFlag(QCamera::Feature::CustomFocusPoint);
}

void CameraSources::log(const QString &line)
{
    qCInfo(lcCamera, "%s", qPrintable(line));
}
