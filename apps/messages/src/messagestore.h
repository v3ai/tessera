#pragma once
// MessageStore - the local SMS history (JSON file), independent of the modem, which may
// delete messages. Plain C++ (no QML) so it is unit-testable. Conversations are keyed by a
// normalised phone number; numbers that share their last 9 digits are one conversation.
#include <QDateTime>
#include <QHash>
#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>

struct SmsMessage {
    enum Status { Sending = 0, Sent = 1, Delivered = 2, Failed = 3, Received = 4 };
    QString id;
    QString key;        // conversation key
    QString number;     // number as the peer is shown (normalised)
    QString text;
    qint64 ts = 0;      // ms since epoch
    bool outgoing = false;
    int status = Received;
    bool read = true;
    qint64 smscTs = 0;  // timestamp the network gave (0 = none); ts is the local arrival time
    // D-Bus path of the modem copy, "" when none. Valid for the current ModemManager session
    // only (ModemManager renumbers its SMS objects on every start): never persisted.
    QString modemPath;
};

class MessageStore
{
public:
    // path "" keeps everything in memory (mock mode, tests).
    explicit MessageStore(const QString &path = QString());

    static QString normalize(const QString &number);   // "+1 (555) 010-0100" -> "+15550100100"
    static bool sameNumber(const QString &a, const QString &b);

    bool load();
    bool save() const;

    QString keyFor(const QString &number) const;
    // Adds a message (id generated when empty); returns the id, or "" for a replay of a message
    // already stored (same sender, text and network timestamp).
    QString add(SmsMessage m);
    bool setStatus(const QString &id, int status, const QString &modemPath = QString());
    const SmsMessage *find(const QString &id) const;
    bool remove(const QString &id);
    QStringList removeConversation(const QString &key);   // returns the modem paths to delete
    bool markRead(const QString &key);
    bool markUnread(const QString &key);                   // flags the newest incoming message
    bool setModemPath(const QString &id, const QString &path);
    // Why the last load() found the history unusable ("" = fine). A corrupt file is moved aside;
    // an unreadable one makes save() refuse so it is not overwritten.
    QString loadProblem() const { return m_loadProblem; }
    bool saveBlocked() const { return m_saveBlocked; }

    QList<SmsMessage> thread(const QString &key) const;    // oldest first
    QStringList keys() const;
    int unread(const QString &key) const;
    int unreadTotal() const;

    // Pins keep their order (oldest pin first, the order of the pinned grid).
    void setPinned(const QString &key, bool pinned);
    bool isPinned(const QString &key) const { return m_pinned.contains(key); }
    QStringList pinned() const { return m_pinned; }

    // "Hide alerts": no notifications for this conversation.
    void setMuted(const QString &key, bool muted);
    bool isMuted(const QString &key) const { return m_muted.contains(key); }

    // Unsent text of a conversation ("" = none). Returns whether it changed.
    bool setDraft(const QString &key, const QString &text);
    QString draft(const QString &key) const { return m_drafts.value(key); }

    int count() const { return m_messages.size(); }
    QString path() const { return m_path; }

private:
    QString m_path;
    QList<SmsMessage> m_messages;
    QStringList m_pinned;
    QSet<QString> m_muted;
    QHash<QString, QString> m_drafts;
    QString m_loadProblem;
    bool m_saveBlocked = false;
};
