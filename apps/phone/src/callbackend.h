#pragma once
#include <QObject>
#include <QString>

// What the call engine needs from a telephony service. Two implementations: MockCallBackend
// (always compiled, simulates calls) and ModemCallBackend (ModemManagerQt Voice, optional).
class CallBackend : public QObject
{
    Q_OBJECT
public:
    // Same numbering as CallEngine::State.
    enum State { Idle, Dialing, Ringing, Active, Held, Ended };

    using QObject::QObject;
    virtual bool available() const = 0;
    virtual bool canHold() const { return false; }
    virtual void dial(const QString &number) = 0;
    virtual void hangup() = 0;
    virtual void sendDtmf(const QString &digit) = 0;
    virtual void setMuted(bool) {}
    virtual void setSpeaker(bool) {}
    virtual void setHeld(bool) {}
    // Mute / speaker are owned by the audio daemon; without it the buttons are disabled.
    virtual bool audioAvailable() const { return true; }

signals:
    // The one current call changed (state Idle: nothing is going on).
    void callChanged(int state, const QString &number, bool incoming);
    // A dial attempt did not work out (no SIM, no service, modem error). No call exists.
    void failed(const QString &number, const QString &reason);
    void availableChanged();
    // The real microphone / speaker state, reported by the audio daemon (or the mock).
    void micChanged(bool muted);
    void speakerChanged(bool on);
};

// Simulated telephony: dialing -> ringing -> active after `delay` ms per stage.
class MockCallBackend : public CallBackend
{
    Q_OBJECT
public:
    explicit MockCallBackend(QObject *parent = nullptr);
    bool available() const override { return true; }
    bool canHold() const override { return m_canHold; }
    void setCanHold(bool on) { m_canHold = on; }
    void dial(const QString &number) override;
    void hangup() override;
    void sendDtmf(const QString &digit) override { m_sent += digit; }
    void setHeld(bool held) override;
    void setMuted(bool m) override { m_muted = m; emit micChanged(m); }
    void setSpeaker(bool s) override { m_speaker = s; emit speakerChanged(s); }

    void setDelay(int ms) { m_delay = ms; }
    // A call that was started (or answered) elsewhere, e.g. by the shell: reflect it as active.
    void remoteCall(const QString &number, bool incoming);
    void remoteHangup();
    // An incoming call that still rings (the shell shows it; we only notice it).
    void remoteRing(const QString &number);

    QString sent() const { return m_sent; }
    bool muted() const { return m_muted; }
    bool speaker() const { return m_speaker; }

private:
    void set(State s);
    int m_delay = 900;
    State m_state = Idle;
    QString m_number;
    bool m_incoming = false;
    QString m_sent;
    bool m_muted = false;
    bool m_speaker = false;
    int m_gen = 0;   // invalidates pending stage timers
    bool m_canHold = true;
};
