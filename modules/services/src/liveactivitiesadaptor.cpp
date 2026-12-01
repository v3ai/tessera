// SPDX-License-Identifier: GPL-3.0-or-later
#include "liveactivitiesadaptor.h"

#include <QDBusArgument>

#include "liveactivitystore.h"
#include "propwatcher.h"

namespace {
// a{sv} arrives with nested QDBusArguments; make it plain Qt types.
QVariantMap plainMap(const QVariantMap &m)
{
    QVariantMap out;
    for (auto it = m.cbegin(); it != m.cend(); ++it)
        out.insert(it.key(), PropWatcher::plain(it.value()));
    return out;
}
} // namespace

LiveActivitiesAdaptor::LiveActivitiesAdaptor(LiveActivityStore *store)
    : QDBusAbstractAdaptor(store)
    , m_store(store)
{
    setAutoRelaySignals(false);
    connect(store, &LiveActivityStore::actionInvoked, this, &LiveActivitiesAdaptor::ActionInvoked);
    connect(store, &LiveActivityStore::dismissed, this, &LiveActivitiesAdaptor::Dismissed);
}

uint LiveActivitiesAdaptor::Start(const QString &app_id, const QString &templ, const QVariantMap &attributes,
                                  const QVariantMap &state, double relevance, qlonglong stale_ms)
{
    const uint id = m_store->start(app_id, templ, plainMap(attributes), plainMap(state), relevance, stale_ms);
    if (id == 0 && m_store->calledFromDBus())
        m_store->sendErrorReply(QDBusError::InvalidArgs, m_store->lastError());
    return id;
}

void LiveActivitiesAdaptor::Update(uint id, const QVariantMap &state, bool alert, qlonglong stale_ms)
{
    if (!m_store->update(id, plainMap(state), alert, stale_ms) && m_store->calledFromDBus())
        m_store->sendErrorReply(QDBusError::InvalidArgs, m_store->lastError());
}

void LiveActivitiesAdaptor::End(uint id, const QVariantMap &final_state, qlonglong dismiss_ms)
{
    if (!m_store->end(id, plainMap(final_state), dismiss_ms) && m_store->calledFromDBus())
        m_store->sendErrorReply(QDBusError::InvalidArgs, m_store->lastError());
}
