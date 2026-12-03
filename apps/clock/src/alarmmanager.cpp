// SPDX-License-Identifier: GPL-3.0-or-later
#include "alarmmanager.h"
#include "clockcore.h"
#include "clocklogic.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QUuid>

static bool isMockEnv()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

// The executable to start for an alarm: the one this app was started as. A process that began
// as the shell's prewarmed host reports the host as applicationFilePath(); the runner keeps
// the app's own path in a property of qApp.
static QString appExecutable()
{
    const QString own = qApp ? qApp->property("tesseraAppExecutable").toString() : QString();
    return own.isEmpty() ? QCoreApplication::applicationFilePath() : own;
}

static AlarmManager::Options defaultOptions()
{
    AlarmManager::Options o;
    o.mock = isMockEnv();
    o.seed = o.mock;
    o.systemctl = !o.mock;
    o.autoTick = !o.mock;
    o.dbus = !o.mock;
    if (!o.mock) {
        o.storePath = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/clock.json");
        o.unitDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/systemd/user");
    } else {
        o.zone = QStringLiteral("Europe/Berlin");
    }
    o.exe = appExecutable();
    return o;
}

// ---------------------------------------------------------------- AlarmSound

AlarmSound::AlarmSound(bool mock, QObject *parent)
    : QObject(parent)
    , m_mock(mock)
{
    m_killTimer.setSingleShot(true);
    m_killTimer.setInterval(300);
    connect(&m_killTimer, &QTimer::timeout, this, [this] {
        if (m_proc.state() != QProcess::NotRunning)
            m_proc.kill();
    });
    connect(&m_proc, &QProcess::finished, this, [this] {
        m_killTimer.stop();
        if (m_playing)
            QTimer::singleShot(300, this, [this] { if (m_playing) launch(); });
    });
}

void AlarmSound::start()
{
    if (m_playing)
        return;
    m_playing = true;
    if (m_mock)
        return;
    if (m_player.isEmpty()) {
        for (const char *p : {"pw-play", "paplay", "aplay"}) {
            m_player = QStandardPaths::findExecutable(QString::fromLatin1(p));
            if (!m_player.isEmpty())
                break;
        }
    }
    if (m_player.isEmpty())
        return; // no player on this system: haptics and the screen still alert
    if (m_file.isEmpty()) {
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
        QDir().mkpath(dir);
        m_file = dir + QStringLiteral("/alarm-tone.wav");
        QFile f(m_file);
        if (!f.exists() && f.open(QIODevice::WriteOnly))
            f.write(ClockLogic::alarmToneWav());
    }
    launch();
}

void AlarmSound::launch()
{
    if (m_player.isEmpty() || m_file.isEmpty())
        return;
    if (m_proc.state() != QProcess::NotRunning)
        return; // still shutting down after stop(): its finished() relaunches while playing
    m_proc.start(m_player, {m_file});
}

void AlarmSound::stop()
{
    m_playing = false;
    if (m_proc.state() != QProcess::NotRunning) {
        // Never block the UI thread: ask politely, and kill it if it ignores SIGTERM.
        m_proc.terminate();
        m_killTimer.start();
    }
}

// ---------------------------------------------------------------- AlarmManager

AlarmManager::AlarmManager(QObject *parent)
    : AlarmManager(defaultOptions(), parent)
{
}

AlarmManager::AlarmManager(const Options &opts, QObject *parent)
    : QObject(parent)
    , m_opts(opts)
    , m_mock(opts.mock)
    , m_sound(opts.mock, this)
{
    if (m_opts.exe.isEmpty())
        m_opts.exe = appExecutable();
    if (m_opts.dbus) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected()) {
            m_primary = bus.registerService(QStringLiteral("org.tessera.Clock"));
            if (m_primary)
                bus.registerObject(QStringLiteral("/Clock"), this, QDBusConnection::ExportScriptableSlots);
        }
    }
    load();
    if (m_alarms.isEmpty() && m_opts.seed) {
        auto mk = [](const char *id, int h, int m, QVariantList d, const char *label, bool on, bool snooze) {
            return QVariantMap{{"id", QString::fromLatin1(id)}, {"hour", h}, {"minute", m}, {"days", d},
                               {"label", QString::fromLatin1(label)}, {"enabled", on}, {"snooze", snooze}};
        };
        m_alarms = {mk("a1", 6, 45, {1, 2, 3, 4, 5}, "Wake up", true, true),
                    mk("a2", 8, 30, {6, 7}, "Long run", false, true),
                    mk("a3", 12, 15, {}, "Call the dentist", true, false),
                    mk("a4", 22, 30, {1, 2, 3, 4, 5, 6, 7}, "Wind down", true, true)};
    }
    for (const QVariant &v : std::as_const(m_alarms))
        recomputeNext(v.toMap().value(QStringLiteral("id")).toString(), nowMs());
    if (m_opts.autoTick) {
        m_timer.setInterval(1000);
        connect(&m_timer, &QTimer::timeout, this, [this] { checkAt(nowMs()); });
        m_timer.start();
    }
    reschedule();
}

qint64 AlarmManager::nowMs() const
{
    return m_mock ? ClockCore::kMockNow : QDateTime::currentMSecsSinceEpoch();
}

void AlarmManager::record(const QString &e)
{
    m_events.append(e);
    emit eventsChanged();
}

void AlarmManager::clearEvents()
{
    m_events.clear();
    emit eventsChanged();
}

int AlarmManager::indexOf(const QString &id) const
{
    for (int i = 0; i < m_alarms.size(); ++i)
        if (m_alarms.at(i).toMap().value(QStringLiteral("id")).toString() == id)
            return i;
    return -1;
}

QVariantMap AlarmManager::alarm(const QString &id) const
{
    const int i = indexOf(id);
    return i < 0 ? QVariantMap() : m_alarms.at(i).toMap();
}

void AlarmManager::recomputeNext(const QString &id, qint64 from)
{
    const QVariantMap a = alarm(id);
    if (a.isEmpty() || !a.value(QStringLiteral("enabled")).toBool()) {
        m_next.remove(id);
        return;
    }
    m_next[id] = ClockLogic::nextFire(a.value(QStringLiteral("hour")).toInt(), a.value(QStringLiteral("minute")).toInt(),
                                      a.value(QStringLiteral("days")).toList(), from, m_opts.zone);
}

qint64 AlarmManager::nextFireOf(const QString &id) const
{
    return m_next.value(id, 0);
}

qint64 AlarmManager::nextFireMs() const
{
    qint64 best = 0;
    for (auto it = m_next.cbegin(); it != m_next.cend(); ++it)
        if (it.value() > 0 && (best == 0 || it.value() < best))
            best = it.value();
    for (auto it = m_snoozed.cbegin(); it != m_snoozed.cend(); ++it)
        if (best == 0 || it.value() < best)
            best = it.value();
    return best;
}

QString AlarmManager::addAlarm(const QVariantMap &in)
{
    reloadIfStale();
    QVariantMap a = in;
    QString id = a.value(QStringLiteral("id")).toString();
    if (id.isEmpty() || indexOf(id) >= 0)
        id = QUuid::createUuid().toString(QUuid::Id128).left(12);
    a.insert(QStringLiteral("id"), id);
    if (!a.contains(QStringLiteral("enabled")))
        a.insert(QStringLiteral("enabled"), true);
    if (!a.contains(QStringLiteral("snooze")))
        a.insert(QStringLiteral("snooze"), true);
    if (!a.contains(QStringLiteral("days")))
        a.insert(QStringLiteral("days"), QVariantList());
    m_alarms.append(a);
    recomputeNext(id, nowMs());
    changed();
    return id;
}

void AlarmManager::updateAlarm(const QVariantMap &a)
{
    reloadIfStale();
    const QString id = a.value(QStringLiteral("id")).toString();
    const int i = indexOf(id);
    if (i < 0)
        return;
    QVariantMap merged = m_alarms.at(i).toMap();
    for (auto it = a.cbegin(); it != a.cend(); ++it)
        merged.insert(it.key(), it.value());
    m_alarms[i] = merged;
    m_snoozed.remove(id);
    recomputeNext(id, nowMs());
    changed();
}

void AlarmManager::removeAlarm(const QString &id)
{
    reloadIfStale();
    const int i = indexOf(id);
    if (i < 0)
        return;
    m_alarms.removeAt(i);
    m_next.remove(id);
    m_snoozed.remove(id);
    changed();
}

void AlarmManager::setEnabled(const QString &id, bool on)
{
    updateAlarm({{QStringLiteral("id"), id}, {QStringLiteral("enabled"), on}});
}

void AlarmManager::changed()
{
    // Keep the list sorted by time of day, like a real alarm list.
    std::stable_sort(m_alarms.begin(), m_alarms.end(), [](const QVariant &x, const QVariant &y) {
        const QVariantMap a = x.toMap(), b = y.toMap();
        const int ta = a.value(QStringLiteral("hour")).toInt() * 60 + a.value(QStringLiteral("minute")).toInt();
        const int tb = b.value(QStringLiteral("hour")).toInt() * 60 + b.value(QStringLiteral("minute")).toInt();
        return ta < tb;
    });
    save();
    reschedule();
    emit alarmsChanged();
}

void AlarmManager::load(bool all)
{
    if (m_opts.storePath.isEmpty())
        return;
    QFile f(m_opts.storePath);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    m_stamp = QFileInfo(m_opts.storePath).lastModified();
    m_alarms = root.value(QStringLiteral("alarms")).toArray().toVariantList();
    m_snoozed.clear();
    const QVariantMap sn = root.value(QStringLiteral("snoozed")).toObject().toVariantMap();
    for (auto it = sn.cbegin(); it != sn.cend(); ++it)
        m_snoozed.insert(it.key(), it.value().toLongLong());
    if (all)
        m_timers = root.value(QStringLiteral("timers")).toArray().toVariantList();
}

// Another Clock process (a unit-started one that could not hand off) may have written the file
// since we read it. Re-read before changing anything so its changes are not overwritten.
void AlarmManager::reloadIfStale()
{
    if (m_opts.storePath.isEmpty())
        return;
    const QFileInfo fi(m_opts.storePath);
    if (!fi.exists() || fi.lastModified() == m_stamp)
        return;
    load(false);
    for (const QVariant &v : std::as_const(m_alarms))
        recomputeNext(v.toMap().value(QStringLiteral("id")).toString(), nowMs());
}

void AlarmManager::save()
{
    if (m_opts.storePath.isEmpty())
        return;
    QJsonObject root;
    QFile f(m_opts.storePath);
    if (f.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(f.readAll()).object(); // keep the cities key
    f.close();
    root.insert(QStringLiteral("alarms"), QJsonArray::fromVariantList(m_alarms));
    QJsonObject sn;
    for (auto it = m_snoozed.cbegin(); it != m_snoozed.cend(); ++it)
        sn.insert(it.key(), double(it.value()));
    root.insert(QStringLiteral("snoozed"), sn);
    root.insert(QStringLiteral("timers"), QJsonArray::fromVariantList(m_timers));
    QDir().mkpath(QFileInfo(m_opts.storePath).absolutePath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        f.close();
        m_stamp = QFileInfo(m_opts.storePath).lastModified();
    }
}

void AlarmManager::reschedule()
{
    if (m_opts.unitDir.isEmpty())
        return;
    QDir().mkpath(m_opts.unitDir);
    struct Unit { QString base; QByteArray timer, service; };
    QList<Unit> units;
    for (const QVariant &v : std::as_const(m_alarms)) {
        const QVariantMap a = v.toMap();
        const QString id = a.value(QStringLiteral("id")).toString();
        const qint64 next = m_next.value(id, 0);
        const qint64 snooze = m_snoozed.value(id, 0);
        if (next <= 0 && snooze <= 0)
            continue;
        const bool on = next > 0;
        units.append({ClockLogic::unitBaseName(id),
                      ClockLogic::timerUnit(id, next, m_opts.zone, QStringLiteral("alarm"),
                                            on ? a.value(QStringLiteral("hour")).toInt() : -1,
                                            on ? a.value(QStringLiteral("minute")).toInt() : -1,
                                            on ? a.value(QStringLiteral("days")).toList() : QVariantList(),
                                            snooze > 0 ? QList<qint64>{snooze} : QList<qint64>{}),
                      ClockLogic::serviceUnit(id, m_opts.exe, QStringLiteral("alarm"))});
    }
    for (const QVariant &v : std::as_const(m_timers)) {
        const QVariantMap t = v.toMap();
        const QString id = t.value(QStringLiteral("id")).toString();
        const qint64 end = t.value(QStringLiteral("endAt")).toLongLong();
        if (!t.value(QStringLiteral("running")).toBool() || end <= nowMs())
            continue;
        units.append({ClockLogic::unitBaseName(id, QStringLiteral("timer")),
                      ClockLogic::timerUnit(id, end, m_opts.zone, QStringLiteral("timer")),
                      ClockLogic::serviceUnit(id, m_opts.exe, QStringLiteral("timer"))});
    }
    QStringList enable, disable, wanted;
    for (const Unit &u : std::as_const(units)) {
        wanted << u.base;
        const QByteArray text = u.timer + '\0' + u.service;
        if (m_unitText.value(u.base) == text)
            continue; // unchanged: leave the running timer alone
        m_unitText.insert(u.base, text);
        QFile t(m_opts.unitDir + QLatin1Char('/') + u.base + QStringLiteral(".timer"));
        if (t.open(QIODevice::WriteOnly | QIODevice::Truncate))
            t.write(u.timer);
        QFile s(m_opts.unitDir + QLatin1Char('/') + u.base + QStringLiteral(".service"));
        if (s.open(QIODevice::WriteOnly | QIODevice::Truncate))
            s.write(u.service);
        enable << u.base + QStringLiteral(".timer");
    }
    for (const QString &base : std::as_const(m_scheduled)) {
        if (wanted.contains(base))
            continue;
        QFile::remove(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".timer"));
        QFile::remove(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".service"));
        m_unitText.remove(base);
        disable << base + QStringLiteral(".timer");
    }
    m_scheduled = wanted;
    if (!m_opts.systemctl || (enable.isEmpty() && disable.isEmpty()))
        return;
    QStringList cmd{QStringLiteral("systemctl --user daemon-reload")};
    if (!disable.isEmpty())
        cmd << QStringLiteral("systemctl --user disable --now %1").arg(disable.join(QLatin1Char(' ')));
    if (!enable.isEmpty()) {
        cmd << QStringLiteral("systemctl --user enable %1").arg(enable.join(QLatin1Char(' ')));
        cmd << QStringLiteral("systemctl --user restart %1").arg(enable.join(QLatin1Char(' ')));
    }
    // Best effort: a system without a systemd user manager just keeps the in-app timer.
    QProcess::startDetached(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), cmd.join(QStringLiteral(" ; "))});
}

bool AlarmManager::recentlyFired(const QString &key, qint64 ms)
{
    const auto it = m_lastFired.constFind(key);
    return it != m_lastFired.constEnd() && qAbs(ms - it.value()) < 90000;
}

// An alarm went off: a one-time alarm switches itself off, a repeating one moves to its next
// day, a pending snooze is void. Returns true when something changed.
bool AlarmManager::consume(const QString &id, qint64 ms)
{
    const int i = indexOf(id);
    if (i < 0)
        return false;
    m_snoozed.remove(id);
    recomputeNext(id, ms);
    if (m_alarms.at(i).toMap().value(QStringLiteral("days")).toList().isEmpty()) {
        QVariantMap off = m_alarms.at(i).toMap();
        off.insert(QStringLiteral("enabled"), false);
        m_alarms[i] = off;
        m_next.remove(id);
    }
    return true;
}

void AlarmManager::checkAt(qint64 ms)
{
    bool dirty = false;
    QStringList due;
    for (auto it = m_snoozed.begin(); it != m_snoozed.end();) {
        if (ms >= it.value()) {
            // Late by more than two minutes (app was suspended): drop silently.
            if (ms - it.value() < 120000 && !due.contains(it.key()))
                due << it.key();
            it = m_snoozed.erase(it);
            dirty = true;
        } else {
            ++it;
        }
    }
    const QStringList ids = m_next.keys();
    for (const QString &id : ids) {
        const qint64 next = m_next.value(id);
        if (next <= 0 || ms < next)
            continue;
        if (ms - next < 120000 && !due.contains(id) && !recentlyFired(id, ms))
            due << id;
        consume(id, ms);
        dirty = true;
    }
    if (dirty) {
        save();
        reschedule();
        emit alarmsChanged();
    }
    // Everything due rings: the first now, the rest queued behind it.
    for (const QString &id : std::as_const(due)) {
        m_lastFired[id] = ms;
        ringAlarm(id);
    }
}

void AlarmManager::fireAlarm(const QString &id)
{
    const qint64 now = nowMs();
    if (alarm(id).isEmpty() || recentlyFired(id, now))
        return;
    m_lastFired[id] = now;
    if (consume(id, now)) {
        save();
        reschedule();
        emit alarmsChanged();
    }
    ringAlarm(id);
}

void AlarmManager::ringAlarm(const QString &id)
{
    const QVariantMap a = alarm(id);
    if (a.isEmpty())
        return;
    const QString label = a.value(QStringLiteral("label")).toString();
    enqueue({{QStringLiteral("kind"), QStringLiteral("alarm")},
             {QStringLiteral("id"), id},
             {QStringLiteral("title"), label.isEmpty() ? QStringLiteral("Alarm") : label},
             {QStringLiteral("hour"), a.value(QStringLiteral("hour"))},
             {QStringLiteral("minute"), a.value(QStringLiteral("minute"))},
             {QStringLiteral("canSnooze"), a.value(QStringLiteral("snooze"))}});
}

void AlarmManager::ringTimer(const QString &title)
{
    enqueue({{QStringLiteral("kind"), QStringLiteral("timer")},
             {QStringLiteral("id"), QString()},
             {QStringLiteral("title"), title.isEmpty() ? QStringLiteral("Timer") : title},
             {QStringLiteral("canSnooze"), false}});
}

void AlarmManager::enqueue(const QVariantMap &r)
{
    if (!ringing()) {
        startRing(r);
        return;
    }
    // Same alarm already showing or waiting: once is enough.
    const QString id = r.value(QStringLiteral("id")).toString();
    if (!id.isEmpty()) {
        if (m_ring.value(QStringLiteral("id")).toString() == id)
            return;
        for (const QVariantMap &p : std::as_const(m_pending))
            if (p.value(QStringLiteral("id")).toString() == id)
                return;
    }
    m_pending.append(r);
    record(QStringLiteral("queued:") + r.value(QStringLiteral("title")).toString());
    notify(r.value(QStringLiteral("kind")).toString() == QLatin1String("timer") ? QStringLiteral("Timer done") : QStringLiteral("Alarm"),
           r.value(QStringLiteral("title")).toString());
}

void AlarmManager::setTimers(const QVariantList &timers)
{
    m_timers = timers;
    save();
    reschedule();
}

void AlarmManager::timerDone(const QString &id, const QString &label)
{
    const qint64 now = nowMs();
    const QString key = QStringLiteral("timer:") + id;
    if (!id.isEmpty() && recentlyFired(key, now))
        return;
    m_lastFired[key] = now;
    for (int i = 0; i < m_timers.size(); ++i) {
        if (m_timers.at(i).toMap().value(QStringLiteral("id")).toString() == id) {
            m_timers.removeAt(i);
            save();
            reschedule();
            break;
        }
    }
    ringTimer(label);
}

void AlarmManager::fireTimer(const QString &id)
{
    for (const QVariant &v : std::as_const(m_timers)) {
        const QVariantMap t = v.toMap();
        if (t.value(QStringLiteral("id")).toString() == id) {
            timerDone(id, t.value(QStringLiteral("label")).toString());
            emit timersChanged();
            return;
        }
    }
    // Not in the list: the running app already handled it.
}

bool AlarmManager::handOff(const QString &kind, const QString &id)
{
    if (m_mock || m_primary)
        return false;
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.Clock"), QStringLiteral("/Clock"),
                                                    QStringLiteral("org.tessera.Clock"),
                                                    kind == QLatin1String("timer") ? QStringLiteral("RingTimer") : QStringLiteral("RingAlarm"));
    m << id;
    return QDBusConnection::sessionBus().call(m, QDBus::Block, 2000).type() == QDBusMessage::ReplyMessage;
}

void AlarmManager::startRing(const QVariantMap &r)
{
    m_ring = r;
    m_sound.start();
    record(QStringLiteral("sound:start"));
    notify(r.value(QStringLiteral("kind")).toString() == QLatin1String("timer") ? QStringLiteral("Timer done") : QStringLiteral("Alarm"),
           r.value(QStringLiteral("title")).toString());
    emit ringChanged();
}

void AlarmManager::stopRinging()
{
    if (!ringing())
        return;
    m_ring.clear();
    m_sound.stop();
    record(QStringLiteral("sound:stop"));
    emit ringChanged();
    if (!m_pending.isEmpty())
        startRing(m_pending.takeFirst());   // an alert that came due meanwhile
}

void AlarmManager::snoozeRinging()
{
    if (!ringing())
        return;
    const QString id = m_ring.value(QStringLiteral("id")).toString();
    if (m_ring.value(QStringLiteral("canSnooze")).toBool() && !id.isEmpty()) {
        m_snoozed[id] = nowMs() + qint64(snoozeMinutes()) * 60000;
        record(QStringLiteral("snooze:") + id);
        save();
        reschedule();   // the snooze is a unit too, so it survives the app
        emit alarmsChanged();
    }
    stopRinging();
}

void AlarmManager::notify(const QString &title, const QString &body)
{
    record(QStringLiteral("notify:") + body);
    if (m_mock)
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.Notifications"),
                                                    QStringLiteral("/org/freedesktop/Notifications"),
                                                    QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
    // desktop-entry names the app: the shell files the notification under it (badge on the Clock
    // icon, tapping opens Clock). "default" is the action of tapping the notification itself.
    m << QStringLiteral("Clock") << uint(0) << QStringLiteral("org.tessera.Clock") << title << body
      << QStringList{QStringLiteral("default"), tr("Open")}
      << QVariantMap{{QStringLiteral("urgency"), QVariant::fromValue<uchar>(2)}, {QStringLiteral("category"), QStringLiteral("alarm")},
                     {QStringLiteral("desktop-entry"), QStringLiteral("org.tessera.Clock")}}
      << int(-1);
    QDBusConnection::sessionBus().asyncCall(m); // no notification service: the error is ignored
}
