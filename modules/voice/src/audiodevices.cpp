// SPDX-License-Identifier: GPL-3.0-or-later
#include "audiodevices.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QMediaDevices>
#include <unistd.h>

Q_DECLARE_LOGGING_CATEGORY(lcVoiceAudio)

AudioInput AudioInput::fromDevice(const QAudioDevice &d, bool isDefault)
{
    AudioInput in;
    in.id = d.id();
    in.description = d.description();
    in.isDefault = isDefault;
    in.device = d;
    return in;
}

namespace AudioDevices {

bool looksLikeMonitor(const AudioInput &in)
{
    return in.id.toLower().contains("monitor") || in.description.contains(QLatin1String("monitor"), Qt::CaseInsensitive);
}

bool looksLikeMicrophone(const AudioInput &in)
{
    if (looksLikeMonitor(in))
        return false;
    const QString text = QString::fromLatin1(in.id) + QLatin1Char(' ') + in.description;
    for (const char *w : {"mic", "headset", "capture", "internal", "handset", "voice"})
        if (text.contains(QLatin1String(w), Qt::CaseInsensitive))
            return true;
    return false;
}

InputChoice chooseInput(const QList<AudioInput> &inputs, const AudioInput &def, const QString &systemProblem)
{
    InputChoice c;
    if (!def.isNull() && !looksLikeMonitor(def)) {
        c.input = def;
        c.how = QStringLiteral("default");
        return c;
    }
    for (const AudioInput &in : inputs)
        if (looksLikeMicrophone(in)) {
            c.input = in;
            c.how = QStringLiteral("microphone");
            return c;
        }
    for (const AudioInput &in : inputs)
        if (!looksLikeMonitor(in)) {
            c.input = in;
            c.how = QStringLiteral("first");
            return c;
        }
    if (!inputs.isEmpty()) {
        c.input = inputs.first();
        c.how = QStringLiteral("first");
        return c;
    }
    if (!def.isNull()) { // only a monitor, and nothing else
        c.input = def;
        c.how = QStringLiteral("default");
        return c;
    }
    c.problem = !systemProblem.isEmpty()
        ? systemProblem
        : QObject::tr("The audio system has no microphone: no input device is listed.");
    return c;
}

static bool hasSocket(const QString &dir)
{
    return !dir.isEmpty()
        && (QFileInfo::exists(dir + QLatin1String("/pipewire-0")) || QFileInfo::exists(dir + QLatin1String("/pulse/native")));
}

QString audioSystemProblem()
{
    // A remote or explicitly configured server: not ours to judge.
    if (!qEnvironmentVariableIsEmpty("PULSE_SERVER") || !qEnvironmentVariableIsEmpty("PIPEWIRE_REMOTE"))
        return {};
    const QString dir = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (hasSocket(dir))
        return {};
    // The session may run with a private runtime dir (no /run/user/<uid> at login) while the
    // audio server runs in the real one: point the client libraries there.
    const QString real = QStringLiteral("/run/user/%1").arg(getuid());
    if (real != dir && hasSocket(real)) {
        qCWarning(lcVoiceAudio) << "no audio socket in XDG_RUNTIME_DIR" << dir << "but one in" << real << "- using it";
        if (QFileInfo::exists(real + QLatin1String("/pulse/native")))
            qputenv("PULSE_SERVER", ("unix:" + real + QLatin1String("/pulse/native")).toLocal8Bit());
        if (QFileInfo::exists(real + QLatin1String("/pipewire-0")))
            qputenv("PIPEWIRE_RUNTIME_DIR", real.toLocal8Bit());
        return {};
    }
    if (dir.isEmpty())
        return QObject::tr("The audio system is not reachable: XDG_RUNTIME_DIR is not set.");
    return QObject::tr("The audio system is not reachable: no PipeWire or PulseAudio socket in %1.").arg(dir);
}

QString environmentSummary()
{
    const QString dir = qEnvironmentVariable("XDG_RUNTIME_DIR");
    return QStringLiteral("XDG_RUNTIME_DIR=%1 pipewire-0=%2 pulse/native=%3 PULSE_SERVER=%4 PIPEWIRE_REMOTE=%5 "
                          "QT_AUDIO_BACKEND=%6 QT_MEDIA_BACKEND=%7")
        .arg(dir.isEmpty() ? QStringLiteral("(unset)") : dir)
        .arg(QFileInfo::exists(dir + QLatin1String("/pipewire-0")))
        .arg(QFileInfo::exists(dir + QLatin1String("/pulse/native")))
        .arg(qEnvironmentVariable("PULSE_SERVER", QStringLiteral("(unset)")),
             qEnvironmentVariable("PIPEWIRE_REMOTE", QStringLiteral("(unset)")),
             qEnvironmentVariable("QT_AUDIO_BACKEND", QStringLiteral("(default)")),
             qEnvironmentVariable("QT_MEDIA_BACKEND", QStringLiteral("(default)")));
}

void logInputs(const QList<AudioInput> &inputs, const AudioInput &def, const InputChoice &choice)
{
    qCInfo(lcVoiceAudio).noquote() << "audio inputs:" << inputs.size()
                                   << "default:" << (def.isNull() ? QStringLiteral("(none)") : QString::fromLatin1(def.id));
    for (const AudioInput &in : inputs) {
        QString fmt = QStringLiteral("-");
        if (!in.device.isNull()) {
            const QAudioFormat f = in.device.preferredFormat();
            fmt = QStringLiteral("%1 Hz %2 ch fmt %3").arg(f.sampleRate()).arg(f.channelCount()).arg(int(f.sampleFormat()));
        }
        qCInfo(lcVoiceAudio).noquote() << "  input id=" << in.id << "description=" << in.description
                                       << "isDefault=" << in.isDefault << "preferred=" << fmt;
    }
    if (choice.problem.isEmpty())
        qCInfo(lcVoiceAudio).noquote() << "audio input chosen:" << choice.input.id << "(" << choice.how << ")";
    else
        qCWarning(lcVoiceAudio).noquote() << "no audio input:" << choice.problem << "|" << environmentSummary();
}

} // namespace AudioDevices

QtAudioDeviceProvider::QtAudioDeviceProvider(QObject *parent)
    : AudioDeviceProvider(parent)
{
    // Created in the GUI thread and kept: the platform's device monitor follows the thread
    // that first asks, and audioInputsChanged is only delivered to an object living there.
    auto *md = new QMediaDevices(this);
    connect(md, &QMediaDevices::audioInputsChanged, this, &AudioDeviceProvider::changed);
}

QList<AudioInput> QtAudioDeviceProvider::inputs() const
{
    const QAudioDevice def = QMediaDevices::defaultAudioInput();
    QList<AudioInput> out;
    for (const QAudioDevice &d : QMediaDevices::audioInputs())
        out << AudioInput::fromDevice(d, d.isDefault() || (!def.isNull() && d.id() == def.id()));
    return out;
}

AudioInput QtAudioDeviceProvider::defaultInput() const
{
    const QAudioDevice def = QMediaDevices::defaultAudioInput();
    return def.isNull() ? AudioInput() : AudioInput::fromDevice(def, true);
}
