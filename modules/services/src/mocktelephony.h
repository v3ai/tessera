// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "telephonybackend.h"

#include <QList>
#include <QStringList>
#include <QVariantMap>

// Scriptable in-memory telephony (TESSERA_MOCK=1, tests, screenshots).
// SIM secrets: PIN "1234", PUK "12345678".
class MockTelephony : public TelephonyBackend
{
    Q_OBJECT
public:
    explicit MockTelephony(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("mock"); }
    void start() override;
    void dial(const QString &number) override;
    void accept(const QString &callId) override;
    void hangup(const QString &callId) override;
    bool hold(const QString &callId, bool on) override;
    bool singleCallHold() const override { return true; }
    void acceptWaiting(const QString &callId, bool endActive) override;
    void sendDtmf(const QString &callId, const QString &tones) override;
    void sendSms(const QString &number, const QString &text) override;
    void deleteSms(const QString &id) override;
    void unlock(quint64 request, bool puk, const QString &code, const QString &newPin) override;

    // Script hooks (used through Telephony::simulate*).
    void incoming(const QString &number, const QString &name);
    bool remoteAnswer();
    bool remoteHangup();
    void incomingSms(const QString &number, const QString &text);
    void setSignal(qreal quality);
    void setModemPresent(bool present);
    void setSimPresent(bool present);
    void setSim(const QString &lock, int pinRetries, int pukRetries);
    // {available, simPresent, operatorName, technology, roaming}: any subset.
    void setModem(const QVariantMap &state);
    void reset();
    QString dtmfLog() const { return m_dtmf.join(QString()); }
    ModemStatus status() const { return m_status; }

private:
    CallInfo *find(const QString &id);
    void publish();
    void finish(quint64 request, bool ok);
    void endCall(const QString &id);

    ModemStatus m_status;
    QList<CallInfo> m_calls;
    QStringList m_dtmf;
    int m_nextCall = 1;
    int m_nextSms = 1;
};
