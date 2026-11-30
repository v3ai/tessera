#include "callengine.h"

#include "callbackend.h"
#include "modemcallbackend.h"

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
    connect(m_backend, &CallBackend::callChanged, this, &CallEngine::onCall);

    m_ticker.setInterval(250);
    connect(&m_ticker, &QTimer::timeout, this, &CallEngine::tick);
    // "Call ended" stays up for a moment, then the screen goes away.
    m_resetTimer.setSingleShot(true);
    m_resetTimer.setInterval(900);
    connect(&m_resetTimer, &QTimer::timeout, this, [this] {
        m_state = Idle;
        m_number.clear();
        m_incoming = false;
        m_answered = false;
        m_duration = 0;
        m_dtmf.clear();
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

bool CallEngine::available() const { return m_backend->available(); }
bool CallEngine::canHold() const { return m_backend->canHold(); }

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

bool CallEngine::dial(const QString &number)
{
    const QString n = number.trimmed();
    if (n.isEmpty() || (m_state != Idle && m_state != Ended) || !m_backend->available())
        return false;
    m_resetTimer.stop();
    m_muted = m_speaker = false;
    emit mutedChanged();
    emit speakerChanged();
    onCall(Dialing, n, false);   // show the call screen at once; the service confirms later
    m_backend->dial(n);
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
    m_muted = on;
    m_backend->setMuted(on);
    emit mutedChanged();
}

void CallEngine::setSpeaker(bool on)
{
    if (on == m_speaker)
        return;
    m_speaker = on;
    m_backend->setSpeaker(on);
    emit speakerChanged();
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
    if (m_state != Active && m_state != Held)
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
        emit dtmfChanged();
        emit durationChanged();
    }
    if (number != m_number || incoming != m_incoming) {
        m_number = number;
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
        emit callFinished(m_number, m_incoming, m_answered, m_duration);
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
