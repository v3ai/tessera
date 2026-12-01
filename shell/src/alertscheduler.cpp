// SPDX-License-Identifier: GPL-3.0-or-later
#include "alertscheduler.h"

#include "appmodel.h"
#include "notificationstore.h"
#include "session.h"
#include "shelllauncher.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <algorithm>

namespace {
const QString kService = QStringLiteral("org.tessera.Alerts");
const QString kPath = QStringLiteral("/org/tessera/Alerts");
const QString kCategory = QStringLiteral("x-tessera.alert");
constexpr int kMaxIdLength = 128;
constexpr int kMaxTitleLength = 256;
constexpr int kMaxBodyLength = 1024;
constexpr qint64 kMaxStoreBytes = 1024 * 1024;
constexpr int kMaxSteps = 4000; // ~10 years of daily occurrences

bool cleanId(const QString &s)
{
    if (s.isEmpty() || s.size() > kMaxIdLength)
        return false;
    for (const QChar c : s)
        if (c.unicode() < 0x20 || c.unicode() == 0x7f)
            return false;
    return true;
}

bool knownRepeat(const QString &r)
{
    return r.isEmpty() || r == QLatin1String("daily") || r == QLatin1String("weekdays")
        || r == QLatin1String("weekly");
}

bool isWeekend(const QDateTime &t)
{
    return t.date().dayOfWeek() >= 6;
}
} // namespace

AlertScheduler::AlertScheduler(QObject *parent)
    : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, [this] {
        deliverDue();
        plan();
    });
    Session *s = Session::instance();
    if (!s->mock() && !s->ephemeral())
        m_storePath = s->dataDir() + QStringLiteral("/alerts.json");
    load();
    NotificationStore *store = NotificationStore::instance();
    connect(store, &NotificationStore::actionInvoked, this, [this](uint id, const QString &key) {
        if (key == QLatin1String("default") && m_byNotification.contains(int(id)))
            openFromNotification(int(id));
    });
    connect(store, &NotificationStore::closed, this, [this](uint id, uint) { m_byNotification.remove(int(id)); });
    // Missed while the shell was down: deliver once the event loop runs (after QML wiring).
    QTimer::singleShot(0, this, [this] {
        deliverDue();
        plan();
    });
}

AlertScheduler::~AlertScheduler()
{
    unregister();
}

// ---------------------------------------------------------------- D-Bus

void AlertScheduler::setExported(bool on)
{
    if (m_exported == on)
        return;
    m_exported = on;
    Q_EMIT exportedChanged();
    updateRegistration();
}

void AlertScheduler::updateRegistration()
{
    const bool want = m_exported && !Session::instance()->mock();
    if (want && !m_registered)
        registerOn(QDBusConnection::sessionBus());
    else if (!want && m_registered)
        unregister();
}

bool AlertScheduler::registerOn(const QDBusConnection &connection)
{
    unregister();
    QDBusConnection bus(connection);
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject(kPath, this,
                            QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals)) {
        qWarning("tessera: could not export %s", qPrintable(kPath));
        return false;
    }
    if (!bus.registerService(kService)) {
        qWarning("tessera: could not own %s (another shell running?)", qPrintable(kService));
        bus.unregisterObject(kPath);
        return false;
    }
    m_busName = bus.name();
    m_registered = true;
    Q_EMIT registeredChanged();
    return true;
}

void AlertScheduler::unregister()
{
    if (!m_registered)
        return;
    QDBusConnection bus(m_busName);
    if (bus.isConnected()) {
        bus.unregisterObject(kPath);
        bus.unregisterService(kService);
    }
    m_busName.clear();
    m_registered = false;
    Q_EMIT registeredChanged();
}

// ---------------------------------------------------------------- time

QDateTime AlertScheduler::parseWhen(const QString &when)
{
    const QString w = when.trimmed();
    if (w.isEmpty() || w.size() > 64)
        return {};
    QDateTime t = QDateTime::fromString(w, Qt::ISODateWithMs);
    if (!t.isValid())
        t = QDateTime::fromString(w, Qt::ISODate);
    return t;
}

QDateTime AlertScheduler::nextOccurrence(const QDateTime &start, const QString &repeat, const QDateTime &after)
{
    if (!start.isValid() || !knownRepeat(repeat))
        return {};
    const bool weekdays = repeat == QLatin1String("weekdays");
    if (start > after && !(weekdays && isWeekend(start)))
        return start;
    if (repeat.isEmpty())
        return {};
    const int step = repeat == QLatin1String("weekly") ? 7 : 1;
    // Jump close to `after` first (local dates, so wall-clock time survives DST).
    qint64 days = qMax<qint64>(0, start.date().daysTo(after.date()));
    days -= days % step;
    if (days > 0)
        days -= step; // land just before, then walk forward
    QDateTime t = start.addDays(qMax<qint64>(0, days));
    for (int i = 0; i < kMaxSteps; ++i) {
        if (t > after && !(weekdays && isWeekend(t)))
            return t;
        t = t.addDays(step);
    }
    return {};
}

QDateTime AlertScheduler::now() const
{
    return m_nowOverride > 0 ? QDateTime::fromMSecsSinceEpoch(m_nowOverride) : QDateTime::currentDateTime();
}

void AlertScheduler::setNow(qint64 msecs)
{
    m_nowOverride = qMax<qint64>(0, msecs);
    plan();
}

void AlertScheduler::plan()
{
    if (m_alerts.isEmpty() || m_nowOverride > 0) {
        m_timer.stop(); // tests drive deliverDue() themselves
        return;
    }
    const QDateTime n = now();
    qint64 soonest = std::numeric_limits<qint64>::max();
    for (const Alert &a : std::as_const(m_alerts))
        soonest = qMin(soonest, n.msecsTo(a.when));
    m_timer.start(int(qBound(qint64(0), soonest, qint64(kMaxPollMs))));
}

// ---------------------------------------------------------------- API

int AlertScheduler::indexOf(const QString &appId, const QString &alertId) const
{
    for (int i = 0; i < m_alerts.size(); ++i)
        if (m_alerts.at(i).appId == appId && m_alerts.at(i).id == alertId)
            return i;
    return -1;
}

bool AlertScheduler::Schedule(const QString &appId, const QString &alertId, const QString &when,
                              const QVariantMap &options)
{
    if (!cleanId(appId) || !cleanId(alertId) || AppModel::instance()->indexOf(appId) < 0)
        return false;
    Alert a;
    a.appId = appId;
    a.id = alertId;
    a.repeat = options.value(QStringLiteral("repeat")).toString();
    if (!knownRepeat(a.repeat))
        return false;
    const QDateTime start = parseWhen(when);
    if (!start.isValid())
        return false;
    const QDateTime n = now();
    // A one-shot alert slightly in the past fires at once; repeating ones start at
    // their next occurrence.
    a.when = a.repeat.isEmpty() ? start : nextOccurrence(start, a.repeat, n.addMSecs(-1));
    if (!a.when.isValid() || a.when.msecsTo(n) > kLateGraceMs)
        return false;
    a.title = options.value(QStringLiteral("title")).toString().left(kMaxTitleLength);
    a.body = options.value(QStringLiteral("body")).toString().left(kMaxBodyLength);
    const QString uri = options.value(QStringLiteral("uri")).toString();
    if (!uri.isEmpty()) {
        a.uri = ShellLauncher::normalizedUri(uri);
        if (a.uri.isEmpty())
            return false;
    }
    a.urgent = options.value(QStringLiteral("urgent")).toBool();

    const int existing = indexOf(appId, alertId);
    if (existing >= 0) {
        m_alerts[existing] = a;
    } else {
        const auto perApp = std::count_if(m_alerts.cbegin(), m_alerts.cend(),
                                          [&](const Alert &x) { return x.appId == appId; });
        if (perApp >= kMaxPerApp || m_alerts.size() >= kMaxTotal)
            return false;
        m_alerts.append(a);
    }
    save();
    plan();
    Q_EMIT changed();
    return true;
}

bool AlertScheduler::Cancel(const QString &appId, const QString &alertId)
{
    const int i = indexOf(appId, alertId);
    if (i < 0)
        return false;
    m_alerts.removeAt(i);
    save();
    plan();
    Q_EMIT changed();
    return true;
}

int AlertScheduler::CancelAll(const QString &appId)
{
    const auto removed = m_alerts.removeIf([&](const Alert &a) { return a.appId == appId; });
    if (removed > 0) {
        save();
        plan();
        Q_EMIT changed();
    }
    return int(removed);
}

QStringList AlertScheduler::Pending(const QString &appId) const
{
    QList<Alert> mine;
    for (const Alert &a : m_alerts)
        if (a.appId == appId)
            mine.append(a);
    std::stable_sort(mine.begin(), mine.end(), [](const Alert &x, const Alert &y) { return x.when < y.when; });
    QStringList ids;
    for (const Alert &a : std::as_const(mine))
        ids.append(a.id);
    return ids;
}

namespace {
QVariantMap toMap(const AlertScheduler::Alert &a)
{
    if (a.appId.isEmpty())
        return {};
    return {{QStringLiteral("appId"), a.appId},       {QStringLiteral("id"), a.id},
            {QStringLiteral("when"), a.when},         {QStringLiteral("repeat"), a.repeat},
            {QStringLiteral("title"), a.title},       {QStringLiteral("body"), a.body},
            {QStringLiteral("uri"), a.uri},           {QStringLiteral("urgent"), a.urgent}};
}
} // namespace

QVariantMap AlertScheduler::alert(const QString &appId, const QString &alertId) const
{
    const int i = indexOf(appId, alertId);
    return i < 0 ? QVariantMap() : toMap(m_alerts.at(i));
}

QVariantMap AlertScheduler::alertForNotification(int notificationId) const
{
    return toMap(m_byNotification.value(notificationId));
}

bool AlertScheduler::openFromNotification(int notificationId)
{
    const Alert a = m_byNotification.value(notificationId);
    AppModel *apps = AppModel::instance();
    if (a.appId.isEmpty() || apps->indexOf(a.appId) < 0)
        return false;
    return a.uri.isEmpty() ? apps->launch(a.appId) : apps->launchWithUrl(a.appId, a.uri);
}

// ---------------------------------------------------------------- delivery

int AlertScheduler::deliverDue()
{
    const QDateTime n = now();
    int fired = 0;
    bool touched = false;
    QList<Alert> due;
    for (int i = 0; i < m_alerts.size();) {
        Alert &a = m_alerts[i];
        if (a.when > n) {
            ++i;
            continue;
        }
        touched = true;
        const qint64 lateBy = a.when.msecsTo(n);
        if (lateBy <= kLateGraceMs) {
            due.append(a);
        }
        const QDateTime next = a.repeat.isEmpty() ? QDateTime() : nextOccurrence(a.when, a.repeat, n);
        if (next.isValid()) {
            a.when = next;
            ++i;
        } else {
            m_alerts.removeAt(i);
        }
    }
    std::stable_sort(due.begin(), due.end(), [](const Alert &x, const Alert &y) { return x.when < y.when; });
    for (const Alert &a : std::as_const(due)) {
        deliver(a, a.when.msecsTo(n) > kMaxPollMs);
        ++fired;
    }
    if (touched) {
        save();
        Q_EMIT changed();
    }
    return fired;
}

void AlertScheduler::deliver(const Alert &a, bool late)
{
    Q_EMIT Fired(a.appId, a.id);
    const QString appName = AppModel::instance()->app(a.appId).value(QStringLiteral("name")).toString();
    QString body = a.body;
    if (late) {
        const QString at = QLocale().toString(a.when.time(), QLocale::ShortFormat);
        body = body.isEmpty() ? tr("Missed, %1").arg(at) : tr("%1 (missed, %2)").arg(body, at);
    }
    const QVariantMap fields{
        {QStringLiteral("appName"), appName.isEmpty() ? a.appId : appName},
        {QStringLiteral("appId"), a.appId},
        {QStringLiteral("summary"), a.title.isEmpty() ? appName : a.title},
        {QStringLiteral("body"), body},
        {QStringLiteral("category"), kCategory},
        {QStringLiteral("urgency"), a.urgent ? 2 : 1},
        {QStringLiteral("actions"), QVariantList{QVariantMap{{QStringLiteral("key"), QStringLiteral("default")},
                                                             {QStringLiteral("label"), tr("Open")}}}},
    };
    NotificationStore *store = NotificationStore::instance();
    const int id = store->post(fields);
    if (id > 0 && !store->get(id).isEmpty())
        m_byNotification.insert(id, a);
    Q_EMIT delivered(a.appId, a.id, id > 0 && !store->get(id).isEmpty() ? id : 0);
}

// ---------------------------------------------------------------- storage

void AlertScheduler::setStorePath(const QString &path)
{
    if (m_storePath == path)
        return;
    m_storePath = path;
    m_alerts.clear();
    load();
    plan();
    Q_EMIT storePathChanged();
    Q_EMIT changed();
}

void AlertScheduler::load()
{
    if (m_storePath.isEmpty())
        return;
    QFile f(m_storePath);
    if (!f.exists() || f.size() > kMaxStoreBytes || !f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray arr = QJsonDocument::fromJson(f.readAll()).array();
    for (const QJsonValue &v : arr) {
        if (m_alerts.size() >= kMaxTotal)
            break;
        const QJsonObject o = v.toObject();
        Alert a;
        a.appId = o.value(QLatin1String("appId")).toString();
        a.id = o.value(QLatin1String("id")).toString();
        a.when = parseWhen(o.value(QLatin1String("when")).toString());
        a.repeat = o.value(QLatin1String("repeat")).toString();
        a.title = o.value(QLatin1String("title")).toString().left(kMaxTitleLength);
        a.body = o.value(QLatin1String("body")).toString().left(kMaxBodyLength);
        a.uri = ShellLauncher::normalizedUri(o.value(QLatin1String("uri")).toString());
        a.urgent = o.value(QLatin1String("urgent")).toBool();
        if (!cleanId(a.appId) || !cleanId(a.id) || !a.when.isValid() || !knownRepeat(a.repeat)
            || indexOf(a.appId, a.id) >= 0)
            continue;
        m_alerts.append(a);
    }
}

void AlertScheduler::save() const
{
    if (m_storePath.isEmpty())
        return;
    QJsonArray arr;
    for (const Alert &a : m_alerts) {
        arr.append(QJsonObject{{QStringLiteral("appId"), a.appId},
                               {QStringLiteral("id"), a.id},
                               // Local times stay local (no offset): a daily 07:00 alarm
                               // stays at 07:00 after a time-zone change.
                               {QStringLiteral("when"), a.when.toString(Qt::ISODateWithMs)},
                               {QStringLiteral("repeat"), a.repeat},
                               {QStringLiteral("title"), a.title},
                               {QStringLiteral("body"), a.body},
                               {QStringLiteral("uri"), a.uri},
                               {QStringLiteral("urgent"), a.urgent}});
    }
    QDir().mkpath(QFileInfo(m_storePath).absolutePath());
    QSaveFile f(m_storePath);
    if (!f.open(QIODevice::WriteOnly)) {
        qWarning("tessera: cannot write %s", qPrintable(m_storePath));
        return;
    }
    f.write(QJsonDocument(arr).toJson(QJsonDocument::Indented));
    if (!f.commit())
        qWarning("tessera: cannot write %s", qPrintable(m_storePath));
}
