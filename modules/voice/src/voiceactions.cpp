#include "voiceactions.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QAudioDevice>
#include <QAudioFormat>
#include <QAudioSink>
#include <QMediaDevices>
#include <QDBusUnixFileDescriptor>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <cmath>
#include <algorithm>

#include "appmodel.h"
#include "session.h"
#include "settingsstore.h"
#include "voiceintents.h"

namespace {

constexpr qreal kContactThreshold = 0.78;
constexpr qint64 kInhibitHorizonMs = 12LL * 3600 * 1000; // hold the phone awake for an alarm this close

QString lastIdPart(const QString &id)
{
    const int dot = id.lastIndexOf(QLatin1Char('.'));
    return dot >= 0 ? id.mid(dot + 1) : id;
}

// Words that mean the same contact ("mum" for "Mom").
const QList<QStringList> &familyWords()
{
    static const QList<QStringList> g = {
        {QStringLiteral("mom"), QStringLiteral("mum"), QStringLiteral("mother"), QStringLiteral("mama"), QStringLiteral("mommy"), QStringLiteral("mummy"), QStringLiteral("ma")},
        {QStringLiteral("dad"), QStringLiteral("father"), QStringLiteral("papa"), QStringLiteral("daddy"), QStringLiteral("pa")},
        {QStringLiteral("grandma"), QStringLiteral("granny"), QStringLiteral("grandmother"), QStringLiteral("nana")},
        {QStringLiteral("grandpa"), QStringLiteral("grandfather"), QStringLiteral("granddad")},
    };
    return g;
}

QStringList alternatives(const QString &word)
{
    const QString w = word.toLower();
    for (const QStringList &g : familyWords())
        if (g.contains(w))
            return g;
    return {w};
}

// Unfolds vCard lines (a CRLF followed by a space continues the previous line).
QStringList vcardLines(const QByteArray &data)
{
    QString text = QString::fromUtf8(data);
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QStringLiteral("\n "), QString());
    text.replace(QStringLiteral("\n\t"), QString());
    return text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
}

} // namespace

VoiceActions::VoiceActions(QObject *parent)
    : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &VoiceActions::fireDue);
    m_retry.setSingleShot(true);
    m_retry.setInterval(1000);
    connect(&m_retry, &QTimer::timeout, this, &VoiceActions::playLoop);
    // Resume from suspend: the monotonic QTimer stood still, the wall clock did not.
    if (!Session::instance()->mock() && QDBusConnection::systemBus().isConnected())
        QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                                             QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("PrepareForSleep"),
                                             this, SLOT(onPrepareForSleep(bool)));
    restore();
}

void VoiceActions::fireDue()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    QList<Entry> due;
    for (const Entry &e : std::as_const(m_entries))
        if (e.endMs <= now + 20)
            due << e;
    m_entries.erase(std::remove_if(m_entries.begin(), m_entries.end(), [&](const Entry &e) { return e.endMs <= now + 20; }),
                    m_entries.end());
    persist();
    reschedule();
    for (const Entry &e : std::as_const(due))
        ring(e);
}

void VoiceActions::onPrepareForSleep(bool starting)
{
    if (!starting)
        resumed();
}

void VoiceActions::resumed()
{
    // Anything that came due while the phone slept rings now; the rest is re-armed from the wall clock.
    fireDue();
}

void VoiceActions::shiftEntriesForTesting(qint64 ms)
{
    for (Entry &e : m_entries)
        e.endMs -= ms;
}

VoiceActions *VoiceActions::instance()
{
    static VoiceActions *s = new VoiceActions;
    return s;
}

VoiceActions *VoiceActions::create(QQmlEngine *, QJSEngine *)
{
    VoiceActions *e = instance();
    QQmlEngine::setObjectOwnership(e, QQmlEngine::CppOwnership);
    return e;
}

// ---------------------------------------------------------------------------- apps

QVariantMap VoiceActions::resolveApp(const QString &spoken0) const
{
    VoiceIntents *vi = VoiceIntents::instance();
    QString spoken = spoken0.trimmed().toLower();
    // "wifi settings", "display settings" -> the Settings app
    if (spoken.endsWith(QLatin1String(" settings")) || spoken.endsWith(QLatin1String(" preferences")))
        spoken = QStringLiteral("settings");
    if (spoken.isEmpty())
        return {};
    AppModel *apps = AppModel::instance();
    struct Hit {
        int row = -1;
        qreal score = 0;
    };
    QList<Hit> hits;
    for (int i = 0; i < apps->count(); ++i) {
        const QVariantMap a = apps->get(i);
        qreal best = vi->similarity(spoken, a.value(QStringLiteral("name")).toString());
        best = std::max(best, 0.97 * vi->similarity(spoken, a.value(QStringLiteral("genericName")).toString()));
        best = std::max(best, 0.97 * vi->similarity(spoken, lastIdPart(a.value(QStringLiteral("appId")).toString())));
        // keywords are whole words: an exact one is a decent hint
        QStringList kws = a.value(QStringLiteral("keywords")).toStringList();
        if (kws.isEmpty())
            kws = a.value(QStringLiteral("keywords")).toString().split(QLatin1Char(';'), Qt::SkipEmptyParts);
        for (const QString &k : std::as_const(kws))
            if (k.trimmed().toLower() == spoken)
                best = std::max(best, 0.86);
        // "text editor" for "editor": every spoken word inside the name
        hits.append({i, best});
    }
    std::sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) { return a.score > b.score; });
    if (hits.isEmpty() || hits.first().score < kContactThreshold)
        return {};
    const QVariantMap a = apps->get(hits.first().row);
    QVariantMap r;
    r.insert(QStringLiteral("appId"), a.value(QStringLiteral("appId")));
    r.insert(QStringLiteral("name"), a.value(QStringLiteral("name")));
    r.insert(QStringLiteral("score"), hits.first().score);
    QVariantList options;
    for (const Hit &h : std::as_const(hits)) {
        if (h.score < hits.first().score - 0.02)
            break;
        const QVariantMap o = apps->get(h.row);
        if (std::any_of(options.cbegin(), options.cend(), [&](const QVariant &x) { return x.toMap().value(QStringLiteral("name")) == o.value(QStringLiteral("name")); }))
            continue;
        QVariantMap opt;
        opt.insert(QStringLiteral("appId"), o.value(QStringLiteral("appId")));
        opt.insert(QStringLiteral("name"), o.value(QStringLiteral("name")));
        options << opt;
    }
    // several apps by about the same name, and not an exact one
    r.insert(QStringLiteral("ambiguous"), options.size() > 1 && hits.first().score < 1.0);
    r.insert(QStringLiteral("options"), options);
    return r;
}

QString VoiceActions::appFor(const QStringList &names, const QString &mime) const
{
    AppModel *apps = AppModel::instance();
    if (!mime.isEmpty()) {
        const QString h = apps->handlerFor(mime);
        if (!h.isEmpty())
            return h;
    }
    for (const QString &n : names) {
        const QVariantMap m = resolveApp(n);
        if (!m.isEmpty() && m.value(QStringLiteral("score")).toReal() >= 0.9)
            return m.value(QStringLiteral("appId")).toString();
    }
    return {};
}

// ---------------------------------------------------------------------------- contacts

QString VoiceActions::contactsPath() const
{
    if (!m_contactsDirOverride.isEmpty())
        return m_contactsDirOverride;
    const QString base = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return base + QStringLiteral("/tessera/contacts");
}

void VoiceActions::setContactsDir(const QString &path)
{
    m_contactsDirOverride = path;
    m_contactsStamp = -1;
}

void VoiceActions::loadContacts() const
{
    const QString dirPath = contactsPath();
    const QDir dir(dirPath);
    qint64 stamp = 0;
    const QFileInfoList files = dir.entryInfoList({QStringLiteral("*.vcf")}, QDir::Files, QDir::Name);
    for (const QFileInfo &fi : files)
        stamp += fi.lastModified().toMSecsSinceEpoch() + fi.size();
    stamp += files.size();
    if (stamp == m_contactsStamp && dirPath == m_contactsLoadedFrom)
        return;
    m_contactsStamp = stamp;
    m_contactsLoadedFrom = dirPath;
    m_contacts.clear();
    for (const QFileInfo &fi : files) {
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly))
            continue;
        Contact c;
        c.uid = fi.completeBaseName();
        QString fn, n;
        QStringList numbers;
        QString mobile;
        for (const QString &line : vcardLines(f.read(256 * 1024))) {
            const int colon = line.indexOf(QLatin1Char(':'));
            if (colon < 0)
                continue;
            const QString head = line.left(colon).toUpper();
            const QString value = line.mid(colon + 1).trimmed();
            const QString prop = head.section(QLatin1Char(';'), 0, 0);
            if (prop == QLatin1String("FN"))
                fn = value;
            else if (prop == QLatin1String("N")) {
                const QStringList p = value.split(QLatin1Char(';'));
                n = (p.value(1) + QLatin1Char(' ') + p.value(2) + QLatin1Char(' ') + p.value(0)).simplified();
            } else if (prop == QLatin1String("NICKNAME"))
                c.nick = value;
            else if (prop == QLatin1String("TEL")) {
                numbers << value;
                if (head.contains(QLatin1String("CELL")) || head.contains(QLatin1String("MOBILE")))
                    mobile = value;
            }
        }
        c.name = fn.isEmpty() ? n : fn;
        c.number = mobile.isEmpty() ? numbers.value(0) : mobile;
        if (!c.name.isEmpty())
            m_contacts << c;
    }
    if (m_contacts.isEmpty() && Session::instance()->mock()) {
        // Demo address book for TESSERA_MOCK (the real one is empty there).
        const char *demo[][2] = {{"Mom", "+1 555 0101"},         {"Dad", "+1 555 0102"},          {"Ada Brandt", "+1 555 0143"},
                                 {"Sam Okafor", "+1 555 0177"},  {"Jonas Weber", "+1 555 0188"}, {"Priya Nair", "+1 555 0199"}};
        for (const auto &d : demo)
            m_contacts << Contact{QString::fromLatin1(d[0]).toLower().replace(QLatin1Char(' '), QLatin1Char('-')), QString::fromLatin1(d[0]), QString(), QString::fromLatin1(d[1])};
    }
}

int VoiceActions::contactCount() const
{
    loadContacts();
    return int(m_contacts.size());
}

QVariantList VoiceActions::findContacts(const QString &spoken, qreal threshold) const
{
    loadContacts();
    VoiceIntents *vi = VoiceIntents::instance();
    const QString q = spoken.trimmed().toLower();
    QVariantList out;
    if (q.isEmpty())
        return out;
    const QStringList qAlts = alternatives(q);
    struct Scored {
        const Contact *c;
        qreal score;
    };
    QList<Scored> scored;
    for (const Contact &c : std::as_const(m_contacts)) {
        qreal best = 0;
        for (const QString &qa : qAlts) {
            best = std::max(best, vi->similarity(qa, c.name));
            if (!c.nick.isEmpty())
                best = std::max(best, vi->similarity(qa, c.nick));
        }
        if (best >= threshold)
            scored.append({&c, best});
    }
    std::stable_sort(scored.begin(), scored.end(), [](const Scored &a, const Scored &b) { return a.score > b.score; });
    for (const Scored &s : std::as_const(scored)) {
        QVariantMap m;
        m.insert(QStringLiteral("name"), s.c->name);
        m.insert(QStringLiteral("number"), s.c->number);
        m.insert(QStringLiteral("uid"), s.c->uid);
        m.insert(QStringLiteral("score"), s.score);
        out << m;
    }
    return out;
}

QVariantMap VoiceActions::splitRecipient(const QString &rest) const
{
    const QStringList words = rest.simplified().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    QVariantMap r;
    r.insert(QStringLiteral("contact"), rest.simplified());
    r.insert(QStringLiteral("message"), QString());
    for (const qreal need : {0.9, kContactThreshold}) {
        for (int n = std::min<int>(4, int(words.size())); n >= 1; --n) {
            const QString head = words.mid(0, n).join(QLatin1Char(' ')).toLower();
            const QVariantList hits = findContacts(head, need);
            if (!hits.isEmpty()) {
                r.insert(QStringLiteral("contact"), head);
                QString msg = words.mid(n).join(QLatin1Char(' '));
                msg.replace(QRegularExpression(QStringLiteral("^(?:that|saying|says|say|to say|and say)\\s+"), QRegularExpression::CaseInsensitiveOption), QString());
                if (!msg.isEmpty())
                    msg[0] = msg.at(0).toUpper();
                r.insert(QStringLiteral("message"), msg);
                return r;
            }
        }
    }
    return r;
}

bool VoiceActions::isEmergencyNumber(const QString &number) const
{
    const QString n = QString(number).remove(QRegularExpression(QStringLiteral("[^0-9]")));
    static const QStringList nums = {QStringLiteral("911"), QStringLiteral("112"), QStringLiteral("999"), QStringLiteral("000"),
                                     QStringLiteral("110"), QStringLiteral("118"), QStringLiteral("119")};
    return nums.contains(n);
}

// ---------------------------------------------------------------------------- timers and alarms

int VoiceActions::secondsUntil(const QDateTime &now, int hour, int minute, bool ambiguous) const
{
    auto until = [&](int h) {
        QDateTime t(now.date(), QTime(h % 24, minute), now.timeZone());
        if (t <= now)
            t = t.addDays(1);
        return int(now.secsTo(t));
    };
    if (!ambiguous)
        return until(hour);
    const int h12 = hour % 12;
    return std::min(until(h12), until(h12 + 12));
}

QVariantMap VoiceActions::addTimer(int seconds, const QString &kind, const QString &label)
{
    Entry e;
    e.id = QStringLiteral("v%1-%2").arg(QDateTime::currentMSecsSinceEpoch(), 0, 36).arg(m_nextId++);
    e.kind = kind == QLatin1String("alarm") ? kind : QStringLiteral("timer");
    e.label = label;
    e.seconds = qMax(1, seconds);
    e.endMs = QDateTime::currentMSecsSinceEpoch() + qint64(e.seconds) * 1000;
    m_entries << e;
    persist();
    reschedule();
    Q_EMIT timersChanged();
    QVariantMap m;
    m.insert(QStringLiteral("id"), e.id);
    m.insert(QStringLiteral("kind"), e.kind);
    m.insert(QStringLiteral("endMs"), e.endMs);
    m.insert(QStringLiteral("seconds"), e.seconds);
    return m;
}

int VoiceActions::cancelAll(const QString &kind)
{
    int n = 0;
    for (int i = int(m_entries.size()) - 1; i >= 0; --i) {
        if (kind.isEmpty() || m_entries.at(i).kind == kind) {
            m_entries.removeAt(i);
            ++n;
        }
    }
    if (n) {
        persist();
        reschedule();
        Q_EMIT timersChanged();
    }
    return n;
}

void VoiceActions::clearTimers()
{
    cancelAll();
}

QVariantList VoiceActions::timers() const
{
    QVariantList out;
    for (const Entry &e : m_entries) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), e.id);
        m.insert(QStringLiteral("kind"), e.kind);
        m.insert(QStringLiteral("label"), e.label);
        m.insert(QStringLiteral("endMs"), e.endMs);
        out << m;
    }
    return out;
}

int VoiceActions::secondsLeft(const QString &kind) const
{
    qint64 best = -1;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (const Entry &e : m_entries)
        if (e.kind == kind && (best < 0 || e.endMs < best))
            best = e.endMs;
    return best < 0 ? -1 : int(qMax<qint64>(0, (best - now + 500) / 1000));
}

void VoiceActions::fireNow(const QString &id)
{
    for (int i = 0; i < m_entries.size(); ++i) {
        if (m_entries.at(i).id == id) {
            const Entry e = m_entries.takeAt(i);
            persist();
            reschedule();
            ring(e);
            return;
        }
    }
}

void VoiceActions::ring(const Entry &e)
{
    Q_EMIT timersChanged();
    Q_EMIT fired(e.kind, e.label, e.seconds);
}

void VoiceActions::updateSleepInhibitor()
{
    // While something is due within the horizon, hold a logind "block" sleep inhibitor: a suspended phone
    // cannot ring (the RTC wake alarm needs root, see docs/core-requests/voice.md).
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    bool want = false;
    for (const Entry &e : std::as_const(m_entries))
        if (e.endMs - now <= kInhibitHorizonMs)
            want = true;
    if (want == m_inhibiting)
        return;
    m_inhibiting = want;
    if (Session::instance()->mock() || !QDBusConnection::systemBus().isConnected())
        return;
    if (!want) {
        m_sleepFd = QDBusUnixFileDescriptor(); // closing the descriptor releases the lock
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                                                      QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("Inhibit"));
    msg << QStringLiteral("sleep") << QStringLiteral("Vera") << QStringLiteral("A timer or alarm is due soon") << QStringLiteral("block");
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<QDBusUnixFileDescriptor> r = *watcher;
        if (!r.isError() && m_inhibiting)
            m_sleepFd = r.value();
        watcher->deleteLater();
    });
}

void VoiceActions::reschedule()
{
    updateSleepInhibitor();
    m_timer.stop();
    if (m_entries.isEmpty())
        return;
    qint64 soonest = m_entries.first().endMs;
    for (const Entry &e : std::as_const(m_entries))
        soonest = std::min(soonest, e.endMs);
    const qint64 ms = std::clamp<qint64>(soonest - QDateTime::currentMSecsSinceEpoch(), 0, 24LL * 3600 * 1000);
    m_timer.start(int(ms));
}

void VoiceActions::persist()
{
    QVariantList l;
    for (const Entry &e : std::as_const(m_entries)) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), e.id);
        m.insert(QStringLiteral("kind"), e.kind);
        m.insert(QStringLiteral("label"), e.label);
        m.insert(QStringLiteral("endMs"), e.endMs);
        m.insert(QStringLiteral("seconds"), e.seconds);
        l << m;
    }
    SettingsStore::instance()->setValue(QStringLiteral("voice.timers"), l, true);
}

void VoiceActions::reload()
{
    m_timer.stop();
    m_entries.clear();
    m_missed.clear();
    m_tooOld.clear();
    restore();
    Q_EMIT timersChanged();
}

void VoiceActions::restore()
{
    constexpr qint64 kRingLateMs = 2LL * 3600 * 1000;
    const QVariantList l = SettingsStore::instance()->value(QStringLiteral("voice.timers")).toList();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    bool dropped = false;
    for (const QVariant &v : l) {
        const QVariantMap m = v.toMap();
        Entry e;
        e.id = m.value(QStringLiteral("id")).toString();
        e.kind = m.value(QStringLiteral("kind")).toString();
        e.label = m.value(QStringLiteral("label")).toString();
        e.endMs = m.value(QStringLiteral("endMs")).toLongLong();
        e.seconds = m.value(QStringLiteral("seconds")).toInt();
        if (e.id.isEmpty())
            continue;
        if (e.endMs > now) {
            m_entries << e;
            continue;
        }
        // Came due while the shell was not running: never dropped silently.
        dropped = true;
        QVariantMap miss;
        miss.insert(QStringLiteral("kind"), e.kind);
        miss.insert(QStringLiteral("seconds"), e.seconds);
        miss.insert(QStringLiteral("endMs"), e.endMs);
        miss.insert(QStringLiteral("lateSec"), int((now - e.endMs) / 1000));
        (now - e.endMs <= kRingLateMs ? m_missed : m_tooOld) << miss;
    }
    if (dropped)
        persist();
    reschedule();
}

QVariantList VoiceActions::takeMissed()
{
    for (const QVariant &v : std::as_const(m_tooOld)) {
        const QVariantMap m = v.toMap();
        const QString at = QDateTime::fromMSecsSinceEpoch(m.value(QStringLiteral("endMs")).toLongLong()).toString(QStringLiteral("h:mm"));
        notify(m.value(QStringLiteral("kind")).toString() == QLatin1String("alarm") ? tr("Missed alarm") : tr("Missed timer"),
               tr("It was due at %1, while the phone was off.").arg(at));
    }
    m_tooOld.clear();
    const QVariantList out = m_missed;
    m_missed.clear();
    return out;
}

// ---------------------------------------------------------------------------- ringing and notifications

namespace {
// A two-tone beep, three times, then a pause: original, 16-bit mono PCM at 16 kHz.
constexpr int kRingRate = 16000;
QByteArray ringPcm()
{
    QByteArray pcm;
    auto tone = [&](double hz, int ms) {
        const int n = kRingRate * ms / 1000;
        for (int i = 0; i < n; ++i) {
            const double env = std::min({1.0, i / 200.0, (n - i) / 200.0});
            const qint16 v = qint16(std::sin(2 * M_PI * hz * i / kRingRate) * 9000 * env);
            pcm.append(reinterpret_cast<const char *>(&v), 2);
        }
    };
    auto pause = [&](int ms) { pcm.append(QByteArray(kRingRate * ms / 1000 * 2, '\0')); };
    for (int i = 0; i < 3; ++i) {
        tone(880, 140);
        pause(60);
        tone(1175, 140);
        pause(160);
    }
    pause(700);
    return pcm;
}
} // namespace

void VoiceActions::startRinging()
{
    if (m_ringing)
        return;
    m_ringing = true;
    ++m_ringStarts;
    Q_EMIT ringingChanged();
    playLoop();
}

// Plays the tone in this process (no external player needed). If there is no audio output or it fails,
// the haptics and the screen carry on and a new try is made once a second, never in a tight loop.
void VoiceActions::playLoop()
{
    if (!m_ringing)
        return;
    ++m_playAttempts;
    bool ok = !m_failPlayback;
    if (Session::instance()->mock()) {
        m_playing = ok;
    } else if (ok) {
        const QAudioDevice dev = QMediaDevices::defaultAudioOutput();
        QAudioFormat fmt;
        fmt.setSampleRate(kRingRate);
        fmt.setChannelCount(1);
        fmt.setSampleFormat(QAudioFormat::Int16);
        if (dev.isNull() || !dev.isFormatSupported(fmt)) {
            ok = false;
        } else {
            if (!m_sink) {
                m_pcm.setData(ringPcm());
                m_sink = new QAudioSink(dev, fmt, this);
                connect(m_sink, &QAudioSink::stateChanged, this, [this](QAudio::State st) {
                    if (!m_ringing)
                        return;
                    if (st == QAudio::IdleState) { // end of the tone: again
                        m_sink->stop();
                        playLoop();
                    } else if (st == QAudio::StoppedState && m_sink->error() != QAudio::NoError) {
                        m_playing = false;
                        m_retry.start(); // throttled: one new try per second
                    }
                });
            }
            m_pcm.open(QIODevice::ReadOnly);
            m_pcm.seek(0);
            m_sink->start(&m_pcm);
            m_playing = m_sink->error() == QAudio::NoError;
            ok = m_playing;
        }
    }
    if (!ok) {
        m_playing = false;
        m_retry.start();
    }
}

void VoiceActions::stopRinging()
{
    if (!m_ringing)
        return;
    m_ringing = false;
    m_playing = false;
    m_retry.stop();
    if (m_sink) {
        m_sink->disconnect(this);
        m_sink->stop();
        m_sink->deleteLater();
        m_sink = nullptr;
        m_pcm.close();
    }
    Q_EMIT ringingChanged();
}

void VoiceActions::notify(const QString &summary, const QString &body)
{
    m_lastNotification = summary + QLatin1Char('|') + body;
    ++m_notifications;
    if (Session::instance()->mock())
        return;
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
                                                      QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
    msg << QStringLiteral("Vera") << uint(0) << QStringLiteral("alarm-symbolic") << summary << body << QStringList() << QVariantMap() << int(0);
    QDBusConnection::sessionBus().asyncCall(msg);
}
