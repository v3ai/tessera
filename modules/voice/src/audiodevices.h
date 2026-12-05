// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAudioDevice>
#include <QByteArray>
#include <QList>
#include <QObject>
#include <QString>

// One audio input as the engine sees it. `device` is what QAudioSource opens; the other fields
// are plain values so tests can describe inputs without a real audio system (a null `device`).
struct AudioInput {
    QByteArray id;
    QString description;
    bool isDefault = false;
    QAudioDevice device;

    bool isNull() const { return id.isEmpty() && device.isNull(); }
    static AudioInput fromDevice(const QAudioDevice &d, bool isDefault);
};

// What to open, or why nothing can be opened (`problem` is a user-facing, precise sentence).
struct InputChoice {
    AudioInput input;
    QString problem;
    QString how; // "default", "microphone", "first" (log only)
};

namespace AudioDevices {
// A monitor "input" is what a speaker plays (PulseAudio/PipeWire "*.monitor"), never a microphone.
bool looksLikeMonitor(const AudioInput &in);
bool looksLikeMicrophone(const AudioInput &in);
// The default input if it is a real input; else the first non-monitor input that looks like a
// microphone; else the first non-monitor input; else the first input. `systemProblem` (from
// audioSystemProblem()) is only used to word the error when the list is empty.
InputChoice chooseInput(const QList<AudioInput> &inputs, const AudioInput &defaultInput, const QString &systemProblem);
// Non-empty when the audio server's socket cannot be found ("" when it can, or when the
// session talks to a remote server). May point PULSE_SERVER at /run/user/<uid> when the
// session's XDG_RUNTIME_DIR does not hold the sockets but that directory does.
QString audioSystemProblem();
// Environment summary for the log (runtime dir, sockets, backend variables).
QString environmentSummary();
// One line per input at Info level (tessera.voice.audio).
void logInputs(const QList<AudioInput> &inputs, const AudioInput &defaultInput, const InputChoice &choice);
} // namespace AudioDevices

// Where the engine learns about inputs. Lives in the GUI thread (QMediaDevices is not documented
// as usable from other threads, and in practice its list stays empty there); tests replace it.
class AudioDeviceProvider : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual QList<AudioInput> inputs() const = 0;
    virtual AudioInput defaultInput() const = 0;
    // "" or why the audio server cannot be reached (checked when no input is listed).
    virtual QString systemProblem() const { return AudioDevices::audioSystemProblem(); }
Q_SIGNALS:
    // The list of inputs or the default changed.
    void changed();
};

// QMediaDevices: audioInputs(), defaultAudioInput(), audioInputsChanged().
class QtAudioDeviceProvider : public AudioDeviceProvider
{
    Q_OBJECT
public:
    explicit QtAudioDeviceProvider(QObject *parent = nullptr);
    QList<AudioInput> inputs() const override;
    AudioInput defaultInput() const override;
};
