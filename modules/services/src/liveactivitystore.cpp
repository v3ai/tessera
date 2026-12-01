// SPDX-License-Identifier: GPL-3.0-or-later
#include "liveactivitystore.h"

#include <QDateTime>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>

#include "appmodel.h"
#include "liveactivitiesadaptor.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

namespace {
const char kBusName[] = "org.tessera.LiveActivities1";
const char kBusPath[] = "/org/tessera/LiveActivities";
const QStringList kTemplates = {QStringLiteral("progress"), QStringLiteral("timer"), QStringLiteral("score"),
                                QStringLiteral("call"), QStringLiteral("media"), QStringLiteral("generic")};
} // namespace

LiveActivityStore::LiveActivityStore(QObject *parent)
    : QAbstractListModel(parent)
{
    m_sweepTimer = new QTimer(this);
    m_sweepTimer->setSingleShot(true);
    connect(m_sweepTimer, &QTimer::timeout, this, &LiveActivityStore::sweep);
}

LiveActivityStore *LiveActivityStore::instance()
{
    static LiveActivityStore *s = [] {
        auto *store = new LiveActivityStore(nullptr);
        Registry::instance()->registerObject(QStringLiteral("LiveActivities"), store);
        auto *session = Session::instance();
        if (session->mock()) {
            if (qEnvironmentVariableIntValue("TESSERA_MOCK_LIVE") == 1)
                store->seedMock();
        } else {
            store->registerOnBus(QDBusConnection::sessionBus());
        }
        return store;
    }();
    return s;
}

LiveActivityStore *LiveActivityStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

// ------------------------------------------------------------------ model

int LiveActivityStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

QVariant LiveActivityStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const Item &a = m_items.at(index.row());
    switch (role) {
    case IdRole: return a.id;
    case AppIdRole: return a.appId;
    case AppNameRole: return a.appName;
    case IconNameRole: return a.iconName;
    case TemplateRole: return a.templ;
    case AttributesRole: return a.attributes;
    case StateRole: return a.state;
    case RelevanceRole: return a.relevance;
    case StaleTimeRole: return a.staleTime;
    case StaleRole: return a.phase == u"stale";
    case PhaseRole: return a.phase;
    case StartTimeRole: return a.startTime;
    case EndTimeRole: return a.endTime;
    case DismissAtRole: return a.dismissAt;
    case AccentRole: return a.accent;
    case BackgroundRole: return a.background;
    case ActionsRole: return a.actions;
    default: return {};
    }
}

QHash<int, QByteArray> LiveActivityStore::roleNames() const
{
    return {{IdRole, "activityId"}, {AppIdRole, "appId"}, {AppNameRole, "appName"}, {IconNameRole, "iconName"},
            {TemplateRole, "template"}, {AttributesRole, "attributes"}, {StateRole, "activityState"},
            {RelevanceRole, "relevance"}, {StaleTimeRole, "staleTime"}, {StaleRole, "stale"},
            {PhaseRole, "phase"}, {StartTimeRole, "startTime"}, {EndTimeRole, "endTime"},
            {DismissAtRole, "dismissAt"}, {AccentRole, "accent"}, {BackgroundRole, "background"},
            {ActionsRole, "actions"}};
}

int LiveActivityStore::rowOf(uint id) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items.at(i).id == id)
            return i;
    return -1;
}

void LiveActivityStore::changed(int row)
{
    const QModelIndex i = index(row);
    Q_EMIT dataChanged(i, i);
}

bool LiveActivityStore::fail(const QString &message)
{
    m_lastError = message;
    Q_EMIT lastErrorChanged();
    return false;
}

int LiveActivityStore::payloadSize(const QVariantMap &attributes, const QVariantMap &state)
{
    const QJsonObject o{{QStringLiteral("a"), QJsonObject::fromVariantMap(attributes)},
                        {QStringLiteral("s"), QJsonObject::fromVariantMap(state)}};
    return int(QJsonDocument(o).toJson(QJsonDocument::Compact).size());
}

qint64 LiveActivityStore::now() const
{
    return m_fakeNow > 0 ? m_fakeNow : QDateTime::currentMSecsSinceEpoch();
}

void LiveActivityStore::setNow(qint64 ms)
{
    m_fakeNow = ms;
    sweep();
}

void LiveActivityStore::advanceClock(qint64 ms)
{
    if (m_fakeNow <= 0)
        m_fakeNow = QDateTime::currentMSecsSinceEpoch();
    m_fakeNow += ms;
    sweep();
}

// ------------------------------------------------------------------ API

uint LiveActivityStore::start(const QString &appId, const QString &templ, const QVariantMap &attributes,
                              const QVariantMap &state, double relevance, qint64 staleMs, const QVariantMap &options)
{
    if (appId.isEmpty()) {
        fail(QStringLiteral("app_id is empty"));
        return 0;
    }
    if (!kTemplates.contains(templ)) {
        fail(QStringLiteral("unknown template \"%1\"").arg(templ));
        return 0;
    }
    if (payloadSize(attributes, state) > kMaxPayloadBytes) {
        fail(QStringLiteral("attributes + state exceed %1 bytes").arg(kMaxPayloadBytes));
        return 0;
    }
    int live = 0;
    for (const Item &a : std::as_const(m_items))
        live += a.appId == appId && a.phase != u"ended";
    if (live >= kMaxPerApp) {
        fail(QStringLiteral("%1 already has %2 live activities").arg(appId).arg(kMaxPerApp));
        return 0;
    }

    Item a;
    a.id = m_nextId++;
    a.appId = appId;
    a.templ = templ;
    a.attributes = attributes;
    a.state = state;
    a.relevance = qBound(0.0, relevance, 1.0);
    a.startTime = now();
    a.staleTime = staleMs > 0 ? a.startTime + staleMs : 0;
    const QVariantMap app = AppModel::instance()->app(appId);
    a.appName = options.value(QStringLiteral("appName"), app.value(QStringLiteral("name"), appId)).toString();
    a.iconName = options.value(QStringLiteral("iconName"), app.value(QStringLiteral("icon"))).toString();
    a.accent = options.value(QStringLiteral("accent")).toString();
    a.background = options.value(QStringLiteral("background")).toString();
    a.actions = options.value(QStringLiteral("actions")).toList().mid(0, kMaxActions);

    beginInsertRows({}, 0, 0);
    m_items.prepend(a);
    endInsertRows();
    Q_EMIT countChanged();
    scheduleSweep();
    return a.id;
}

bool LiveActivityStore::update(uint id, const QVariantMap &state, bool alert, qint64 staleMs)
{
    const int row = rowOf(id);
    if (row < 0)
        return fail(QStringLiteral("no live activity %1").arg(id));
    Item &a = m_items[row];
    if (a.phase == u"ended")
        return fail(QStringLiteral("live activity %1 has ended").arg(id));
    QVariantMap merged = a.state;
    for (auto it = state.cbegin(); it != state.cend(); ++it)
        merged.insert(it.key(), it.value());
    if (payloadSize(a.attributes, merged) > kMaxPayloadBytes)
        return fail(QStringLiteral("attributes + state exceed %1 bytes").arg(kMaxPayloadBytes));
    a.state = merged;
    if (staleMs > 0)
        a.staleTime = now() + staleMs;
    if (a.phase == u"stale" && (a.staleTime == 0 || a.staleTime > now()))
        a.phase = QStringLiteral("active");   // fresh data
    changed(row);
    if (alert) {
        if (ShellState::instance()->property("locked").toBool())
            ShellState::instance()->requestWake(QStringLiteral("activity"));
        Q_EMIT alerted(id);
    }
    scheduleSweep();
    return true;
}

bool LiveActivityStore::end(uint id, const QVariantMap &finalState, qint64 dismissMs)
{
    const int row = rowOf(id);
    if (row < 0)
        return fail(QStringLiteral("no live activity %1").arg(id));
    if (dismissMs < 0) {
        beginRemoveRows({}, row, row);
        m_items.removeAt(row);
        endRemoveRows();
        Q_EMIT countChanged();
        return true;
    }
    Item &a = m_items[row];
    for (auto it = finalState.cbegin(); it != finalState.cend(); ++it)
        a.state.insert(it.key(), it.value());
    a.phase = QStringLiteral("ended");
    a.endTime = now();
    const qint64 keep = dismissMs == 0 ? kEndedKeepMs : qMin(dismissMs, kEndedKeepMs);
    a.dismissAt = qMin(a.endTime + keep, a.startTime + kMaxTotalMs);
    changed(row);
    scheduleSweep();
    return true;
}

void LiveActivityStore::dismiss(uint id)
{
    const int row = rowOf(id);
    if (row < 0)
        return;
    beginRemoveRows({}, row, row);
    m_items.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    Q_EMIT dismissed(id);
}

void LiveActivityStore::invokeAction(uint id, const QString &key)
{
    if (rowOf(id) >= 0 && !key.isEmpty())
        Q_EMIT actionInvoked(id, key);
}

QVariantMap LiveActivityStore::get(uint id) const
{
    const int row = rowOf(id);
    if (row < 0)
        return {};
    QVariantMap m;
    const auto roles = roleNames();
    for (auto it = roles.cbegin(); it != roles.cend(); ++it)
        m.insert(QString::fromLatin1(it.value()), data(index(row), it.key()));
    return m;
}

void LiveActivityStore::clear()
{
    if (m_items.isEmpty())
        return;
    beginResetModel();
    m_items.clear();
    endResetModel();
    Q_EMIT countChanged();
}

// ------------------------------------------------------------------ lifetime

// Stale flags, the 8 h auto-end and removal of ended activities; then arm the
// timer for the next deadline.
void LiveActivityStore::sweep()
{
    const qint64 t = now();
    for (int row = int(m_items.size()) - 1; row >= 0; --row) {
        Item &a = m_items[row];
        if (a.phase != u"ended" && t - a.startTime >= kMaxActiveMs) {
            a.phase = QStringLiteral("ended");
            a.endTime = t;
            a.dismissAt = qMin(t + kEndedKeepMs, a.startTime + kMaxTotalMs);
            changed(row);
        }
        if (a.phase == u"active" && a.staleTime > 0 && t >= a.staleTime) {
            a.phase = QStringLiteral("stale");
            changed(row);
        }
        if (a.phase == u"ended" && t >= a.dismissAt) {
            beginRemoveRows({}, row, row);
            m_items.removeAt(row);
            endRemoveRows();
            Q_EMIT countChanged();
        }
    }
    scheduleSweep();
}

void LiveActivityStore::scheduleSweep()
{
    if (m_fakeNow > 0) {   // tests drive the clock
        m_sweepTimer->stop();
        return;
    }
    const qint64 t = now();
    qint64 next = -1;
    auto consider = [&](qint64 at) {
        if (at > 0 && (next < 0 || at < next))
            next = at;
    };
    for (const Item &a : std::as_const(m_items)) {
        if (a.phase != u"ended")
            consider(a.startTime + kMaxActiveMs);
        if (a.phase == u"active")
            consider(a.staleTime);
        if (a.phase == u"ended")
            consider(a.dismissAt);
    }
    if (next < 0) {
        m_sweepTimer->stop();
        return;
    }
    m_sweepTimer->start(int(qBound<qint64>(0, next - t + 5, 60LL * 60 * 1000)));
}

// ------------------------------------------------------------------ D-Bus / mock

bool LiveActivityStore::registerOnBus(const QDBusConnection &bus)
{
    if (m_onBus)
        return true;
    if (!bus.isConnected())
        return false;
    QDBusConnection conn = bus;
    if (!m_adaptor)
        m_adaptor = new LiveActivitiesAdaptor(this);
    if (!conn.registerObject(QString::fromLatin1(kBusPath), this))
        return false;
    if (!conn.registerService(QString::fromLatin1(kBusName))) {
        conn.unregisterObject(QString::fromLatin1(kBusPath));
        return false;
    }
    m_onBus = true;
    Q_EMIT onBusChanged();
    return true;
}

void LiveActivityStore::seedMock()
{
    start(QStringLiteral("org.tessera.mock.clock"), QStringLiteral("timer"), {{QStringLiteral("title"), QStringLiteral("Timer")}},
          {{QStringLiteral("endTime"), now() + 9 * 60 * 1000}, {QStringLiteral("paused"), false}}, 0.8, 0,
          {{QStringLiteral("actions"), QVariantList{QVariantMap{{QStringLiteral("key"), QStringLiteral("pause")},
                                                                {QStringLiteral("label"), QStringLiteral("Pause")},
                                                                {QStringLiteral("icon"), QStringLiteral("media-playback-pause-symbolic")}},
                                                    QVariantMap{{QStringLiteral("key"), QStringLiteral("cancel")},
                                                                {QStringLiteral("label"), QStringLiteral("Cancel")},
                                                                {QStringLiteral("icon"), QStringLiteral("window-close-symbolic")}}}}});
    start(QStringLiteral("org.tessera.mock.maps"), QStringLiteral("progress"), {{QStringLiteral("title"), QStringLiteral("Delivery")}},
          {{QStringLiteral("status"), QStringLiteral("On the way")}, {QStringLiteral("progress"), 0.6}}, 0.5,
          30 * 60 * 1000);
}
