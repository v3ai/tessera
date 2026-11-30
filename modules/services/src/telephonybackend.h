// SPDX-License-Identifier: GPL-3.0-or-later
// Backend interface behind the Telephony facade. Two implementations:
// MockTelephony (scriptable, TESSERA_MOCK=1) and MmTelephony (ModemManager over D-Bus).
#pragma once

#include <QDateTime>
#include <QObject>
#include <QString>

struct ModemStatus
{
    bool available = false;      // a modem object exists
    bool simPresent = false;
    QString lock = QStringLiteral("none"); // "none" | "pin" | "puk" | "blocked" ("network": other lock, not user-fixable)
    int pinRetries = -1;         // -1 unknown
    int pukRetries = -1;
    QString operatorName;
    QString technology;          // "GSM" "3G" "LTE" "5G" ... or empty
    qreal signal = 0;            // 0..1 (modem signal quality)
    bool roaming = false;
};

struct CallInfo
{
    QString id;
    QString number;
    QString name;
    // dialing | ringing | waiting (rings while another call is live) | active | held | ended
    QString state = QStringLiteral("dialing");
    QString direction = QStringLiteral("outgoing"); // incoming | outgoing
    QDateTime startedAt;
};

struct SmsInfo
{
    QString id;
    QString number;
    QString text;
    QDateTime time;
    bool incoming = true;
    bool fresh = false;          // arrived while running -> unread
    QString state = QStringLiteral("received"); // received | sending | sent | failed
};

class TelephonyBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual QString name() const = 0;
    virtual void start() = 0; // connect and emit the initial state

    virtual void dial(const QString &number) = 0;
    virtual void accept(const QString &callId) = 0;
    virtual void hangup(const QString &callId) = 0;
    // Put the (active) call on hold / resume it. Returns false when unsupported.
    virtual bool hold(const QString &callId, bool on) = 0;
    // True when one call alone can be put on hold (ModemManager: only with a second call).
    virtual bool singleCallHold() const { return false; }
    // Answer a *waiting* call (another call is live): park the live one (endActive=false)
    // or end it. Plain accept() is refused for waiting calls by ModemManager.
    virtual void acceptWaiting(const QString &callId, bool endActive) = 0;
    virtual void sendDtmf(const QString &callId, const QString &tones) = 0;
    virtual void sendSms(const QString &number, const QString &text) = 0;
    virtual void deleteSms(const QString &id) = 0;
    // Answer a SIM PIN (puk=false) or PUK (puk=true, with the new PIN) prompt.
    // Reports through unlockFinished(request, ...).
    virtual void unlock(quint64 request, bool puk, const QString &code, const QString &newPin) = 0;

Q_SIGNALS:
    void statusChanged(const ModemStatus &status);
    void callChanged(const CallInfo &call);   // created or changed
    void callEnded(const QString &id);
    void smsChanged(const SmsInfo &sms);
    void smsDeleted(const QString &id);
    void unlockFinished(quint64 request, bool ok, const QString &lock, int retries);
    // A call action (accept / acceptWaiting / hold / hangup / dial) was refused.
    void callActionFailed(const QString &action, const QString &callId);
};
