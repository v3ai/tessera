// VoiceEngine — the speech side of Vera (the voice assistant): microphone, "Hey Vera" wake
// phrase, speech to text, text to speech. Everything runs on the phone; nothing is sent anywhere.
//
// The assistant layer (qml/: overlay, intents, actions) only talks to this API. Backends:
//   "mock"  TESSERA_MOCK / tests: no audio; mockUtterance() / mockWakeWord() drive it.
//   "none"  no speech models or no microphone: available = false, errorString says why.
//   others  real engines (see README.md "Engine").
//
// Flow: startListening() -> state "listening", partialResult()* as words arrive, then one
// finalResult(text) (empty when nothing was said) and state "idle". The assistant decides what to
// do and may call speak(text) -> state "speaking" -> speakingFinished() -> "idle".
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QThread;
class EngineWorker;
class AudioDeviceProvider;

class VoiceEngine : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    // "idle" | "listening" | "speaking" | "error"
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString partialText READ partialText NOTIFY partialTextChanged)
    Q_PROPERTY(QString finalText READ finalText NOTIFY finalTextChanged)
    // Microphone level 0..1 while listening (drives the overlay's glow), 0 otherwise.
    Q_PROPERTY(qreal level READ level NOTIFY levelChanged)
    // Set by the shell from LiveSettings (voice.wakeWord, screen on): run the "Hey Vera" detector.
    Q_PROPERTY(bool wakeWordEnabled READ wakeWordEnabled WRITE setWakeWordEnabled NOTIFY wakeWordEnabledChanged)
    // The detector is running right now (enabled, available, not listening/speaking).
    Q_PROPERTY(bool wakeWordActive READ wakeWordActive NOTIFY wakeWordActiveChanged)
    // The models offer the "Hey Vera" detector (read only). False: only the power button starts
    // the assistant; Settings should show the wake phrase as unavailable.
    Q_PROPERTY(bool wakeWordAvailable READ wakeWordAvailable NOTIFY wakeWordAvailableChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)

public:
    explicit VoiceEngine(QObject *parent = nullptr);
    ~VoiceEngine() override;
    static VoiceEngine *instance();
    static VoiceEngine *create(QQmlEngine *, QJSEngine *);

    QString backend() const { return m_backend; }
    bool available() const { return m_available; }
    QString state() const { return m_state; }
    QString partialText() const { return m_partial; }
    QString finalText() const { return m_final; }
    qreal level() const { return m_level; }
    bool wakeWordEnabled() const { return m_wakeWordEnabled; }
    void setWakeWordEnabled(bool on);
    bool wakeWordActive() const;
    bool wakeWordAvailable() const { return m_wakeSupported; }
    QString errorString() const { return m_error; }

    // source: "button" (power key), "wake" (Hey Vera), "tap" (overlay mic). No-op while listening.
    Q_INVOKABLE void startListening(const QString &source);
    // Ends the utterance now: finalResult() with what was heard so far.
    Q_INVOKABLE void stopListening();
    // Drops listening or speaking without results.
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void speak(const QString &text);
    Q_INVOKABLE void stopSpeaking();

    // Mock backend (tests, TESSERA_MOCK): the next or current listen hears `text` (word by word).
    Q_INVOKABLE void mockUtterance(const QString &text);
    // Mock backend only (no-op elsewhere): the engine becomes (un)available with this errorString,
    // e.g. to test the assistant without a speech engine. Cancels a running listen or speech.
    Q_INVOKABLE void mockSetAvailable(bool available, const QString &error = QString());
    // Mock backend: as if "Hey Vera" was heard (only while wakeWordActive).
    Q_INVOKABLE void mockWakeWord();
    // Number of speak() calls and the last text (tests).
    Q_INVOKABLE int spokenCount() const { return m_spokenCount; }
    Q_INVOKABLE QString lastSpoken() const { return m_lastSpoken; }

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void stateChanged();
    void partialTextChanged();
    void finalTextChanged();
    void levelChanged();
    void wakeWordEnabledChanged();
    void wakeWordActiveChanged();
    void wakeWordAvailableChanged();
    void errorStringChanged();

    void wakeWordDetected();
    void partialResult(const QString &text);
    void finalResult(const QString &text);
    void speakingFinished();
    void errorOccurred(const QString &message);

private:
    void setState(const QString &s);
    void setPartial(const QString &t);
    void setLevel(qreal l);
    void mockStep();
    void finishListening();

    // Real engine (sherpa-onnx; see README.md "Engine"): everything heavy runs in m_worker's thread.
    void startRealEngine(const QString &modelsRoot);
public:
    // Tests only: drive the engine with this worker (no thread: its signals are delivered directly).
    void attachWorkerForTest(EngineWorker *worker);
    // Replace the device provider (tests: simulated inputs; it must live in this thread). Pushes
    // the current choice to the worker.
    void setDeviceProvider(AudioDeviceProvider *provider);

private:
    void connectWorker();
    void pushInputDevice();
    void syncWorkerWake();
    void fail(const QString &message);
    void shutdownWorker();

    QString m_backend = QStringLiteral("mock");
    bool m_available = true;
    QString m_state = QStringLiteral("idle");
    QString m_partial;
    QString m_final;
    qreal m_level = 0;
    bool m_wakeWordEnabled = false;
    QString m_error;
    int m_spokenCount = 0;
    QString m_lastSpoken;

    // mock
    QStringList m_mockWords;
    int m_mockIndex = 0;
    QTimer m_mockTimer;
    QTimer m_speakTimer;

    // real engine
    EngineWorker *m_worker = nullptr;
    QThread *m_thread = nullptr;
    bool m_wakeSupported = true; // the models offer a wake phrase detector
    bool m_lastWakeSync = false;
    AudioDeviceProvider *m_devices = nullptr;
    bool m_micError = false; // m_error is a microphone notice (cleared when the microphone opens)
    int m_nextRequest = 0, m_listenId = 0, m_speakId = 0; // stale results of cancelled requests are dropped
};
