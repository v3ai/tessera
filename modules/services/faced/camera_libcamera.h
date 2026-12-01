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
class FrameBuffer;
class FrameBufferAllocator;
class Request;
class Stream;
} // namespace libcamera

struct CameraSettings {
    QString id;          // faced.conf [camera] id= (empty: Location front, else model imx576)
    int rotation = -1;   // faced.conf [camera] rotation= (-1: properties::Rotation, else 270)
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

    // Enumerates cameras (CameraManager started and stopped again).
    void probe();

private:
    void requestComplete(libcamera::Request *request);
    QImage toImage(const libcamera::FrameBuffer *buffer) const;

    CameraSettings m_settings;
    QString m_cameraId;
    QString m_model;
    int m_rotation = 270;
    QString m_format;
    QSize m_size;
    int m_stride = 0;
    std::unique_ptr<libcamera::CameraManager> m_manager;
    std::shared_ptr<libcamera::Camera> m_camera;
    std::unique_ptr<libcamera::FrameBufferAllocator> m_allocator;
    std::vector<std::unique_ptr<libcamera::Request>> m_requests;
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
};
