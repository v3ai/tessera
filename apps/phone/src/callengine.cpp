#include "callengine.h"

#include <QDateTime>

#include "callbackend.h"
#include "modemcallbackend.h"
#include "phonenumber.h"

CallEngine::CallEngine(QObject *parent)
    : QObject(parent)
{
    const bool mock = qEnvironmentVariableIsSet("TESSERA_MOCK");
    if (!mock)
        m_backend = new ModemCallBackend(this);
    if (!m_backend) {
        m_mock = new MockCallBackend(this);
        m_backend = m_mock;
    }
    useBackend(m_backend);
    m_shellCallUi = qEnvironmentVariable("TESSERA_SHELL_CALL_UI") == QLatin1String("1");

    m_ticker.setInterval(250);
    connect(&m_ticker, &QTimer::timeout, this, &CallEngine::tick);
    // "Call ended" stays up for a moment, then the screen goes away.
    m_resetTimer.setSingleShot(true);
    m_resetTimer.setInterval(kEndedHoldMs);
    connect(&m_resetTimer, &QTimer::timeout, this, [this] {
        m_state = Idle;
        m_number.clear();
        m_incoming = false;
        m_answered = false;
        m_duration = 0;
        m_dtmf.clear();
        // The audio daemon resets mute / speaker with the call; follow it.
        if (m_muted || m_speaker) {
            m_muted = m_speaker = false;
            emit mutedChanged();
            emit speakerChanged();
        }
        if (!m_failure.isEmpty()) {
            m_failure.clear();
            emit failureChanged();
        }
        emit dtmfChanged();
        emit numberChanged();
        emit durationChanged();
        emit stateChanged();
    });

    // Screenshots / manual runs: TESSERA_PHONE_MOCK_CALL=<number> starts with a call from the shell.
    if (m_mock && qEnvironmentVariableIsSet("TESSERA_PHONE_MOCK_CALL"))
        QMetaObject::invokeMethod(this, [this] { simulateRemoteCall(qEnvironmentVariable("TESSERA_PHONE_MOCK_CALL")); },
                                  Qt::QueuedConnection);
}

CallEngine::~CallEngine() = default;

void CallEngine::useBackend(CallBackend *b)
{
    if (m_backend && m_backend != b)
        m_backend->disconnect(this);
    m_backend = b;
    m_mock = qobject_cast<MockCallBackend *>(b);
    connect(b, &CallBackend::callChanged, this, &CallEngine::onCall);
    connect(b, &CallBackend::failed, this, &CallEngine::showFailure);
    connect(b, &CallBackend::availableChanged, this, &CallEngine::availableChanged);
    connect(b, &CallBackend::micChanged, this, [this](bool on) {
        if (on != m_muted) {
            m_muted = on;
            emit mutedChanged();
        }
    });
    connect(b, &CallBackend::speakerChanged, this, [this](bool on) {
        if (on != m_speaker) {
            m_speaker = on;
            emit speakerChanged();
        }
    });
}

// A dial that never became a call (no SIM, no service, unsupported code): show why, do not log.
void CallEngine::showFailure(const QString &number, const QString &reason)
{
    m_resetTimer.stop();
    m_ticker.stop();
    m_answered = false;
    m_duration = 0;
    m_dtmf.clear();
    emit dtmfChanged();
    emit durationChanged();
    m_number = number;
    m_incoming = false;
    m_failure = reason.isEmpty() ? QStringLiteral("Call failed") : reason;
    emit numberChanged();
    emit failureChanged();
    m_state = Ended;
    emit stateChanged();
    m_resetTimer.start(2200);
}

bool CallEngine::available() const { return m_backend->available(); }
bool CallEngine::canHold() const { return m_backend->canHold(); }
bool CallEngine::audioAvailable() const { return m_backend->audioAvailable(); }

bool CallEngine::present() const
{
    if (m_state == Idle)
        return false;
    if (m_state == Ringing && m_incoming)
        return false;
    return true;
}

void CallEngine::setMockDelay(int ms)
{
    if (ms == m_mockDelay)
        return;
    m_mockDelay = ms;
    if (m_mock)
        m_mock->setDelay(ms);
    emit mockDelayChanged();
}

void CallEngine::setShellCallUi(bool on)
{
    if (on == m_shellCallUi)
        return;
    m_shellCallUi = on;
    emit shellCallUiChanged();
}

bool CallEngine::dial(const QString &number)
{
    const QString n = number.trimmed();
    const QString clean = phone::dialable(n);
    if (clean.isEmpty() || (m_state != Idle && m_state != Ended))
        return false;
    if (!m_backend->available()) {
        showFailure(n, QStringLiteral("No cellular service"));
        return false;
    }
    if (phone::isServiceCode(clean)) {
        showFailure(n, QStringLiteral("Service codes are not supported"));
        return false;
    }
    m_resetTimer.stop();
    onCall(Dialing, n, false);   // show the call screen at once; the service confirms later
    m_backend->dial(clean);
    return true;
}

void CallEngine::hangup()
{
    if (m_state == Idle || m_state == Ended)
        return;
    m_backend->hangup();
}

void CallEngine::toggleHold()
{
    if (m_state == Active)
        m_backend->setHeld(true);
    else if (m_state == Held)
        m_backend->setHeld(false);
}

void CallEngine::setMuted(bool on)
{
    if (on == m_muted)
        return;
    if (!m_backend->audioAvailable())
        return;
    m_backend->setMuted(on);   // the backend reports the real state back (micChanged)
}

void CallEngine::setSpeaker(bool on)
{
    if (on == m_speaker)
        return;
    if (!m_backend->audioAvailable())
        return;
    m_backend->setSpeaker(on);   // the backend reports the real state back (speakerChanged)
}

void CallEngine::playTone(const QString &digit)
{
    m_lastTone = digit;
    emit toneRequested(digit);
}

void CallEngine::sendDtmf(const QString &digit)
{
    if (digit.size() != 1 || !QStringLiteral("0123456789*#").contains(digit))
        return;
    playTone(digit);
    if (m_state != Active)   // the modem refuses tones on a held call
        return;
    m_backend->sendDtmf(digit);
    m_dtmf += digit;
    emit dtmfChanged();
}

void CallEngine::simulateRemoteCall(const QString &number, bool incoming)
{
    if (m_mock)
        m_mock->remoteCall(number, incoming);
}

void CallEngine::simulateIncomingRing(const QString &number)
{
    if (m_mock)
        m_mock->remoteRing(number);
}

void CallEngine::simulateHoldSupport(bool on)
{
    if (!m_mock)
        return;
    m_mock->setCanHold(on);
    emit stateChanged();   // canHold notifies with the state
}

void CallEngine::simulateRemoteHangup()
{
    if (m_mock)
        m_mock->remoteHangup();
}

void CallEngine::onCall(int s, const QString &number, bool incoming)
{
    const State next = State(s);
    if (next == Idle) {
        if (m_state != Idle && m_state != Ended)
            onCall(Ended, m_number, m_incoming);
        return;
    }
    if (m_state == Ended && next != Ended)
        m_resetTimer.stop();
    if (m_state == Idle || m_state == Ended) {
        m_answered = false;
        m_duration = 0;
        m_dtmf.clear();
        m_startMs = QDateTime::currentMSecsSinceEpoch();
        if (!m_failure.isEmpty()) {
            m_failure.clear();
            emit failureChanged();
        }
        emit dtmfChanged();
        emit durationChanged();
    }
    // The service reports the normalised number; keep what the user typed while they match.
    const bool same = !m_number.isEmpty() && phone::dialable(number) == phone::dialable(m_number);
    const QString shown = same ? m_number : number;
    if (shown != m_number || incoming != m_incoming) {
        m_number = shown;
        m_incoming = incoming;
        emit numberChanged();
    }
    const State prev = m_state;
    if (next == Active && !m_answered) {
        m_answered = true;
        m_clock.start();
        m_ticker.start();
    }
    if (next == Ended) {
        if (prev == Ended || prev == Idle)
            return;
        tick();
        m_ticker.stop();
        m_state = Ended;
        emit stateChanged();
        if (!m_number.isEmpty())
            emit callFinished(m_number, m_incoming, m_answered, m_duration, m_startMs);
        m_resetTimer.start();
        return;
    }
    m_state = next;
    emit stateChanged();
}

void CallEngine::tick()
{
    if (!m_answered)
        return;
    const int d = int(m_clock.elapsed() / 1000);
    if (d != m_duration) {
        m_duration = d;
        emit durationChanged();
    }
}
