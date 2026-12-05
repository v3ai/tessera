// SPDX-License-Identifier: GPL-3.0-or-later
#include "engineworker.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QMetaObject>
#include <QPointer>
#include <QRegularExpression>
#include <QThread>
#include <algorithm>
#include <cstring>
#include <ctime>
#include <mutex>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "audiocapture.h"
#include "audioplayer.h"

// Warnings only by default: the journal must never get what was said or what the voice says. Even
// with info/debug on, only sizes and timings are logged, never recognised or spoken text.
Q_LOGGING_CATEGORY(lcVoice, "tessera.voice", QtWarningMsg)

using namespace sherpart;

namespace {

constexpr int kRate = 16000;
constexpr double kKwsBlockSec = 0.08;   // the spotter is decoded in blocks of this length
constexpr double kStatsEverySec = 60.0; // wake detector load line in the log
// Added to the spotter's end-of-phrase time. The last token is stamped when the spotter decided,
// which can be after the next word began, so the recogniser starts a little earlier and the
// tail of "vera" it may then hear is dropped by stripWakeResidue().
constexpr float kWakeMarginSec = -0.3f;
constexpr float kTailPaddingSec = 0.66f; // zeros appended so the recogniser flushes its last words

// The recogniser may hear the end of the wake phrase ("a", "vera", "hey vera"): not part of the
// command. Dropped from the front (at most two words, and never the whole text).
QString stripWakeResidue(const QString &text)
{
    static const QStringList residue = {QStringLiteral("hey"), QStringLiteral("hay"), QStringLiteral("hi"),
                                        QStringLiteral("a"),   QStringLiteral("era"), QStringLiteral("vera"),
                                        QStringLiteral("vira"), QStringLiteral("ver")};
    QStringList w = text.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (int i = 0; i < 2 && w.size() > 1 && residue.contains(w.first()); ++i)
        w.removeFirst();
    return w.join(QLatin1Char(' '));
}

QString cleanText(const char *raw)
{
    QString t = QString::fromUtf8(raw ? raw : "").toLower().simplified();
    return t;
}

} // namespace

double threadCpuSeconds()
{
    timespec ts;
    if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts) != 0)
        return 0;
    return double(ts.tv_sec) + double(ts.tv_nsec) * 1e-9;
}

EngineWorker::EngineWorker(QObject *parent)
    : QObject(parent)
    , m_ttsMutex(std::make_shared<std::mutex>())
{
    m_retryTimer.setSingleShot(true);
    connect(&m_retryTimer, &QTimer::timeout, this, [this] { updateCapture(); });
}

EngineWorker::~EngineWorker()
{
    stopTtsJob();
    retireTtsJob();
    for (RetiredJob &j : m_retired) {
        j.cancel->store(true);
        if (j.thread.joinable())
            j.thread.join();
    }
    m_retired.clear();
    if (m_loadThread.joinable())
        m_loadThread.join();
    if (m_api) {
        if (m_preloadedAsr)
            m_api->destroyRecognizer(m_preloadedAsr);
        if (m_preloadedTts)
            m_api->destroyTts(m_preloadedTts);
    }
    unloadAll();
}

EngineWorker::Probe EngineWorker::probe(const QString &root)
{
    Probe p;
    p.root = root;
    p.library = libraryPresent();
    p.asr = findAsr(root).ok;
    p.kws = findKws(root).ok;
    p.tts = findTts(root).ok;
    p.phonemizer = enginephon::Espeak::libraryPresent();
    if (!p.library)
        p.problem = QObject::tr("The speech library (sherpa-onnx) is not installed.");
    else if (!p.asr)
        p.problem = QObject::tr("The speech recognition model is not installed (%1).").arg(root);
    return p;
}

void EngineWorker::init(const QString &modelsRoot)
{
    m_root = modelsRoot;
    if (m_skipModels)
        return;
    // The library and its version are checked now, not at the first listen: a library that is
    // there but cannot be used must show as "unavailable" before anyone relies on the assistant.
    QString err;
    if (!api(&err)) {
        Q_EMIT unavailable(err);
        return;
    }
    if (findTts(m_root).ok && enginephon::Espeak::libraryPresent()) {
        // The voice's phonemizer; the job thread only uses it afterwards.
        if (!m_espeak.init(qEnvironmentVariable("TESSERA_ESPEAK_DATA"), QStringLiteral("en-us"), &err)) {
            m_ttsFailed = true;
            Q_EMIT notice(err);
        }
    }
    // Nice +5: the engine must never compete with the compositor for a core. Threads created
    // later (onnxruntime's pool) inherit it.
    if (!m_nullAudio)
        setpriority(PRIO_PROCESS, id_t(syscall(SYS_gettid)), 5);
    m_levelTimer.start();
}

// ---------------------------------------------------------------------------------- model load

bool EngineWorker::loadKws()
{
    if (m_skipModels)
        return true;
    if (m_spotter)
        return true;
    if (m_kwsFailed)
        return false;
    QString err;
    m_api = api(&err);
    const ModelFiles f = findKws(m_root);
    if (!m_api || !f.ok) {
        m_kwsFailed = true;
        Q_EMIT notice(m_api ? tr("The wake phrase model is not installed.") : err);
        return false;
    }
    const QByteArray enc = f.encoder.toUtf8(), dec = f.decoder.toUtf8(), joi = f.joiner.toUtf8(),
                     tok = f.tokens.toUtf8(), kw = f.keywords.toUtf8();
    KeywordSpotterConfig cfg;
    std::memset(&cfg, 0, sizeof cfg);
    cfg.feat.sampleRate = kRate;
    cfg.feat.featureDim = 80;
    cfg.model.transducer = {enc.constData(), dec.constData(), joi.constData()};
    cfg.model.tokens = tok.constData();
    cfg.model.numThreads = 1;
    cfg.model.provider = "cpu";
    cfg.maxActivePaths = 4;
    cfg.numTrailingBlanks = 1;
    cfg.keywordsScore = qEnvironmentVariable("TESSERA_VOICE_KWS_SCORE", QStringLiteral("2.5")).toFloat();
    cfg.keywordsThreshold = qEnvironmentVariable("TESSERA_VOICE_KWS_THRESHOLD", QStringLiteral("0.15")).toFloat();
    const QByteArray kwFile = kw;
    cfg.keywordsFile = kwFile.constData();
    QElapsedTimer t;
    t.start();
    m_spotter = m_api->createSpotter(&cfg);
    if (!m_spotter) {
        m_kwsFailed = true;
        Q_EMIT notice(tr("The wake phrase model could not be loaded."));
        return false;
    }
    m_kwsStream = m_api->createKwsStream(m_spotter);
    qCInfo(lcVoice) << "wake model loaded in" << t.elapsed() << "ms";
    return m_kwsStream != nullptr;
}

namespace {

const Recognizer *makeRecognizer(const Api *a, const ModelFiles &f)
{
    const QByteArray enc = f.encoder.toUtf8(), dec = f.decoder.toUtf8(), joi = f.joiner.toUtf8(),
                     tok = f.tokens.toUtf8();
    OnlineRecognizerConfig cfg;
    std::memset(&cfg, 0, sizeof cfg);
    cfg.feat.sampleRate = kRate;
    cfg.feat.featureDim = 80;
    cfg.model.transducer = {enc.constData(), dec.constData(), joi.constData()};
    cfg.model.tokens = tok.constData();
    cfg.model.numThreads = 2;
    cfg.model.provider = "cpu";
    cfg.decodingMethod = "greedy_search";
    cfg.maxActivePaths = 4;
    cfg.enableEndpoint = 0; // the Endpointer decides (energy + text), see engineendpoint.h
    QElapsedTimer t;
    t.start();
    const Recognizer *r = a->createRecognizer(&cfg);
    qCInfo(lcVoice) << "speech recognition model" << (r ? "loaded in" : "FAILED after") << t.elapsed() << "ms";
    return r;
}

const Tts *makeTts(const Api *a, const ModelFiles &f)
{
    const QByteArray model = f.model.toUtf8(), tok = f.tokens.toUtf8();
    OfflineTtsConfig cfg;
    std::memset(&cfg, 0, sizeof cfg);
    cfg.model.vits.model = model.constData();
    cfg.model.vits.tokens = tok.constData();
    cfg.model.vits.noiseScale = qEnvironmentVariable("TESSERA_VOICE_TTS_NOISE", QStringLiteral("0.667")).toFloat();
    cfg.model.vits.noiseScaleW = qEnvironmentVariable("TESSERA_VOICE_TTS_NOISEW", QStringLiteral("0.8")).toFloat();
    cfg.model.vits.lengthScale = 1.0f;
    cfg.model.numThreads = 2;
    cfg.model.provider = "cpu";
    cfg.maxNumSentences = 1; // callback after every sentence: playback starts early
    QElapsedTimer t;
    t.start();
    const Tts *tts = a->createTts(&cfg);
    qCInfo(lcVoice) << "voice model" << (tts ? "loaded in" : "FAILED after") << t.elapsed() << "ms";
    return tts;
}

} // namespace

// Loads the recogniser and the voice on a helper thread (they take a second or more on the
// phone) so the first listen or reply does not wait for them; the worker thread keeps serving
// the microphone meanwhile.
void EngineWorker::preload()
{
    if (m_preloading || m_shutdown)
        return;
    const bool needAsr = !m_asr && !m_asrFailed, needTts = !m_tts && !m_ttsFailed;
    if (!needAsr && !needTts)
        return;
    QString err;
    m_api = api(&err);
    if (!m_api)
        return; // the sync loaders report it when something is asked for
    m_preloading = true;
    const Api *a = m_api;
    const ModelFiles asrFiles = findAsr(m_root), ttsFiles = findTts(m_root);
    QPointer<EngineWorker> self(this);
    m_loadThread = std::thread([=, this]() {
        const Recognizer *r = needAsr && asrFiles.ok ? makeRecognizer(a, asrFiles) : nullptr;
        const Tts *t = needTts && ttsFiles.ok ? makeTts(a, ttsFiles) : nullptr;
        {
            std::lock_guard<std::mutex> lock(m_preloadMutex);
            m_preloadedAsr = r;
            m_preloadedTts = t;
        }
        if (self)
            QMetaObject::invokeMethod(self.data(), [self] { if (self) self->adoptPreloaded(); }, Qt::QueuedConnection);
    });
}

void EngineWorker::adoptPreloaded()
{
    if (m_loadThread.joinable())
        m_loadThread.join();
    if (!m_preloading)
        return;
    m_preloading = false;
    {
        std::lock_guard<std::mutex> lock(m_preloadMutex);
        if (m_preloadedAsr) {
            m_asr = m_preloadedAsr;
            m_preloadedAsr = nullptr;
        }
        if (m_preloadedTts) {
            m_tts = m_preloadedTts;
            m_preloadedTts = nullptr;
            m_ttsRate = m_api->ttsSampleRate(m_tts);
        }
    }
    if (!m_pendingSpeak.isNull() && m_mode == Mode::Speaking) {
        const QString text = m_pendingSpeak;
        m_pendingSpeak = QString();
        m_mode = Mode::Idle;
        speak(text, m_speakId);
    }
}

bool EngineWorker::loadAsr()
{
    adoptPreloaded(); // waits for a running preload
    if (m_asr)
        return true;
    if (m_asrFailed) {
        Q_EMIT failed(m_asrError, m_listenId);
        return false;
    }
    QString err;
    m_api = api(&err);
    const ModelFiles f = findAsr(m_root);
    if (!m_api || !f.ok) {
        m_asrFailed = true;
        m_asrError = m_api ? tr("The speech recognition model is not installed.") : err;
        Q_EMIT failed(m_asrError, m_listenId);
        return false;
    }
    m_asr = makeRecognizer(m_api, f);
    if (!m_asr) {
        m_asrFailed = true;
        m_asrError = tr("The speech recognition model could not be loaded.");
        Q_EMIT failed(m_asrError, m_listenId);
        return false;
    }
    return true;
}

bool EngineWorker::loadTts()
{
    adoptPreloaded();
    if (m_tts)
        return true;
    if (m_ttsFailed)
        return false;
    QString err;
    m_api = api(&err);
    const ModelFiles f = findTts(m_root);
    if (!m_api || !f.ok) {
        m_ttsFailed = true;
        Q_EMIT notice(m_api ? tr("The voice model is not installed.") : err);
        return false;
    }
    m_tts = makeTts(m_api, f);
    if (!m_tts) {
        m_ttsFailed = true;
        Q_EMIT notice(tr("The voice model could not be loaded."));
        return false;
    }
    m_ttsRate = m_api->ttsSampleRate(m_tts);
    return true;
}

void EngineWorker::unloadAll()
{
    if (!m_api)
        return;
    if (m_asrStream) {
        m_api->destroyStream(m_asrStream);
        m_asrStream = nullptr;
    }
    if (m_asr) {
        m_api->destroyRecognizer(m_asr);
        m_asr = nullptr;
    }
    if (m_kwsStream) {
        m_api->destroyStream(m_kwsStream);
        m_kwsStream = nullptr;
    }
    if (m_spotter) {
        m_api->destroySpotter(m_spotter);
        m_spotter = nullptr;
    }
    if (m_tts) {
        m_api->destroyTts(m_tts);
        m_tts = nullptr;
    }
}

// Restarts the spotter's stream: its clock (result timestamps) restarts at the next sample.
void EngineWorker::resetKws()
{
    if (!m_spotter)
        return;
    m_api->kwsReset(m_spotter, m_kwsStream);
    m_kwsPending.clear();
    m_kwsStreamStart = m_ring.end();
}

void EngineWorker::shutdown()
{
    m_shutdown = true;
    m_retryTimer.stop();
    m_capture.reset();
    m_ring.clear();
    if (m_player)
        m_player->stop();
    stopTtsJob();
    retireTtsJob();
    // Quitting: wait for the voice's thread now, so nothing outlives the engine.
    for (RetiredJob &j : m_retired) {
        j.cancel->store(true);
        if (j.thread.joinable())
            j.thread.join();
    }
    m_retired.clear();
}

// --------------------------------------------------------------------------------- microphone

void EngineWorker::updateCapture()
{
    const bool wake = m_wakeActive && m_mode == Mode::Idle && !m_kwsFailed;
    const bool want = (m_mode == Mode::Listening || wake) && !m_shutdown;
    if (m_nullAudio && !m_captureFactory)
        return;
    if (want && (!m_capture || !m_capture->isOpen())) {
        // After a loss the wake detector waits for its backoff; a listen the user asked for
        // tries at once.
        if (m_retryTimer.isActive() && m_mode != Mode::Listening)
            return;
        if (m_inputKnown && !m_inputProblem.isEmpty()) {
            captureLost(m_inputProblem); // no device to open: the precise reason, retried on change
            return;
        }
        if (!m_capture) {
            m_capture = m_captureFactory ? m_captureFactory() : std::make_unique<AudioCapture>();
            m_capture->setBlockHandler([this](const float *s, int n) { onBlock(s, n); });
            connect(m_capture.get(), &AudioCapture::failed, this, [this](const QString &msg) {
                // Queued by AudioCapture: closing the device is safe here.
                if (m_capture)
                    m_capture->close();
                captureLost(msg);
            });
        }
        QString err;
        if (m_capture->open(m_input, &err)) {
            m_retryStep = 0;
            m_retryTimer.stop();
            Q_EMIT microphoneOpened();
        } else {
            captureLost(err);
        }
    } else if (!want && m_capture && m_capture->isOpen()) {
        m_capture->close();
        m_ring.clear(); // nothing is kept of what the microphone heard
        resetKws();
    }
}

void EngineWorker::setInputDevice(const AudioInput &input, const QString &problem)
{
    const bool changed = !m_inputKnown || m_input.id != input.id || m_inputProblem != problem;
    m_input = input;
    m_inputProblem = problem;
    m_inputKnown = true;
    if (!changed || m_shutdown)
        return;
    // The default moved (headset plugged in) or the first input appeared: switch now.
    if (m_capture && m_capture->isOpen()) {
        m_capture->close();
        m_ring.clear();
        resetKws();
    }
    m_retryTimer.stop();
    m_retryStep = 0;
    updateCapture();
}

// The microphone could not be opened or was lost (PipeWire restarted, device unplugged): end a
// listen with the error, tell the user once, and keep trying for the wake detector with a growing
// delay (1 s, 2 s, 5 s, then every 30 s).
void EngineWorker::captureLost(const QString &msg)
{
    m_ring.clear();
    resetKws();
    if (m_mode == Mode::Listening)
        failListen(msg);
    else
        Q_EMIT notice(msg);
    scheduleCaptureRetry();
}

void EngineWorker::scheduleCaptureRetry()
{
    if (m_shutdown || m_retryDelays.isEmpty() || !m_wakeActive || m_kwsFailed)
        return;
    const int delay = m_retryDelays.at(std::min<int>(m_retryStep, int(m_retryDelays.size()) - 1));
    ++m_retryStep;
    m_retryTimer.start(delay);
}

void EngineWorker::onBlock(const float *s, int n)
{
    m_ring.push(s, n);
    if (m_mode == Mode::Listening)
        asrFeed(s, n);
    else if (m_mode == Mode::Idle && m_wakeActive)
        kwsFeed(s, n);
}

void EngineWorker::injectAudio(const QVector<float> &samples)
{
    // Like the microphone: in blocks of 40 ms.
    const int block = kRate / 25;
    for (int i = 0; i < samples.size(); i += block)
        onBlock(samples.constData() + i, int(qMin<qsizetype>(block, samples.size() - i)));
}

// ------------------------------------------------------------------------------- wake phrase

void EngineWorker::setWakeActive(bool on)
{
    if (m_wakeActive == on)
        return;
    m_wakeActive = on;
    if (on) {
        preload(); // the recogniser and the voice, ready by the time the phrase is heard
        if (loadKws()) {
            resetKws();
            m_kwsCpu = m_kwsAudioSec = 0;
        }
    }
    updateCapture();
}

void EngineWorker::kwsFeed(const float *s, int n)
{
    if (!m_spotter)
        return;
    const double cpu0 = threadCpuSeconds();
    m_kwsPending.insert(m_kwsPending.end(), s, s + n);
    const int block = int(kKwsBlockSec * kRate);
    if (int(m_kwsPending.size()) >= block) {
        m_api->acceptWaveform(m_kwsStream, kRate, m_kwsPending.data(), int(m_kwsPending.size()));
        m_kwsAudioSec += double(m_kwsPending.size()) / kRate;
        m_kwsPending.clear();
        bool hit = false;
        while (m_api->kwsReady(m_spotter, m_kwsStream)) {
            m_api->kwsDecode(m_spotter, m_kwsStream);
            const KeywordResult *r = m_api->kwsResult(m_spotter, m_kwsStream);
            if (r && r->keyword && r->keyword[0]) {
                qCInfo(lcVoice) << "wake phrase heard";
                hit = true;
                // Where the phrase ended (the stream's clock starts at its last reset): the
                // recogniser starts there, so "hey vera, open the camera" in one breath works.
                const float lastToken = r->count > 0 && r->timestamps ? r->timestamps[r->count - 1] : 0.f;
                const qint64 phraseEnd = m_kwsStreamStart + qint64(lastToken * kRate) + qint64(kWakeMarginSec * kRate);
                m_wakeIndex = std::min<qint64>(phraseEnd, m_ring.end());
                qCDebug(lcVoice) << "wake phrase ends at sample" << m_wakeIndex << "of" << m_ring.end();
            }
            if (r)
                m_api->kwsDestroyResult(r);
            if (hit) {
                resetKws();
                break;
            }
        }
        if (hit && (!m_hadWake || m_sinceWake.elapsed() > 1500)) {
            m_hadWake = true;
            m_sinceWake.start();
            Q_EMIT wakeDetected();
        }
    }
    m_kwsCpu += threadCpuSeconds() - cpu0;
    if (m_kwsAudioSec >= kStatsEverySec) {
        m_kwsLoad = m_kwsCpu / m_kwsAudioSec;
        qCInfo(lcVoice, "wake detector: %.1f %% of one core over %.0f s of audio", 100.0 * m_kwsCpu / m_kwsAudioSec,
               m_kwsAudioSec);
        m_kwsCpu = m_kwsAudioSec = 0;
    }
}

// ----------------------------------------------------------------------------------- listening

void EngineWorker::startListening(bool fromWake, int id)
{
    m_listenId = id;
    if (m_mode == Mode::Listening || m_shutdown)
        return;
    if (m_mode == Mode::Speaking)
        endSpeaking(false);
    if (!loadAsr())
        return; // failed() was sent
    preload();
    m_mode = Mode::Listening;
    asrBegin(fromWake);
    updateCapture();
    if (m_mode == Mode::Listening && fromWake) {
        // The words after the wake phrase may already be in the ring: feed them first.
        std::vector<float> backlog(size_t(std::max<qint64>(0, m_ring.end() - m_wakeIndex)));
        qint64 from = m_wakeIndex;
        const int n = backlog.empty() ? 0 : m_ring.readFrom(m_wakeIndex, backlog.data(), int(backlog.size()), &from);
        // In the blocks the microphone delivers (the level meter and the energy gate expect them).
        const int block = kRate / 25;
        for (int i = 0; i < n && m_mode == Mode::Listening; i += block)
            asrFeed(backlog.data() + i, std::min(block, n - i));
        std::fill(backlog.begin(), backlog.end(), 0.f);
    }
    if (fromWake)
        m_ring.clear();
}

void EngineWorker::asrBegin(bool fromWake)
{
    m_fromWake = fromWake;
    if (m_asrStream)
        m_api->destroyStream(m_asrStream);
    m_asrStream = m_api->createStream(m_asr);
    m_endpointer.reset();
    m_gate.reset();
    m_meter.reset();
    m_lastText.clear();
    m_asrAudioSec = 0;
    m_asrCpuStart = threadCpuSeconds();
    m_kwsPending.clear();
}

QString EngineWorker::asrText()
{
    const OnlineRecognizerResult *r = m_api->getResult(m_asr, m_asrStream);
    const QString t = cleanText(r ? r->text : nullptr);
    if (r)
        m_api->destroyResult(r);
    return t;
}

void EngineWorker::asrFeed(const float *s, int n)
{
    if (!m_asrStream || n <= 0)
        return;
    const double seconds = double(n) / kRate;
    const float blockRms = rms(s, n);
    m_asrAudioSec += seconds;

    m_api->acceptWaveform(m_asrStream, kRate, s, n);
    while (m_api->isReady(m_asr, m_asrStream))
        m_api->decode(m_asr, m_asrStream);
    const QString text = m_fromWake ? stripWakeResidue(asrText()) : asrText();
    const bool changed = text != m_lastText;
    if (changed) {
        m_lastText = text;
        Q_EMIT partial(text, m_listenId);
    }

    const qreal lv = m_meter.update(blockRms, seconds);
    if (m_levelTimer.elapsed() >= 33) { // at most 30 Hz to the UI
        m_levelTimer.restart();
        Q_EMIT level(lv);
    }

    const bool voiced = m_gate.feed(blockRms);
    switch (m_endpointer.feed(seconds, voiced, changed, !text.isEmpty())) {
    case Endpointer::Continue: break;
    case Endpointer::NoSpeech: asrEnd(true); break;
    case Endpointer::EndOfUtterance:
    case Endpointer::MaxLength: asrEnd(true); break;
    }
}

void EngineWorker::asrEnd(bool emitFinal)
{
    if (m_mode != Mode::Listening)
        return;
    QString text;
    if (m_asrStream && emitFinal) {
        // Flush: the recogniser holds back its last words until it sees a little more audio.
        const std::vector<float> tail(size_t(kTailPaddingSec * kRate), 0.f);
        m_api->acceptWaveform(m_asrStream, kRate, tail.data(), int(tail.size()));
        m_api->inputFinished(m_asrStream);
        while (m_api->isReady(m_asr, m_asrStream))
            m_api->decode(m_asr, m_asrStream);
        text = m_fromWake ? stripWakeResidue(asrText()) : asrText();
    }
    const double cpu = threadCpuSeconds() - m_asrCpuStart;
    if (m_asrAudioSec > 0)
        qCInfo(lcVoice, "listen: %.1f s of audio, %.2f s CPU (real-time factor %.2f), %lld words", m_asrAudioSec, cpu,
               cpu / m_asrAudioSec, qint64(text.split(QLatin1Char(' '), Qt::SkipEmptyParts).size()));
    if (m_asrStream) {
        m_api->destroyStream(m_asrStream);
        m_asrStream = nullptr;
    }
    m_mode = Mode::Idle;
    updateCapture();
    m_kwsPending.clear();
    if (m_wakeActive && m_spotter)
        resetKws();
    Q_EMIT level(0);
    if (emitFinal)
        Q_EMIT finalReady(text, m_listenId);
}

void EngineWorker::stopListening()
{
    if (m_mode == Mode::Listening)
        asrEnd(true);
}

void EngineWorker::failListen(const QString &msg)
{
    if (m_asrStream) {
        m_api->destroyStream(m_asrStream);
        m_asrStream = nullptr;
    }
    m_mode = Mode::Idle;
    updateCapture();
    Q_EMIT level(0);
    Q_EMIT failed(msg, m_listenId);
}

void EngineWorker::cancel()
{
    if (m_mode == Mode::Listening) {
        asrEnd(false);
    } else if (m_mode == Mode::Speaking) {
        endSpeaking(false);
    }
}

// -------------------------------------------------------------------------------------- speech

// A cancelled job ends within one generated sentence; do not wait for it here (the worker
// thread serves the microphone) but keep its thread to join: it uses the voice, which is only
// destroyed after every job has ended.
void EngineWorker::retireTtsJob()
{
    // Reap the finished ones first.
    for (size_t i = 0; i < m_retired.size();) {
        if (m_retired[i].done->load()) {
            m_retired[i].thread.join();
            m_retired.erase(m_retired.begin() + long(i));
        } else {
            ++i;
        }
    }
    if (m_ttsThread.joinable())
        m_retired.push_back({std::move(m_ttsThread), m_ttsCancel, m_ttsDone});
}

void EngineWorker::stopTtsJob()
{
    if (m_ttsCancel)
        m_ttsCancel->store(true);
    ++m_ttsJob; // results of the old job are dropped
    retireTtsJob();
    m_ttsStarted = false;
    m_ttsCollected.clear();
}

void EngineWorker::speak(const QString &text, int id)
{
    m_speakId = id;
    if (m_shutdown)
        return;
    if (m_mode == Mode::Listening)
        asrEnd(false);
    m_pendingSpeak = QString();
    stopTtsJob();
    if (m_player)
        m_player->stop();
    m_mode = Mode::Speaking;
    updateCapture(); // the mic is released while speaking
    if (m_preloading && !m_tts) { // still loading in the background: speak when it is there
        m_pendingSpeak = text;
        return;
    }
    if (!loadTts()) {
        m_mode = Mode::Idle;
        Q_EMIT speakingFinished(m_speakId);
        return;
    }
    const int job = m_ttsJob;
    m_ttsCancel = std::make_shared<std::atomic_bool>(false);
    m_ttsDone = std::make_shared<std::atomic_bool>(false);
    const std::shared_ptr<std::atomic_bool> jobDone = m_ttsDone;
    m_ttsTimer.start();
    m_ttsStarted = false;
    const auto *apiPtr = m_api;
    const Tts *tts = m_tts;
    const std::shared_ptr<std::atomic_bool> cancel = m_ttsCancel;
    const std::shared_ptr<std::mutex> mutex = m_ttsMutex;
    const QString espeakData = qEnvironmentVariable("TESSERA_ESPEAK_DATA");
    const int rate = m_ttsRate;
    QPointer<EngineWorker> self(this);
    enginephon::Espeak *espeak = &m_espeak;

    m_ttsThread = std::thread([=]() {
        struct Finished {
            std::atomic_bool *flag;
            ~Finished() { flag->store(true); }
        } finished{jobDone.get()};
        std::lock_guard<std::mutex> lock(*mutex);
        QString error;
        auto post = [&](auto fn) {
            if (self)
                QMetaObject::invokeMethod(self.data(), fn, Qt::QueuedConnection);
        };
        if (cancel->load())
            return;
        if (!espeak->ready() && !espeak->init(espeakData, QStringLiteral("en-us"), &error)) {
            post([self, job, error] { if (self) self->ttsDone(job, error); });
            return;
        }
        const QStringList sentences = espeak->phonemize(text);
        std::vector<int32_t> codepoints, lens;
        for (const QString &s : sentences) {
            const QList<uint> cps = s.toUcs4();
            lens.push_back(int32_t(cps.size()));
            for (uint c : cps)
                codepoints.push_back(int32_t(c));
        }
        if (lens.empty()) {
            post([self, job] { if (self) self->ttsDone(job, QString()); });
            return;
        }
        GenerationConfig gc;
        std::memset(&gc, 0, sizeof gc);
        gc.speed = 1.0f;
        gc.silenceScale = 0.2f;
        gc.phonemeCodepoints = codepoints.data();
        gc.phonemeCodepointsLens = lens.data();
        gc.phonemeCodepointsNumSentences = int32_t(lens.size());
        struct Ctx {
            const std::atomic_bool *cancel;
            QPointer<EngineWorker> self;
            int job;
            int rate;
        } ctx{cancel.get(), self, job, rate};
        auto cb = [](const float *samples, int32_t n, float, void *arg) -> int32_t {
            auto *c = static_cast<Ctx *>(arg);
            if (c->cancel->load() || !c->self)
                return 0;
            std::vector<float> chunk(samples, samples + n);
            EngineWorker *w = c->self.data();
            const int job = c->job, rate = c->rate;
            QMetaObject::invokeMethod(
                w, [w, job, rate, chunk = std::move(chunk)] { w->ttsChunk(job, chunk, rate); }, Qt::QueuedConnection);
            return 1;
        };
        const GeneratedAudio *audio = apiPtr->ttsGenerate(tts, "", &gc, cb, &ctx);
        if (audio)
            apiPtr->ttsDestroyAudio(audio);
        else if (!cancel->load())
            error = QStringLiteral("The voice failed to speak.");
        post([self, job, error] { if (self) self->ttsDone(job, error); });
    });
}

void EngineWorker::ttsChunk(int job, const std::vector<float> &samples, int rate)
{
    if (job != m_ttsJob || m_mode != Mode::Speaking || samples.empty())
        return;
    if (!m_ttsStarted) {
        m_ttsStarted = true;
        qCInfo(lcVoice, "voice: first audio after %lld ms", m_ttsTimer.elapsed());
        if (!m_nullAudio) {
            if (!m_player) {
                m_player = std::make_unique<AudioPlayer>();
                connect(m_player.get(), &AudioPlayer::finished, this, [this] {
                    if (m_mode == Mode::Speaking) {
                        m_mode = Mode::Idle;
                        updateCapture();
                        if (m_wakeActive && m_spotter)
                            resetKws();
                        Q_EMIT speakingFinished(m_speakId);
                    }
                });
                connect(m_player.get(), &AudioPlayer::failed, this, [this](const QString &msg) {
                    if (m_mode == Mode::Speaking) {
                        stopTtsJob();
                        m_mode = Mode::Idle;
                        updateCapture();
                        Q_EMIT failed(msg, m_speakId);
                    }
                });
            }
            QString err;
            if (!m_player->begin(rate, &err)) {
                stopTtsJob();
                m_mode = Mode::Idle;
                updateCapture();
                Q_EMIT failed(err, m_speakId);
                return;
            }
        }
    }
    if (m_nullAudio)
        m_ttsCollected.insert(m_ttsCollected.end(), samples.begin(), samples.end());
    else
        m_player->append(samples.data(), int(samples.size()));
}

void EngineWorker::ttsDone(int job, const QString &error)
{
    if (job != m_ttsJob || m_mode != Mode::Speaking)
        return;
    if (!error.isEmpty()) {
        if (m_player)
            m_player->stop();
        m_mode = Mode::Idle;
        updateCapture();
        Q_EMIT failed(error, m_speakId);
        return;
    }
    qCInfo(lcVoice, "voice: generated in %lld ms", m_ttsTimer.elapsed());
    if (m_nullAudio || !m_ttsStarted) {
        // Nothing to play out (tests, or the text had no speakable words).
        m_mode = Mode::Idle;
        const std::vector<float> all = std::move(m_ttsCollected);
        m_ttsCollected.clear();
        if (m_nullAudio)
            Q_EMIT speechSynthesized(QVector<float>(all.begin(), all.end()), m_ttsRate);
        Q_EMIT speakingFinished(m_speakId);
        return;
    }
    m_player->end(); // speakingFinished() follows when it has played out
}

void EngineWorker::stopSpeaking()
{
    endSpeaking(true);
}

void EngineWorker::endSpeaking(bool notify)
{
    if (m_mode != Mode::Speaking)
        return;
    m_pendingSpeak = QString();
    stopTtsJob();
    if (m_player)
        m_player->stop();
    m_mode = Mode::Idle;
    updateCapture();
    if (m_wakeActive && m_spotter)
        resetKws();
    if (notify)
        Q_EMIT speakingFinished(m_speakId);
}
