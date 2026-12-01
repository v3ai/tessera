// SPDX-License-Identifier: GPL-3.0-or-later
#include "audioservice.h"

#include "common.h"

#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <algorithm>

using namespace settingsapp;

namespace settingsapp {

qreal parseWpctlVolume(const QString &out)
{
    static const QRegularExpression re(QStringLiteral(R"(Volume:\s*([0-9]*\.?[0-9]+))"));
    const auto m = re.match(out);
    return m.hasMatch() ? m.captured(1).toDouble() : -1;
}

qreal parsePactlVolume(const QString &out)
{
    static const QRegularExpression re(QStringLiteral(R"((\d+)%)"));
    const auto m = re.match(out);
    return m.hasMatch() ? m.captured(1).toDouble() / 100.0 : -1;
}

} // namespace settingsapp

namespace {

class MockAudio : public AudioBackend
{
public:
    bool available() const override { return true; }
    qreal volume() const override { return m_v; }
    void setVolume(qreal v) override
    {
        m_v = std::clamp(v, 0.0, 1.0);
        Q_EMIT changed();
    }
    void refresh() override {}

private:
    qreal m_v = 0.7;
};

class SystemAudio : public AudioBackend
{
public:
    SystemAudio()
    {
        m_wpctl = !QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty();
        m_pactl = !QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty();
        refresh();
    }
    bool available() const override { return m_ok; }
    qreal volume() const override { return m_v; }
    void setVolume(qreal v) override
    {
        v = std::clamp(v, 0.0, 1.0);
        m_v = v;
        if (m_wpctl && !m_wpctlFailed)
            run(QStringLiteral("wpctl"), {QStringLiteral("set-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), QString::number(v, 'f', 2)}, false);
        else if (m_pactl)
            run(QStringLiteral("pactl"), {QStringLiteral("set-sink-volume"), QStringLiteral("@DEFAULT_SINK@"), QString::number(qRound(v * 100)) + QLatin1Char('%')}, false);
    }
    void refresh() override
    {
        if (m_busy)
            return;
        if (m_wpctl && !m_wpctlFailed)
            run(QStringLiteral("wpctl"), {QStringLiteral("get-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@")}, true);
        else if (m_pactl)
            run(QStringLiteral("pactl"), {QStringLiteral("get-sink-volume"), QStringLiteral("@DEFAULT_SINK@")}, true);
    }

private:
    void run(const QString &prog, const QStringList &args, bool read)
    {
        auto *p = new QProcess(this);
        if (read)
            m_busy = true;
        connect(p, &QProcess::finished, this, [this, p, prog, read](int code, QProcess::ExitStatus st) {
            p->deleteLater();
            if (read)
                m_busy = false;
            const bool ok = st == QProcess::NormalExit && code == 0;
            if (!ok) {
                // wpctl without a running PipeWire: try pactl (PulseAudio / pipewire-pulse) instead.
                if (prog == QLatin1String("wpctl") && m_pactl) {
                    m_wpctlFailed = true;
                    if (read)
                        refresh();
                }
                return;
            }
            if (!read)
                return;
            const QString out = QString::fromUtf8(p->readAllStandardOutput());
            const qreal v = prog == QLatin1String("wpctl") ? parseWpctlVolume(out) : parsePactlVolume(out);
            if (v < 0)
                return;
            const bool wasOk = m_ok;
            m_ok = true;
            const qreal nv = std::clamp(v, 0.0, 1.0);
            if (!wasOk || qAbs(nv - m_v) > 0.004) {
                m_v = nv;
                Q_EMIT changed();
            }
        });
        connect(p, &QProcess::errorOccurred, this, [this, p, read](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart) {
                if (read)
                    m_busy = false;
                p->deleteLater();
            }
        });
        p->start(prog, args);
    }

    bool m_wpctl = false, m_pactl = false, m_wpctlFailed = false;
    bool m_ok = false, m_busy = false;
    qreal m_v = 0.5;
};

} // namespace

namespace settingsapp {
std::unique_ptr<AudioBackend> makeMockAudioBackend() { return std::make_unique<MockAudio>(); }
std::unique_ptr<AudioBackend> makeSystemAudioBackend() { return std::make_unique<SystemAudio>(); }
} // namespace settingsapp

AudioService::AudioService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockAudioBackend() : makeSystemAudioBackend())
{
    init();
}

AudioService::AudioService(std::unique_ptr<AudioBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void AudioService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &AudioBackend::changed, this, [this] {
        if (!m_write.isActive())
            m_shown = -1;
        Q_EMIT changed();
    });
    m_write.setSingleShot(true);
    m_write.setInterval(60);
    connect(&m_write, &QTimer::timeout, this, [this] {
        if (m_shown >= 0) {
            const qreal v = m_shown;
            m_shown = -1;          // the backend now holds it; later external changes show through
            m_b->setVolume(v);
        }
    });
    m_poll.setInterval(2000);
    connect(&m_poll, &QTimer::timeout, this, [this] {
        if (!m_write.isActive())
            m_b->refresh();
    });
}

qreal AudioService::volume() const { return m_shown >= 0 ? m_shown : m_b->volume(); }

void AudioService::setVolume(qreal v)
{
    v = std::clamp(v, 0.0, 1.0);
    m_shown = v;
    Q_EMIT changed();
    if (!m_write.isActive())
        m_write.start();
}

void AudioService::setWatching(bool on)
{
    if (on == m_poll.isActive())
        return;
    if (on) {
        m_b->refresh();
        m_poll.start();
    } else {
        m_poll.stop();
    }
    Q_EMIT watchingChanged();
}
