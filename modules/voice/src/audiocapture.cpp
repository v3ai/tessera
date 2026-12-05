// SPDX-License-Identifier: GPL-3.0-or-later
#include "audiocapture.h"

#include <QAudioDevice>
#include <QAudioSource>
#include <QIODevice>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcVoiceAudio, "tessera.voice.audio", QtInfoMsg)

AudioCapture::AudioCapture(QObject *parent)
    : QObject(parent)
{
}

AudioCapture::~AudioCapture()
{
    close();
}

bool AudioCapture::open(const AudioInput &input, QString *error)
{
    if (m_source)
        return true;
    const QAudioDevice dev = input.device;
    if (dev.isNull()) {
        if (error)
            *error = tr("No microphone device is available.");
        return false;
    }
    QAudioFormat fmt;
    fmt.setSampleRate(kRate);
    fmt.setChannelCount(1);
    fmt.setSampleFormat(QAudioFormat::Int16);
    if (!dev.isFormatSupported(fmt))
        fmt = dev.preferredFormat();
    if (fmt.sampleFormat() == QAudioFormat::Unknown) {
        if (error)
            *error = tr("The microphone \"%1\" offers no usable audio format.").arg(dev.description());
        return false;
    }
    auto source = std::make_unique<QAudioSource>(dev, fmt);
    // About 40 ms per read: a level update every 40 ms, small enough for a lively glow, big
    // enough that the thread sleeps between blocks.
    source->setBufferSize(fmt.bytesForDuration(80'000));
    QIODevice *io = source->start();
    if (!io || source->error() != QAudio::NoError) {
        const QAudio::Error e = source->error();
        qCWarning(lcVoiceAudio) << "cannot open" << dev.id() << "error" << e;
        if (error) {
            const QString why = e == QAudio::OpenError   ? tr("the device refused to open")
                : e == QAudio::IOError                  ? tr("input/output error")
                : e == QAudio::UnderrunError            ? tr("underrun")
                : e == QAudio::FatalError               ? tr("the audio system failed")
                                                        : tr("no data");
            *error = tr("The microphone \"%1\" could not be opened (%2).").arg(dev.description(), why);
        }
        return false;
    }
    m_format = fmt;
    m_io = io;
    m_resampler = std::make_unique<Resampler>(fmt.sampleRate(), kRate);
    connect(io, &QIODevice::readyRead, this, &AudioCapture::onReadyRead);
    connect(source.get(), &QAudioSource::stateChanged, this, [this](QAudio::State s) {
        if (s == QAudio::StoppedState && m_source && m_source->error() != QAudio::NoError) {
            qCWarning(lcVoiceAudio) << "capture stopped with error" << m_source->error();
            QMetaObject::invokeMethod(this, [this] { Q_EMIT failed(tr("The microphone stopped working.")); },
                                      Qt::QueuedConnection);
        }
    });
    m_source = std::move(source);
    qCInfo(lcVoiceAudio) << "capture open" << fmt.sampleRate() << "Hz" << fmt.channelCount() << "ch"
                         << fmt.sampleFormat();
    return true;
}

void AudioCapture::close()
{
    if (!m_source)
        return;
    m_source->disconnect(this);
    if (m_io)
        m_io->disconnect(this);
    m_source->stop();
    // Not deleted here: close() may run inside one of the source's own signals.
    m_source.release()->deleteLater();
    m_io = nullptr;
    m_resampler.reset();
}

void AudioCapture::onReadyRead()
{
    if (!m_io || !m_source)
        return;
    const QByteArray data = m_io->readAll();
    if (data.isEmpty())
        return;
    m_mono.clear();
    m_out.clear();
    convertToMonoFloat(data.constData(), int(data.size()), m_format.sampleFormat(), m_format.channelCount(), m_mono);
    m_resampler->process(m_mono.data(), int(m_mono.size()), m_out);
    if (!m_out.empty() && m_block)
        m_block(m_out.data(), int(m_out.size()));
}
