// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAudioFormat>
#include <QByteArray>
#include <QObject>
#include <QTimer>
#include <memory>
#include <vector>

#include "audioutil.h"

class QAudioSink;
class QIODevice;

// Plays mono float audio (the TTS voice, 16-24 kHz) on the default output in push mode. Chunks
// can arrive while the voice is still being generated; finished() fires once end() was called and
// everything queued has been played. Lives in the engine's worker thread.
class AudioPlayer : public QObject
{
    Q_OBJECT
public:
    explicit AudioPlayer(QObject *parent = nullptr);
    ~AudioPlayer() override;

    // Starts a clip of the given sample rate (opens the output).
    bool begin(int sampleRate, QString *error);
    void append(const float *samples, int n);
    // No more chunks: finished() follows when the queue is played out.
    void end();
    // Drops what is queued and closes the output; no finished().
    void stop();
    bool active() const { return m_sink != nullptr; }

Q_SIGNALS:
    void finished();
    void failed(const QString &message);

private:
    void pump();

    std::unique_ptr<QAudioSink> m_sink;
    QIODevice *m_io = nullptr;
    QAudioFormat m_format;
    std::unique_ptr<Resampler> m_resampler;
    QByteArray m_pending;
    QTimer m_timer;
    bool m_ended = false;
    int m_idleTicks = 0;
};
