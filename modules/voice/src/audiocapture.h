// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAudioFormat>
#include <QObject>
#include <functional>
#include <memory>
#include <vector>

#include "audiodevices.h"
#include "audioutil.h"

class QAudioSource;
class QIODevice;

// Microphone capture as 16 kHz mono float blocks (Qt Multimedia QAudioSource: PipeWire through
// the GStreamer/PulseAudio backend). Opens the input the engine chose (see audiodevices.h), asks for 16 kHz mono 16 bit and
// converts (downmix, resample) when the device only offers something else. Lives in the engine's
// worker thread; the device is released as soon as close() is called, so nothing records while
// no wake detector or listen needs it.
class AudioCapture : public QObject
{
    Q_OBJECT
public:
    static constexpr int kRate = 16000;
    using BlockFn = std::function<void(const float *samples, int n)>;

    explicit AudioCapture(QObject *parent = nullptr);
    ~AudioCapture() override;

    // `block` is called from readyRead (about every 40 ms).
    void setBlockHandler(BlockFn fn) { m_block = std::move(fn); }
    // Virtual so tests can swap in a fake that fails.
    virtual bool open(const AudioInput &input, QString *error);
    virtual void close();
    virtual bool isOpen() const { return m_source != nullptr; }
    QAudioFormat format() const { return m_format; }

Q_SIGNALS:
    // The device failed while open (unplugged, server gone). Always delivered queued, after the
    // device's own signal has returned: the receiver may close() this object.
    void failed(const QString &message);

private:
    void onReadyRead();

    std::unique_ptr<QAudioSource> m_source;
    QIODevice *m_io = nullptr;
    QAudioFormat m_format;
    std::unique_ptr<Resampler> m_resampler;
    std::vector<float> m_mono, m_out;
    BlockFn m_block;
};
