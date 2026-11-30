#pragma once
#include <QDBusMessage>

#include "callbackend.h"

// ModemManager Voice through ModemManagerQt, microphone / speaker through callaudiod. Built with
// PHONE_HAVE_MM when KF6ModemManagerQt is installed; without it the backend reports "unavailable"
// and the app degrades to a keypad that cannot place calls.
//
// Every call is tracked by its object path. The one "current" call that the engine sees is chosen
// by priority (active, held, dialing, ringing) and a waiting / second incoming call never replaces
// a call in progress. Modems that come and go (reprobe, ModemManager restart) are followed.
class ModemCallBackend : public CallBackend
{
    Q_OBJECT
public:
    explicit ModemCallBackend(QObject *parent = nullptr);
    ~ModemCallBackend() override;
    bool available() const override;
    void dial(const QString &number) override;
    void hangup() override;
    void sendDtmf(const QString &digit) override;
    void setMuted(bool on) override;
    void setSpeaker(bool on) override;
    bool audioAvailable() const override;

private slots:
    void onAudioProperties(const QDBusMessage &msg);

private:
    void refreshAudio();
    void audioCall(const char *method, bool arg, bool isMic);
    struct Impl;
    Impl *d;
};
