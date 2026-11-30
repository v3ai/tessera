// SPDX-License-Identifier: GPL-3.0-or-later
#include "mocktelephony.h"

#include <QMetaObject>

namespace {
const QString kPin = QStringLiteral("1234");
const QString kPuk = QStringLiteral("12345678");

ModemStatus defaults()
{
    ModemStatus s;
    s.available = true;
    s.simPresent = true;
    s.lock = QStringLiteral("none");
    s.pinRetries = 3;
    s.pukRetries = 10;
    s.operatorName = QStringLiteral("Carrier");
    s.technology = QStringLiteral("LTE");
    s.signal = 0.75;
    s.roaming = false;
    return s;
}
} // namespace

MockTelephony::MockTelephony(QObject *parent)
    : TelephonyBackend(parent)
    , m_status(defaults())
{
}

void MockTelephony::start()
{
    Q_EMIT statusChanged(m_status);
}

CallInfo *MockTelephony::find(const QString &id)
{
    for (CallInfo &c : m_calls)
        if (c.id == id)
            return &c;
    return nullptr;
}

void MockTelephony::publish()
{
    Q_EMIT statusChanged(m_status);
}

void MockTelephony::dial(const QString &number)
{
    if (!m_status.available || m_status.lock != QLatin1String("none") || number.trimmed().isEmpty())
        return;
    CallInfo c;
    c.id = QStringLiteral("mock-call-%1").arg(m_nextCall++);
    c.number = number.trimmed();
    c.state = QStringLiteral("dialing");
    c.direction = QStringLiteral("outgoing");
    c.startedAt = QDateTime::currentDateTime();
    m_calls.append(c);
    Q_EMIT callChanged(c);
}

void MockTelephony::incoming(const QString &number, const QString &name)
{
    // Like the network: a call arriving while another one is live is "waiting".
    bool live = false;
    for (const CallInfo &o : std::as_const(m_calls))
        live |= o.state == QLatin1String("active") || o.state == QLatin1String("held")
                || o.state == QLatin1String("dialing");
    CallInfo c;
    c.id = QStringLiteral("mock-call-%1").arg(m_nextCall++);
    c.number = number;
    c.name = name;
    c.state = live ? QStringLiteral("waiting") : QStringLiteral("ringing");
    c.direction = QStringLiteral("incoming");
    c.startedAt = QDateTime::currentDateTime();
    m_calls.append(c);
    Q_EMIT callChanged(c);
}

void MockTelephony::accept(const QString &callId)
{
    CallInfo *c = find(callId);
    if (!c)
        return;
    // ModemManager only lets Call.Accept answer a call that is RINGING_IN; a waiting
    // call has to go through HoldAndAccept / HangupAndAccept.
    if (c->state != QLatin1String("ringing")) {
        Q_EMIT callActionFailed(QStringLiteral("accept"), callId);
        return;
    }
    c->state = QStringLiteral("active");
    Q_EMIT callChanged(*c);
}

void MockTelephony::acceptWaiting(const QString &callId, bool endActive)
{
    CallInfo *c = find(callId);
    if (!c || c->state != QLatin1String("waiting")) {
        Q_EMIT callActionFailed(QStringLiteral("accept"), callId);
        return;
    }
    QStringList toEnd;
    for (CallInfo &o : m_calls) {
        if (o.state != QLatin1String("active") && o.state != QLatin1String("dialing"))
            continue;
        if (endActive)
            toEnd << o.id;
        else {
            o.state = QStringLiteral("held");
            Q_EMIT callChanged(o);
        }
    }
    for (const QString &id : std::as_const(toEnd)) {
        for (int i = 0; i < m_calls.size(); ++i)
            if (m_calls.at(i).id == id) {
                m_calls.removeAt(i);
                Q_EMIT callEnded(id);
                break;
            }
    }
    c = find(callId);
    c->state = QStringLiteral("active");
    Q_EMIT callChanged(*c);
}

void MockTelephony::endCall(const QString &id)
{
    for (int i = 0; i < m_calls.size(); ++i) {
        if (m_calls.at(i).id != id)
            continue;
        m_calls.removeAt(i);
        Q_EMIT callEnded(id);
        break;
    }
    // A held call comes back when the active one ends and nothing else is going on.
    bool anyLive = false;
    for (const CallInfo &c : std::as_const(m_calls))
        anyLive |= c.state == QLatin1String("active") || c.state == QLatin1String("dialing")
                   || c.state == QLatin1String("ringing");
    if (!anyLive) {
        // A waiting call starts ringing for real once the line is free.
        for (CallInfo &c : m_calls)
            if (c.state == QLatin1String("waiting")) {
                c.state = QStringLiteral("ringing");
                Q_EMIT callChanged(c);
                return;
            }
    }
    if (!anyLive)
        for (CallInfo &c : m_calls)
            if (c.state == QLatin1String("held")) {
                c.state = QStringLiteral("active");
                Q_EMIT callChanged(c);
                break;
            }
}

void MockTelephony::hangup(const QString &callId)
{
    endCall(callId);
}

bool MockTelephony::hold(const QString &callId, bool on)
{
    CallInfo *c = find(callId);
    if (!c)
        return false;
    if (on && c->state == QLatin1String("active")) {
        c->state = QStringLiteral("held");
        // Swap: a call that was already parked comes back.
        for (CallInfo &o : m_calls)
            if (o.id != callId && o.state == QLatin1String("held")) {
                o.state = QStringLiteral("active");
                Q_EMIT callChanged(o);
                break;
            }
    } else if (!on && c->state == QLatin1String("held"))
        c->state = QStringLiteral("active");
    else
        return false;
    Q_EMIT callChanged(*c);
    return true;
}

void MockTelephony::sendDtmf(const QString &callId, const QString &tones)
{
    CallInfo *c = find(callId);
    if (c && c->state == QLatin1String("active"))
        m_dtmf << tones;
}

bool MockTelephony::remoteAnswer()
{
    for (CallInfo &c : m_calls) {
        if (c.state == QLatin1String("dialing")) {
            c.state = QStringLiteral("active");
            Q_EMIT callChanged(c);
            return true;
        }
    }
    return false;
}

bool MockTelephony::remoteHangup()
{
    // Whoever is "current": ringing, dialing, active, held.
    for (const char *state : {"ringing", "dialing", "active", "held"})
        for (const CallInfo &c : std::as_const(m_calls))
            if (c.state == QLatin1String(state)) {
                endCall(c.id);
                return true;
            }
    return false;
}

void MockTelephony::sendSms(const QString &number, const QString &text)
{
    if (!m_status.available || number.trimmed().isEmpty() || text.isEmpty())
        return;
    SmsInfo s;
    s.id = QStringLiteral("mock-sms-%1").arg(m_nextSms++);
    s.number = number.trimmed();
    s.text = text;
    s.time = QDateTime::currentDateTime();
    s.incoming = false;
    s.state = QStringLiteral("sent");
    Q_EMIT smsChanged(s);
}

void MockTelephony::incomingSms(const QString &number, const QString &text)
{
    SmsInfo s;
    s.id = QStringLiteral("mock-sms-%1").arg(m_nextSms++);
    s.number = number;
    s.text = text;
    s.time = QDateTime::currentDateTime();
    s.incoming = true;
    s.fresh = true;
    Q_EMIT smsChanged(s);
}

void MockTelephony::deleteSms(const QString &id)
{
    Q_EMIT smsDeleted(id);
}

void MockTelephony::finish(quint64 request, bool ok)
{
    const QString lock = m_status.lock;
    const int retries = lock == QLatin1String("pin") ? m_status.pinRetries
                      : lock == QLatin1String("puk") ? m_status.pukRetries : -1;
    // Asynchronous like the real thing: callers never see the answer inline.
    QMetaObject::invokeMethod(this, [this, request, ok, lock, retries] {
        Q_EMIT unlockFinished(request, ok, lock, retries);
    }, Qt::QueuedConnection);
}

void MockTelephony::unlock(quint64 request, bool puk, const QString &code, const QString &newPin)
{
    const QString lock = m_status.lock;
    if (lock == QLatin1String("none")) {
        finish(request, true);
        return;
    }
    if (lock == QLatin1String("blocked")) {
        finish(request, false);
        return;
    }
    if (!puk && lock == QLatin1String("pin")) {
        if (code == kPin) {
            m_status.lock = QStringLiteral("none");
            m_status.pinRetries = 3;
            publish();
            finish(request, true);
            return;
        }
        m_status.pinRetries = qMax(0, m_status.pinRetries - 1);
        if (m_status.pinRetries == 0)
            m_status.lock = QStringLiteral("puk");
        publish();
        finish(request, false);
        return;
    }
    if (puk && lock == QLatin1String("puk")) {
        const bool pinOk = newPin.size() >= 4 && newPin.size() <= 8;
        if (code == kPuk && pinOk) {
            m_status.lock = QStringLiteral("none");
            m_status.pinRetries = 3;
            m_status.pukRetries = 10;
            publish();
            finish(request, true);
            return;
        }
        m_status.pukRetries = qMax(0, m_status.pukRetries - (code == kPuk ? 0 : 1));
        if (m_status.pukRetries == 0)
            m_status.lock = QStringLiteral("blocked");
        publish();
        finish(request, false);
        return;
    }
    // PIN given while a PUK is wanted (or vice versa): rejected, nothing is spent.
    finish(request, false);
}

void MockTelephony::setSignal(qreal quality)
{
    m_status.signal = qBound<qreal>(0, quality, 1);
    publish();
}

void MockTelephony::setModemPresent(bool present)
{
    m_status.available = present;
    publish();
}

void MockTelephony::setSimPresent(bool present)
{
    m_status.simPresent = present;
    publish();
}

void MockTelephony::setSim(const QString &lock, int pinRetries, int pukRetries)
{
    m_status.lock = lock;
    m_status.pinRetries = pinRetries;
    m_status.pukRetries = pukRetries;
    publish();
}

void MockTelephony::setModem(const QVariantMap &state)
{
    auto has = [&](const char *k) { return state.contains(QLatin1String(k)); };
    if (has("available"))
        m_status.available = state.value(QStringLiteral("available")).toBool();
    if (has("simPresent"))
        m_status.simPresent = state.value(QStringLiteral("simPresent")).toBool();
    if (has("operatorName"))
        m_status.operatorName = state.value(QStringLiteral("operatorName")).toString();
    if (has("technology"))
        m_status.technology = state.value(QStringLiteral("technology")).toString();
    if (has("roaming"))
        m_status.roaming = state.value(QStringLiteral("roaming")).toBool();
    publish();
}

void MockTelephony::reset()
{
    const QList<CallInfo> calls = m_calls;
    m_calls.clear();
    for (const CallInfo &c : calls)
        Q_EMIT callEnded(c.id);
    m_dtmf.clear();
    m_status = defaults();
    publish();
}
