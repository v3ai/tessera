// SPDX-License-Identifier: GPL-3.0-or-later
// SmsNotifier — texts that arrive while Messages is not running still notify
// (apps-comm spec 5.6). OWNED BY CORE (shell).
//
// On Telephony.messageReceived, when no window of `appId` exists, posts a
// notification titled with the sender's name (vCard address book, else the
// number), body = text, appId = Messages, category "im.received", one per
// conversation (a newer text replaces the card). Tapping it starts Messages
// on that thread: `<Exec> --conversation=<key>` through AppModel.launchWithUrl
// (the app's %u field code; a running single-instance app gets the argument
// forwarded). The shell never deletes modem SMS: Messages imports them.
#pragma once

#include <QHash>
#include <QObject>
#include <QQmlEngine>
#include <QVariantMap>

class SmsNotifier : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // Desktop id of the messaging app (window check, notification appId, launch target).
    Q_PROPERTY(QString appId READ appId WRITE setAppId NOTIFY appIdChanged)
    Q_PROPERTY(QString appName READ appName WRITE setAppName NOTIFY appIdChanged)
    // vCard directories searched for the sender's name (default: <dataDir>/contacts
    // and ~/.local/share/contacts outside mock mode; none in mock mode).
    Q_PROPERTY(QStringList contactDirs READ contactDirs WRITE setContactDirs NOTIFY contactDirsChanged)
    // Notifications this object posted (tests).
    Q_PROPERTY(int postedCount READ postedCount NOTIFY posted)

public:
    explicit SmsNotifier(QObject *parent = nullptr);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    QString appId() const { return m_appId; }
    void setAppId(const QString &id);
    QString appName() const { return m_appName; }
    void setAppName(const QString &name);
    QStringList contactDirs() const { return m_contactDirs; }
    void setContactDirs(const QStringList &dirs);
    int postedCount() const { return m_postedCount; }

    // Handle one received text: returns the notification id, or 0 when the
    // messaging app is running (it notifies itself) or nothing was posted.
    Q_INVOKABLE int handleMessage(const QString &number, const QString &text);
    // Conversation key / hints of a notification this object posted ({} if not ours).
    Q_INVOKABLE QString conversationFor(int notificationId) const;
    Q_INVOKABLE QVariantMap hintsFor(int notificationId) const;
    // Open the conversation of one of our notifications (what a tap does).
    Q_INVOKABLE bool openConversation(int notificationId);
    Q_INVOKABLE bool appRunning() const;
    Q_INVOKABLE QString displayName(const QString &number) const;

    // "+1 (555) 010-0100" -> "+15550100100"; alphanumeric senders ("BANK") are kept.
    // Same rule as the Messages store, so the key opens the same thread.
    static QString normalize(const QString &number);
    // Two numbers are the same subscriber when the last 7..9 digits match.
    static bool sameNumber(const QString &a, const QString &b);
    // FN of the first card in `vcf` with a TEL matching `number`, "" if none.
    static QString nameInVcf(const QByteArray &vcf, const QString &number);

Q_SIGNALS:
    void enabledChanged();
    void appIdChanged();
    void contactDirsChanged();
    void posted(int notificationId, const QString &conversation);
    // A tap asked for the conversation (emitted before the launch).
    void openRequested(const QString &appId, const QString &conversation);

private:
    void onActionInvoked(uint id, const QString &key);
    void onClosed(uint id);

    bool m_enabled = true;
    QString m_appId = QStringLiteral("org.tessera.Messages");
    QString m_appName = QStringLiteral("Messages");
    QStringList m_contactDirs;
    int m_postedCount = 0;
    QHash<QString, int> m_idByKey; // conversation -> live notification id
    QHash<int, QString> m_keyById;
};
