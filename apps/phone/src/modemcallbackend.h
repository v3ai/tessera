#pragma once
#include "callbackend.h"

// ModemManager Voice through ModemManagerQt, microphone / speaker through callaudiod. Built with
// PHONE_HAVE_MM when KF6ModemManagerQt is installed; without it the backend reports "unavailable"
// and the app degrades to a keypad that cannot place calls.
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

private:
    struct Impl;
    Impl *d;
};
