#include "modemcallbackend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDebug>

#ifdef PHONE_HAVE_MM
#include <ModemManagerQt/Call>
#include <ModemManagerQt/Manager>
#include <ModemManagerQt/ModemDevice>
#include <ModemManagerQt/ModemVoice>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#endif

namespace {
void callAudio(const char *method, bool arg)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.mobian_project.CallAudio"),
                                                    QStringLiteral("/org/mobian_project/CallAudio"),
                                                    QStringLiteral("org.mobian_project.CallAudio"),
                                                    QLatin1String(method));
    m << arg;
    bus.asyncCall(m);   // fire and forget: no callaudiod, no routing
}
} // namespace

#ifdef PHONE_HAVE_MM

struct ModemCallBackend::Impl {
    ModemCallBackend *q = nullptr;
    QList<ModemManager::ModemVoice::Ptr> voices;
    ModemManager::Call::Ptr call;

    static int mapState(MMCallState s)
    {
        switch (s) {
        case MM_CALL_STATE_DIALING: return Dialing;
        case MM_CALL_STATE_RINGING_OUT:
        case MM_CALL_STATE_RINGING_IN:
        case MM_CALL_STATE_WAITING: return Ringing;
        case MM_CALL_STATE_ACTIVE: return Active;
        case MM_CALL_STATE_HELD: return Held;
        case MM_CALL_STATE_TERMINATED: return Ended;
        default: return Idle;
        }
    }

    void report()
    {
        if (!call) {
            emit q->callChanged(Idle, QString(), false);
            return;
        }
        const bool incoming = call->direction() == MM_CALL_DIRECTION_INCOMING;
        emit q->callChanged(mapState(call->state()), call->number(), incoming);
    }

    void track(const ModemManager::Call::Ptr &c)
    {
        if (!c || (call && call->uni() == c->uni()))
            return;
        if (call && call->state() != MM_CALL_STATE_TERMINATED && c->state() == MM_CALL_STATE_TERMINATED)
            return;   // an old finished call showing up in the list: ignore
        call = c;
        connect(c.data(), &ModemManager::Call::stateChanged, q, [this, c] { if (call == c) report(); });
        connect(c.data(), &ModemManager::Call::numberChanged, q, [this, c] { if (call == c) report(); });
        report();
    }

    void attach(const ModemManager::ModemDevice::Ptr &dev)
    {
        auto voice = dev->interface(ModemManager::ModemDevice::VoiceInterface).objectCast<ModemManager::ModemVoice>();
        if (!voice)
            return;
        for (const auto &v : std::as_const(voices))
            if (v->uni() == voice->uni())
                return;
        voices << voice;
        connect(voice.data(), &ModemManager::ModemVoice::callAdded, q, [this, voice](const QString &uni) {
            track(voice->findCall(uni));
        });
        for (const auto &c : voice->calls())
            if (c->state() != MM_CALL_STATE_TERMINATED)
                track(c);
    }

    void scan()
    {
        for (const auto &dev : ModemManager::modemDevices()) {
            attach(dev);
            connect(dev.data(), &ModemManager::ModemDevice::interfaceAdded, q, [this, dev] { attach(dev); },
                    Qt::UniqueConnection);
        }
    }
};

ModemCallBackend::ModemCallBackend(QObject *parent)
    : CallBackend(parent), d(new Impl)
{
    d->q = this;
    d->scan();
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemAdded, this, [this] { d->scan(); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::serviceAppeared, this, [this] { d->scan(); });
}

ModemCallBackend::~ModemCallBackend() { delete d; }

bool ModemCallBackend::available() const { return !d->voices.isEmpty(); }

void ModemCallBackend::dial(const QString &number)
{
    if (d->voices.isEmpty())
        return;
    auto voice = d->voices.first();
    auto *w = new QDBusPendingCallWatcher(voice->createCall(number), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, voice](QDBusPendingCallWatcher *self) {
        QDBusPendingReply<QDBusObjectPath> r = *self;
        self->deleteLater();
        if (r.isError()) {
            qWarning().noquote() << "phone: createCall failed:" << r.error().message();
            emit callChanged(Ended, QString(), false);
            return;
        }
        auto c = voice->findCall(r.value().path());
        if (!c)
            return;
        d->track(c);
        c->start();
    });
}

void ModemCallBackend::hangup()
{
    if (d->call)
        d->call->hangup();
}

void ModemCallBackend::sendDtmf(const QString &digit)
{
    if (d->call)
        d->call->sendDtmf(digit);
}

#else // no ModemManagerQt at build time

struct ModemCallBackend::Impl {};
ModemCallBackend::ModemCallBackend(QObject *parent) : CallBackend(parent), d(new Impl) {}
ModemCallBackend::~ModemCallBackend() { delete d; }
bool ModemCallBackend::available() const { return false; }
void ModemCallBackend::dial(const QString &) {}
void ModemCallBackend::hangup() {}
void ModemCallBackend::sendDtmf(const QString &) {}

#endif

void ModemCallBackend::setMuted(bool on) { callAudio("MuteMic", on); }
void ModemCallBackend::setSpeaker(bool on) { callAudio("EnableSpeaker", on); }
