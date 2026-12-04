// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QVector>
#include <atomic>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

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
    // Share of one core the wake detector used over the last minute of audio (0 until a minute
    // was processed; measured with the thread's CPU clock).
    double wakeCpuLoad() const { return m_kwsLoad.load(); }

public Q_SLOTS:
    void init(const QString &modelsRoot);
    void setWakeActive(bool on);
    void startListening(bool fromWake);
    void stopListening();
    void cancel();
    void speak(const QString &text);
    void stopSpeaking();
    // 16 kHz mono float audio as if it came from the microphone.
    void injectAudio(const QVector<float> &samples);
    void shutdown();

Q_SIGNALS:
    void wakeDetected();
    void partial(const QString &text);
    void finalReady(const QString &text);
    void level(qreal level);
    void speakingFinished();
    // The current operation failed (the engine goes back to idle).
    void failed(const QString &message);
    // The component is not usable but the rest is (e.g. no wake model): informational.
    void notice(const QString &message);
    // Tests: the complete synthesised speech (null audio mode only).
    void speechSynthesized(const QVector<float> &samples, int sampleRate);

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
    Mode m_mode = Mode::Idle;
    bool m_wakeActive = false;
    bool m_shutdown = false;

    std::unique_ptr<AudioCapture> m_capture;
    std::unique_ptr<AudioPlayer> m_player;
    AudioRing m_ring{16000 * 10}; // the last 10 s: what was said right after the wake phrase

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
    std::shared_ptr<std::mutex> m_ttsMutex;
    std::vector<float> m_ttsCollected; // null audio mode
    bool m_ttsStarted = false;
    QElapsedTimer m_ttsTimer;
    enginephon::Espeak m_espeak;
};

// CPU seconds used so far by the calling thread.
double threadCpuSeconds();
