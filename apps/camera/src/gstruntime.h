// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QLoggingCategory>
#include <QSize>
#include <QString>
#include <cstddef>
#include <cstdint>

// The few GStreamer calls the Camera app's own capture pipeline needs, resolved at run time.
//
// On the phone the cameras sit behind libcamera (qcom-camss: the raw /dev/video nodes need a
// configured media graph and a software ISP). When Qt Multimedia only offers those raw nodes, the
// app builds its own `libcamerasrc` / `pipewiresrc` pipeline instead. GStreamer is loaded with
// dlopen so the app builds without its headers and still runs (with "No camera") where it is not
// installed. Only ABI-stable public structs of GStreamer 1.x are mirrored here.
// "tessera.camera" (info on by default): devices, every pipeline tried and every bus error with
// its debug string, so a device log says exactly what failed.
Q_DECLARE_LOGGING_CATEGORY(lcCamera)

namespace gstrt {

using gboolean = int;
using GType = std::size_t;
using ClockTime = std::uint64_t;

struct Element;
struct Bus;
struct Message;
struct Sample;
struct Buffer;
struct Caps;
struct Structure;
struct Device;
struct Event;

struct GErrorMirror {
    std::uint32_t domain;
    int code;
    char *message;
};

struct GListMirror {
    void *data;
    GListMirror *next;
    GListMirror *prev;
};

// GstMiniObject / GstMessage (public, unchanged since 1.0).
struct MiniObjectMirror {
    GType type;
    int refcount;
    int lockstate;
    unsigned flags;
    void *copy;
    void *dispose;
    void *free;
    unsigned privUint;
    void *privPointer;
};
struct MessageMirror {
    MiniObjectMirror miniObject;
    unsigned type;
    std::uint64_t timestamp;
    void *src;
    std::uint32_t seqnum;
};

// GstMapInfo.
struct MapInfo {
    void *memory = nullptr;
    int flags = 0;
    std::uint8_t *data = nullptr;
    std::size_t size = 0;
    std::size_t maxsize = 0;
    void *userData[4] = {};
    void *reserved[4] = {};
};

// GstVideoMeta (libgstvideo, public layout since 1.0): the real plane offsets and strides of a
// buffer. libcamera's frames can have padded lines; without this the picture shears and, for
// YUV, the chroma lands on the wrong rows (green / pink bands).
struct VideoMetaMirror {
    unsigned metaFlags;
    const void *metaInfo;
    Buffer *buffer;
    unsigned flags;
    int format;
    int id;
    unsigned width;
    unsigned height;
    unsigned nPlanes;
    std::size_t offset[4];
    int stride[4];
};

enum State { StateNull = 1, StateReady = 2, StatePaused = 3, StatePlaying = 4 };
enum StateChange { ChangeFailure = 0, ChangeSuccess = 1, ChangeAsync = 2, ChangeNoPreroll = 3 };
enum MessageType : unsigned {
    MessageEos = 1u << 0,
    MessageError = 1u << 1,
    MessageStateChanged = 1u << 6,
};
enum MapFlags { MapRead = 1 };
constexpr ClockTime Millisecond = 1000000;

struct Api {
    gboolean (*initCheck)(int *, char ***, GErrorMirror **);
    Element *(*pipelineNew)(const char *);
    Element *(*parseBinFromDescription)(const char *, gboolean, GErrorMirror **);
    Element *(*elementFactoryMake)(const char *, const char *);
    void *(*elementFactoryFind)(const char *);
    gboolean (*binAdd)(Element *, Element *);
    Element *(*binGetByName)(Element *, const char *);
    gboolean (*elementLink)(Element *, Element *);
    int (*elementSetState)(Element *, int);
    int (*elementGetState)(Element *, int *, int *, ClockTime);
    Bus *(*elementGetBus)(Element *);
    gboolean (*elementSendEvent)(Element *, Event *);
    Event *(*eventNewEos)();
    Message *(*busPopFiltered)(Bus *, unsigned);
    void (*messageParseError)(Message *, GErrorMirror **, char **);
    void *(*objectRef)(void *);
    void (*objectUnref)(void *);
    char *(*objectGetName)(void *);
    void *(*miniObjectRef)(void *);
    void (*miniObjectUnref)(void *);
    Buffer *(*sampleGetBuffer)(Sample *);
    Caps *(*sampleGetCaps)(Sample *);
    Structure *(*capsGetStructure)(const Caps *, unsigned);
    gboolean (*structureGetInt)(const Structure *, const char *, int *);
    const char *(*structureGetString)(const Structure *, const char *);
    void (*structureFree)(Structure *);
    gboolean (*bufferMap)(Buffer *, MapInfo *, int);
    void (*bufferUnmap)(Buffer *, MapInfo *);
    void *(*deviceMonitorNew)();
    unsigned (*deviceMonitorAddFilter)(void *, const char *, Caps *);
    GListMirror *(*deviceMonitorGetDevices)(void *);
    char *(*deviceGetDisplayName)(Device *);
    Structure *(*deviceGetProperties)(Device *);
    Element *(*deviceCreateElement)(Device *, const char *);
    Caps *(*deviceGetCaps)(Device *);
    char *(*capsToString)(const Caps *);
    // gstreamer-video (optional: null when libgstvideo is not there)
    const VideoMetaMirror *(*bufferGetVideoMeta)(Buffer *);
    // gstreamer-app
    Sample *(*appSinkTryPullSample)(Element *, ClockTime);
    // GObject properties of an element (the libcamerasrc controls): set from text, read as text
    void (*utilSetObjectArg)(void *, const char *, const char *);
    void *(*objectClassFindProperty)(void *, const char *);
    void (*gValueInit)(void *, GType);
    void (*gValueUnset)(void *);
    void (*gObjectGetProperty)(void *, const char *, void *);
    char *(*gstValueSerialize)(const void *);
    // glib / gobject
    void (*gFree)(void *);
    void (*gErrorFree)(GErrorMirror *);
    void (*gListFree)(GListMirror *);
    const char *(*gTypeName)(GType);
    const char *(*gQuarkToString)(std::uint32_t);
};

// GStreamer, loaded and initialised once (thread safe); nullptr when it is not installed or
// TESSERA_CAMERA_GSTREAMER=0.
const Api *api();
// True when an element factory of that name is installed.
bool hasElement(const char *factory);
// A property of an element as text ("" when the element has no such property or it cannot be
// read), e.g. "5000", "1.5" or "< 1.2, 1.8 >" for a GstValueArray. Any thread.
QString propertyText(void *element, const char *name, bool *exists = nullptr);
// Sets a property from text (numbers, enum nicks, "< a, b >" arrays); false when it does not exist.
bool setPropertyText(void *element, const char *name, const QString &value);
// Message text of a GError (freed).
QString takeError(GErrorMirror *error);
// A GError taken apart (freed): domain ("gst-resource-error-quark", ...), code and message.
struct ErrorInfo {
    QString domain;
    int code = 0;
    QString message;
};
ErrorInfo takeErrorInfo(GErrorMirror *error);
// Type flags of a bus message (GST_MESSAGE_TYPE).
unsigned messageType(Message *message);
// Name of the element that posted a message ("" when unknown).
QString messageSourceName(Message *message);

// One video source the GStreamer device providers report.
struct DeviceInfo {
    QString name;              // display name (Qt Multimedia's GStreamer backend uses it as description)
    QString kind;              // "libcamera", "pipewire", "v4l2" or "other"
    QString path;              // v4l2: /dev/videoN
    QString driver;            // v4l2: kernel driver ("uvcvideo", "qcom-camss", ...)
    QString location;          // "front", "back", "external" or ""
    int rotation = -1;         // sensor mounting rotation in degrees, -1 unknown
    QString caps;              // what the provider says the device can stream (for logs)
    QList<QSize> sizes;        // fixed frame sizes found in those caps, largest first
    QSize largest;             // the largest frame in those caps, size ranges included (may be null)
    QString model;             // libcamera: sensor model ("imx582"), "" unknown
    Device *device = nullptr;  // referenced until the list is probed again
};
// Probes the video source providers once and caches the result (GUI thread). `refresh` probes
// again (a PipeWire camera node or a libcamera device that was not there at start); elements made
// from the old devices stay valid, the old DeviceInfo::device pointers do not.
const QList<DeviceInfo> &videoDevices(bool refresh = false);
// Fixed frame sizes in a caps string ("width=(int)1920, height=(int)1080"), largest first, no
// duplicates. Ranges are left out: they say nothing about what the sensor really gives.
QList<QSize> sizesInCaps(const QString &caps);
// The largest frame a caps string allows, counting the upper end of size ranges
// ("width=(int)[ 2, 3996, 2 ], height=(int)[ 2, 2256, 2 ]") as well as fixed sizes. For a sensor
// behind libcamera's software ISP this is the whole sensor area; anything smaller is a crop.
QSize largestSizeInCaps(const QString &caps);
// "front" / "back" / "external" from a libcamera Location value (0, 1, 2); "" otherwise.
QString locationName(int libcameraLocation);

} // namespace gstrt
