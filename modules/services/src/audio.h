// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QProcess;
class QQmlEngine;
class QJSEngine;
class QTimer;

// Output volume. Real backend: PipeWire through wpctl (falls back to pactl).
// `backend` is "mock", "wpctl", "pactl" or "none". Hardware volume keys are wired here.
// The programs can be overridden with TESSERA_WPCTL / TESSERA_PACTL (tests).
// Registered in Registry as "Audio".
class Audio : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available READ available NOTIFY backendChanged) // a sound server tool exists (always true in mock)
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY volumeChanged) // 0..1
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(bool silentMode READ silentMode WRITE setSilentMode NOTIFY silentModeChanged) // ringer silenced (shell-level, FP4 has no switch)
    Q_PROPERTY(QString outputName MEMBER m_outputName NOTIFY outputNameChanged)
    Q_PROPERTY(qreal step MEMBER m_step NOTIFY stepChanged) // volume key step
    // [{id, name, active}] of the available outputs (sinks).
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY outputsChanged)

public:
    static Audio *instance();
    static Audio *create(QQmlEngine *, QJSEngine *);
    QString backend() const { return m_backend; }
    bool available() const { return m_backend != QLatin1String("none"); }
    qreal volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    bool silentMode() const { return m_silentMode; }
    QVariantList outputs() const { return m_outputs; }
    void setVolume(qreal v);
    void setMuted(bool m);
    void setSilentMode(bool s);

    // Raise by `step` (also called on the hardware key).
    Q_INVOKABLE void volumeUp();
    // Lower by `step` (also called on the hardware key).
    Q_INVOKABLE void volumeDown();
    // Make the output with this id (see `outputs`) the default.
    Q_INVOKABLE void setOutput(const QString &id);
    Q_INVOKABLE void refresh();

    // (Re)select the real backend; mock values are dropped. Used at startup
    // when not mocking, and by tests.
    void startReal();

    // Pure parsers (tested).
    static bool parseWpctlVolume(const QString &text, qreal *volume, bool *muted);
    static QVariantList parseWpctlSinks(const QString &status);
    // `pactl list short sinks` + the default sink name; id and name are the sink name.
    static QVariantList parsePactlSinks(const QString &shortList, const QString &defaultSink);
    // Whether a chunk of `pactl subscribe` output can change the output volume, mute or
    // the list of outputs (and so is worth a refresh).
    static bool subscribeEventMatters(const QString &events);

Q_SIGNALS:
    void backendChanged();
    void volumeChanged();
    void mutedChanged();
    void silentModeChanged();
    void outputNameChanged();
    void outputsChanged();
    void stepChanged();

private:
    explicit Audio(QObject *parent = nullptr);
    void runTool(const QStringList &args, const std::function<void(const QString &)> &done = {});
    void pushVolume();
    void applyState(qreal volume, bool muted);
    void applyOutputs(const QVariantList &o);
    void watchChanges(const QString &pactl);
    QString m_backend = QStringLiteral("mock");
    QString m_program;
    qreal m_volume;
    bool m_muted;
    bool m_silentMode;
    QString m_outputName;
    qreal m_step;
    QVariantList m_outputs;
    QTimer *m_pushTimer = nullptr;
    QTimer *m_refreshTimer = nullptr;
    QProcess *m_subscribe = nullptr;
    QTimer *m_subscribeRestart = nullptr;
    QString m_pactl;
    int m_subscribeFailures = 0;
    bool m_pushing = false;
};
