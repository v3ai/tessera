// SPDX-License-Identifier: GPL-3.0-or-later
#include "audioplayer.h"

#include <QAudioDevice>
#include <QAudioSink>
#include <QIODevice>
#include <QMediaDevices>

AudioPlayer::AudioPlayer(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(25);
    connect(&m_timer, &QTimer::timeout, this, &AudioPlayer::pump);
}

AudioPlayer::~AudioPlayer()
{
    stop();
}

bool AudioPlayer::begin(int sampleRate, QString *error)
{
    stop();
    const QAudioDevice dev = QMediaDevices::defaultAudioOutput();
    if (dev.isNull()) {
        if (error)
            *error = tr("No audio output was found.");
        return false;
    }
    QAudioFormat fmt;
    fmt.setSampleRate(sampleRate);
    fmt.setChannelCount(1);
    fmt.setSampleFormat(QAudioFormat::Int16);
    if (!dev.isFormatSupported(fmt))
        fmt = dev.preferredFormat();
    auto sink = std::make_unique<QAudioSink>(dev, fmt);
    sink->setBufferSize(fmt.bytesForDuration(300'000));
    QIODevice *io = sink->start();
    if (!io || sink->error() != QAudio::NoError) {
        if (error)
            *error = tr("The audio output could not be opened.");
        return false;
    }
    m_format = fmt;
    m_io = io;
    m_resampler = std::make_unique<Resampler>(sampleRate, fmt.sampleRate());
    m_pending.clear();
    m_ended = false;
    m_idleTicks = 0;
    m_sink = std::move(sink);
    m_timer.start();
    return true;
}

void AudioPlayer::append(const float *samples, int n)
{
    if (!m_sink || n <= 0)
        return;
    std::vector<float> converted;
    m_resampler->process(samples, n, converted);
    convertFromMonoFloat(converted.data(), int(converted.size()), m_format.sampleFormat(),
                         m_format.channelCount(), m_pending);
    pump();
}

void AudioPlayer::end()
{
    if (!m_sink)
        return;
    m_ended = true;
    m_idleTicks = 0;
    pump();
}

void AudioPlayer::stop()
{
    m_timer.stop();
    if (m_sink) {
        m_sink->stop();
        m_sink.reset();
    }
    m_io = nullptr;
    m_pending.clear();
    m_resampler.reset();
    m_ended = false;
}

void AudioPlayer::pump()
{
    if (!m_sink || !m_io)
        return;
    while (!m_pending.isEmpty()) {
        const qsizetype free = m_sink->bytesFree();
        if (free <= 0)
            break;
        const qint64 wrote = m_io->write(m_pending.constData(), qMin<qsizetype>(free, m_pending.size()));
        if (wrote <= 0)
            break;
        m_pending.remove(0, int(wrote));
    }
    if (m_sink->error() != QAudio::NoError && m_sink->error() != QAudio::UnderrunError) {
        stop();
        Q_EMIT failed(tr("The audio output stopped working."));
        return;
    }
    if (m_ended && m_pending.isEmpty()) {
        // Everything is handed to the device: done when its buffer has drained (it reports
        // idle, or has all its space free again).
        const bool drained = m_sink->state() == QAudio::IdleState
            || m_sink->bytesFree() >= m_sink->bufferSize();
        m_idleTicks = drained ? m_idleTicks + 1 : 0;
        if (m_idleTicks >= 2) {
            stop();
            Q_EMIT finished();
        }
    }
}
