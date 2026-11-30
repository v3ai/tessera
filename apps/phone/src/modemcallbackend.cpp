#include "modemcallbackend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDebug>
#include <QSet>

#ifdef PHONE_HAVE_MM
#include <ModemManagerQt/Call>
#include <ModemManagerQt/Manager>
#include <ModemManagerQt/ModemDevice>
#include <ModemManagerQt/ModemVoice>
#endif

namespace {
const QString kAudioService = QStringLiteral("org.mobian_project.CallAudio");
const QString kAudioPath = QStringLiteral("/org/mobian_project/CallAudio");
const QString kAudioIface = QStringLiteral("org.mobian_project.CallAudio");
}

#ifdef PHONE_HAVE_MM

struct ModemCallBackend::Impl {
    struct Tracked {
        ModemManager::Call::Ptr call;
        QString voice;
        qint64 seq = 0;
        QList<QMetaObject::Connection> conns;
    };

    ModemCallBackend *q = nullptr;
    QHash<QString, ModemManager::ModemVoice::Ptr> voices;           // by modem path
    QHash<QString, QList<QMetaObject::Connection>> voiceConns;
    QHash<QString, QList<QMetaObject::Connection>> deviceConns;     // by modem path
    QHash<QString, Tracked> calls;                                  // by call path
    qint64 seq = 0;
    QString current, curNumber, lastKey;
    bool curIncoming = false;
    bool dialInFlight = false, pendingHangup = false;
    QString dialNumber;

    // Priority of a call for being "the" call: -1 = not a live call.
    static int prio(MMCallState s, bool incoming)
    {
        switch (s) {
        case MM_CALL_STATE_ACTIVE: return 4;
        case MM_CALL_STATE_HELD: return 3;
        case MM_CALL_STATE_DIALING:
        case MM_CALL_STATE_RINGING_OUT: return 2;
        // A new outgoing call is UNKNOWN until Start() was called: it is a call that is dialing.
        case MM_CALL_STATE_UNKNOWN: return incoming ? -1 : 2;
        case MM_CALL_STATE_RINGING_IN:
        case MM_CALL_STATE_WAITING: return 1;
        default: return -1;
        }
    }
    static int mapState(MMCallState s)
    {
        switch (s) {
        case MM_CALL_STATE_UNKNOWN:
        case MM_CALL_STATE_DIALING: return Dialing;
        case MM_CALL_STATE_RINGING_OUT:
        case MM_CALL_STATE_RINGING_IN:
        case MM_CALL_STATE_WAITING: return Ringing;
        case MM_CALL_STATE_ACTIVE: return Active;
        case MM_CALL_STATE_HELD: return Held;
        default: return Ended;
        }
    }
    static bool incomingOf(const Tracked &t) { return t.call->direction() == MM_CALL_DIRECTION_INCOMING; }
    static bool isDead(const Tracked &t) { return t.call->state() == MM_CALL_STATE_TERMINATED; }

    void forget(const QString &uni)
    {
        const auto it = calls.find(uni);
        if (it == calls.end())
            return;
        for (const auto &c : std::as_const(it->conns))
            QObject::disconnect(c);
        calls.erase(it);
    }

    // Recompute the current call and tell the engine what changed.
    void settle()
    {
        if (!current.isEmpty()) {
            const auto it = calls.constFind(current);
            if (it == calls.constEnd() || isDead(*it)) {
                emit q->callChanged(Ended, curNumber, curIncoming);   // this call is over
                forget(current);
                current.clear();
                lastKey.clear();
            }
        }
        // Never let a ringing / waiting call replace one that is in progress.
        const auto cur = calls.constFind(current);
        const int curPrio = cur == calls.constEnd() ? -1 : prio(cur->call->state(), incomingOf(*cur));
        if (current.isEmpty() || curPrio <= 1) {
            QString best;
            int bestPrio = curPrio;
            qint64 bestSeq = -1;
            for (auto i = calls.constBegin(); i != calls.constEnd(); ++i) {
                if (i.key() == current)
                    continue;
                const int p = prio(i->call->state(), incomingOf(*i));
                if (p < 0)
                    continue;
                if (p > bestPrio || (p == bestPrio && !best.isEmpty() && i->seq > bestSeq)) {
                    best = i.key();
                    bestPrio = p;
                    bestSeq = i->seq;
                }
            }
            if (!best.isEmpty()) {
                current = best;
                lastKey.clear();
                curNumber.clear();
            }
        }
        // Finished calls that never were current are just dropped.
        for (auto i = calls.begin(); i != calls.end();) {
            if (i.key() != current && isDead(*i)) {
                for (const auto &c : std::as_const(i->conns))
                    QObject::disconnect(c);
                i = calls.erase(i);
            } else {
                ++i;
            }
        }
        const auto now = calls.constFind(current);
        if (current.isEmpty() || now == calls.constEnd())
            return;
        curIncoming = incomingOf(*now);
        const QString number = now->call->number();
        if (!number.isEmpty())
            curNumber = number;
        else if (curNumber.isEmpty() && dialInFlight)
            curNumber = dialNumber;
        const int st = mapState(now->call->state());
        const QString key = QString::number(st) + '|' + curNumber + '|' + (curIncoming ? '1' : '0') + '|' + current;
        if (key == lastKey)
            return;
        lastKey = key;
        emit q->callChanged(st, curNumber, curIncoming);
        q->refreshAudio();
    }

    void track(const ModemManager::Call::Ptr &c, const QString &voiceUni)
    {
        if (!c || calls.contains(c->uni()))
            return;
        Tracked t;
        t.call = c;
        t.voice = voiceUni;
        t.seq = ++seq;
        // Weak by design: the lambdas capture nothing of the call, so it is freed with the entry.
        t.conns << connect(c.data(), &ModemManager::Call::stateChanged, q, [this] { settle(); })
                << connect(c.data(), &ModemManager::Call::numberChanged, q, [this] { settle(); });
        calls.insert(c->uni(), t);
        settle();
    }

    void dropCall(const QString &uni)
    {
        if (!calls.contains(uni))
            return;
        if (uni == current) {
            emit q->callChanged(Ended, curNumber, curIncoming);
            current.clear();
            lastKey.clear();
        }
        forget(uni);
        settle();
    }

    void attach(const ModemManager::ModemDevice::Ptr &dev)
    {
        auto voice = dev->interface(ModemManager::ModemDevice::VoiceInterface).objectCast<ModemManager::ModemVoice>();
        if (!voice)
            return;
        const QString uni = dev->uni();
        if (voices.contains(uni))
            return;
        voices.insert(uni, voice);
        QList<QMetaObject::Connection> cs;
        cs << connect(voice.data(), &ModemManager::ModemVoice::callAdded, q, [this, uni](const QString &callUni) {
            const auto v = voices.value(uni);
            if (v)
                track(v->findCall(callUni), uni);
        });
        cs << connect(voice.data(), &ModemManager::ModemVoice::callDeleted, q,
                      [this](const QString &callUni) { dropCall(callUni); });
        voiceConns.insert(uni, cs);
        for (const auto &c : voice->calls())
            if (c->state() != MM_CALL_STATE_TERMINATED)
                track(c, uni);
    }

    void detach(const QString &uni)
    {
        if (!voices.contains(uni))
            return;
        const auto vc = voiceConns.take(uni);
        for (const auto &c : vc)
            QObject::disconnect(c);
        voices.remove(uni);
        // Calls on a modem that is gone are over.
        const auto keys = calls.keys();
        for (const QString &k : keys)
            if (calls.value(k).voice == uni)
                dropCall(k);
        if (dialInFlight && voices.isEmpty()) {
            dialInFlight = false;
            emit q->failed(dialNumber, QStringLiteral("No cellular service"));
        }
    }

    // Make `voices` match what ModemManager has now.
    void sync()
    {
        const bool was = !voices.isEmpty();
        QSet<QString> live;
        for (const auto &dev : ModemManager::modemDevices()) {
            const QString uni = dev->uni();
            if (!deviceConns.contains(uni)) {
                QList<QMetaObject::Connection> cs;
                cs << connect(dev.data(), &ModemManager::ModemDevice::interfaceAdded, q, [this] { sync(); });
                cs << connect(dev.data(), &ModemManager::ModemDevice::interfaceRemoved, q, [this] { sync(); });
                deviceConns.insert(uni, cs);
            }
            if (dev->interface(ModemManager::ModemDevice::VoiceInterface)) {
                live.insert(uni);
                attach(dev);
            }
        }
        const auto have = voices.keys();
        for (const QString &uni : have)
            if (!live.contains(uni))
                detach(uni);
        if (was != !voices.isEmpty())
            emit q->availableChanged();
    }

    void modemGone(const QString &uni)
    {
        const auto dc = deviceConns.take(uni);
        for (const auto &c : dc)
            QObject::disconnect(c);
        detach(uni);
        sync();
    }

    void everythingGone()
    {
        const auto have = voices.keys();
        for (const QString &uni : have)
            detach(uni);
        for (const auto &cs : std::as_const(deviceConns))
            for (const auto &c : cs)
                QObject::disconnect(c);
        deviceConns.clear();
        if (!current.isEmpty())
            dropCall(current);
        emit q->availableChanged();
    }

    static QString reasonFor(const QString &errorName)
    {
        if (errorName.contains(QLatin1String("SimNotInserted")) || errorName.contains(QLatin1String("SimPin")))
            return QStringLiteral("No SIM");
        if (errorName.contains(QLatin1String("NoNetwork")) || errorName.contains(QLatin1String("NetworkNotAllowed"))
            || errorName.contains(QLatin1String("NetworkTimeout")) || errorName.contains(QLatin1String("NetworkNotSupported")))
            return QStringLiteral("No service");
        return QStringLiteral("Call failed");
    }
};

ModemCallBackend::ModemCallBackend(QObject *parent)
    : CallBackend(parent), d(new Impl)
{
    d->q = this;
    d->sync();
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemAdded, this, [this] { d->sync(); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemRemoved, this,
            [this](const QString &uni) { d->modemGone(uni); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::serviceAppeared, this, [this] { d->sync(); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::serviceDisappeared, this, [this] { d->everythingGone(); });
    QDBusConnection::sessionBus().connect(kAudioService, kAudioPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                                          QStringLiteral("PropertiesChanged"), this,
                                          SLOT(onAudioProperties(QDBusMessage)));
}

ModemCallBackend::~ModemCallBackend() { delete d; }

bool ModemCallBackend::available() const { return !d->voices.isEmpty(); }

void ModemCallBackend::dial(const QString &number)
{
    if (d->voices.isEmpty()) {
        emit failed(number, QStringLiteral("No cellular service"));
        return;
    }
    const QString voiceUni = d->voices.keys().first();
    auto voice = d->voices.value(voiceUni);
    d->dialInFlight = true;
    d->pendingHangup = false;
    d->dialNumber = number;
    auto *w = new QDBusPendingCallWatcher(voice->createCall(number), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, voice, voiceUni, number](QDBusPendingCallWatcher *self) {
        QDBusPendingReply<QDBusObjectPath> r = *self;
        self->deleteLater();
        d->dialInFlight = false;
        const bool cancelled = d->pendingHangup;
        d->pendingHangup = false;
        if (r.isError()) {
            qWarning().noquote() << "phone: createCall failed:" << r.error().name() << r.error().message();
            if (!cancelled)
                emit failed(number, Impl::reasonFor(r.error().name()));
            return;
        }
        const QString path = r.value().path();
        if (cancelled) {   // End was tapped before the modem answered: never start it
            voice->deleteCall(path);
            return;
        }
        auto c = voice->findCall(path);
        if (!c) {
            emit failed(number, QStringLiteral("Call failed"));
            return;
        }
        d->track(c, voiceUni);
        auto *s = new QDBusPendingCallWatcher(c->start(), this);
        connect(s, &QDBusPendingCallWatcher::finished, this, [this, number, path, voice](QDBusPendingCallWatcher *sw) {
            const bool err = sw->isError();
            const QString name = err ? sw->error().name() : QString();
            sw->deleteLater();
            if (!err)
                return;
            qWarning().noquote() << "phone: Call.Start failed:" << name;
            d->forget(path);   // dropped silently: the failure screen replaces the call screen
            d->current.clear();
            d->lastKey.clear();
            voice->deleteCall(path);
            emit failed(number, Impl::reasonFor(name));
        });
    });
}

void ModemCallBackend::hangup()
{
    if (d->dialInFlight) {
        // The call does not exist yet (or is still UNKNOWN): cancel it when the modem answers.
        d->pendingHangup = true;
        emit callChanged(Ended, d->dialNumber, false);
        return;
    }
    const auto it = d->calls.constFind(d->current);
    if (it != d->calls.constEnd())
        it->call->hangup();
}

void ModemCallBackend::sendDtmf(const QString &digit)
{
    const auto it = d->calls.constFind(d->current);
    if (it != d->calls.constEnd() && it->call->state() == MM_CALL_STATE_ACTIVE)
        it->call->sendDtmf(digit);
}

#else // no ModemManagerQt at build time

struct ModemCallBackend::Impl {};
ModemCallBackend::ModemCallBackend(QObject *parent) : CallBackend(parent), d(new Impl) {}
ModemCallBackend::~ModemCallBackend() { delete d; }
bool ModemCallBackend::available() const { return false; }
void ModemCallBackend::dial(const QString &number) { emit failed(number, QStringLiteral("No cellular service")); }
void ModemCallBackend::hangup() {}
void ModemCallBackend::sendDtmf(const QString &) {}

#endif

// ----- audio: callaudiod is the source of truth for mute / speaker

bool ModemCallBackend::audioAvailable() const
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    return bus.isConnected() && bus.interface() && bus.interface()->isServiceRegistered(kAudioService);
}

void ModemCallBackend::audioCall(const char *method, bool arg, bool isMic)
{
    if (!audioAvailable())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kAudioService, kAudioPath, kAudioIface, QLatin1String(method));
    m << arg;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, arg, isMic](QDBusPendingCallWatcher *self) {
        const bool err = self->isError();
        self->deleteLater();
        if (err)
            refreshAudio();   // show what the daemon really does
        else if (isMic)
            emit micChanged(arg);
        else
            emit speakerChanged(arg);
    });
}

void ModemCallBackend::setMuted(bool on) { audioCall("MuteMic", on, true); }
void ModemCallBackend::setSpeaker(bool on) { audioCall("EnableSpeaker", on, false); }

// SpeakerState / MicState are enums (0 off, 1 on, 255 unknown).
static void applyAudio(ModemCallBackend *b, const QVariantMap &p)
{
    const QVariant mic = p.value(QStringLiteral("MicState"));
    if (mic.isValid() && mic.toUInt() <= 1)
        emit b->micChanged(mic.toUInt() == 0);   // MicState 1 = microphone on
    const QVariant spk = p.value(QStringLiteral("SpeakerState"));
    if (spk.isValid() && spk.toUInt() <= 1)
        emit b->speakerChanged(spk.toUInt() == 1);
}

void ModemCallBackend::refreshAudio()
{
    if (!audioAvailable())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kAudioService, kAudioPath,
                                                    QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    m << kAudioIface;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *self) {
        QDBusPendingReply<QVariantMap> r = *self;
        self->deleteLater();
        if (!r.isError())
            applyAudio(this, r.value());
    });
}

void ModemCallBackend::onAudioProperties(const QDBusMessage &msg)
{
    const QList<QVariant> a = msg.arguments();
    if (a.size() < 2 || a.at(0).toString() != kAudioIface)
        return;
    applyAudio(this, qdbus_cast<QVariantMap>(a.at(1).value<QDBusArgument>()));
}
