// SPDX-License-Identifier: GPL-3.0-or-later
#include "messagemodel.h"

#include <algorithm>

namespace TelephonyNumbers {

QString normalize(const QString &number)
{
    const QString t = number.trimmed();
    bool hasLetters = false;
    for (const QChar c : t)
        hasLetters |= c.isLetter();
    if (hasLetters)
        return t.toLower();
    QString out;
    for (const QChar c : t) {
        if (c.isDigit())
            out += c;
        else if (c == QLatin1Char('+') && out.isEmpty())
            out += c;
    }
    if (out.startsWith(QLatin1String("00")))
        out = QLatin1Char('+') + out.mid(2);
    return out;
}

bool same(const QString &a, const QString &b)
{
    const QString na = normalize(a), nb = normalize(b);
    if (na == nb)
        return true;
    auto digits = [](const QString &s) {
        QString d;
        for (const QChar c : s)
            if (c.isDigit())
                d += c;
        return d;
    };
    if (na.isEmpty() || nb.isEmpty() || na.at(0).isLetter() || nb.at(0).isLetter())
        return false;
    const QString da = digits(na), db = digits(nb);
    if (da.size() < 7 || db.size() < 7)
        return false;
    return da.right(9) == db.right(9);
}

} // namespace TelephonyNumbers

// ---------------------------------------------------------------- MessageModel

MessageModel::MessageModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int MessageModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_msgs.size());
}

QVariant MessageModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_msgs.size())
        return {};
    const Msg &m = m_msgs.at(index.row());
    switch (role) {
    case IdRole: return m.sms.id;
    case NumberRole: return m.sms.number;
    case ThreadKeyRole: return m.key;
    case TextRole: return m.sms.text;
    case TimestampRole: return m.sms.time;
    case IncomingRole: return m.sms.incoming;
    case ReadRole: return m.read;
    case StateRole: return m.sms.state;
    }
    return {};
}

QHash<int, QByteArray> MessageModel::roleNames() const
{
    return {{IdRole, "id"}, {NumberRole, "number"}, {ThreadKeyRole, "threadKey"},
            {TextRole, "text"}, {TimestampRole, "timestamp"}, {IncomingRole, "incoming"},
            {ReadRole, "read"}, {StateRole, "state"}};
}

QVariantMap MessageModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_msgs.size())
        return m;
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

int MessageModel::indexOf(const QString &id) const
{
    for (int i = 0; i < m_msgs.size(); ++i)
        if (m_msgs.at(i).sms.id == id)
            return i;
    return -1;
}

QString MessageModel::keyFor(const QString &number) const
{
    for (const Msg &m : m_msgs)
        if (TelephonyNumbers::same(m.sms.number, number))
            return m.key;
    return TelephonyNumbers::normalize(number);
}

bool MessageModel::hasThread(const QString &number) const
{
    for (const Msg &m : m_msgs)
        if (TelephonyNumbers::same(m.sms.number, number))
            return true;
    return false;
}

int MessageModel::recount() const
{
    int n = 0;
    for (const Msg &m : m_msgs)
        n += (m.sms.incoming && !m.read) ? 1 : 0;
    return n;
}

void MessageModel::setUnread(int n)
{
    if (n == m_unread)
        return;
    m_unread = n;
    Q_EMIT unreadChanged();
}

void MessageModel::upsert(const SmsInfo &sms)
{
    const int row = indexOf(sms.id);
    if (row >= 0) {
        Msg &m = m_msgs[row];
        m.sms.state = sms.state;
        if (!sms.text.isEmpty())
            m.sms.text = sms.text;
        Q_EMIT dataChanged(index(row), index(row));
        Q_EMIT threadTouched(m.key);
        return;
    }
    Msg m;
    m.sms = sms;
    if (!m.sms.time.isValid())
        m.sms.time = QDateTime::currentDateTime();
    m.key = keyFor(sms.number);
    m.read = !(sms.incoming && sms.fresh);
    // Keep chronological order (stable for equal timestamps).
    int pos = int(m_msgs.size());
    while (pos > 0 && m_msgs.at(pos - 1).sms.time > m.sms.time)
        --pos;
    beginInsertRows({}, pos, pos);
    m_msgs.insert(pos, m);
    endInsertRows();
    Q_EMIT countChanged();
    setUnread(recount());
    Q_EMIT threadTouched(m.key);
}

void MessageModel::remove(const QString &id)
{
    const int row = indexOf(id);
    if (row < 0)
        return;
    const QString key = m_msgs.at(row).key;
    beginRemoveRows({}, row, row);
    m_msgs.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    setUnread(recount());
    Q_EMIT threadTouched(key);
}

void MessageModel::removeThread(const QString &number)
{
    const QString key = keyFor(number);
    for (int i = int(m_msgs.size()) - 1; i >= 0; --i) {
        if (m_msgs.at(i).key != key)
            continue;
        beginRemoveRows({}, i, i);
        m_msgs.removeAt(i);
        endRemoveRows();
    }
    Q_EMIT countChanged();
    setUnread(recount());
    Q_EMIT threadTouched(key);
}

void MessageModel::markThreadRead(const QString &number)
{
    const QString key = keyFor(number);
    bool any = false;
    for (int i = 0; i < m_msgs.size(); ++i) {
        Msg &m = m_msgs[i];
        if (m.key == key && !m.read) {
            m.read = true;
            any = true;
            Q_EMIT dataChanged(index(i), index(i), {ReadRole});
        }
    }
    if (any) {
        setUnread(recount());
        Q_EMIT threadTouched(key);
    }
}

void MessageModel::clear()
{
    if (m_msgs.isEmpty())
        return;
    QStringList keys;
    for (const Msg &m : std::as_const(m_msgs))
        keys << m.key;
    beginResetModel();
    m_msgs.clear();
    endResetModel();
    Q_EMIT countChanged();
    setUnread(0);
    for (const QString &k : std::as_const(keys))
        Q_EMIT threadTouched(k);
}

// ----------------------------------------------------------- ConversationModel

ConversationModel::ConversationModel(MessageModel *source, const QString &key, QObject *parent)
    : QSortFilterProxyModel(parent)
    , m_key(key)
{
    setSourceModel(source);
    setFilterRole(MessageModel::ThreadKeyRole);
    // Rows are already chronological; stay in source order.
    setDynamicSortFilter(true);
}

bool ConversationModel::filterAcceptsRow(int row, const QModelIndex &parent) const
{
    return sourceModel()->index(row, 0, parent).data(MessageModel::ThreadKeyRole).toString() == m_key;
}

QVariantMap ConversationModel::get(int row) const
{
    return static_cast<MessageModel *>(sourceModel())->get(mapToSource(index(row, 0)).row());
}

// ----------------------------------------------------------------- ThreadModel

ThreadModel::ThreadModel(MessageModel *source, QObject *parent)
    : QAbstractListModel(parent)
    , m_src(source)
{
    connect(m_src, &MessageModel::threadTouched, this, &ThreadModel::refresh);
    for (int i = 0; i < m_src->rowCount(); ++i)
        refresh(m_src->index(i).data(MessageModel::ThreadKeyRole).toString());
}

int ThreadModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_threads.size());
}

QVariant ThreadModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_threads.size())
        return {};
    const Thread &t = m_threads.at(index.row());
    switch (role) {
    case KeyRole: return t.key;
    case NumberRole: return t.number;
    case LastTextRole: return t.lastText;
    case LastTimestampRole: return t.lastTime;
    case LastIncomingRole: return t.lastIncoming;
    case UnreadRole: return t.unread;
    case CountRole: return t.count;
    }
    return {};
}

QHash<int, QByteArray> ThreadModel::roleNames() const
{
    return {{KeyRole, "key"}, {NumberRole, "number"}, {LastTextRole, "lastText"},
            {LastTimestampRole, "lastTimestamp"}, {LastIncomingRole, "lastIncoming"},
            {UnreadRole, "unread"}, {CountRole, "count"}};
}

QVariantMap ThreadModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_threads.size())
        return m;
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

int ThreadModel::indexOfKey(const QString &key) const
{
    for (int i = 0; i < m_threads.size(); ++i)
        if (m_threads.at(i).key == key)
            return i;
    return -1;
}

ThreadModel::Thread ThreadModel::compute(const QString &key) const
{
    Thread t;
    t.key = key;
    for (int i = 0; i < m_src->rowCount(); ++i) {
        const QModelIndex ix = m_src->index(i);
        if (ix.data(MessageModel::ThreadKeyRole).toString() != key)
            continue;
        ++t.count; // rows are chronological: the last match is the newest
        t.number = ix.data(MessageModel::NumberRole).toString();
        t.lastText = ix.data(MessageModel::TextRole).toString();
        t.lastTime = ix.data(MessageModel::TimestampRole).toDateTime();
        t.lastIncoming = ix.data(MessageModel::IncomingRole).toBool();
        if (ix.data(MessageModel::IncomingRole).toBool() && !ix.data(MessageModel::ReadRole).toBool())
            ++t.unread;
    }
    return t;
}

void ThreadModel::refresh(const QString &key)
{
    const Thread t = compute(key);
    const int row = indexOfKey(key);
    if (t.count == 0) {
        if (row < 0)
            return;
        beginRemoveRows({}, row, row);
        m_threads.removeAt(row);
        endRemoveRows();
        Q_EMIT countChanged();
        return;
    }
    // Target position: newest first.
    auto target = [&](int skip) {
        int pos = 0;
        for (int i = 0; i < m_threads.size(); ++i) {
            if (i == skip)
                continue;
            if (m_threads.at(i).lastTime >= t.lastTime)
                ++pos;
        }
        return pos;
    };
    if (row < 0) {
        const int pos = target(-1);
        beginInsertRows({}, pos, pos);
        m_threads.insert(pos, t);
        endInsertRows();
        Q_EMIT countChanged();
        return;
    }
    const int pos = target(row);
    if (pos != row) {
        // beginMoveRows destination is "before row dest" in the old numbering.
        const int dest = pos > row ? pos + 1 : pos;
        beginMoveRows({}, row, row, {}, dest);
        m_threads.move(row, pos);
        endMoveRows();
    }
    m_threads[pos] = t;
    Q_EMIT dataChanged(index(pos), index(pos));
}
