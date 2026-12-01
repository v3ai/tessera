#pragma once
// MessagesService - the app's single backend object (QML_ELEMENT). It ties together the local
// history (MessageStore), the contacts (ContactBook), the radio (SmsBackend) and desktop
// notifications, and hands QML two list models: ConversationModel and ThreadModel.
#include "contactbook.h"
#include "messagestore.h"
#include "smsbackend.h"

#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QHash>
#include <QQmlParserStatus>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class MessagesService;

namespace MessageFormat {
QString listTime(qint64 ts, qint64 now);     // "14:05", "Yesterday", "Wednesday", "12 Mar"
QString headerTime(qint64 ts, qint64 now);   // "Today 14:05", "Yesterday 09:12", ...
QString headerDay(qint64 ts, qint64 now);    // the day part of headerTime: "Today", "Tuesday", "12 Nov 2026 at"
QString timeOfDay(qint64 ts);                // "14:05" (locale 12/24 h)
QString prettyNumber(const QString &n);      // "+15550100" stays, long runs are not touched
}

class ConversationModel : public QAbstractListModel
{
    Q_OBJECT
public:
    enum Roles { KeyRole = Qt::UserRole + 1, NameRole, NumberRole, SnippetRole, TsRole, TimeLabelRole, UnreadRole,
                 PinnedRole, GroupRole, LastOutgoingRole, LastStatusRole, KnownRole, MutedRole, DraftRole };
    struct Item {
        QString key, name, number, snippet, timeLabel, group, draft;
        qint64 ts = 0;
        int unread = 0, lastStatus = 0;
        bool pinned = false, lastOutgoing = false, known = false, muted = false;
    };
    explicit ConversationModel(MessagesService *svc);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    void rebuild();
    int rowOfKey(const QString &key) const;

private:
    QList<Item> compute() const;
    MessagesService *m_svc;
    QList<Item> m_items;
};

class ThreadModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(MessagesService *service READ service WRITE setService NOTIFY serviceChanged)
    Q_PROPERTY(QString key READ key WRITE setKey NOTIFY keyChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
public:
    enum Roles { IdRole = Qt::UserRole + 1, TextRole, TsRole, OutgoingRole, StatusRole, HeaderRole, StartsRunRole,
                 EndsRunRole, StatusLabelRole, HeaderDayRole, HeaderClockRole, TimeLabelRole };
    struct Item {
        QString id, text, header, headerDay, headerClock, timeLabel, statusLabel;
        qint64 ts = 0;
        int status = 0;
        bool outgoing = false, startsRun = false, endsRun = false;
    };
    explicit ThreadModel(QObject *parent = nullptr);
    MessagesService *service() const { return m_svc; }
    void setService(MessagesService *s);
    QString key() const { return m_key; }
    void setKey(const QString &k);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE void refresh();
    Q_INVOKABLE int rowOfId(const QString &id) const;

Q_SIGNALS:
    void serviceChanged();
    void keyChanged();
    void countChanged();

private:
    QList<Item> compute() const;
    MessagesService *m_svc = nullptr;
    QString m_key;
    QList<Item> m_items;
};

class MessagesService : public QObject, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(bool mock READ mock WRITE setMock NOTIFY mockChanged)
    Q_PROPERTY(bool seedMock READ seedMock WRITE setSeedMock)
    Q_PROPERTY(QString dataDir READ dataDir WRITE setDataDir)
    Q_PROPERTY(QString contactsDir READ contactsDir WRITE setContactsDir)
    Q_PROPERTY(bool appActive READ appActive WRITE setAppActive NOTIFY appActiveChanged)
    Q_PROPERTY(QString openConversation READ openConversation WRITE setOpenConversation NOTIFY openConversationChanged)
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
    Q_PROPERTY(QObject *conversations READ conversations CONSTANT)
    Q_PROPERTY(int unreadTotal READ unreadTotal NOTIFY changed)
    Q_PROPERTY(int totalConversations READ totalConversations NOTIFY changed)
    Q_PROPERTY(QString historyProblem READ historyProblem NOTIFY historyProblemChanged)
    Q_PROPERTY(bool radioAvailable READ radioAvailable NOTIFY radioAvailableChanged)
    Q_PROPERTY(qint64 nowMs READ nowMs WRITE setNowMs NOTIFY changed)
    Q_PROPERTY(QVariantList pinnedConversations READ pinnedConversations NOTIFY changed)
    Q_PROPERTY(QString lastOpened READ lastOpened NOTIFY lastOpenedChanged)
    Q_PROPERTY(QVariantMap lastNotification READ lastNotification NOTIFY notificationPosted)
    Q_PROPERTY(int notificationCount READ notificationCount NOTIFY notificationPosted)
public:
    explicit MessagesService(QObject *parent = nullptr);
    ~MessagesService() override;
    void classBegin() override {}
    void componentComplete() override;

    bool mock() const { return m_mock; }
    void setMock(bool m);
    bool seedMock() const { return m_seedMock; }
    void setSeedMock(bool s) { m_seedMock = s; }
    QString dataDir() const { return m_dataDir; }
    void setDataDir(const QString &d) { m_dataDir = d; }
    QString contactsDir() const { return m_contactsDir; }
    void setContactsDir(const QString &d) { m_contactsDir = d; }
    bool appActive() const { return m_appActive; }
    void setAppActive(bool a);
    QString openConversation() const { return m_open; }
    void setOpenConversation(const QString &key);
    QString filter() const { return m_filter; }
    void setFilter(const QString &f);
    QObject *conversations() const { return m_conversations; }
    int unreadTotal() const { return m_store.unreadTotal(); }
    int totalConversations() const { return m_store.keys().size(); }
    bool radioAvailable() const { return m_backend && m_backend->available(); }
    qint64 nowMs() const { return m_nowMs > 0 ? m_nowMs : QDateTime::currentMSecsSinceEpoch(); }
    void setNowMs(qint64 n);
    QString historyProblem() const;   // "" when the history loads and saves fine
    QVariantMap lastNotification() const { return m_lastNotification; }
    int notificationCount() const { return m_notificationCount; }
    // Pinned conversations in pin order: [{key, name, known, unread}] (the pinned grid).
    QVariantList pinnedConversations() const;
    QString lastOpened() const { return m_lastOpened; }

    // QML API
    Q_INVOKABLE QString keyFor(const QString &number) const;
    Q_INVOKABLE bool send(const QString &number, const QString &text);
    Q_INVOKABLE void retry(const QString &id);
    Q_INVOKABLE void markRead(const QString &key);
    Q_INVOKABLE void markUnread(const QString &key);
    Q_INVOKABLE void deleteMessage(const QString &id);
    Q_INVOKABLE void deleteConversation(const QString &key);
    Q_INVOKABLE void setPinned(const QString &key, bool pinned);
    Q_INVOKABLE bool isPinned(const QString &key) const { return m_store.isPinned(key); }
    Q_INVOKABLE QString displayName(const QString &key) const;     // contact name or the number
    Q_INVOKABLE bool isKnown(const QString &key) const;
    // Alphanumeric sender ids ("BANK") cannot receive SMS.
    Q_INVOKABLE bool canReply(const QString &key) const;
    Q_INVOKABLE QString prettyNumber(const QString &number) const { return MessageFormat::prettyNumber(number); }
    Q_INVOKABLE int smsSegments(const QString &text) const;
    Q_INVOKABLE QVariantList suggest(const QString &query, int limit = 30) const;
    Q_INVOKABLE int threadSize(const QString &key) const { return m_store.thread(key).size(); }
    Q_INVOKABLE void copyText(const QString &text);
    // Opens a link through the system handler; in mock mode only records it in lastOpened.
    Q_INVOKABLE void openLink(const QString &url);
    Q_INVOKABLE void reloadContacts();
    Q_INVOKABLE void setMuted(const QString &key, bool muted);
    Q_INVOKABLE bool isMuted(const QString &key) const { return m_store.isMuted(key); }
    Q_INVOKABLE bool isUnread(const QString &key) const { return m_store.unread(key) > 0; }
    Q_INVOKABLE void setDraft(const QString &key, const QString &text);
    Q_INVOKABLE QString draft(const QString &key) const { return m_store.draft(key); }
    // Last `count` messages of a conversation, oldest first: [{text, outgoing}] (context menu preview).
    Q_INVOKABLE QVariantList preview(const QString &key, int count = 4) const;
    // Messages whose text contains `query`, newest first:
    // [{key, id, name, known, dateLabel, snippet (rich text, match in bold)}].
    Q_INVOKABLE QVariantList searchMessages(const QString &query, int limit = 50) const;
    // {uid, name, number, label, known} for the thread header and the details page.
    Q_INVOKABLE QVariantMap contactInfo(const QString &key) const;
    // Conversations with unread messages other than `key` (the thread's back button count).
    Q_INVOKABLE int otherUnreadConversations(const QString &key) const;
    // A typed recipient: {text, number, name, valid}. A contact name resolves to its first number.
    Q_INVOKABLE QVariantMap resolveRecipient(const QString &text) const;
    // sms:<n>[,<n>][?body=<text>] (also smsto:) -> {numbers: [..], body}; empty numbers if not an sms URI.
    Q_INVOKABLE QVariantMap parseSmsUri(const QString &uri) const;
    // The launch request on the command line (first "sms:" / "smsto:" URI or "--conversation=<key>"),
    // or "" when none. TESSERA_APP_ARGS adds arguments (screenshots and scripts).
    Q_INVOKABLE QString launchArgument() const;
    // Mock only: pretend the network delivered a message now.
    Q_INVOKABLE void simulateIncoming(const QString &number, const QString &text);

    // C++ side
    MessageStore &store() { return m_store; }
    const MessageStore &store() const { return m_store; }
    const ContactBook &contacts() const { return m_contacts; }
    MockSmsBackend *mockBackend() const { return qobject_cast<MockSmsBackend *>(m_backend); }
    SmsBackend *backend() const { return m_backend; }
    void setBackend(SmsBackend *b);

Q_SIGNALS:
    void changed();
    void mockChanged();
    void appActiveChanged();
    void openConversationChanged();
    void filterChanged();
    void radioAvailableChanged();
    void notificationPosted();
    void historyProblemChanged();
    void lastOpenedChanged();
    void openRequested(const QString &key);   // a notification for this conversation was tapped
    void messageReceived(const QString &key, const QString &text);

private:
    bool commit(bool immediate = true);      // save (now or debounced), rebuild models, emit changed
    bool saveNow();
    void flushSave();
    void closeNotification(const QString &key);
    void onReceived(const QString &number, const QString &text, qint64 ts, const QString &modemPath);
    void notify(const QString &key, const QString &text);
    void seed();
private Q_SLOTS:
    void onNotificationAction(uint id, const QString &action);
    void onNotificationClosed(uint id, uint reason);
private:

    bool m_mock = false;
    bool m_seedMock = true;
    bool m_started = false;
    QString m_dataDir, m_contactsDir, m_open, m_filter;
    bool m_appActive = true;
    qint64 m_nowMs = 0;
    MessageStore m_store;
    ContactBook m_contacts;
    SmsBackend *m_backend = nullptr;
    ConversationModel *m_conversations;
    QFileSystemWatcher m_watcher;
    QTimer m_contactsDebounce;
    QTimer m_saveTimer;
    QString m_historyProblem, m_saveProblem;
    bool m_notifySignalsConnected = false;
    QHash<QString, uint> m_notificationIds;
    QVariantMap m_lastNotification;
    QString m_lastOpened;
    int m_notificationCount = 0;
    friend class ThreadModel;
};
