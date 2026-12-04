#include "voiceengine.h"

#include <QQmlEngine>

#include "session.h"

namespace {
constexpr int kMockWordMs = 60;      // one word of a mock utterance
constexpr int kMockSpeakWordMs = 20; // one spoken word in the mock
} // namespace

VoiceEngine::VoiceEngine(QObject *parent)
    : QObject(parent)
{
    m_mockTimer.setInterval(kMockWordMs);
    connect(&m_mockTimer, &QTimer::timeout, this, &VoiceEngine::mockStep);
    m_speakTimer.setSingleShot(true);
    connect(&m_speakTimer, &QTimer::timeout, this, [this] {
        setState(QStringLiteral("idle"));
        Q_EMIT speakingFinished();
    });
    if (!Session::instance()->mock()) {
        // No real engine yet: say so instead of pretending.
        m_backend = QStringLiteral("none");
        m_available = false;
        m_error = tr("Speech recognition is not installed.");
    }
}

VoiceEngine::~VoiceEngine() = default;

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
}

bool VoiceEngine::wakeWordActive() const
{
    return m_wakeWordEnabled && m_available && m_state == QLatin1String("idle");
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
    Q_UNUSED(source)
    if (!m_available) {
        Q_EMIT errorOccurred(m_error);
        return;
    }
    if (m_state == QLatin1String("listening"))
        return;
    m_speakTimer.stop();
    setPartial(QString());
    setState(QStringLiteral("listening"));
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
    finishListening();
}

void VoiceEngine::cancel()
{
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
    const int words = int(text.split(QLatin1Char(' '), Qt::SkipEmptyParts).size());
    m_speakTimer.start(qMax(1, words) * kMockSpeakWordMs);
}

void VoiceEngine::stopSpeaking()
{
    if (m_state != QLatin1String("speaking"))
        return;
    m_speakTimer.stop();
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

void VoiceEngine::mockWakeWord()
{
    if (!wakeWordActive())
        return;
    Q_EMIT wakeWordDetected();
}
