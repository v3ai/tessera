// SPDX-License-Identifier: GPL-3.0-or-later
#include "telephony.h"
#include "networktime.h"
#include "timezonewatcher.h"

#include "callaudio.h"
#include "mmtelephony.h"
#include "mocktelephony.h"
#include "registry.h"
#include "session.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QVariantMap>

Telephony *Telephony::instance()
{
    static Telephony *s = new Telephony;
    return s;
}

Telephony *Telephony::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

int Telephony::barsFor(qreal q)
{
    if (q < 0.05)
        return 0;
    if (q < 0.30)
        return 1;
    if (q < 0.55)
        return 2;
    if (q < 0.80)
        return 3;
    return 4;
}

Telephony::Telephony(QObject *parent)
    : QObject(parent)
    , m_calls(new CallModel(this))
    , m_messages(new MessageModel(this))
    , m_threads(new ThreadModel(m_messages, this))
{
    qRegisterMetaType<ModemStatus>("ModemStatus");
    qRegisterMetaType<CallInfo>("CallInfo");
    qRegisterMetaType<SmsInfo>("SmsInfo");
    Registry::instance()->registerObject(QStringLiteral("Telephony"), this);

    const bool mockMode = Session::instance()->mock();
    // Mock calls never reach the real log; an ephemeral session writes nothing.
    if (!mockMode && !Session::instance()->ephemeral())
        m_callLogPath = Session::instance()->dataDir() + QStringLiteral("/calls.json");
    m_audio = new CallAudio(mockMode, qEnvironmentVariable("TESSERA_CALLAUDIO_BUS"), this);
    connect(m_audio, &CallAudio::changed, this, &Telephony::audioChanged);
    connect(m_calls, &CallModel::durationTick, this, &Telephony::callDurationChanged);
    connect(m_messages, &MessageModel::unreadChanged, this, &Telephony::unreadMessagesChanged);

    if (mockMode) {
        setBackend(new MockTelephony);
    } else {
        setBackend(new MmTelephony);
        TimeZoneWatcher::instance(); // the shell follows the system time zone (issue 11)
        NetworkTime::instance(); // the clock from the cellular network when NTP cannot help (P2)
    }
}

Telephony::~Telephony() = default;

void Telephony::setBackend(TelephonyBackend *backend)
{
    if (m_backend) {
        m_backend->disconnect(this);
        m_backend->deleteLater();
    }
    // Forget everything of the previous backend.
    m_calls->clear();
    m_messages->clear();
    m_answered.clear();
    m_audio->reset();
    m_status = ModemStatus();
    m_currentId.clear();
    m_callState = QStringLiteral("idle");
    m_callScreenParked = false;

    m_backend = backend;
    m_backendName = backend->name();
    backend->setParent(this);
    connect(backend, &TelephonyBackend::statusChanged, this, &Telephony::onStatus);
    connect(backend, &TelephonyBackend::callChanged, this, &Telephony::onCall);
    connect(backend, &TelephonyBackend::callEnded, this, &Telephony::onCallEnded);
    connect(backend, &TelephonyBackend::smsChanged, this, &Telephony::onSms);
    connect(backend, &TelephonyBackend::smsDeleted, m_messages, &MessageModel::remove);
    connect(backend, &TelephonyBackend::unlockFinished, this, &Telephony::onUnlock);
    connect(backend, &TelephonyBackend::callActionFailed, this,
            [this](const QString &action) { Q_EMIT callActionFailed(action); });
    Q_EMIT backendChanged();
    backend->start();
}

MockTelephony *Telephony::mock() const
{
    return qobject_cast<MockTelephony *>(m_backend);
}

// ------------------------------------------------------------------ modem state

void Telephony::onStatus(const ModemStatus &s)
{
    const ModemStatus old = m_status;
    m_status = s;
    if (old.available != s.available)
        Q_EMIT availableChanged();
    if (old.simPresent != s.simPresent)
        Q_EMIT simPresentChanged();
    if (old.lock != s.lock || old.pinRetries != s.pinRetries || old.pukRetries != s.pukRetries)
        Q_EMIT lockStateChanged();
    if (old.operatorName != s.operatorName)
        Q_EMIT operatorNameChanged();
    if (!qFuzzyCompare(old.signal + 1, s.signal + 1))
        Q_EMIT signalStrengthChanged();
    if (old.technology != s.technology)
        Q_EMIT technologyChanged();
    if (old.roaming != s.roaming)
        Q_EMIT roamingChanged();
}

// ------------------------------------------------------------------------ calls

static int priority(const QString &state)
{
    if (state == QLatin1String("ringing") || state == QLatin1String("waiting")) return 4;
    if (state == QLatin1String("dialing")) return 3;
    if (state == QLatin1String("active")) return 2;
    if (state == QLatin1String("held")) return 1;
    return 0;
}

int Telephony::currentRow() const
{
    int best = -1, bestPrio = 0;
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const int p = priority(m_calls->info(i).state);
        if (p > bestPrio) {
            bestPrio = p;
            best = i;
        }
    }
    return best;
}

void Telephony::recomputeCallState()
{
    const int row = currentRow();
    QString state = row < 0 ? QStringLiteral("idle") : m_calls->info(row).state;
    if (state == QLatin1String("waiting"))
        state = QStringLiteral("ringing"); // consumers see one ringing call; callWaiting tells them apart
    const QString id = row < 0 ? QString() : m_calls->info(row).id;
    const bool idChanged = id != m_currentId;
    m_currentId = id;
    if (state != m_callState) {
        m_callState = state;
        Q_EMIT callStateChanged();
        // A parked call screen only makes sense for a call that goes on: the end of the call or a
        // new ring (incoming / waiting) brings the full screen back.
        if (state == QLatin1String("idle") || state == QLatin1String("ringing"))
            unparkCallScreen();
    }
    if (idChanged)
        Q_EMIT currentCallChanged();
    Q_EMIT callDurationChanged();
    Q_EMIT callsChanged();
    // Route audio for the call while one is established or being placed.
    bool inCall = false;
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const QString st = m_calls->info(i).state;
        inCall |= st == QLatin1String("dialing") || st == QLatin1String("active") || st == QLatin1String("held");
    }
    m_audio->setInCall(inCall);
}

void Telephony::parkCallScreen()
{
    if (m_callScreenParked || m_callState == QLatin1String("idle") || m_callState == QLatin1String("ringing"))
        return;
    m_callScreenParked = true;
    Q_EMIT callScreenParkedChanged();
}

void Telephony::unparkCallScreen()
{
    if (!m_callScreenParked)
        return;
    m_callScreenParked = false;
    Q_EMIT callScreenParkedChanged();
}

void Telephony::onCall(const CallInfo &c)
{
    const bool isNew = m_calls->indexOf(c.id) < 0;
    if (c.state == QLatin1String("active") || c.state == QLatin1String("held"))
        m_answered.insert(c.id, true);
    m_calls->upsert(c);
    recomputeCallState();
    if (isNew && (c.state == QLatin1String("ringing") || c.state == QLatin1String("waiting")))
        Q_EMIT incomingCall(c.number, c.name);
}

void Telephony::onCallEnded(const QString &id)
{
    const int row = m_calls->indexOf(id);
    if (row < 0)
        return;
    const CallInfo info = m_calls->info(row);
    const int duration = m_calls->durationOf(row);
    const bool answered = m_answered.take(id);
    m_calls->remove(id);
    recomputeCallState();
    appendCallLog(info, duration, answered);
    Q_EMIT callEnded(info.number, duration, info.direction == QLatin1String("incoming"), answered);
}

void Telephony::setCallLogPath(const QString &path)
{
    m_callLogPath = path;
}

QVariantList Telephony::callLog() const
{
    if (m_callLogPath.isEmpty())
        return {};
    QFile f(m_callLogPath);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).array().toVariantList();
}

void Telephony::appendCallLog(const CallInfo &info, int duration, bool answered)
{
    if (m_callLogPath.isEmpty() || info.number.isEmpty())
        return;
    const bool incoming = info.direction == QLatin1String("incoming");
    const qint64 start = info.startedAt.isValid() ? info.startedAt.toMSecsSinceEpoch()
                                                  : QDateTime::currentMSecsSinceEpoch() - qint64(duration) * 1000;
    QJsonObject row{
        {QStringLiteral("id"), QStringLiteral("%1-%2").arg(start).arg(info.number)},
        {QStringLiteral("number"), info.number},
        {QStringLiteral("name"), info.name},
        {QStringLiteral("direction"), !incoming ? QStringLiteral("out") : answered ? QStringLiteral("in")
                                                                                   : QStringLiteral("missed")},
        {QStringLiteral("time"), start},
        {QStringLiteral("duration"), answered ? duration : 0},
    };
    QJsonArray rows;
    {
        QFile in(m_callLogPath);
        if (in.open(QIODevice::ReadOnly))
            rows = QJsonDocument::fromJson(in.readAll()).array();
    }
    rows.append(row);
    while (rows.size() > kCallLogMax)
        rows.removeFirst();
    QDir().mkpath(QFileInfo(m_callLogPath).absolutePath());
    QSaveFile out(m_callLogPath);
    if (!out.open(QIODevice::WriteOnly))
        return;
    out.write(QJsonDocument(rows).toJson(QJsonDocument::Indented));
    out.commit();
}

QString Telephony::currentNumber() const
{
    const int r = currentRow();
    return r < 0 ? QString() : m_calls->info(r).number;
}

QString Telephony::currentName() const
{
    const int r = currentRow();
    return r < 0 ? QString() : m_calls->info(r).name;
}

int Telephony::callDuration() const
{
    const int r = currentRow();
    return r < 0 ? 0 : m_calls->durationOf(r);
}

void Telephony::dial(const QString &number)
{
    if (m_backend && !number.trimmed().isEmpty())
        m_backend->dial(number.trimmed());
}

bool Telephony::canHold() const
{
    bool active = false, held = false;
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const QString st = m_calls->info(i).state;
        active |= st == QLatin1String("active");
        held |= st == QLatin1String("held");
    }
    return held || (active && m_backend && m_backend->singleCallHold());
}

bool Telephony::swapAvailable() const
{
    bool active = false, held = false;
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const QString st = m_calls->info(i).state;
        active |= st == QLatin1String("active");
        held |= st == QLatin1String("held");
    }
    return active && held;
}

bool Telephony::callWaiting() const
{
    for (int i = 0; i < m_calls->rowCount(); ++i)
        if (m_calls->info(i).state == QLatin1String("waiting"))
            return true;
    return false;
}

void Telephony::accept()
{
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const CallInfo c = m_calls->info(i);
        if (c.state == QLatin1String("ringing")) {
            m_backend->accept(c.id);
            return;
        }
        if (c.state == QLatin1String("waiting")) {
            m_backend->acceptWaiting(c.id, false);
            return;
        }
    }
}

void Telephony::acceptWaiting(bool endActive)
{
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const CallInfo c = m_calls->info(i);
        if (c.state == QLatin1String("waiting")) {
            m_backend->acceptWaiting(c.id, endActive);
            return;
        }
    }
    accept();
}

void Telephony::hangup()
{
    const int r = currentRow();
    if (r >= 0)
        m_backend->hangup(m_calls->info(r).id);
}

void Telephony::hangupCall(const QString &callId)
{
    if (m_calls->indexOf(callId) >= 0)
        m_backend->hangup(callId);
}

bool Telephony::hold(bool on)
{
    for (int i = 0; i < m_calls->rowCount(); ++i) {
        const CallInfo c = m_calls->info(i);
        if (on && c.state == QLatin1String("active"))
            return m_backend->hold(c.id, true);
        if (!on && c.state == QLatin1String("held"))
            return m_backend->hold(c.id, false);
    }
    return false;
}

void Telephony::sendDtmf(const QString &tones)
{
    for (int i = 0; i < m_calls->rowCount(); ++i)
        if (m_calls->info(i).state == QLatin1String("active")) {
            m_backend->sendDtmf(m_calls->info(i).id, tones);
            return;
        }
}

bool Telephony::speaker() const { return m_audio->speaker(); }
bool Telephony::muted() const { return m_audio->muted(); }
bool Telephony::callAudioAvailable() const
{
    return m_backendName == QLatin1String("mock") || m_audio->available();
}
void Telephony::setSpeaker(bool on) { m_audio->setSpeaker(on); }
void Telephony::setMuted(bool on) { m_audio->setMuted(on); }

// -------------------------------------------------------------------------- SIM

void Telephony::unlockPin(const QString &pin, const QJSValue &callback)
{
    unlock(false, pin, QString(), callback);
}

void Telephony::unlockPuk(const QString &puk, const QString &newPin, const QJSValue &callback)
{
    unlock(true, puk, newPin, callback);
}

void Telephony::unlock(bool puk, const QString &code, const QString &pin, const QJSValue &cb)
{
    const quint64 req = m_nextRequest++;
    if (cb.isCallable())
        m_unlockCallbacks.insert(req, cb);
    m_backend->unlock(req, puk, code, pin);
}

void Telephony::onUnlock(quint64 req, bool ok, const QString &lock, int retries)
{
    QVariantMap result{{QStringLiteral("ok"), ok}, {QStringLiteral("lock"), lock},
                       {QStringLiteral("retries"), retries}};
    QJSValue cb = m_unlockCallbacks.take(req);
    if (cb.isCallable())
        cb.call({QJSValue(ok), QJSValue(retries), QJSValue(lock)}); // callback(ok, retriesLeft, lock)
    Q_EMIT unlockFinished(result);
}

// -------------------------------------------------------------------------- SMS

void Telephony::onSms(const SmsInfo &s)
{
    const bool isNew = m_messages->indexOf(s.id) < 0;
    m_messages->upsert(s);
    if (isNew && s.incoming && s.fresh)
        Q_EMIT messageReceived(s.number, s.text);
}

void Telephony::sendSms(const QString &number, const QString &text)
{
    if (m_backend && !number.trimmed().isEmpty() && !text.isEmpty())
        m_backend->sendSms(number.trimmed(), text);
}

void Telephony::deleteMessage(const QString &id)
{
    if (m_messages->indexOf(id) < 0)
        return;
    m_backend->deleteSms(id);
    // Backends confirm through smsDeleted, but never leave a ghost row behind.
    m_messages->remove(id);
}

void Telephony::deleteThread(const QString &number)
{
    const QString key = m_messages->keyFor(number);
    QStringList ids;
    for (int i = 0; i < m_messages->rowCount(); ++i)
        if (m_messages->index(i).data(MessageModel::ThreadKeyRole).toString() == key)
            ids << m_messages->index(i).data(MessageModel::IdRole).toString();
    for (const QString &id : std::as_const(ids))
        m_backend->deleteSms(id);
    m_messages->removeThread(number);
}

void Telephony::markThreadRead(const QString &number)
{
    m_messages->markThreadRead(number);
}

QAbstractItemModel *Telephony::conversation(const QString &number)
{
    const QString key = m_messages->keyFor(number);
    ConversationModel *&m = m_conversations[key];
    if (!m) {
        m = new ConversationModel(m_messages, key, this);
        QJSEngine::setObjectOwnership(m, QJSEngine::CppOwnership);
    }
    return m;
}

// ------------------------------------------------------------------------- mock

bool Telephony::simulateIncomingCall(const QString &number, const QString &name)
{
    if (auto *m = mock()) { m->incoming(number, name); return true; }
    return false;
}

bool Telephony::simulateRemoteAnswer()
{
    auto *m = mock();
    return m && m->remoteAnswer();
}

bool Telephony::simulateRemoteHangup()
{
    auto *m = mock();
    return m && m->remoteHangup();
}

bool Telephony::simulateSms(const QString &number, const QString &text)
{
    if (auto *m = mock()) { m->incomingSms(number, text); return true; }
    return false;
}

bool Telephony::simulateSignal(qreal quality)
{
    if (auto *m = mock()) { m->setSignal(quality); return true; }
    return false;
}

bool Telephony::simulateModemPresent(bool present)
{
    if (auto *m = mock()) { m->setModemPresent(present); return true; }
    return false;
}

bool Telephony::simulateSimPresent(bool present)
{
    if (auto *m = mock()) { m->setSimPresent(present); return true; }
    return false;
}

bool Telephony::simulateSim(const QString &lock, int pinRetries, int pukRetries)
{
    if (auto *m = mock()) { m->setSim(lock, pinRetries, pukRetries); return true; }
    return false;
}

bool Telephony::simulateModem(const QVariantMap &state)
{
    if (auto *m = mock()) { m->setModem(state); return true; }
    return false;
}

bool Telephony::advanceClock(int ms)
{
    if (!mock())
        return false;
    m_calls->advanceClock(ms);
    return true;
}

QString Telephony::dtmfSent() const
{
    auto *m = mock();
    return m ? m->dtmfLog() : QString();
}

bool Telephony::resetMock()
{
    auto *m = mock();
    if (!m)
        return false;
    m->reset();
    m_calls->clear();
    m_messages->clear();
    m_answered.clear();
    m_audio->reset();
    recomputeCallState();
    return true;
}
