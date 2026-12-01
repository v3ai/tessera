// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QList>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// One entry of the notification list (the data behind org.freedesktop.Notifications).
struct Notification
{
    uint id = 0;
    QString appId;      // desktop-entry hint, "" when the sender gave none
    QString appName;
    QString summary;
    QString body;
    QString iconName;   // app_icon argument (icon name or file path)
    QString imagePath;  // image-path hint
    QString category;
    QString appKey;     // the app: appId, else appName (mutes and per-app settings use it)
    QString thread;     // x-tessera-thread hint: its own group inside the app ("" = none)
    QString group;      // grouping key: appKey, or appKey + "/" + thread
    QString level = QStringLiteral("active"); // interruption level: passive, active, time-sensitive, critical
    QString hiddenBody; // x-tessera-hidden-body: shown instead of "Notification" when previews are hidden
    bool seen = false;      // listed on the lock screen until seen (unlock, banner shown, center opened)
    bool silenced = false;  // arrived quietly because of Do Not Disturb or a mute
    QDateTime time;
    int urgency = 1;    // 0 low, 1 normal, 2 critical
    QVariantList actions; // [{key, label, destructive, auth}]
    bool transient = false; // banner only: never kept in the history, never persisted
    bool resident = false;  // survives an action invocation
    bool silent = false;    // suppress-sound hint: no haptic tick
    int expireTimeout = -1; // ms as sent by the client: -1 default, 0 never
    qint64 expiresAt = 0;   // ms since epoch, 0 = does not expire

    QVariantMap toMap() const;
    static Notification fromMap(const QVariantMap &m);
};

// Flat list of every live notification, newest first. Roles: id, appId, appName,
// summary, body, iconName, imagePath, category, group, time (Date), urgency,
// actions, transient, resident, silent. `get(i)` returns the same as a map,
// so it can stand in for the old ListModel.
class NotificationModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Role {
        IdRole = Qt::UserRole + 1, AppIdRole, AppNameRole, SummaryRole, BodyRole, IconNameRole,
        ImagePathRole, CategoryRole, GroupRole, TimeRole, UrgencyRole, ActionsRole, TransientRole,
        ResidentRole, SilentRole, AppKeyRole, ThreadRole, LevelRole, HiddenBodyRole, SeenRole, SilencedRole
    };
    explicit NotificationModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_items.size()); }
    const QList<Notification> &items() const { return m_items; }
    int indexOfId(uint id) const;

    Q_INVOKABLE QVariantMap get(int row) const;

    void prepend(const Notification &n);
    // Replace in place and move the entry to the top (an update counts as news).
    void replace(int row, const Notification &n);
    void removeAt(int row);
    void clearAll();
    // Marks the rows seen; returns how many changed.
    int setSeen(const QList<int> &rows);

Q_SIGNALS:
    void countChanged();

private:
    QList<Notification> m_items;
};

// Notifications grouped by app (or app thread), newest group first, transient
// notifications left out. Filters: All, Recent (not seen yet: the lock screen),
// History (seen), Sections (recent groups, then history groups: one list for the
// lock screen and the Notification Center with a history section).
// Roles: key (unique in the model), groupKey (the store's grouping key), history,
// appId, appName, appKey, iconName, count, latestTime, latestSummary, latestBody,
// urgency (max), items (list of notification maps, newest first).
class NotificationGroupModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Filter { All, Recent, History, Sections };
    enum Role {
        KeyRole = Qt::UserRole + 1, AppIdRole, AppNameRole, IconNameRole, CountRole, LatestTimeRole,
        LatestSummaryRole, LatestBodyRole, UrgencyRole, ItemsRole, GroupKeyRole, HistoryRole, AppKeyRole
    };
    explicit NotificationGroupModel(NotificationModel *source, Filter filter = All, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_groups.size()); }
    Q_INVOKABLE QVariantMap get(int row) const;

Q_SIGNALS:
    void countChanged();

private:
    struct Group
    {
        QString key, groupKey, appId, appName, appKey, iconName, latestSummary, latestBody;
        bool history = false;
        int count = 0;
        int urgency = 0;
        QDateTime latestTime;
        QVariantList items;
        bool sameAs(const Group &o) const;
    };
    void rebuild();
    QList<Group> compute() const;

    NotificationModel *m_source;
    Filter m_filter;
    QList<Group> m_groups;
};
