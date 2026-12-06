#include "voiceengine.h"

#include <QCoreApplication>
#include <QLoggingCategory>
#include <QQmlEngine>
#include <QThread>

#include "audiodevices.h"
#include "engineworker.h"
#include "registry.h"
#include "session.h"

Q_DECLARE_LOGGING_CATEGORY(lcVoice)
Q_DECLARE_LOGGING_CATEGORY(lcVoiceAudio)

namespace {
constexpr int kMockWordMs = 60;      // one word of a mock utterance
constexpr int kMockSpeakWordMs = 20; // one spoken word in the mock
} // namespace

VoiceEngine::VoiceEngine(QObject *parent)
    : QObject(parent)
{
    // Found at run time by modules that must not depend on voice (the keyboard's dictation).
    Registry::instance()->registerObject(QStringLiteral("VoiceEngine"), this);
    m_mockTimer.setInterval(kMockWordMs);
    connect(&m_mockTimer, &QTimer::timeout, this, &VoiceEngine::mockStep);
    m_speakTimer.setSingleShot(true);
    connect(&m_speakTimer, &QTimer::timeout, this, [this] {
        setState(QStringLiteral("idle"));
        Q_EMIT speakingFinished();
    });
    if (!Session::instance()->mock()) {
        const EngineWorker::Probe p = EngineWorker::probe(sherpart::modelsRoot());
        if (p.problem.isEmpty()) {
            m_wakeSupported = p.kws;
            startRealEngine(p.root);
        } else {
            // No speech library or models: say so instead of pretending.
            m_backend = QStringLiteral("none");
            m_available = false;
            m_error = p.problem;
            qCInfo(lcVoice) << "voice engine unavailable:" << m_error; // a fixed message, no user text
        }
    }
}

VoiceEngine::~VoiceEngine()
{
    shutdownWorker();
}

void VoiceEngine::startRealEngine(const QString &modelsRoot)
{
    m_backend = QStringLiteral("sherpa-onnx");
    m_available = true;
    m_thread = new QThread(this);
    m_thread->setObjectName(QStringLiteral("vera-voice"));
    m_worker = new EngineWorker; // no parent: lives in m_thread
    m_worker->moveToThread(m_thread);
    connect(m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
    connectWorker();
    setDeviceProvider(new QtAudioDeviceProvider(this)); // GUI thread: discovery happens here
    connect(qApp, &QCoreApplication::aboutToQuit, this, &VoiceEngine::shutdownWorker);
    m_thread->start();
    QMetaObject::invokeMethod(m_worker, [w = m_worker, modelsRoot] { w->init(modelsRoot); }, Qt::QueuedConnection);
}

void VoiceEngine::attachWorkerForTest(EngineWorker *worker)
{
    m_backend = QStringLiteral("sherpa-onnx");
    m_available = true;
    m_worker = worker;
    connectWorker();
}

void VoiceEngine::setDeviceProvider(AudioDeviceProvider *provider)
{
    if (m_devices && m_devices != provider)
        m_devices->disconnect(this);
    m_devices = provider;
    qCInfo(lcVoiceAudio).noquote() << "audio environment:" << AudioDevices::environmentSummary();
    connect(provider, &AudioDeviceProvider::changed, this, &VoiceEngine::pushInputDevice);
    pushInputDevice();
}

// Choose the input in the GUI thread and hand it to the worker (a value: queued across threads).
// The worker reopens the microphone at once when this changed something.
void VoiceEngine::pushInputDevice()
{
    if (!m_devices || !m_worker)
        return;
    const QList<AudioInput> inputs = m_devices->inputs();
    const AudioInput def = m_devices->defaultInput();
    const InputChoice choice = AudioDevices::chooseInput(
        inputs, def, inputs.isEmpty() && def.isNull() ? m_devices->systemProblem() : QString());
    AudioDevices::logInputs(inputs, def, choice);
    QMetaObject::invokeMethod(
        m_worker, [w = m_worker, in = choice.input, problem = choice.problem] { w->setInputDevice(in, problem); },
        Qt::AutoConnection);
}

void VoiceEngine::connectWorker()
{
    connect(m_worker, &EngineWorker::microphoneOpened, this, [this] {
        if (m_micError) {
            m_micError = false;
            m_error.clear();
            Q_EMIT errorStringChanged();
        }
    });
    connect(m_worker, &EngineWorker::wakeDetected, this, [this] {
        if (wakeWordActive())
            Q_EMIT wakeWordDetected();
    });
    connect(m_worker, &EngineWorker::partial, this, [this](const QString &text, int id) {
        if (m_state != QLatin1String("listening") || id != m_listenId)
            return;
        setPartial(text);
        Q_EMIT partialResult(text);
    });
    connect(m_worker, &EngineWorker::finalReady, this, [this](const QString &text, int id) {
        if (m_state != QLatin1String("listening") || id != m_listenId)
            return;
        setLevel(0);
        m_final = text;
        Q_EMIT finalTextChanged();
        setState(QStringLiteral("idle"));
        Q_EMIT finalResult(text);
    });
    connect(m_worker, &EngineWorker::level, this, [this](qreal l) {
        setLevel(m_state == QLatin1String("listening") ? l : 0);
    });
    connect(m_worker, &EngineWorker::speakingFinished, this, [this](int id) {
        if (m_state != QLatin1String("speaking") || id != m_speakId)
            return;
        setState(QStringLiteral("idle"));
        Q_EMIT speakingFinished();
    });
    connect(m_worker, &EngineWorker::failed, this, [this](const QString &msg, int id) {
        const bool current = (m_state == QLatin1String("listening") && id == m_listenId)
            || (m_state == QLatin1String("speaking") && id == m_speakId);
        if (current)
            fail(msg);
    });
    connect(m_worker, &EngineWorker::unavailable, this, [this](const QString &msg) {
        // The library is there but unusable (wrong version, missing symbols).
        qCWarning(lcVoice) << "voice engine unusable:" << msg;
        const bool wasActive = wakeWordActive();
        m_listenId = m_speakId = 0;
        setLevel(0);
        setPartial(QString());
        m_backend = QStringLiteral("none");
        m_available = false;
        m_error = msg;
        if (m_state != QLatin1String("idle"))
            m_state = QStringLiteral("idle"), Q_EMIT stateChanged();
        Q_EMIT backendChanged();
        Q_EMIT availableChanged();
        Q_EMIT errorStringChanged();
        if (wasActive != wakeWordActive())
            Q_EMIT wakeWordActiveChanged();
        syncWorkerWake();
        Q_EMIT errorOccurred(msg);
    });
    connect(m_worker, &EngineWorker::notice, this, [this](const QString &msg) {
        qCWarning(lcVoice) << msg;
        m_micError = true;
        if (m_error != msg) {
            m_error = msg;
            Q_EMIT errorStringChanged();
        }
        Q_EMIT errorOccurred(msg);
    });
}

void VoiceEngine::shutdownWorker()
{
    if (!m_thread)
        return;
    QThread *t = m_thread;
    EngineWorker *w = m_worker;
    m_thread = nullptr;
    m_worker = nullptr;
    QMetaObject::invokeMethod(w, &EngineWorker::shutdown, Qt::BlockingQueuedConnection);
    t->quit();
    t->wait(5000);
}

void VoiceEngine::syncWorkerWake()
{
    if (!m_worker)
        return;
    const bool on = wakeWordActive();
    if (on == m_lastWakeSync)
        return;
    m_lastWakeSync = on;
    QMetaObject::invokeMethod(m_worker, [w = m_worker, on] { w->setWakeActive(on); }, Qt::QueuedConnection);
}

// An operation failed: state "error" with the message, then back to idle.
void VoiceEngine::fail(const QString &message)
{
    setLevel(0);
    if (m_error != message) {
        m_error = message;
        Q_EMIT errorStringChanged();
    }
    setState(QStringLiteral("error"));
    Q_EMIT errorOccurred(message);
    QTimer::singleShot(0, this, [this] {
        if (m_state == QLatin1String("error"))
            setState(QStringLiteral("idle"));
    });
}

VoiceEngine *VoiceEngine::instance()
{
    static VoiceEngine *s = new VoiceEngine;
    return s;
}

VoiceEngine *VoiceEngine::create(QQmlEngine *, QJSEngine *)
{
    VoiceEngine *e = instance();
    QQmlEngine::setObjectOwnership(e, QQmlEngine::CppOwnership);
    return e;
}

void VoiceEngine::setWakeWordEnabled(bool on)
{
    if (m_wakeWordEnabled == on)
        return;
    const bool wasActive = wakeWordActive();
    m_wakeWordEnabled = on;
    Q_EMIT wakeWordEnabledChanged();
    if (wasActive != wakeWordActive())
        Q_EMIT wakeWordActiveChanged();
    syncWorkerWake();
}

bool VoiceEngine::wakeWordActive() const
{
    return m_wakeWordEnabled && m_available && m_wakeSupported && m_state == QLatin1String("idle");
}

void VoiceEngine::setState(const QString &s)
{
    if (m_state == s)
        return;
    const bool wasActive = wakeWordActive();
    m_state = s;
    Q_EMIT stateChanged();
    if (wasActive != wakeWordActive())
        Q_EMIT wakeWordActiveChanged();
    syncWorkerWake();
}

void VoiceEngine::setPartial(const QString &t)
{
    if (m_partial == t)
        return;
    m_partial = t;
    Q_EMIT partialTextChanged();
}

void VoiceEngine::setLevel(qreal l)
{
    if (qFuzzyCompare(m_level + 1, l + 1))
        return;
    m_level = l;
    Q_EMIT levelChanged();
}

void VoiceEngine::startListening(const QString &source)
{
    if (!m_available) {
        Q_EMIT errorOccurred(m_error);
        return;
    }
    if (m_state == QLatin1String("listening"))
        return;
    m_speakTimer.stop();
    setPartial(QString());
    setState(QStringLiteral("listening"));
    if (m_worker) {
        const bool fromWake = source == QLatin1String("wake");
        m_listenId = ++m_nextRequest;
        QMetaObject::invokeMethod(m_worker, [w = m_worker, fromWake, id = m_listenId] { w->startListening(fromWake, id); },
                                  Qt::QueuedConnection);
        return;
    }
    if (!m_mockWords.isEmpty())
        m_mockTimer.start();
}

void VoiceEngine::mockStep()
{
    if (m_state != QLatin1String("listening") || m_mockIndex >= m_mockWords.size()) {
        m_mockTimer.stop();
        if (m_state == QLatin1String("listening"))
            finishListening();
        return;
    }
    ++m_mockIndex;
    setLevel(0.4 + 0.1 * (m_mockIndex % 3));
    const QString text = m_mockWords.mid(0, m_mockIndex).join(QLatin1Char(' '));
    setPartial(text);
    Q_EMIT partialResult(text);
}

void VoiceEngine::finishListening()
{
    m_mockTimer.stop();
    const QString text = m_partial;
    m_mockWords.clear();
    m_mockIndex = 0;
    setLevel(0);
    m_final = text;
    Q_EMIT finalTextChanged();
    setState(QStringLiteral("idle"));
    Q_EMIT finalResult(text);
}

void VoiceEngine::stopListening()
{
    if (m_state != QLatin1String("listening"))
        return;
    if (m_worker) { // the final result follows once the recogniser has flushed
        QMetaObject::invokeMethod(m_worker, &EngineWorker::stopListening, Qt::QueuedConnection);
        return;
    }
    finishListening();
}

void VoiceEngine::cancel()
{
    if (m_worker) {
        m_listenId = m_speakId = 0; // whatever the worker still reports for them is stale
        QMetaObject::invokeMethod(m_worker, &EngineWorker::cancel, Qt::QueuedConnection);
    }
    m_mockTimer.stop();
    m_speakTimer.stop();
    m_mockWords.clear();
    m_mockIndex = 0;
    setLevel(0);
    setPartial(QString());
    setState(QStringLiteral("idle"));
}

void VoiceEngine::speak(const QString &text)
{
    ++m_spokenCount;
    m_lastSpoken = text;
    if (!m_available || text.trimmed().isEmpty()) {
        Q_EMIT speakingFinished();
        return;
    }
    m_mockTimer.stop();
    setState(QStringLiteral("speaking"));
    if (m_worker) {
        m_speakId = ++m_nextRequest;
        QMetaObject::invokeMethod(m_worker, [w = m_worker, text, id = m_speakId] { w->speak(text, id); },
                                  Qt::QueuedConnection);
        return;
    }
    const int words = int(text.split(QLatin1Char(' '), Qt::SkipEmptyParts).size());
    m_speakTimer.start(qMax(1, words) * kMockSpeakWordMs);
}

void VoiceEngine::stopSpeaking()
{
    if (m_state != QLatin1String("speaking"))
        return;
    m_speakTimer.stop();
    if (m_worker) {
        m_speakId = 0;
        QMetaObject::invokeMethod(m_worker, &EngineWorker::stopSpeaking, Qt::QueuedConnection);
    }
    setState(QStringLiteral("idle"));
    Q_EMIT speakingFinished();
}

void VoiceEngine::mockUtterance(const QString &text)
{
    m_mockWords = text.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    m_mockIndex = 0;
    if (m_state == QLatin1String("listening"))
        m_mockTimer.start();
}

void VoiceEngine::mockSetAvailable(bool available, const QString &error)
{
    if (m_backend != QLatin1String("mock"))
        return;
    const bool wasActive = wakeWordActive();
    if (!available)
        cancel();
    if (m_available != available) {
        m_available = available;
        Q_EMIT availableChanged();
    }
    const QString err = available ? QString() : error;
    if (m_error != err) {
        m_error = err;
        Q_EMIT errorStringChanged();
    }
    if (wasActive != wakeWordActive())
        Q_EMIT wakeWordActiveChanged();
}

void VoiceEngine::mockWakeWord()
{
    if (!wakeWordActive())
        return;
    Q_EMIT wakeWordDetected();
}
