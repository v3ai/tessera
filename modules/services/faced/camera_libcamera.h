// SPDX-License-Identifier: GPL-3.0-or-later
// The front camera through the libcamera C++ API (docs/specs/biometrics.md 6.1). QtMultimedia cannot
// stream from qcom-camss on the FP4 (it opens /dev/video0 with v4l2src), so faced talks to libcamera.
// The camera manager exists only while streaming: between scans nothing of the camera stack is open.
#pragma once

#include "faceengine.h"

#include <QElapsedTimer>
#include <QMutex>
#include <QString>

#include <atomic>
#include <map>
#include <memory>
#include <vector>

namespace libcamera {
class Camera;
class CameraManager;
class ControlList;
class FrameBuffer;
class FrameBufferAllocator;
class Request;
class Stream;
} // namespace libcamera

struct CameraSettings {
    QString id;          // faced.conf [camera] id= (empty: Location front, else model imx576)
    // faced.conf [camera] rotation=: the counter-clockwise turn (0/90/180/270) that makes the frames
    // libcamera delivers upright. -1 (default): what libcamera says (the configuration's orientation,
    // which follows properties::Rotation; the FP4 front sensor reports 90).
    int rotation = -1;
    int maxWidth = 960;  // frames are scaled down to this width for the engine
};

class LibcameraSource : public FrameSource
{
    Q_OBJECT
public:
    explicit LibcameraSource(const CameraSettings &s, QObject *parent = nullptr);
    ~LibcameraSource() override;

    bool found() const override { return !m_cameraId.isEmpty(); }
    QVariantMap info() const override;
    OpenResult start() override;
    void stop() override;
    bool running() const override { return m_running; }
    FramePrep::Orientation orientation() const override { return m_orientation; }

    // Enumerates cameras (CameraManager started and stopped again).
    void probe();

    // Frames dropped at the start of a stream while auto exposure settles (6.2): always the first
    // kSkipFrames, then until AeState says converged, exposure x gain holds still for kSteadyFrames
    // frames, or kSettleCapMs have passed since the first frame.
    static constexpr int kSkipFrames = 2;
    static constexpr int kSteadyFrames = 3;
    static constexpr int kSettleCapMs = 500;

private:
    void requestComplete(libcamera::Request *request);
    bool aeSettled(const libcamera::ControlList &metadata, qint64 tMs);
    QImage toImage(const libcamera::FrameBuffer *buffer) const;

    CameraSettings m_settings;
    QString m_cameraId;
    QString m_model;
    QString m_location;
    int m_sensorRotation = 0; // properties::Rotation
    FramePrep::Orientation m_orientation;
    QString m_format;
    QString m_controls;       // the exposure controls the camera offers, for the log
    QSize m_size;
    int m_stride = 0;
    bool ensureManager();
    std::unique_ptr<libcamera::CameraManager> m_manager;
    std::shared_ptr<libcamera::Camera> m_camera;
    std::unique_ptr<libcamera::FrameBufferAllocator> m_allocator;
    std::vector<std::unique_ptr<libcamera::Request>> m_requests;
    std::unique_ptr<libcamera::ControlList> m_aeControls; // set on the first requests as well as at start
    libcamera::Stream *m_stream = nullptr;
    struct Mapping {
        void *addr = nullptr;
        size_t length = 0;
    };
    std::map<const libcamera::FrameBuffer *, std::vector<Mapping>> m_maps;
    std::atomic<bool> m_running{false};
    std::atomic<qint64> m_lastEmit{0};
    quint32 m_fourcc = 0;
    QElapsedTimer m_clock;

    // Auto exposure, written on libcamera's thread.
    mutable QMutex m_aeLock;
    int m_frames = 0;
    qint64 m_firstFrameMs = -1;
    bool m_settled = false;
    int m_steady = 0;
    double m_lastEv = -1;
    QString m_ae; // "steady after 7 frames / 233 ms: exposure 33000 us, gain 4.00"
};
