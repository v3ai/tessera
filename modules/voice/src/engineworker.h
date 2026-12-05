// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QVector>
#include <QTimer>
#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "audiodevices.h"
#include "audioutil.h"
#include "enginephonemizer.h"
#include "engineendpoint.h"
#include "enginesherpa.h"

class AudioCapture;
class AudioPlayer;

// The real speech engine behind VoiceEngine. Lives in its own thread (VoiceEngine moves it
// there), owns the microphone, the sherpa-onnx recogniser, wake-phrase spotter and voice, and
// talks to the GUI thread only through queued slots and signals: inference never runs on the GUI
// thread. The mic is open only while the wake detector or a listen needs it.
//
// Not public API: the QML-facing class is VoiceEngine. Tests (tst_engine*) drive this class
// directly with synthetic audio (injectAudio) and without audio devices (setNullAudio).
class EngineWorker : public QObject
{
    Q_OBJECT
public:
    explicit EngineWorker(QObject *parent = nullptr);
    ~EngineWorker() override;

    // Which speech components the models directory offers (cheap: file checks only).
    struct Probe {
        bool library = false, asr = false, kws = false, tts = false, phonemizer = false;
        QString root;
        QString problem; // why the engine cannot be used ("" when it can)
    };
    static Probe probe(const QString &root);

    // Tests: no microphone and no loudspeaker; audio comes from injectAudio(), synthesised speech
    // from speechSynthesized(). Call before init().
    void setNullAudio(bool on) { m_nullAudio = on; }
    // Tests: no speech library or models at all (exercises the microphone handling alone).
    void setSkipModels(bool on) { m_skipModels = on; }
    // Tests: the microphone object to use (a fake that fails on demand). Call before init().
    using CaptureFactory = std::function<std::unique_ptr<AudioCapture>()>;
    void setCaptureFactory(CaptureFactory f) { m_captureFactory = std::move(f); }
    // Delays of the microphone reopen attempts after it was lost (the last one repeats).
    void setRetryDelays(const QList<int> &ms) { m_retryDelays = ms; }
    // Share of one core the wake detector used over the last minute of audio (0 until a minute
    // was processed; measured with the thread's CPU clock).
    double wakeCpuLoad() const { return m_kwsLoad.load(); }

public Q_SLOTS:
    void init(const QString &modelsRoot);
    void setWakeActive(bool on);
    // id: the request number VoiceEngine gave (results carry it, stale ones are dropped there).
    void startListening(bool fromWake, int id = 0);
    void stopListening();
    void cancel();
    void speak(const QString &text, int id = 0);
    void stopSpeaking();
    // 16 kHz mono float audio as if it came from the microphone.
    void injectAudio(const QVector<float> &samples);
    // The input to record from, chosen by VoiceEngine in the GUI thread (QMediaDevices does not
    // list devices reliably here). `problem` non-empty: there is none, and why. A different
    // input closes an open microphone and reopens at once; so does a first usable one after a
    // failure (no waiting for the retry delay).
    void setInputDevice(const AudioInput &input, const QString &problem);
    void shutdown();

Q_SIGNALS:
    void wakeDetected();
    void partial(const QString &text, int id);
    void finalReady(const QString &text, int id);
    void level(qreal level);
    void speakingFinished(int id);
    // The current operation failed (the engine goes back to idle).
    void failed(const QString &message, int id);
    // The speech library cannot be used at all (missing symbols, wrong version, no models).
    void unavailable(const QString &message);
    // The component is not usable but the rest is (e.g. no wake model): informational.
    void notice(const QString &message);
    // Tests: the complete synthesised speech (null audio mode only).
    void speechSynthesized(const QVector<float> &samples, int sampleRate);
    // The microphone opened (clears an earlier "no microphone" notice).
    void microphoneOpened();

private:
    enum class Mode { Idle, Listening, Speaking };

    bool loadKws();
    bool loadAsr();
    bool loadTts();
    void preload();
    void adoptPreloaded();
    void unloadAll();
    void resetKws();
    void updateCapture();
    void captureLost(const QString &msg);
    void scheduleCaptureRetry();
    void retireTtsJob();
    void onBlock(const float *s, int n);
    void kwsFeed(const float *s, int n);
    void asrFeed(const float *s, int n);
    void asrBegin(bool fromWake);
    void asrEnd(bool emitFinal);
    QString asrText();
    void failListen(const QString &msg);

    void ttsChunk(int job, const std::vector<float> &samples, int rate);
    void ttsDone(int job, const QString &error);
    void stopTtsJob();
    void endSpeaking(bool notify);

    QString m_root;
    bool m_nullAudio = false;
    bool m_skipModels = false;
    Mode m_mode = Mode::Idle;
    bool m_wakeActive = false;
    bool m_shutdown = false;

    std::unique_ptr<AudioCapture> m_capture;
    CaptureFactory m_captureFactory;
    AudioInput m_input;
    QString m_inputProblem;
    bool m_inputKnown = false;
    QTimer m_retryTimer;
    QList<int> m_retryDelays{1000, 2000, 5000, 30000};
    int m_retryStep = 0;
    int m_listenId = 0, m_speakId = 0;
    std::unique_ptr<AudioPlayer> m_player;
    AudioRing m_ring{16000 * 3}; // the last 3 s: what was said right after the wake phrase

    // sherpa objects
    const sherpart::Api *m_api = nullptr;
    const sherpart::Spotter *m_spotter = nullptr;
    const sherpart::Stream *m_kwsStream = nullptr;
    const sherpart::Recognizer *m_asr = nullptr;
    const sherpart::Stream *m_asrStream = nullptr;
    const sherpart::Tts *m_tts = nullptr;
    int m_ttsRate = 0;
    bool m_kwsFailed = false, m_asrFailed = false, m_ttsFailed = false;
    QString m_asrError;
    bool m_preloading = false;
    std::thread m_loadThread;
    std::mutex m_preloadMutex;
    const sherpart::Recognizer *m_preloadedAsr = nullptr;
    const sherpart::Tts *m_preloadedTts = nullptr;
    QString m_pendingSpeak; // a reply asked for before the voice finished loading
    std::vector<float> m_kwsPending; // < 80 ms waiting for a decode
    qint64 m_wakeIndex = 0;          // ring index where the wake phrase ended (recogniser starts here)
    qint64 m_kwsStreamStart = 0;     // ring index of the first sample of the spotter stream
    QElapsedTimer m_sinceWake;
    bool m_hadWake = false;

    // listen
    Endpointer m_endpointer;
    EnergyGate m_gate;
    LevelMeter m_meter;
    QString m_lastText;
    bool m_fromWake = false;
    double m_asrAudioSec = 0;
    double m_asrCpuStart = 0;
    QElapsedTimer m_levelTimer;

    // wake detector load statistics (logged once a minute)
    double m_kwsCpu = 0, m_kwsAudioSec = 0;
    std::atomic<double> m_kwsLoad{0};

    // speak
    int m_ttsJob = 0;
    std::shared_ptr<std::atomic_bool> m_ttsCancel;
    std::thread m_ttsThread;
    // Cancelled jobs whose threads may still be inside the voice: joined at shutdown, never
    // detached (the voice and this object must outlive them).
    struct RetiredJob {
        std::thread thread;
        std::shared_ptr<std::atomic_bool> cancel, done;
    };
    std::vector<RetiredJob> m_retired;
    std::shared_ptr<std::atomic_bool> m_ttsDone;
    std::shared_ptr<std::mutex> m_ttsMutex;
    std::vector<float> m_ttsCollected; // null audio mode
    bool m_ttsStarted = false;
    QElapsedTimer m_ttsTimer;
    enginephon::Espeak m_espeak;
};

// CPU seconds used so far by the calling thread.
double threadCpuSeconds();
