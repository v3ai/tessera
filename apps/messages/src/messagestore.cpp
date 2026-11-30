#include "messagestore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QUuid>
#include <algorithm>

MessageStore::MessageStore(const QString &path) : m_path(path) {}

static bool isAlphaSender(const QString &s)
{
    for (const QChar c : s)
        if (c.isLetter())
            return true;
    return false;
}

QString MessageStore::normalize(const QString &number)
{
    const QString t = number.trimmed();
    // Alphanumeric sender ids ("BANK") are kept verbatim.
    if (isAlphaSender(t))
        return t;
    QString out;
    for (const QChar c : t) {
        if (c.isDigit() || (c == QLatin1Char('+') && out.isEmpty()))
            out += c;
    }
    return out;
}

bool MessageStore::sameNumber(const QString &a, const QString &b)
{
    const QString na = normalize(a), nb = normalize(b);
    if (na == nb)
        return true;
    if (isAlphaSender(na) || isAlphaSender(nb))
        return false;
    auto digits = [](const QString &s) {
        QString d;
        for (const QChar c : s)
            if (c.isDigit())
                d += c;
        return d;
    };
    const QString da = digits(na), db = digits(nb);
    if (da.size() < 7 || db.size() < 7)
        return false;
    const int n = int(std::min<qsizetype>({ 9, da.size(), db.size() }));
    return da.right(n) == db.right(n);
}

QString MessageStore::keyFor(const QString &number) const
{
    const QString n = normalize(number);
    for (const SmsMessage &m : m_messages) {
        if (m.key == n)
            return m.key;
    }
    for (const SmsMessage &m : m_messages) {
        if (sameNumber(m.key, n))
            return m.key;
    }
    return n;
}

bool MessageStore::add(SmsMessage m)
{
    if (!m.modemPath.isEmpty() && hasModemPath(m.modemPath))
        return false;
    if (!m.outgoing) {
        // The modem replays stored messages on start; match by content.
        for (const SmsMessage &e : std::as_const(m_messages)) {
            if (!e.outgoing && e.ts == m.ts && e.text == m.text && sameNumber(e.number, m.number))
                return false;
        }
    }
    if (m.id.isEmpty())
        m.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m.number = normalize(m.number);
    m.key = keyFor(m.number);
    m_messages.append(m);
    return true;
}

bool MessageStore::setStatus(const QString &id, int status, const QString &modemPath)
{
    for (SmsMessage &m : m_messages) {
        if (m.id == id) {
            m.status = status;
            if (!modemPath.isEmpty())
                m.modemPath = modemPath;
            return true;
        }
    }
    return false;
}

const SmsMessage *MessageStore::find(const QString &id) const
{
    for (const SmsMessage &m : m_messages)
        if (m.id == id)
            return &m;
    return nullptr;
}

bool MessageStore::remove(const QString &id)
{
    for (int i = 0; i < m_messages.size(); ++i) {
        if (m_messages[i].id == id) {
            m_messages.removeAt(i);
            return true;
        }
    }
    return false;
}

QStringList MessageStore::removeConversation(const QString &key)
{
    QStringList paths;
    for (int i = m_messages.size() - 1; i >= 0; --i) {
        if (m_messages[i].key == key) {
            if (!m_messages[i].modemPath.isEmpty())
                paths << m_messages[i].modemPath;
            m_messages.removeAt(i);
        }
    }
    m_pinned.remove(key);
    return paths;
}

bool MessageStore::markRead(const QString &key)
{
    bool changed = false;
    for (SmsMessage &m : m_messages) {
        if (m.key == key && !m.read) {
            m.read = true;
            changed = true;
        }
    }
    return changed;
}

bool MessageStore::markUnread(const QString &key)
{
    SmsMessage *last = nullptr;
    for (SmsMessage &m : m_messages) {
        if (m.key == key && !m.outgoing && (!last || m.ts >= last->ts))
            last = &m;
    }
    if (!last || !last->read)
        return false;
    last->read = false;
    return true;
}

bool MessageStore::hasModemPath(const QString &path) const
{
    for (const SmsMessage &m : m_messages)
        if (m.modemPath == path)
            return true;
    return false;
}

QList<SmsMessage> MessageStore::thread(const QString &key) const
{
    QList<SmsMessage> out;
    for (const SmsMessage &m : m_messages)
        if (m.key == key)
            out.append(m);
    std::stable_sort(out.begin(), out.end(), [](const SmsMessage &a, const SmsMessage &b) { return a.ts < b.ts; });
    return out;
}

QStringList MessageStore::keys() const
{
    QStringList out;
    QSet<QString> seen;
    for (const SmsMessage &m : m_messages) {
        if (!seen.contains(m.key)) {
            seen.insert(m.key);
            out << m.key;
        }
    }
    return out;
}

int MessageStore::unread(const QString &key) const
{
    int n = 0;
    for (const SmsMessage &m : m_messages)
        if (m.key == key && !m.read)
            ++n;
    return n;
}

int MessageStore::unreadTotal() const
{
    int n = 0;
    for (const SmsMessage &m : m_messages)
        if (!m.read)
            ++n;
    return n;
}

void MessageStore::setPinned(const QString &key, bool pinned)
{
    if (pinned)
        m_pinned.insert(key);
    else
        m_pinned.remove(key);
}

bool MessageStore::load()
{
    m_messages.clear();
    m_pinned.clear();
    if (m_path.isEmpty())
        return true;
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : root.value(QStringLiteral("messages")).toArray()) {
        const QJsonObject o = v.toObject();
        SmsMessage m;
        m.id = o.value(QStringLiteral("id")).toString();
        m.number = o.value(QStringLiteral("number")).toString();
        m.key = o.value(QStringLiteral("key")).toString(m.number);
        m.text = o.value(QStringLiteral("text")).toString();
        m.ts = o.value(QStringLiteral("ts")).toVariant().toLongLong();
        m.outgoing = o.value(QStringLiteral("out")).toBool();
        m.status = o.value(QStringLiteral("status")).toInt(m.outgoing ? SmsMessage::Sent : SmsMessage::Received);
        m.read = o.value(QStringLiteral("read")).toBool(true);
        m.modemPath = o.value(QStringLiteral("modem")).toString();
        // A send that was interrupted by closing the app can never complete.
        if (m.status == SmsMessage::Sending)
            m.status = SmsMessage::Failed;
        if (!m.id.isEmpty())
            m_messages.append(m);
    }
    for (const QJsonValue &v : root.value(QStringLiteral("pinned")).toArray())
        m_pinned.insert(v.toString());
    return true;
}

bool MessageStore::save() const
{
    if (m_path.isEmpty())
        return true;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QJsonArray arr;
    for (const SmsMessage &m : m_messages) {
        QJsonObject o;
        o[QStringLiteral("id")] = m.id;
        o[QStringLiteral("key")] = m.key;
        o[QStringLiteral("number")] = m.number;
        o[QStringLiteral("text")] = m.text;
        o[QStringLiteral("ts")] = m.ts;
        o[QStringLiteral("out")] = m.outgoing;
        o[QStringLiteral("status")] = m.status;
        o[QStringLiteral("read")] = m.read;
        if (!m.modemPath.isEmpty())
            o[QStringLiteral("modem")] = m.modemPath;
        arr.append(o);
    }
    QJsonArray pins;
    for (const QString &p : m_pinned)
        pins.append(p);
    QJsonObject root;
    root[QStringLiteral("version")] = 1;
    root[QStringLiteral("messages")] = arr;
    root[QStringLiteral("pinned")] = pins;
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    return f.commit();
}
