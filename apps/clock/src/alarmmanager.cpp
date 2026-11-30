// SPDX-License-Identifier: GPL-3.0-or-later
#include "alarmmanager.h"
#include "clockcore.h"
#include "clocklogic.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QUuid>

static bool isMockEnv()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

static AlarmManager::Options defaultOptions()
{
    AlarmManager::Options o;
    o.mock = isMockEnv();
    o.seed = o.mock;
    o.systemctl = !o.mock;
    o.autoTick = !o.mock;
    if (!o.mock) {
        o.storePath = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/clock.json");
        o.unitDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/systemd/user");
    } else {
        o.zone = QStringLiteral("Europe/Berlin");
    }
    o.exe = QCoreApplication::applicationFilePath();
    return o;
}

// ---------------------------------------------------------------- AlarmSound

AlarmSound::AlarmSound(bool mock, QObject *parent)
    : QObject(parent)
    , m_mock(mock)
{
    connect(&m_proc, &QProcess::finished, this, [this] {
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
    m_proc.start(m_player, {m_file});
}

void AlarmSound::stop()
{
    m_playing = false;
    if (m_proc.state() != QProcess::NotRunning) {
        m_proc.terminate();
        m_proc.waitForFinished(300);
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
        m_opts.exe = QCoreApplication::applicationFilePath();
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

void AlarmManager::load()
{
    if (m_opts.storePath.isEmpty())
        return;
    QFile f(m_opts.storePath);
    if (!f.open(QIODevice::ReadOnly))
        return;
    m_alarms = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("alarms")).toArray().toVariantList();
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
    QDir().mkpath(QFileInfo(m_opts.storePath).absolutePath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
}

void AlarmManager::reschedule()
{
    if (m_opts.unitDir.isEmpty())
        return;
    QDir().mkpath(m_opts.unitDir);
    QStringList enable, disable, wanted;
    for (const QVariant &v : std::as_const(m_alarms)) {
        const QString id = v.toMap().value(QStringLiteral("id")).toString();
        const qint64 next = m_next.value(id, 0);
        const QString base = ClockLogic::unitBaseName(id);
        if (next <= 0)
            continue;
        QFile t(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".timer"));
        if (t.open(QIODevice::WriteOnly | QIODevice::Truncate))
            t.write(ClockLogic::timerUnit(id, next, m_opts.zone));
        QFile s(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".service"));
        if (s.open(QIODevice::WriteOnly | QIODevice::Truncate))
            s.write(ClockLogic::serviceUnit(id, m_opts.exe));
        wanted << id;
        enable << base + QStringLiteral(".timer");
    }
    for (const QString &id : std::as_const(m_scheduled)) {
        if (wanted.contains(id))
            continue;
        const QString base = ClockLogic::unitBaseName(id);
        QFile::remove(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".timer"));
        QFile::remove(m_opts.unitDir + QLatin1Char('/') + base + QStringLiteral(".service"));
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

void AlarmManager::checkAt(qint64 ms)
{
    bool dirty = false;
    QString due;
    QString dueSnooze;
    for (auto it = m_snoozed.begin(); it != m_snoozed.end();) {
        if (ms >= it.value() && dueSnooze.isEmpty()) {
            dueSnooze = it.key();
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
        if (ms - next < 120000 && due.isEmpty())
            due = id;           // fires now
        // Late by more than two minutes (app was suspended): skip silently.
        recomputeNext(id, ms);
        const QVariantMap a = alarm(id);
        if (a.value(QStringLiteral("days")).toList().isEmpty()) {
            // A one-time alarm switches itself off after it went off.
            const int i = indexOf(id);
            QVariantMap off = m_alarms.at(i).toMap();
            off.insert(QStringLiteral("enabled"), false);
            m_alarms[i] = off;
            m_next.remove(id);
        }
        dirty = true;
    }
    if (dirty) {
        save();
        reschedule();
        emit alarmsChanged();
    }
    if (!due.isEmpty())
        ringAlarm(due);
    else if (!dueSnooze.isEmpty())
        ringAlarm(dueSnooze);
}

void AlarmManager::ringAlarm(const QString &id)
{
    const QVariantMap a = alarm(id);
    if (a.isEmpty() || ringing())
        return;
    const QString label = a.value(QStringLiteral("label")).toString();
    startRing({{QStringLiteral("kind"), QStringLiteral("alarm")},
               {QStringLiteral("id"), id},
               {QStringLiteral("title"), label.isEmpty() ? QStringLiteral("Alarm") : label},
               {QStringLiteral("hour"), a.value(QStringLiteral("hour"))},
               {QStringLiteral("minute"), a.value(QStringLiteral("minute"))},
               {QStringLiteral("canSnooze"), a.value(QStringLiteral("snooze"))}});
}

void AlarmManager::ringTimer(const QString &title)
{
    if (ringing())
        return;
    startRing({{QStringLiteral("kind"), QStringLiteral("timer")},
               {QStringLiteral("id"), QString()},
               {QStringLiteral("title"), title.isEmpty() ? QStringLiteral("Timer") : title},
               {QStringLiteral("canSnooze"), false}});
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
}

void AlarmManager::snoozeRinging()
{
    if (!ringing())
        return;
    const QString id = m_ring.value(QStringLiteral("id")).toString();
    if (m_ring.value(QStringLiteral("canSnooze")).toBool() && !id.isEmpty()) {
        m_snoozed[id] = nowMs() + qint64(snoozeMinutes()) * 60000;
        record(QStringLiteral("snooze:") + id);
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
    m << QStringLiteral("Clock") << uint(0) << QStringLiteral("org.tessera.Clock") << title << body << QStringList()
      << QVariantMap{{QStringLiteral("urgency"), QVariant::fromValue<uchar>(2)}, {QStringLiteral("category"), QStringLiteral("alarm")}}
      << int(-1);
    QDBusConnection::sessionBus().asyncCall(m); // no notification service: the error is ignored
}
