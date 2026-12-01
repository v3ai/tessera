#include "callbackend.h"

#include <QTimer>

MockCallBackend::MockCallBackend(QObject *parent)
    : CallBackend(parent)
{
}

void MockCallBackend::set(State s)
{
    m_state = s;
    emit callChanged(s, m_number, m_incoming);
}

void MockCallBackend::dial(const QString &number)
{
    if (m_state != Idle && m_state != Ended)
        return;
    m_number = number;
    m_incoming = false;
    m_sent.clear();
    setMuted(false);
    setSpeaker(false);
    const int gen = ++m_gen;
    set(Dialing);
    QTimer::singleShot(m_delay, this, [this, gen] {
        if (gen != m_gen)
            return;
        set(Ringing);
        QTimer::singleShot(m_delay * 2, this, [this, gen] {
            if (gen == m_gen)
                set(Active);
        });
    });
}

void MockCallBackend::hangup()
{
    if (m_state == Idle || m_state == Ended)
        return;
    ++m_gen;
    set(Ended);
}

void MockCallBackend::setHeld(bool held)
{
    if (held && m_state == Active)
        set(Held);
    else if (!held && m_state == Held)
        set(Active);
}

void MockCallBackend::remoteCall(const QString &number, bool incoming)
{
    ++m_gen;
    m_number = number;
    m_incoming = incoming;
    m_sent.clear();
    set(Active);
}

void MockCallBackend::remoteHangup()
{
    hangup();
}

void MockCallBackend::remoteRing(const QString &number)
{
    ++m_gen;
    m_number = number;
    m_incoming = true;
    m_sent.clear();
    set(Ringing);
}
