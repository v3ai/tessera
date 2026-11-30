// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "telephonybackend.h"

#include <QAbstractListModel>
#include <QSortFilterProxyModel>
#include <QVector>
#include <QtQml/qqmlregistration.h>

namespace TelephonyNumbers {
// "+49 (151) 123-456" -> "+49151123456"; "0049 151" -> "+49151"; alphanumeric
// sender ids ("BANK") are lower-cased and kept as they are.
QString normalize(const QString &number);
// Same subscriber? Equal after normalizing, or one is a national form of the
// other (the last 9 digits match and both have at least 7 digits).
bool same(const QString &a, const QString &b);
}

// All messages, oldest first. Roles: id, number (as the network gave it),
// threadKey, text, timestamp, incoming, read, state.
class MessageModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Telephony.messages")
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int unread READ unread NOTIFY unreadChanged)

public:
    enum Role { IdRole = Qt::UserRole + 1, NumberRole, ThreadKeyRole, TextRole, TimestampRole,
                IncomingRole, ReadRole, StateRole };
    Q_ENUM(Role)

    explicit MessageModel(QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE QVariantMap get(int row) const;

    int unread() const { return m_unread; }
    int indexOf(const QString &id) const;
    // Thread key of `number`: the key of an existing thread with the same
    // subscriber, otherwise its normalized form.
    QString keyFor(const QString &number) const;
    bool hasThread(const QString &number) const;

    void upsert(const SmsInfo &sms);
    void remove(const QString &id);
    void removeThread(const QString &number);
    void markThreadRead(const QString &number);
    void clear();

Q_SIGNALS:
    void countChanged();
    void unreadChanged();
    // Something about thread `key` changed (messages added, removed, read).
    void threadTouched(const QString &key);

private:
    struct Msg
    {
        SmsInfo sms;
        QString key;
        bool read = true;
    };
    void setUnread(int n);
    int recount() const;
    QVector<Msg> m_msgs;
    int m_unread = 0;
};

// Messages of one conversation. Obtained from Telephony.conversation(number).
class ConversationModel : public QSortFilterProxyModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Telephony.conversation()")
public:
    ConversationModel(MessageModel *source, const QString &key, QObject *parent = nullptr);
    Q_INVOKABLE QVariantMap get(int row) const;

protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override;

private:
    QString m_key;
};

// One row per conversation, newest first. Roles: key, number, lastText,
// lastTimestamp, lastIncoming, unread, count.
class ThreadModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Telephony.threads")
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Role { KeyRole = Qt::UserRole + 1, NumberRole, LastTextRole, LastTimestampRole,
                LastIncomingRole, UnreadRole, CountRole };
    Q_ENUM(Role)

    explicit ThreadModel(MessageModel *source, QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE QVariantMap get(int row) const;
    int indexOfKey(const QString &key) const;

Q_SIGNALS:
    void countChanged();

private:
    struct Thread
    {
        QString key;
        QString number;
        QString lastText;
        QDateTime lastTime;
        bool lastIncoming = true;
        int unread = 0;
        int count = 0;
    };
    Thread compute(const QString &key) const;
    void refresh(const QString &key);
    MessageModel *m_src;
    QVector<Thread> m_threads;
};
