// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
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
    // gstreamer-app
    Sample *(*appSinkTryPullSample)(Element *, ClockTime);
    // glib / gobject
    void (*gFree)(void *);
    void (*gErrorFree)(GErrorMirror *);
    void (*gListFree)(GListMirror *);
    const char *(*gTypeName)(GType);
};

// GStreamer, loaded and initialised once (thread safe); nullptr when it is not installed or
// TESSERA_CAMERA_GSTREAMER=0.
const Api *api();
// True when an element factory of that name is installed.
bool hasElement(const char *factory);
// Message text of a GError (freed).
QString takeError(GErrorMirror *error);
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
    Device *device = nullptr;  // referenced for the life of the process
};
// Probes the video source providers once and caches the result (GUI thread).
const QList<DeviceInfo> &videoDevices();

} // namespace gstrt
