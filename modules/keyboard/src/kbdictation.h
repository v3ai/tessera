// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// KbDictation - the keyboard's microphone button: speech to text into the focused field.
//
// It drives a speech engine found at run time (no build or import dependency): by default
// the object registered as "VoiceEngine" in the Registry (modules/voice registers its
// VoiceEngine there). Any QObject with the same shape works (tests use a QML stand-in):
//   properties  bool available, QString errorString, QString state
//   methods     startListening(QString source), stopListening(), cancel()
//   signals     partialResult(QString), finalResult(QString), errorOccurred(QString),
//               availableChanged(), stateChanged()
//
// toggle() starts listening, or stops it (the final result then arrives). The recognised
// text comes out through textReady(); KeyboardEngine commits it. Without an engine, or
// with one that is not available, toggle() only shows `hint` for a moment and asks for an
// error haptic: nothing is typed.
class KbDictation : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("owned by KeyboardEngine (engine.dictation)")
    // The speech engine. Unset (null) follows Registry "VoiceEngine"; setting it pins it.
    Q_PROPERTY(QObject *voice READ voice WRITE setVoice NOTIFY voiceChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool listening READ listening NOTIFY listeningChanged)
    // "listening" | "idle" | "unavailable"
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    // Short text for the strip: "Listening", the words heard so far, or why it cannot listen.
    Q_PROPERTY(QString hint READ hint NOTIFY hintChanged)
    // How long an "unavailable" / error hint stays (ms).
    Q_PROPERTY(int hintMs READ hintMs WRITE setHintMs NOTIFY hintMsChanged)

public:
    explicit KbDictation(QObject *parent = nullptr);

    QObject *voice() const { return m_voice; }
    void setVoice(QObject *voice);
    bool available() const;
    bool listening() const { return m_listening; }
    QString state() const;
    QString hint() const { return m_hint; }
    int hintMs() const { return m_hintMs; }
    void setHintMs(int ms);

    Q_INVOKABLE void toggle();
    // Stops listening without typing anything (keyboard hidden, field changed).
    Q_INVOKABLE void cancel();

    // Recognisers write ALL CAPS: lower-case it (with "I" kept) unless it already has case.
    static QString normalized(const QString &raw);

Q_SIGNALS:
    void voiceChanged();
    void availableChanged();
    void listeningChanged();
    void stateChanged();
    void hintChanged();
    void hintMsChanged();
    void textReady(const QString &text);
    // "selection" (start / stop) | "error" (cannot listen, recognition failed)
    void feedback(const QString &kind);

private Q_SLOTS:
    void onPartial(const QString &text);
    void onFinal(const QString &text);
    void onError(const QString &message);
    void onVoiceAvailableChanged();
    void onVoiceStateChanged();

private:
    void attach(QObject *voice);
    void followRegistry();
    void setListening(bool on);
    void setHint(const QString &hint, bool transient);
    static bool invoke(QObject *target, const char *method, const QString *arg = nullptr);

    QPointer<QObject> m_voice;
    bool m_pinned = false;
    bool m_listening = false;
    QString m_hint;
    int m_hintMs = 2500;
    QTimer m_hintTimer;
};
