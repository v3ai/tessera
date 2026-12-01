// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QDBusConnection>
#include <QDBusContext>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QTimer;
class LiveActivitiesAdaptor;

// Live activities (lockscreen spec 13.1): ongoing, glanceable state an app
// publishes (a timer, a delivery, a score) for the lock screen, the cover sheet
// and the status bar. One list, newest first. D-Bus interface
// org.tessera.LiveActivities1 at /org/tessera/LiveActivities on the session bus
// (not in mock mode: in-process only, seeded when TESSERA_MOCK_LIVE=1).
//
// Limits: attributes + state at most 4 KB (JSON), at most 5 live activities per
// app, live at most 8 h after start (then ended automatically), an ended one
// stays until its dismissAt, at most 4 h after ending and 12 h after start.
// Roles: id, appId, appName, iconName, template, attributes, state, relevance,
// staleTime, stale, phase ("active" | "stale" | "ended"), startTime, endTime,
// dismissAt, accent, background, actions.
class LiveActivityStore : public QAbstractListModel, protected QDBusContext
{
    Q_OBJECT
    QML_NAMED_ELEMENT(LiveActivities)
    QML_SINGLETON
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(bool onBus READ onBus NOTIFY onBusChanged)

public:
    enum Role {
        IdRole = Qt::UserRole + 1, AppIdRole, AppNameRole, IconNameRole, TemplateRole, AttributesRole,
        StateRole, RelevanceRole, StaleTimeRole, StaleRole, PhaseRole, StartTimeRole, EndTimeRole,
        DismissAtRole, AccentRole, BackgroundRole, ActionsRole
    };
    Q_ENUM(Role)

    static constexpr int kMaxPayloadBytes = 4096;
    static constexpr int kMaxPerApp = 5;
    static constexpr qint64 kMaxActiveMs = 8LL * 3600 * 1000;
    static constexpr qint64 kEndedKeepMs = 4LL * 3600 * 1000;
    static constexpr qint64 kMaxTotalMs = 12LL * 3600 * 1000;
    static constexpr int kMaxActions = 2;

    static LiveActivityStore *instance();
    static LiveActivityStore *create(QQmlEngine *, QJSEngine *);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_items.size()); }
    QString lastError() const { return m_lastError; }
    bool onBus() const { return m_onBus; }

    // Returns the new id, 0 when rejected (lastError says why). `options` may carry
    // appName, iconName, accent, background, actions ([{key, label, icon}]).
    Q_INVOKABLE uint start(const QString &appId, const QString &templ, const QVariantMap &attributes,
                           const QVariantMap &state, double relevance = 0.5, qint64 staleMs = 0,
                           const QVariantMap &options = {});
    // Merges `state` into the activity's state. `alert` asks for attention (wakes a
    // locked screen, banner when unlocked). staleMs > 0 sets a new stale time.
    Q_INVOKABLE bool update(uint id, const QVariantMap &state, bool alert = false, qint64 staleMs = 0);
    // dismissMs: 0 = default (4 h), -1 = remove now, otherwise that long (capped).
    Q_INVOKABLE bool end(uint id, const QVariantMap &finalState = {}, qint64 dismissMs = 0);
    // The user swiped it away: removed now, Dismissed is emitted.
    Q_INVOKABLE void dismiss(uint id);
    // A button of the activity was pressed: forwarded to the app.
    Q_INVOKABLE void invokeAction(uint id, const QString &key);
    Q_INVOKABLE QVariantMap get(uint id) const;
    Q_INVOKABLE void clear();

    // Tests: a fake clock (ms since epoch); 0 returns to the real clock. Advancing
    // the fake clock runs the lifetime rules immediately.
    Q_INVOKABLE void setNow(qint64 ms);
    Q_INVOKABLE void advanceClock(qint64 ms);
    qint64 now() const;

    bool registerOnBus(const QDBusConnection &bus);
    void seedMock();

Q_SIGNALS:
    void countChanged();
    void lastErrorChanged();
    void onBusChanged();
    void actionInvoked(uint id, const QString &key);
    void dismissed(uint id);
    void alerted(uint id);   // an update asked for attention

private:
    friend class LiveActivitiesAdaptor;
    explicit LiveActivityStore(QObject *parent = nullptr);
    struct Item {
        uint id = 0;
        QString appId, appName, iconName, templ;
        QVariantMap attributes, state;
        double relevance = 0.5;
        qint64 staleTime = 0;     // 0: never stale
        QString phase = QStringLiteral("active");
        qint64 startTime = 0, endTime = 0, dismissAt = 0;
        QString accent, background;
        QVariantList actions;
    };
    int rowOf(uint id) const;
    bool fail(const QString &message);
    void changed(int row);
    void sweep();
    void scheduleSweep();
    static int payloadSize(const QVariantMap &attributes, const QVariantMap &state);

    QList<Item> m_items;
    uint m_nextId = 1;
    qint64 m_fakeNow = 0;
    QString m_lastError;
    QTimer *m_sweepTimer = nullptr;
    bool m_onBus = false;
    LiveActivitiesAdaptor *m_adaptor = nullptr;
};
