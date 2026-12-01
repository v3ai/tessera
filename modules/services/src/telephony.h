// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "callmodel.h"
#include "messagemodel.h"
#include "telephonybackend.h"

#include <QHash>
#include <QJSValue>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class CallAudio;
class MockTelephony;

// Modem / SIM / calls / SMS. Registered in Registry as "Telephony".
//
// Backends: "mock" (TESSERA_MOCK=1, scriptable with simulate*) or "modemmanager"
// (org.freedesktop.ModemManager1 on the system bus). Without a modem the real
// backend reports available:false and every action is a no-op.
class Telephony : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    // --- modem / SIM
    Q_PROPERTY(bool available READ available NOTIFY availableChanged) // a modem is present
    Q_PROPERTY(bool simPresent READ simPresent NOTIFY simPresentChanged)
    Q_PROPERTY(bool simLocked READ simLocked NOTIFY lockStateChanged) // PIN or PUK required
    Q_PROPERTY(QString lockState READ lockState NOTIFY lockStateChanged) // "none" | "pin" | "puk" | "blocked"
    Q_PROPERTY(int pinRetries READ pinRetries NOTIFY lockStateChanged) // -1 unknown
    Q_PROPERTY(int pukRetries READ pukRetries NOTIFY lockStateChanged)
    Q_PROPERTY(QString operatorName READ operatorName NOTIFY operatorNameChanged)
    Q_PROPERTY(qreal signalStrength READ signalStrength NOTIFY signalStrengthChanged) // 0..1
    Q_PROPERTY(int signalBars READ signalBars NOTIFY signalStrengthChanged)           // 0..4
    Q_PROPERTY(QString technology READ technology NOTIFY technologyChanged)
    Q_PROPERTY(bool roaming READ roaming NOTIFY roamingChanged)
    // --- calls
    Q_PROPERTY(QString callState READ callState NOTIFY callStateChanged) // "idle" | "ringing" | "dialing" | "active" | "held"
    Q_PROPERTY(CallModel *calls READ calls CONSTANT)
    Q_PROPERTY(QString currentNumber READ currentNumber NOTIFY currentCallChanged) // number of the call the UI shows
    Q_PROPERTY(QString currentName READ currentName NOTIFY currentCallChanged)
    Q_PROPERTY(int callDuration READ callDuration NOTIFY callDurationChanged) // s, current call
    Q_PROPERTY(bool onHold READ onHold NOTIFY callStateChanged)
    // The full-screen in-call screen is parked (minimised): only the status bar pill shows the
    // call and the user can use the phone. Cleared when the call ends or another one rings.
    Q_PROPERTY(bool callScreenParked READ callScreenParked NOTIFY callScreenParkedChanged)
    // The connected call can be put on hold (ModemManager: only with a second call to swap to).
    Q_PROPERTY(bool canHold READ canHold NOTIFY callsChanged)
    // An active and a held call exist: the hold button swaps them.
    Q_PROPERTY(bool swapAvailable READ swapAvailable NOTIFY callsChanged)
    // The ringing call arrived while another one is live (call waiting): answering needs a choice.
    Q_PROPERTY(bool callWaiting READ callWaiting NOTIFY callsChanged)
    Q_PROPERTY(bool speaker READ speaker NOTIFY audioChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY audioChanged)
    Q_PROPERTY(bool callAudioAvailable READ callAudioAvailable NOTIFY audioChanged) // callaudiod is running
    // --- SMS
    Q_PROPERTY(MessageModel *messages READ messages CONSTANT)
    Q_PROPERTY(ThreadModel *threads READ threads CONSTANT)
    Q_PROPERTY(int unreadMessages READ unreadMessages NOTIFY unreadMessagesChanged)

public:
    static Telephony *instance();
    static Telephony *create(QQmlEngine *, QJSEngine *);
    ~Telephony() override;

    QString backend() const { return m_backendName; }
    bool available() const { return m_status.available; }
    bool simPresent() const { return m_status.simPresent; }
    bool simLocked() const { return m_status.lock != QLatin1String("none"); }
    QString lockState() const { return m_status.lock; }
    int pinRetries() const { return m_status.pinRetries; }
    int pukRetries() const { return m_status.pukRetries; }
    QString operatorName() const { return m_status.operatorName; }
    qreal signalStrength() const { return m_status.signal; }
    int signalBars() const { return barsFor(m_status.signal); }
    QString technology() const { return m_status.technology; }
    bool roaming() const { return m_status.roaming; }
    QString callState() const { return m_callState; }
    CallModel *calls() const { return m_calls; }
    QString currentNumber() const;
    QString currentName() const;
    int callDuration() const;
    bool onHold() const { return m_callState == QLatin1String("held"); }
    bool callScreenParked() const { return m_callScreenParked; }
    bool canHold() const;
    bool swapAvailable() const;
    bool callWaiting() const;
    bool speaker() const;
    bool muted() const;
    bool callAudioAvailable() const;
    MessageModel *messages() const { return m_messages; }
    ThreadModel *threads() const { return m_threads; }
    int unreadMessages() const { return m_messages->unread(); }

    // Signal bars (0..4) for a 0..1 quality.
    static int barsFor(qreal quality);

    // ---- calls
    Q_INVOKABLE void dial(const QString &number);
    // Answer the ringing call. A waiting call parks the live call (Hold & Accept).
    Q_INVOKABLE void accept();
    // Answer a waiting call by ending the live one (End & Accept) or parking it.
    Q_INVOKABLE void acceptWaiting(bool endActive);
    // End the current call: reject when ringing, cancel when dialing, hang up when active.
    Q_INVOKABLE void hangup();
    Q_INVOKABLE void hangupCall(const QString &callId);
    // Hold / resume the connected call. Returns false when the modem cannot hold.
    Q_INVOKABLE bool hold(bool on = true);
    Q_INVOKABLE void sendDtmf(const QString &tones);
    // Minimise / bring back the shell's in-call screen (only while a call that is not ringing exists).
    Q_INVOKABLE void parkCallScreen();
    Q_INVOKABLE void unparkCallScreen();
    Q_INVOKABLE void setSpeaker(bool on);
    Q_INVOKABLE void setMuted(bool on);

    // ---- SIM. Both deliver {ok, lock, retries} to `callback` (optional) and
    // through unlockFinished. `retries` is what is left for the lock still asked.
    Q_INVOKABLE void unlockPin(const QString &pin, const QJSValue &callback = QJSValue());
    Q_INVOKABLE void unlockPuk(const QString &puk, const QString &newPin, const QJSValue &callback = QJSValue());

    // ---- SMS
    Q_INVOKABLE void sendSms(const QString &number, const QString &text);
    Q_INVOKABLE void deleteMessage(const QString &id);
    Q_INVOKABLE void deleteThread(const QString &number);
    Q_INVOKABLE void markThreadRead(const QString &number);
    // Messages (oldest first) of the conversation with `number`. Live; owned by Telephony.
    Q_INVOKABLE QAbstractItemModel *conversation(const QString &number);

    // ---- mock only (return false on a real backend). Drive state in tests / screenshots.
    Q_INVOKABLE bool simulateIncomingCall(const QString &number, const QString &name = QString());
    Q_INVOKABLE bool simulateRemoteAnswer();   // the party we are dialing picks up
    Q_INVOKABLE bool simulateRemoteHangup();   // the other side ends the current call
    Q_INVOKABLE bool simulateSms(const QString &number, const QString &text);
    Q_INVOKABLE bool simulateSignal(qreal quality);
    Q_INVOKABLE bool simulateModemPresent(bool present); // false = no modem (available:false)
    Q_INVOKABLE bool simulateSimPresent(bool present); // false = empty SIM slot
    Q_INVOKABLE bool simulateSim(const QString &lock, int pinRetries = 3, int pukRetries = 10);
    // Any of {available, simPresent, operatorName, technology, roaming}.
    Q_INVOKABLE bool simulateModem(const QVariantMap &state);
    Q_INVOKABLE bool advanceClock(int ms);     // call duration clock
    Q_INVOKABLE QString dtmfSent() const;      // tones sent on the mock call, concatenated
    Q_INVOKABLE bool resetMock();              // back to the defaults (tests)

    // ---- shared call log (apps-comm S-2) --------------------------------
    // Every finished call, including rings nobody answered, is appended to
    // `callLogPath` (default $XDG_DATA_HOME/tessera/calls.json; empty in an
    // ephemeral session) as a JSON array, newest last, at most kCallLogMax rows:
    //   { "id": "<start ms>-<number>", "number", "name",
    //     "direction": "out" | "in" | "missed", "time": start ms, "duration": s }
    // The Phone app merges it into Recents (by id).
    Q_INVOKABLE QString callLogPath() const { return m_callLogPath; }
    Q_INVOKABLE void setCallLogPath(const QString &path);   // tests / custom location
    Q_INVOKABLE QVariantList callLog() const;                // the file's rows
    static constexpr int kCallLogMax = 500;

    // Run the facade on another backend (tests: a MmTelephony on a private bus).
    // Resets all state; the previous backend is deleted.
    void setBackend(TelephonyBackend *backend);

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void simPresentChanged();
    void lockStateChanged();
    void operatorNameChanged();
    void signalStrengthChanged();
    void technologyChanged();
    void roamingChanged();
    void callStateChanged();
    void callScreenParkedChanged();
    void callsChanged();       // any change to the set of calls or their states
    // A call action was refused by the modem (action: "accept" | "hold"): reset the UI.
    void callActionFailed(const QString &action);
    void currentCallChanged();
    void callDurationChanged();
    void audioChanged();
    void unreadMessagesChanged();
    void unlockFinished(const QVariantMap &result);
    // A call started ringing / a message arrived: for banners, ringtones, haptics.
    void incomingCall(const QString &number, const QString &name);
    void messageReceived(const QString &number, const QString &text);
    void callEnded(const QString &number, int duration, bool incoming, bool answered);

private:
    explicit Telephony(QObject *parent = nullptr);
    void onStatus(const ModemStatus &s);
    void onCall(const CallInfo &c);
    void onCallEnded(const QString &id);
    void onSms(const SmsInfo &s);
    void onUnlock(quint64 req, bool ok, const QString &lock, int retries);
    void recomputeCallState();
    int currentRow() const;
    MockTelephony *mock() const;
    void unlock(bool puk, const QString &code, const QString &pin, const QJSValue &cb);
    void syncAudioToCall();

    TelephonyBackend *m_backend = nullptr;
    QString m_backendName;
    ModemStatus m_status;
    QString m_callState = QStringLiteral("idle");
    QString m_currentId;
    bool m_callScreenParked = false;
    int m_lastDuration = 0;
    CallModel *m_calls;
    MessageModel *m_messages;
    ThreadModel *m_threads;
    CallAudio *m_audio;
    QHash<QString, ConversationModel *> m_conversations;
    QHash<quint64, QJSValue> m_unlockCallbacks;
    QHash<QString, bool> m_answered; // call id -> was ever connected
    QString m_callLogPath;
    void appendCallLog(const CallInfo &info, int duration, bool answered);
    quint64 m_nextRequest = 1;
};
