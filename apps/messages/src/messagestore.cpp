#include "messagestore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QLoggingCategory>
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

QString MessageStore::add(SmsMessage m)
{
    if (!m.outgoing) {
        // The modem can replay messages we already stored; match by content, never by path.
        const qint64 net = m.smscTs ? m.smscTs : m.ts;
        for (const SmsMessage &e : std::as_const(m_messages)) {
            if (!e.outgoing && (e.smscTs ? e.smscTs : e.ts) == net && e.text == m.text && sameNumber(e.number, m.number))
                return {};
        }
    }
    if (m.id.isEmpty())
        m.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m.number = normalize(m.number);
    m.key = keyFor(m.number);
    m_messages.append(m);
    return m.id;
}

bool MessageStore::setModemPath(const QString &id, const QString &path)
{
    for (SmsMessage &m : m_messages) {
        if (m.id == id) {
            m.modemPath = path;
            return true;
        }
    }
    return false;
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
    m_pinned.removeAll(key);
    m_muted.remove(key);
    m_drafts.remove(key);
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
    if (pinned) {
        if (!m_pinned.contains(key))
            m_pinned.append(key);
    } else {
        m_pinned.removeAll(key);
    }
}

void MessageStore::setMuted(const QString &key, bool muted)
{
    if (muted)
        m_muted.insert(key);
    else
        m_muted.remove(key);
}

bool MessageStore::setDraft(const QString &key, const QString &text)
{
    const QString t = text.trimmed().isEmpty() ? QString() : text;
    if (m_drafts.value(key) == t)
        return false;
    if (t.isEmpty())
        m_drafts.remove(key);
    else
        m_drafts.insert(key, t);
    return true;
}

bool MessageStore::load()
{
    m_messages.clear();
    m_pinned.clear();
    m_muted.clear();
    m_drafts.clear();
    m_loadProblem.clear();
    m_saveBlocked = false;
    if (m_path.isEmpty())
        return true;
    if (!QFileInfo::exists(m_path))
        return true;
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly)) {
        m_loadProblem = QStringLiteral("cannot read ") + m_path + QStringLiteral(": ") + f.errorString();
        m_saveBlocked = true;   // never overwrite what we could not read
        qWarning().noquote() << "messages:" << m_loadProblem;
        return false;
    }
    QJsonParseError perr;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &perr);
    f.close();
    if (perr.error != QJsonParseError::NoError || !doc.isObject()) {
        const QString aside = m_path + QStringLiteral(".corrupt-") + QString::number(QDateTime::currentSecsSinceEpoch());
        QFile::rename(m_path, aside);
        m_loadProblem = QStringLiteral("history unreadable (") + perr.errorString() + QStringLiteral("), moved to ") + aside;
        qWarning().noquote() << "messages:" << m_loadProblem;
        return false;
    }
    const QJsonObject root = doc.object();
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
        m.smscTs = o.value(QStringLiteral("smsc")).toVariant().toLongLong();
        // Modem paths from an earlier ModemManager session are meaningless: not loaded.
        // A send that was interrupted by closing the app can never complete.
        if (m.status == SmsMessage::Sending)
            m.status = SmsMessage::Failed;
        if (!m.id.isEmpty())
            m_messages.append(m);
    }
    for (const QJsonValue &v : root.value(QStringLiteral("pinned")).toArray())
        if (!m_pinned.contains(v.toString()))
            m_pinned.append(v.toString());
    for (const QJsonValue &v : root.value(QStringLiteral("muted")).toArray())
        m_muted.insert(v.toString());
    const QJsonObject drafts = root.value(QStringLiteral("drafts")).toObject();
    for (auto it = drafts.begin(); it != drafts.end(); ++it)
        if (!it.value().toString().trimmed().isEmpty())
            m_drafts.insert(it.key(), it.value().toString());
    return true;
}

bool MessageStore::save() const
{
    if (m_path.isEmpty())
        return true;
    if (m_saveBlocked)
        return false;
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
        if (m.smscTs)
            o[QStringLiteral("smsc")] = m.smscTs;
        arr.append(o);
    }
    QJsonArray pins;
    for (const QString &p : m_pinned)
        pins.append(p);
    QStringList mutedKeys(m_muted.begin(), m_muted.end());
    mutedKeys.sort();
    QJsonObject drafts;
    for (auto it = m_drafts.cbegin(); it != m_drafts.cend(); ++it)
        drafts[it.key()] = it.value();
    QJsonObject root;
    root[QStringLiteral("version")] = 1;
    root[QStringLiteral("messages")] = arr;
    root[QStringLiteral("pinned")] = pins;
    root[QStringLiteral("muted")] = QJsonArray::fromStringList(mutedKeys);
    root[QStringLiteral("drafts")] = drafts;
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly)) {
        qWarning().noquote() << "messages: cannot save history:" << f.errorString();
        return false;
    }
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    if (!f.commit()) {
        qWarning().noquote() << "messages: cannot save history:" << f.errorString();
        return false;
    }
    return true;
}
