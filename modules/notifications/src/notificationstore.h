// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "notificationmodel.h"

#include <QDBusConnection>
#include <QDBusContext>
#include <QDateTime>
#include <QHash>
#include <QImage>
#include <QStringList>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class NotificationsAdaptor;

// The notification server. One instance is the QML singleton `NotificationStore`
// and, outside mock mode, the owner of org.freedesktop.Notifications on the
// session bus. Without a bus (or when another daemon owns the name) it works
// as an in-process store: QML and tests can still post and dismiss.
class NotificationStore : public QObject, protected QDBusContext
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Every live notification (including transient ones), newest first.
    Q_PROPERTY(NotificationModel *model READ model CONSTANT)
    // The list of the lock screen and the Notification Center: recent (not seen) groups first,
    // then the history groups (role `history`). No transient entries.
    Q_PROPERTY(NotificationGroupModel *lockModel READ sections CONSTANT)
    // Every group, seen or not (one row per group key).
    Q_PROPERTY(NotificationGroupModel *groups READ groups CONSTANT)
    Q_PROPERTY(NotificationGroupModel *recentModel READ recent CONSTANT)
    Q_PROPERTY(NotificationGroupModel *historyModel READ history CONSTANT)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // Listed notifications not seen yet / seen (transient ones are not counted).
    Q_PROPERTY(int recentCount READ recentCount NOTIFY seenChanged)
    Q_PROPERTY(int historyCount READ historyCount NOTIFY seenChanged)
    // Recent notifications that arrived quietly because of Do Not Disturb ("3 silenced").
    Q_PROPERTY(int silencedCount READ silencedCount NOTIFY seenChanged)
    // Settings > Notifications > Show Previews: "always", "whenUnlocked" (default) or "never"
    // (`notifications.previews`; true / false of older configs mean always / never).
    Q_PROPERTY(QString previewsMode READ previewsMode NOTIFY previewsChanged)
    // True while cards must hide the message text (mode, ShellState.locked and lockAuthenticated).
    Q_PROPERTY(bool previewsHidden READ previewsHidden NOTIFY previewsChanged)
    // The owner is known while still locked (a face match, docs/specs/biometrics.md 7.4): "When
    // Unlocked" previews show. Follows ShellState.lockAuthenticated when core provides it; the lock
    // screen writes it meanwhile (and tests). Turns false whenever the phone unlocks or re-locks.
    Q_PROPERTY(bool lockAuthenticated READ lockAuthenticated WRITE setLockAuthenticated NOTIFY previewsChanged)
    // Notifications per appId (history only): {appId: n}. Drives app icon badges.
    Q_PROPERTY(QVariantMap badges READ badges NOTIFY badgesChanged)
    Q_PROPERTY(int totalBadge READ totalBadge NOTIFY badgesChanged)
    // Read-only mirror of ShellState.doNotDisturb (the single source of truth).
    Q_PROPERTY(bool doNotDisturb READ doNotDisturb NOTIFY doNotDisturbChanged)
    // appIds (group keys) the user muted; bind to this to show the state.
    Q_PROPERTY(QStringList mutedApps READ mutedApps NOTIFY mutedChanged)
    // "dbus" when we own org.freedesktop.Notifications, else "local".
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    // A notification tapped (or acted on) on the lock screen that waits for the unlock: its id
    // (0 = none) and the action key ("" = the tap itself). See requestUnlock().
    Q_PROPERTY(int pendingId READ pendingId NOTIFY pendingChanged)
    Q_PROPERTY(QString pendingAction READ pendingAction NOTIFY pendingChanged)

public:
    enum CloseReason { Expired = 1, Dismissed = 2, Closed = 3, Undefined = 4 };
    Q_ENUM(CloseReason)

    explicit NotificationStore(QObject *parent); // no default: QML must go through create()
    ~NotificationStore() override;
    static NotificationStore *instance();
    static NotificationStore *create(QQmlEngine *, QJSEngine *);

    NotificationModel *model() const { return m_model; }
    NotificationGroupModel *groups() const { return m_groups; }
    NotificationGroupModel *sections() const { return m_sections; }
    NotificationGroupModel *recent() const { return m_recent; }
    NotificationGroupModel *history() const { return m_history; }
    int count() const { return m_model->count(); }
    int recentCount() const;
    int historyCount() const;
    int silencedCount() const;
    QString previewsMode() const { return m_previewsMode; }
    bool previewsHidden() const;
    bool lockAuthenticated() const { return m_lockAuthenticated || m_stateAuthenticated; }
    void setLockAuthenticated(bool on);
    QVariantMap badges() const { return m_badges; }
    int totalBadge() const;
    bool doNotDisturb() const { return m_dnd; }
    // Test hook: production code follows ShellState.doNotDisturb.
    void setDoNotDisturb(bool on);
    QStringList mutedApps() const;
    QString backend() const { return m_onBus ? QStringLiteral("dbus") : QStringLiteral("local"); }

    // ---- QML / in-process API
    // Returns the id. Shows a banner unless DND / muted (critical always passes).
    Q_INVOKABLE int notify(const QString &appName, const QString &summary, const QString &body = {},
                           const QString &iconName = {}, const QString &appId = {});
    // Full form. Keys: appName, appId, summary, body, iconName, imagePath, category, urgency (0..2),
    // actions [{key,label}], transient, resident, silent, expireTimeout (ms), replacesId.
    Q_INVOKABLE int post(const QVariantMap &fields);
    Q_INVOKABLE void dismiss(int id) { close(uint(id), Dismissed); }
    Q_INVOKABLE void close(uint id, int reason = Dismissed);
    Q_INVOKABLE void clear();
    // key: a group key, or a lockModel key ("<group>#history" clears only the seen ones).
    Q_INVOKABLE void clearGroup(const QString &key);
    // Dismiss these ids (e.g. what a stack held when the user cleared it).
    Q_INVOKABLE void clearIds(const QVariantList &ids);
    // Seen notifications move from the lock screen list to the history section.
    Q_INVOKABLE void markSeen(int id);
    Q_INVOKABLE void markAllSeen();
    // Run an action: ActivationToken + ActionInvoked go out on the bus, then the notification
    // closes (reason Dismissed) unless it is resident.
    Q_INVOKABLE void invokeAction(int id, const QString &key);
    // The user tapped the notification itself: its "default" action, then dismiss.
    Q_INVOKABLE void activate(int id);
    Q_INVOKABLE QVariantMap get(int id) const;
    Q_INVOKABLE int badgeCount(const QString &appId) const;
    // Mutes are per app (appKey: appId, else app name). `until`: true = until unmuted, false =
    // unmute, a number = muted until that time (ms since the epoch, store clock).
    Q_INVOKABLE bool isMuted(const QString &appId) const;
    Q_INVOKABLE void setMuted(const QString &appId, const QVariant &until);
    // 0 = muted until unmuted, -1 = not muted, else the end of the mute (ms since the epoch).
    Q_INVOKABLE double mutedUntil(const QString &appId) const;
    // The store's clock (fake time in tests / mock), ms since the epoch.
    Q_INVOKABLE double nowMs() const { return double(now().toMSecsSinceEpoch()); }

    // ---- unlock-and-continue (lock screen)
    // Remember `id` (and an action `key`, "" for a plain tap) and ask the lock screen to unlock
    // (unlockRequested). The lock screen calls runPending() after a successful unlock (and after it
    // launched ShellState.pendingLaunchAppId), or dropPending() when the unlock was cancelled.
    Q_INVOKABLE void requestUnlock(int id, const QString &key = QString());
    Q_INVOKABLE void runPending();
    Q_INVOKABLE void dropPending();
    int pendingId() const { return int(m_pendingId); }
    QString pendingAction() const { return m_pendingKey; }

    // ---- D-Bus server
    // Claims org.freedesktop.Notifications + /org/freedesktop/Notifications on `bus`.
    // Returns false (and keeps working in-process) when that is not possible. When another daemon
    // owns the name we queue for it and `backend` flips to "dbus" once it is ours.
    bool registerOnBus(const QDBusConnection &bus);
    // Entry points used by the adaptor.
    uint dbusNotify(const QString &appName, uint replacesId, const QString &appIcon, const QString &summary,
                    const QString &body, const QStringList &actions, const QVariantMap &hints, int expireTimeout);
    QStringList capabilities() const;
    // Answer the D-Bus call being handled with an error (CloseNotification of an unknown id).
    void replyError(const QString &message) { sendErrorReply(QDBusError::InvalidArgs, message); }

    // ---- persistence
    // Where non-transient notifications are kept; "" disables it. Loading happens in setStoragePath.
    void setStoragePath(const QString &path);
    QString storagePath() const { return m_path; }
    void saveNow();
    static QString defaultStoragePath();

    // ---- test hooks
    void seedMock();
    // Replaces the clock (fake time) and re-checks timed mutes; an invalid time restores it.
    void setNowOverride(const QDateTime &t);
    // Parses the interruption level of a D-Bus notification (urgency byte + x-tessera-interruption).
    static QString levelFor(int urgency, const QString &hint);

Q_SIGNALS:
    void countChanged();
    void badgesChanged();
    void doNotDisturbChanged();
    void mutedChanged();
    void seenChanged();
    void previewsChanged();
    void backendChanged();
    void pendingChanged();
    // Someone asked to unlock the phone to continue with a notification (see requestUnlock()).
    void unlockRequested(int id);
    // A new notification arrived (always, also when DND hides the banner).
    void posted(int id);
    // An existing one was replaced (replaces_id).
    void updated(int id);
    // The UI should pop a banner for this one (DND / mute already applied).
    void banner(int id);
    // Mirrors of the D-Bus signals.
    void closed(uint id, uint reason);
    void actionInvoked(uint id, const QString &key);
    void activationToken(uint id, const QString &token);

private:
    uint nextId();
    QDateTime now() const;
    void refreshBadges();
    void rescheduleExpiry();
    void scheduleSave();
    void load();
    QString sanitize(const QString &text) const;
    QString storeImage(uint id, const QImage &img);
    void dropImage(uint id);
    void ownName();
    void readPreviews();
    void expireMutes();
    void scheduleMuteExpiry();
    void applyOwnership(bool owned);

private Q_SLOTS:
    void onOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    void onStateAuthenticatedChanged();

private:


    NotificationModel *m_model;
    NotificationGroupModel *m_groups;
    NotificationGroupModel *m_sections;
    NotificationGroupModel *m_recent;
    NotificationGroupModel *m_history;
    QVariantMap m_badges;
    QHash<QString, qint64> m_muted; // appKey -> until (ms since epoch), 0 = until unmuted
    QTimer m_muteTimer;
    QDateTime m_nowOverride;
    QString m_previewsMode = QStringLiteral("whenUnlocked");
    bool m_locked = false;
    bool m_lockAuthenticated = false;  // written (lock screen, tests)
    bool m_stateAuthenticated = false; // ShellState.lockAuthenticated, when core has it
    bool m_dnd = false;
    uint m_pendingId = 0;
    QString m_pendingKey;
    bool m_onBus = false;
    uint m_nextId = 1;
    QHash<uint, QString> m_imageFiles; // decoded image-data hints, removed with the notification
    int m_imageSerial = 0;
    QString m_path;
    QTimer m_expiry;
    QTimer m_saveTimer;
    NotificationsAdaptor *m_adaptor = nullptr;
    QDBusConnection m_bus{QString()};
};
