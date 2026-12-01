#pragma once
#include <QElapsedTimer>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class CallBackend;
class MockCallBackend;

// The one call the app knows about: drives the call screen. Talks to ModemManager (Voice) on a
// device and to a simulation under TESSERA_MOCK=1. A call started or answered elsewhere (by the
// shell) shows up here too, as soon as it is active.
class CallEngine : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(State state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString number READ number NOTIFY numberChanged)
    Q_PROPERTY(bool incoming READ incoming NOTIFY numberChanged)
    Q_PROPERTY(int duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(bool speaker READ speaker WRITE setSpeaker NOTIFY speakerChanged)
    Q_PROPERTY(bool held READ held NOTIFY stateChanged)
    Q_PROPERTY(bool canHold READ canHold NOTIFY stateChanged)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool audioAvailable READ audioAvailable NOTIFY availableChanged)
    Q_PROPERTY(QString failure READ failure NOTIFY failureChanged)
    Q_PROPERTY(bool present READ present NOTIFY stateChanged)
    Q_PROPERTY(QString dtmf READ dtmf NOTIFY dtmfChanged)
    Q_PROPERTY(QString lastTone READ lastTone NOTIFY toneRequested)
    Q_PROPERTY(int mockDelay READ mockDelay WRITE setMockDelay NOTIFY mockDelayChanged)
    // The shell draws the in-call UI (TESSERA_SHELL_CALL_UI=1, set by the shell for the apps it
    // launches): then the app only dials and never presents its own call screen.
    Q_PROPERTY(bool shellCallUi READ shellCallUi WRITE setShellCallUi NOTIFY shellCallUiChanged)
    // How long "Call Ended" stays up before the call is gone (ms).
    Q_PROPERTY(int endedHold READ endedHold CONSTANT)
public:
    enum State { Idle, Dialing, Ringing, Active, Held, Ended };
    Q_ENUM(State)

    explicit CallEngine(QObject *parent = nullptr);
    ~CallEngine() override;

    State state() const { return m_state; }
    QString number() const { return m_number; }
    bool incoming() const { return m_incoming; }
    int duration() const { return m_duration; }
    bool muted() const { return m_muted; }
    bool speaker() const { return m_speaker; }
    bool held() const { return m_state == Held; }
    bool canHold() const;
    bool available() const;
    bool audioAvailable() const;
    QString failure() const { return m_failure; }
    // Tests: run the engine on another backend (not owned).
    void useBackend(CallBackend *b);
    // The call screen is up: any call that is dialing, active, held or just ended. An incoming
    // call that still rings is the shell's business, not ours.
    bool present() const;
    QString dtmf() const { return m_dtmf; }
    QString lastTone() const { return m_lastTone; }
    int mockDelay() const { return m_mockDelay; }
    void setMockDelay(int ms);
    bool shellCallUi() const { return m_shellCallUi; }
    void setShellCallUi(bool on);
    int endedHold() const { return kEndedHoldMs; }
    static constexpr int kEndedHoldMs = 1200;
    void setMuted(bool on);
    void setSpeaker(bool on);

    Q_INVOKABLE bool dial(const QString &number);
    Q_INVOKABLE void hangup();
    Q_INVOKABLE void toggleHold();
    // A keypad digit (0-9 * #): plays the local tone hook and, in a call, sends it to the network.
    Q_INVOKABLE void sendDtmf(const QString &digit);
    // Hook for the audio side: emitted for every key press (keypad or in-call).
    Q_INVOKABLE void playTone(const QString &digit);
    // Mock only: pretend the shell placed / answered a call.
    Q_INVOKABLE void simulateRemoteCall(const QString &number, bool incoming = false);
    Q_INVOKABLE void simulateIncomingRing(const QString &number);
    Q_INVOKABLE void simulateRemoteHangup();
    // Mock only: a modem that cannot hold a single call (the Hold button is disabled then).
    Q_INVOKABLE void simulateHoldSupport(bool on);

signals:
    void stateChanged();
    void numberChanged();
    void durationChanged();
    void mutedChanged();
    void speakerChanged();
    void dtmfChanged();
    void toneRequested(const QString &digit);
    void mockDelayChanged();
    void shellCallUiChanged();
    void availableChanged();
    void failureChanged();
    // A call is over. answered = it reached Active; duration in seconds; start in ms since epoch.
    void callFinished(const QString &number, bool incoming, bool answered, int duration, qint64 start);

private:
    void onCall(int state, const QString &number, bool incoming);
    void showFailure(const QString &number, const QString &reason);
    void tick();
    CallBackend *m_backend = nullptr;
    MockCallBackend *m_mock = nullptr;
    State m_state = Idle;
    QString m_number;
    bool m_incoming = false;
    bool m_answered = false;
    int m_duration = 0;
    bool m_muted = false;
    bool m_speaker = false;
    QString m_dtmf;
    QString m_failure;
    qint64 m_startMs = 0;
    QString m_lastTone;
    int m_mockDelay = 900;
    bool m_shellCallUi = false;
    QElapsedTimer m_clock;
    QTimer m_ticker;
    QTimer m_resetTimer;
};
