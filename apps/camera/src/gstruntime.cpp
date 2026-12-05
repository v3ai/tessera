// SPDX-License-Identifier: GPL-3.0-or-later
#include "gstruntime.h"
#include "cameralog.h"
#include <QElapsedTimer>

#include <QLibrary>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <algorithm>
#include <mutex>

Q_LOGGING_CATEGORY(lcGstRuntime, "tessera.camera.gstreamer", QtWarningMsg)
// What a device run needs to tell what failed: devices, pipelines, bus errors. On by default.
Q_LOGGING_CATEGORY(lcCamera, "tessera.camera", QtInfoMsg)

namespace gstrt {

namespace {

template<typename F>
bool resolve(QLibrary &lib, const char *symbol, F &out)
{
    out = reinterpret_cast<F>(lib.resolve(symbol));
    if (!out)
        qCDebug(lcGstRuntime, "GStreamer symbol %s not found", symbol);
    return out != nullptr;
}

Api *load()
{
    if (qEnvironmentVariable("TESSERA_CAMERA_GSTREAMER") == QLatin1String("0"))
        return nullptr;
    // Never unloaded: frames and devices handed out keep pointers into these libraries.
    static QLibrary gst(QStringLiteral("gstreamer-1.0"), 0);
    static QLibrary app(QStringLiteral("gstapp-1.0"), 0);
    static QLibrary gobject(QStringLiteral("gobject-2.0"), 0);
    static QLibrary glib(QStringLiteral("glib-2.0"), 0);
    if (!gst.load() || !app.load() || !gobject.load() || !glib.load()) {
        qCDebug(lcGstRuntime, "GStreamer is not available: %s", qPrintable(gst.errorString()));
        return nullptr;
    }
    static Api a {};
    bool ok = true;
    ok &= resolve(gst, "gst_init_check", a.initCheck);
    ok &= resolve(gst, "gst_pipeline_new", a.pipelineNew);
    ok &= resolve(gst, "gst_parse_bin_from_description", a.parseBinFromDescription);
    ok &= resolve(gst, "gst_element_factory_make", a.elementFactoryMake);
    ok &= resolve(gst, "gst_element_factory_find", a.elementFactoryFind);
    ok &= resolve(gst, "gst_bin_add", a.binAdd);
    ok &= resolve(gst, "gst_bin_get_by_name", a.binGetByName);
    ok &= resolve(gst, "gst_element_link", a.elementLink);
    ok &= resolve(gst, "gst_element_set_state", a.elementSetState);
    ok &= resolve(gst, "gst_element_get_state", a.elementGetState);
    ok &= resolve(gst, "gst_element_get_bus", a.elementGetBus);
    ok &= resolve(gst, "gst_element_send_event", a.elementSendEvent);
    ok &= resolve(gst, "gst_event_new_eos", a.eventNewEos);
    ok &= resolve(gst, "gst_bus_pop_filtered", a.busPopFiltered);
    ok &= resolve(gst, "gst_message_parse_error", a.messageParseError);
    ok &= resolve(gst, "gst_object_ref", a.objectRef);
    ok &= resolve(gst, "gst_object_unref", a.objectUnref);
    ok &= resolve(gst, "gst_object_get_name", a.objectGetName);
    ok &= resolve(gst, "gst_mini_object_ref", a.miniObjectRef);
    ok &= resolve(gst, "gst_mini_object_unref", a.miniObjectUnref);
    ok &= resolve(gst, "gst_sample_get_buffer", a.sampleGetBuffer);
    ok &= resolve(gst, "gst_sample_get_caps", a.sampleGetCaps);
    ok &= resolve(gst, "gst_caps_get_structure", a.capsGetStructure);
    ok &= resolve(gst, "gst_structure_get_int", a.structureGetInt);
    ok &= resolve(gst, "gst_structure_get_string", a.structureGetString);
    ok &= resolve(gst, "gst_structure_free", a.structureFree);
    ok &= resolve(gst, "gst_buffer_map", a.bufferMap);
    ok &= resolve(gst, "gst_buffer_unmap", a.bufferUnmap);
    ok &= resolve(gst, "gst_device_monitor_new", a.deviceMonitorNew);
    ok &= resolve(gst, "gst_device_monitor_add_filter", a.deviceMonitorAddFilter);
    ok &= resolve(gst, "gst_device_monitor_get_devices", a.deviceMonitorGetDevices);
    ok &= resolve(gst, "gst_device_get_display_name", a.deviceGetDisplayName);
    ok &= resolve(gst, "gst_device_get_properties", a.deviceGetProperties);
    ok &= resolve(gst, "gst_device_create_element", a.deviceCreateElement);
    ok &= resolve(gst, "gst_device_get_caps", a.deviceGetCaps);
    ok &= resolve(gst, "gst_caps_to_string", a.capsToString);
    ok &= resolve(app, "gst_app_sink_try_pull_sample", a.appSinkTryPullSample);
    static QLibrary video(QStringLiteral("gstvideo-1.0"), 0);
    if (video.load())
        resolve(video, "gst_buffer_get_video_meta", a.bufferGetVideoMeta);
    // Optional: only the 3A seeding of the camera controls needs them.
    resolve(gst, "gst_util_set_object_arg", a.utilSetObjectArg);
    resolve(gobject, "g_object_class_find_property", a.objectClassFindProperty);
    resolve(gobject, "g_value_init", a.gValueInit);
    resolve(gobject, "g_value_unset", a.gValueUnset);
    resolve(gobject, "g_object_get_property", a.gObjectGetProperty);
    resolve(gst, "gst_value_serialize", a.gstValueSerialize);
    ok &= resolve(glib, "g_free", a.gFree);
    ok &= resolve(glib, "g_error_free", a.gErrorFree);
    ok &= resolve(glib, "g_list_free", a.gListFree);
    ok &= resolve(gobject, "g_type_name", a.gTypeName);
    ok &= resolve(glib, "g_quark_to_string", a.gQuarkToString);
    if (!ok)
        return nullptr;
    GErrorMirror *err = nullptr;
    if (!a.initCheck(nullptr, nullptr, &err)) {
        // (not takeError(): that calls api(), which is still running this)
        qCDebug(lcGstRuntime, "GStreamer failed to initialise: %s", err && err->message ? err->message : "");
        if (err)
            a.gErrorFree(err);
        return nullptr;
    }
    return &a;
}

} // namespace

const Api *api()
{
    static std::once_flag once;
    static Api *instance = nullptr;
    std::call_once(once, [] { instance = load(); });
    return instance;
}

bool hasElement(const char *factory)
{
    const Api *a = api();
    if (!a)
        return false;
    void *f = a->elementFactoryFind(factory);
    if (!f)
        return false;
    a->objectUnref(f);
    return true;
}

namespace {
// GParamSpec's public head (stable): the type instance, the name, the flags, then the value type.
struct ParamSpecMirror {
    void *gClass;
    const char *name;
    unsigned flags;
    GType valueType;
    GType ownerType;
};
} // namespace

static void *findProperty(const Api *a, void *element, const char *name)
{
    if (!a || !element || !a->objectClassFindProperty)
        return nullptr;
    void *klass = *static_cast<void **>(element);     // GTypeInstance.g_class
    return klass ? a->objectClassFindProperty(klass, name) : nullptr;
}

QString propertyText(void *element, const char *name, bool *exists)
{
    const Api *a = api();
    if (exists)
        *exists = false;
    void *spec = findProperty(a, element, name);
    if (!spec || !a->gValueInit || !a->gObjectGetProperty || !a->gstValueSerialize || !a->gValueUnset)
        return QString();
    if (exists)
        *exists = true;
    alignas(8) unsigned char value[24] = {};              // a zeroed GValue
    a->gValueInit(value, static_cast<ParamSpecMirror *>(spec)->valueType);
    a->gObjectGetProperty(element, name, value);
    char *text = a->gstValueSerialize(value);
    const QString s = QString::fromUtf8(text ? text : "");
    a->gFree(text);
    a->gValueUnset(value);
    return s;
}

bool setPropertyText(void *element, const char *name, const QString &value)
{
    const Api *a = api();
    if (!findProperty(a, element, name) || !a->utilSetObjectArg)
        return false;
    a->utilSetObjectArg(element, name, value.toUtf8().constData());
    return true;
}

QString takeError(GErrorMirror *error)
{
    if (!error)
        return QString();
    const QString s = QString::fromUtf8(error->message ? error->message : "");
    if (const Api *a = api())
        a->gErrorFree(error);
    return s;
}

ErrorInfo takeErrorInfo(GErrorMirror *error)
{
    ErrorInfo info;
    if (!error)
        return info;
    const Api *a = api();
    const char *domain = a ? a->gQuarkToString(error->domain) : nullptr;
    info.domain = QString::fromUtf8(domain ? domain : "");
    info.code = error->code;
    info.message = takeError(error);
    return info;
}

unsigned messageType(Message *message)
{
    return message ? reinterpret_cast<MessageMirror *>(message)->type : 0u;
}

QString messageSourceName(Message *message)
{
    const Api *a = api();
    void *src = message ? reinterpret_cast<MessageMirror *>(message)->src : nullptr;
    if (!a || !src)
        return QString();
    char *name = a->objectGetName(src);
    const QString s = QString::fromUtf8(name ? name : "");
    a->gFree(name);
    return s;
}

static QString structString(const Api *a, Structure *s, const char *key)
{
    const char *v = s ? a->structureGetString(s, key) : nullptr;
    return v ? QString::fromUtf8(v) : QString();
}

QList<QSize> sizesInCaps(const QString &caps)
{
    static const QRegularExpression re(QStringLiteral("width=\\(int\\)(\\d+), height=\\(int\\)(\\d+)"));
    QList<QSize> sizes;
    for (auto it = re.globalMatch(caps); it.hasNext();) {
        const QRegularExpressionMatch m = it.next();
        const QSize s(m.captured(1).toInt(), m.captured(2).toInt());
        if (!s.isEmpty() && !sizes.contains(s))
            sizes.append(s);
    }
    std::stable_sort(sizes.begin(), sizes.end(), [](const QSize &x, const QSize &y) {
        return qint64(x.width()) * x.height() > qint64(y.width()) * y.height();
    });
    return sizes;
}

QSize largestSizeInCaps(const QString &caps)
{
    QSize best;
    const auto take = [&best](int w, int h) {
        if (w > 0 && h > 0 && qint64(w) * h > qint64(best.width()) * best.height())
            best = QSize(w, h);
    };
    for (const QSize &s : sizesInCaps(caps))
        take(s.width(), s.height());
    // One caps structure at a time: a width range belongs to the height of the same structure.
    static const QRegularExpression range(QStringLiteral("(width|height)=\\(int\\)\\[\\s*\\d+\\s*,\\s*(\\d+)"));
    static const QRegularExpression fixed(QStringLiteral("(width|height)=\\(int\\)(\\d+)"));
    const QStringList structures = caps.split(QLatin1Char(';'), Qt::SkipEmptyParts);
    for (const QString &st : structures) {
        int w = 0, h = 0;
        bool ranged = false;
        for (auto it = range.globalMatch(st); it.hasNext();) {
            const QRegularExpressionMatch m = it.next();
            (m.captured(1) == QLatin1String("width") ? w : h) = m.captured(2).toInt();
            ranged = true;
        }
        if (!ranged)
            continue;
        for (auto it = fixed.globalMatch(st); it.hasNext();) {
            const QRegularExpressionMatch m = it.next();
            int &v = m.captured(1) == QLatin1String("width") ? w : h;
            if (v == 0)
                v = m.captured(2).toInt();
        }
        take(w, h);
    }
    return best;
}

QString locationName(int libcameraLocation)
{
    switch (libcameraLocation) {
    case 0: return QStringLiteral("front");
    case 1: return QStringLiteral("back");
    case 2: return QStringLiteral("external");
    default: return QString();
    }
}

const QList<DeviceInfo> &videoDevices(bool refresh)
{
    static QList<DeviceInfo> list;
    static bool probed = false;
    if (probed && !refresh)
        return list;
    probed = true;
    const Api *a = api();
    if (!a)
        return list;
    for (const DeviceInfo &old : std::as_const(list))
        if (old.device)
            a->objectUnref(old.device);
    list.clear();
    void *monitor = a->deviceMonitorNew();
    if (!monitor)
        return list;
    a->deviceMonitorAddFilter(monitor, "Video/Source", nullptr);
    QElapsedTimer probeClock;
    probeClock.start();
    cameralog::phase(QStringLiteral("gst-devices-begin"));
    GListMirror *devices = a->deviceMonitorGetDevices(monitor);
    for (GListMirror *l = devices; l; l = l->next) {
        auto *dev = static_cast<Device *>(l->data);
        DeviceInfo info;
        info.device = dev;                        // the list owned a reference: keep it
        char *name = a->deviceGetDisplayName(dev);
        info.name = QString::fromUtf8(name ? name : "");
        a->gFree(name);
        // GObject type name of the device: GstLibcameraDevice, GstPipeWireDevice, GstV4l2Device, ...
        const GType type = **reinterpret_cast<GType **>(dev);
        const QString typeName = QString::fromUtf8(a->gTypeName(type)).toLower();
        Structure *props = a->deviceGetProperties(dev);
        const QString api = structString(a, props, "device.api");
        if (typeName.contains(QLatin1String("libcamera")) || api == QLatin1String("libcamera"))
            info.kind = QStringLiteral("libcamera");
        else if (typeName.contains(QLatin1String("pipewire")))
            info.kind = QStringLiteral("pipewire");
        else if (typeName.contains(QLatin1String("v4l2")) || api == QLatin1String("v4l2"))
            info.kind = QStringLiteral("v4l2");
        else
            info.kind = QStringLiteral("other");
        info.path = structString(a, props, "device.path");
        if (info.path.isEmpty())
            info.path = structString(a, props, "api.v4l2.path");
        info.driver = structString(a, props, "v4l2.device.driver");
        if (info.driver.isEmpty())
            info.driver = structString(a, props, "api.v4l2.cap.driver");
        info.location = structString(a, props, "api.libcamera.location");
        if (info.location.isEmpty())
            info.location = structString(a, props, "camera.location");
        // libcamera's own device provider names the fields after the libcamera properties
        // ("api.libcamera.Location" = 0 front / 1 back / 2 external, "api.libcamera.Rotation",
        // "api.libcamera.Model"); PipeWire has lower-case names and words.
        int loc = -1;
        if (info.location.isEmpty() && props && a->structureGetInt(props, "api.libcamera.Location", &loc))
            info.location = locationName(loc);
        info.model = structString(a, props, "api.libcamera.Model");
        int rot = -1;
        if (props && a->structureGetInt(props, "api.libcamera.Rotation", &rot))
            info.rotation = rot;
        else if (props && a->structureGetInt(props, "api.libcamera.rotation", &rot))
            info.rotation = rot;
        else if (const QString r = structString(a, props, "api.libcamera.rotation"); !r.isEmpty())
            info.rotation = r.toInt();
        if (props)
            a->structureFree(props);
        if (Caps *caps = a->deviceGetCaps(dev)) {
            char *text = a->capsToString(caps);
            info.caps = QString::fromUtf8(text ? text : "");
            a->gFree(text);
            a->miniObjectUnref(caps);
            info.sizes = sizesInCaps(info.caps);
            info.largest = largestSizeInCaps(info.caps);
        }
        qCInfo(lcCamera, "video source '%s' (%s%s%s%s%s%s%s, rotation %d, largest %dx%d) caps: %s", qPrintable(info.name),
               qPrintable(info.kind), info.path.isEmpty() ? "" : ", ", qPrintable(info.path),
               info.model.isEmpty() ? "" : ", ", qPrintable(info.model), info.location.isEmpty() ? "" : ", ",
               qPrintable(info.location), info.rotation, info.largest.width(), info.largest.height(),
               qPrintable(info.caps.left(600)));
        list.append(info);
    }
    a->gListFree(devices);
    a->objectUnref(monitor);
    cameralog::phase(QStringLiteral("gst-devices-done"),
                     QStringLiteral("(%1 device(s), %2 ms for the device monitor, which opens every camera)")
                         .arg(list.size()).arg(probeClock.elapsed()));
    return list;
}

} // namespace gstrt
