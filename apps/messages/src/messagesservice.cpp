#include "messagesservice.h"

#include <QClipboard>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDesktopServices>
#include <QUrl>
#include <QDir>
#include <QGuiApplication>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <algorithm>

namespace {

// Used on a device without ModemManager: sending fails at once, nothing ever arrives.
class NullSmsBackend : public SmsBackend
{
public:
    bool available() const override { return false; }
    void send(const QString &localId, const QString &, const QString &) override
    {
        QMetaObject::invokeMethod(this, [this, localId]() { emit sendFinished(localId, false, QString()); }, Qt::QueuedConnection);
    }
};

// Follows the locale's short time format (12 or 24 hour); seconds are dropped.
QString timeOfDay(const QDateTime &t)
{
    QString fmt = QLocale().timeFormat(QLocale::ShortFormat);
    fmt.remove(QRegularExpression(QStringLiteral("[:.]ss")));
    return QLocale().toString(t.time(), fmt);
}


} // namespace

namespace MessageFormat {

QString listTime(qint64 ts, qint64 now)
{
    const QDateTime t = QDateTime::fromMSecsSinceEpoch(ts), n = QDateTime::fromMSecsSinceEpoch(now);
    const int days = t.date().daysTo(n.date());
    if (days <= 0)
        return timeOfDay(t);
    if (days == 1)
        return QObject::tr("Yesterday");
    if (days < 7)
        return QLocale().dayName(t.date().dayOfWeek(), QLocale::LongFormat);
    return t.date().year() == n.date().year() ? QLocale().toString(t.date(), QStringLiteral("d MMM"))
                                              : QLocale().toString(t.date(), QStringLiteral("d MMM yyyy"));
}

QString headerTime(qint64 ts, qint64 now)
{
    const QDateTime t = QDateTime::fromMSecsSinceEpoch(ts), n = QDateTime::fromMSecsSinceEpoch(now);
    const int days = t.date().daysTo(n.date());
    if (days <= 0)
        return QObject::tr("Today") + QLatin1Char(' ') + timeOfDay(t);
    if (days == 1)
        return QObject::tr("Yesterday") + QLatin1Char(' ') + timeOfDay(t);
    if (days < 7)
        return QLocale().dayName(t.date().dayOfWeek(), QLocale::LongFormat) + QLatin1Char(' ') + timeOfDay(t);
    const QString d = t.date().year() == n.date().year() ? QLocale().toString(t.date(), QStringLiteral("d MMM"))
                                                         : QLocale().toString(t.date(), QStringLiteral("d MMM yyyy"));
    return d + QStringLiteral(", ") + timeOfDay(t);
}

QString prettyNumber(const QString &n)
{
    // Alphanumeric sender ids and anything that is not a plain international number stay as is.
    if (n.size() < 9 || n.at(0) != QLatin1Char('+'))
        return n;
    const QString d = n.mid(1);
    for (const QChar c : d)
        if (!c.isDigit())
            return n;
    if (d.startsWith(QLatin1Char('1')) && d.size() == 11)
        return QStringLiteral("+1 (%1) %2-%3").arg(d.mid(1, 3), d.mid(4, 3), d.mid(7));
    const int cc = d.startsWith(QLatin1Char('1')) || d.startsWith(QLatin1Char('7')) ? 1 : 2;
    return QLatin1Char('+') + d.left(cc) + QLatin1Char(' ') + d.mid(cc, 3) + QLatin1Char(' ') + d.mid(cc + 3);
}

} // namespace MessageFormat

// ---------------------------------------------------------------- ConversationModel

ConversationModel::ConversationModel(MessagesService *svc) : QAbstractListModel(svc), m_svc(svc) {}

int ConversationModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_items.size(); }

QHash<int, QByteArray> ConversationModel::roleNames() const
{
    return { { KeyRole, "key" }, { NameRole, "name" }, { NumberRole, "number" }, { SnippetRole, "snippet" },
             { TsRole, "ts" }, { TimeLabelRole, "timeLabel" }, { UnreadRole, "unread" }, { PinnedRole, "pinned" },
             { GroupRole, "group" }, { LastOutgoingRole, "lastOutgoing" }, { LastStatusRole, "lastStatus" },
             { KnownRole, "known" } };
}

QVariant ConversationModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const Item &i = m_items.at(index.row());
    switch (role) {
    case KeyRole: return i.key;
    case NameRole: return i.name;
    case NumberRole: return i.number;
    case SnippetRole: return i.snippet;
    case TsRole: return i.ts;
    case TimeLabelRole: return i.timeLabel;
    case UnreadRole: return i.unread;
    case PinnedRole: return i.pinned;
    case GroupRole: return i.group;
    case LastOutgoingRole: return i.lastOutgoing;
    case LastStatusRole: return i.lastStatus;
    case KnownRole: return i.known;
    }
    return {};
}

int ConversationModel::rowOfKey(const QString &key) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items[i].key == key)
            return i;
    return -1;
}

QList<ConversationModel::Item> ConversationModel::compute() const
{
    const MessageStore &st = m_svc->store();
    const QString f = m_svc->filter().trimmed();
    const bool filtering = !f.isEmpty();
    const qint64 now = m_svc->nowMs();
    QList<Item> out;
    for (const QString &key : st.keys()) {
        const QList<SmsMessage> th = st.thread(key);
        if (th.isEmpty())
            continue;
        Item it;
        it.key = key;
        it.number = th.last().number;
        const QString contact = m_svc->contacts().nameFor(key);
        it.known = !contact.isEmpty();
        it.name = it.known ? contact : MessageFormat::prettyNumber(key);
        const SmsMessage &last = th.last();
        it.snippet = last.text.simplified();
        it.ts = last.ts;
        it.lastOutgoing = last.outgoing;
        it.lastStatus = last.status;
        it.unread = st.unread(key);
        it.pinned = st.isPinned(key);
        if (filtering) {
            bool hit = it.name.contains(f, Qt::CaseInsensitive) || key.contains(MessageStore::normalize(f).isEmpty() ? f : MessageStore::normalize(f))
                       || it.number.contains(f, Qt::CaseInsensitive);
            if (!hit) {
                for (int i = th.size() - 1; i >= 0; --i) {
                    if (th[i].text.contains(f, Qt::CaseInsensitive)) {
                        it.snippet = th[i].text.simplified();
                        it.ts = th[i].ts;
                        hit = true;
                        break;
                    }
                }
            }
            if (!hit)
                continue;
        }
        it.timeLabel = MessageFormat::listTime(it.ts, now);
        it.group = (!filtering && it.pinned) ? QStringLiteral("Pinned") : QString();
        out.append(it);
    }
    std::stable_sort(out.begin(), out.end(), [](const Item &a, const Item &b) {
        if ((a.group == QLatin1String("Pinned")) != (b.group == QLatin1String("Pinned")))
            return a.group == QLatin1String("Pinned");
        return a.ts > b.ts;
    });
    return out;
}

void ConversationModel::rebuild()
{
    QList<Item> next = compute();
    QSet<QString> newKeys;
    for (const Item &i : next)
        newKeys.insert(i.key);
    // 1. remove rows that vanished (animated by the view)
    for (int i = m_items.size() - 1; i >= 0; --i) {
        if (!newKeys.contains(m_items[i].key)) {
            beginRemoveRows({}, i, i);
            m_items.removeAt(i);
            endRemoveRows();
        }
    }
    // 2. bring the rows into the new order with moves and inserts (never a reset: that would
    //    rebuild the list header and drop the search field's focus)
    for (int j = 0; j < next.size(); ++j) {
        if (j < m_items.size() && m_items[j].key == next[j].key)
            continue;
        int k = -1;
        for (int q = j + 1; q < m_items.size(); ++q) {
            if (m_items[q].key == next[j].key) {
                k = q;
                break;
            }
        }
        if (k >= 0) {
            beginMoveRows({}, k, k, {}, j);
            m_items.move(k, j);
            endMoveRows();
        } else {
            beginInsertRows({}, j, j);
            m_items.insert(j, next[j]);
            endInsertRows();
        }
    }
    for (int i = 0; i < m_items.size(); ++i) {
        const Item &o = m_items[i], &n = next[i];
        if (o.name != n.name || o.snippet != n.snippet || o.ts != n.ts || o.unread != n.unread || o.pinned != n.pinned
            || o.group != n.group || o.lastOutgoing != n.lastOutgoing || o.lastStatus != n.lastStatus
            || o.timeLabel != n.timeLabel || o.known != n.known) {
            m_items[i] = n;
            emit dataChanged(index(i), index(i));
        }
    }
}

// ---------------------------------------------------------------- ThreadModel

ThreadModel::ThreadModel(QObject *parent) : QAbstractListModel(parent) {}

void ThreadModel::setService(MessagesService *s)
{
    if (m_svc == s)
        return;
    if (m_svc)
        disconnect(m_svc, nullptr, this, nullptr);
    m_svc = s;
    if (m_svc)
        connect(m_svc, &MessagesService::changed, this, &ThreadModel::refresh);
    refresh();
    emit serviceChanged();
}

void ThreadModel::setKey(const QString &k)
{
    if (m_key == k)
        return;
    m_key = k;
    refresh();
    emit keyChanged();
}

int ThreadModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_items.size(); }

QHash<int, QByteArray> ThreadModel::roleNames() const
{
    return { { IdRole, "msgId" }, { TextRole, "text" }, { TsRole, "ts" }, { OutgoingRole, "outgoing" },
             { StatusRole, "status" }, { HeaderRole, "header" }, { StartsRunRole, "startsRun" },
             { EndsRunRole, "endsRun" }, { StatusLabelRole, "statusLabel" } };
}

QVariant ThreadModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const Item &i = m_items.at(index.row());
    switch (role) {
    case IdRole: return i.id;
    case TextRole: return i.text;
    case TsRole: return i.ts;
    case OutgoingRole: return i.outgoing;
    case StatusRole: return i.status;
    case HeaderRole: return i.header;
    case StartsRunRole: return i.startsRun;
    case EndsRunRole: return i.endsRun;
    case StatusLabelRole: return i.statusLabel;
    }
    return {};
}

int ThreadModel::rowOfId(const QString &id) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items[i].id == id)
            return i;
    return -1;
}

QList<ThreadModel::Item> ThreadModel::compute() const
{
    QList<Item> out;
    if (!m_svc || m_key.isEmpty())
        return out;
    const QList<SmsMessage> th = m_svc->store().thread(m_key);
    const qint64 now = m_svc->nowMs();
    constexpr qint64 headerGap = 60LL * 60 * 1000;
    constexpr qint64 runGap = 3LL * 60 * 1000;
    int lastOut = -1;
    for (int i = 0; i < th.size(); ++i)
        if (th[i].outgoing)
            lastOut = i;
    for (int i = 0; i < th.size(); ++i) {
        const SmsMessage &m = th[i];
        Item it;
        it.id = m.id;
        it.text = m.text;
        it.ts = m.ts;
        it.outgoing = m.outgoing;
        it.status = m.status;
        const bool newHeader = i == 0 || m.ts - th[i - 1].ts >= headerGap
                               || QDateTime::fromMSecsSinceEpoch(m.ts).date() != QDateTime::fromMSecsSinceEpoch(th[i - 1].ts).date();
        if (newHeader)
            it.header = MessageFormat::headerTime(m.ts, now);
        const bool joinPrev = i > 0 && !newHeader && th[i - 1].outgoing == m.outgoing && m.ts - th[i - 1].ts < runGap;
        const bool joinNext = i + 1 < th.size() && th[i + 1].outgoing == m.outgoing && th[i + 1].ts - m.ts < runGap
                              && th[i + 1].ts - m.ts < headerGap
                              && QDateTime::fromMSecsSinceEpoch(th[i + 1].ts).date() == QDateTime::fromMSecsSinceEpoch(m.ts).date();
        it.startsRun = !joinPrev;
        it.endsRun = !joinNext;
        if (m.outgoing) {
            if (m.status == SmsMessage::Failed)
                it.statusLabel = QObject::tr("Not delivered. Tap to retry");
            else if (i == lastOut) {
                it.statusLabel = m.status == SmsMessage::Sending   ? QObject::tr("Sending")
                                 : m.status == SmsMessage::Sent    ? QObject::tr("Sent")
                                 : m.status == SmsMessage::Delivered ? QObject::tr("Delivered")
                                                                     : QString();
            }
        }
        out.append(it);
    }
    return out;
}

void ThreadModel::refresh()
{
    QList<Item> next = compute();
    const int before = m_items.size();
    // Common case: same prefix, rows appended or removed at the end / in the middle by id.
    QList<QString> oldIds, newIds;
    for (const Item &i : std::as_const(m_items))
        oldIds << i.id;
    for (const Item &i : std::as_const(next))
        newIds << i.id;
    if (oldIds == newIds) {
        for (int i = 0; i < next.size(); ++i) {
            const Item &o = m_items[i], &n = next[i];
            if (o.status != n.status || o.header != n.header || o.startsRun != n.startsRun || o.endsRun != n.endsRun
                || o.statusLabel != n.statusLabel || o.text != n.text) {
                m_items[i] = n;
                emit dataChanged(index(i), index(i));
            }
        }
        return;
    }
    const QSet<QString> newSet(newIds.begin(), newIds.end());
    for (int i = m_items.size() - 1; i >= 0; --i) {
        if (!newSet.contains(m_items[i].id)) {
            beginRemoveRows({}, i, i);
            m_items.removeAt(i);
            endRemoveRows();
        }
    }
    bool reset = false;
    for (int j = 0; j < next.size(); ++j) {
        if (j < m_items.size() && m_items[j].id == next[j].id)
            continue;
        if (j >= m_items.size() || rowOfId(next[j].id) < 0) {
            beginInsertRows({}, j, j);
            m_items.insert(j, next[j]);
            endInsertRows();
            continue;
        }
        reset = true;
        break;
    }
    if (reset) {
        beginResetModel();
        m_items = next;
        endResetModel();
    } else {
        for (int i = 0; i < m_items.size(); ++i)
            m_items[i] = next[i];
        if (!m_items.isEmpty())
            emit dataChanged(index(0), index(m_items.size() - 1));
    }
    if (before != m_items.size())
        emit countChanged();
}

// ---------------------------------------------------------------- MessagesService

MessagesService::MessagesService(QObject *parent)
    : QObject(parent), m_conversations(new ConversationModel(this))
{
    m_mock = qEnvironmentVariableIsSet("TESSERA_MOCK") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    m_contactsDebounce.setSingleShot(true);
    m_contactsDebounce.setInterval(250);
    connect(&m_contactsDebounce, &QTimer::timeout, this, &MessagesService::reloadContacts);
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(400);
    connect(&m_saveTimer, &QTimer::timeout, this, &MessagesService::flushSave);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_contactsDebounce, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_contactsDebounce, qOverload<>(&QTimer::start));
}

MessagesService::~MessagesService()
{
    flushSave();
}

void MessagesService::setMock(bool m)
{
    if (m_mock == m)
        return;
    m_mock = m;
    emit mockChanged();
}

void MessagesService::setBackend(SmsBackend *b)
{
    if (m_backend) {
        disconnect(m_backend, nullptr, this, nullptr);
        m_backend->deleteLater();
    }
    m_backend = b;
    if (!b)
        return;
    b->setParent(this);
    connect(b, &SmsBackend::received, this, &MessagesService::onReceived);
    connect(b, &SmsBackend::sendFinished, this, [this](const QString &id, bool ok, const QString &path) {
        if (m_store.setStatus(id, ok ? SmsMessage::Sent : SmsMessage::Failed, path))
            commit(false);
    });
    connect(b, &SmsBackend::delivered, this, [this](const QString &id) {
        const SmsMessage *m = m_store.find(id);
        if (m && m->status != SmsMessage::Failed && m_store.setStatus(id, SmsMessage::Delivered))
            commit(false);
    });
    connect(b, &SmsBackend::availableChanged, this, &MessagesService::radioAvailableChanged);
}

void MessagesService::componentComplete()
{
    if (m_started)
        return;
    m_started = true;
    QString path;
    if (!m_dataDir.isEmpty())
        path = m_dataDir + QStringLiteral("/messages.json");
    else if (!m_mock)
        path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/messages.json");
    m_store = MessageStore(path);
    m_store.load();
    m_historyProblem = m_store.loadProblem();

    if (!m_contactsDir.isEmpty()) {
        m_contacts.loadDir(m_contactsDir);
    } else if (m_mock) {
        m_contacts.loadBuiltin();
    } else {
        m_contacts.loadDir(ContactBook::defaultDir());
    }
    if (!m_mock || !m_contactsDir.isEmpty()) {
        const QString dir = m_contactsDir.isEmpty() ? ContactBook::defaultDir() : m_contactsDir;
        QDir().mkpath(dir);
        m_watcher.addPath(dir);
    }

    if (!m_backend) {
        if (m_mock) {
            setBackend(new MockSmsBackend);
        } else {
#ifdef TESSERA_HAVE_MODEMMANAGER
            setBackend(new ModemSmsBackend);
#else
            setBackend(new NullSmsBackend);
#endif
        }
    }
    if (m_mock && m_seedMock && m_store.count() == 0)
        seed();
    m_backend->start();
    m_conversations->rebuild();
    emit changed();
}

void MessagesService::seed()
{
    const qint64 now = nowMs();
    constexpr qint64 min = 60 * 1000, hour = 60 * min, day = 24 * hour;
    auto add = [&](const char *num, const QString &text, qint64 ago, bool out, int status, bool read) {
        SmsMessage m;
        m.number = QString::fromLatin1(num);
        m.text = text;
        m.ts = now - ago;
        m.outgoing = out;
        m.status = out ? status : int(SmsMessage::Received);
        m.read = read;
        m_store.add(m);
    };
    const int D = SmsMessage::Delivered;
    // Maya Chen (pinned): a lively recent thread, one unread.
    add("+15550100", tr("Are we still on for the climbing gym tonight?"), 3 * day + 2 * hour, false, 0, true);
    add("+15550100", tr("Yes! 7 works for me"), 3 * day + 90 * min, true, D, true);
    add("+15550100", tr("Perfect. I will bring the rope."), 3 * day + 85 * min, false, 0, true);
    add("+15550100", tr("Just parked, grabbing coffee first. Want one?"), 5 * hour, false, 0, true);
    add("+15550100", tr("Oat flat white please"), 5 * hour - 2 * min, true, D, true);
    add("+15550100", tr("On it"), 5 * hour - 3 * min, false, 0, true);
    add("+15550100", tr("They only had the big size, hope that is okay"), 41 * min, false, 0, false);
    // Jonas Weber
    add("+15550101", tr("Can you send me the address for Saturday?"), day + 4 * hour, false, 0, true);
    add("+15550101", tr("Mill Street 14, the green door"), day + 3 * hour, true, D, true);
    add("+15550101", tr("Got it, thanks!"), day + 2 * hour + 30 * min, false, 0, true);
    // Priya Nair: two unread
    add("+15550102", tr("Did you see the new trail map?"), 3 * hour, false, 0, false);
    add("+15550102", tr("They opened the ridge path again, we should go this weekend"), 2 * hour + 58 * min, false, 0, false);
    // Grandma Rose (pinned)
    add("+15550103", tr("Dinner is at six on Sunday, bring an appetite"), 2 * day, false, 0, true);
    add("+15550103", tr("I will! Can I bring dessert?"), 2 * day - 6 * min, true, D, true);
    add("+15550103", tr("Only if it is the lemon one"), 2 * day - 9 * min, false, 0, true);
    // Leo Martins: last message is ours, not yet delivered
    add("+15550104", tr("Sorry, running ten minutes late"), 9 * min, true, SmsMessage::Sent, true);
    // Unknown number: delivery code
    add("+15550177", tr("Your parcel arrives today between 14:00 and 16:00. Track it at https://parcels.example/t/84213"), 6 * hour, false, 0, true);
    // Sofia: old
    add("+15550105", tr("Invoice attached, let me know if anything is unclear."), 12 * day, false, 0, true);
    add("+15550105", tr("Looks good, paying it tomorrow"), 12 * day - hour, true, D, true);
    m_store.setPinned(m_store.keyFor(QStringLiteral("+15550100")), true);
    m_store.setPinned(m_store.keyFor(QStringLiteral("+15550103")), true);
}

// Saves now (immediate) or soon (debounced, for state changes that are cheap to lose), rebuilds the
// models and returns whether the history is on disk (always true when it is only debounced).
bool MessagesService::commit(bool immediate)
{
    bool ok = true;
    if (immediate) {
        m_saveTimer.stop();
        ok = saveNow();
    } else {
        m_saveTimer.start();
    }
    m_conversations->rebuild();
    emit changed();
    return ok;
}

bool MessagesService::saveNow()
{
    const bool ok = m_store.save();
    const QString problem = ok ? QString() : (m_store.saveBlocked() ? m_historyProblem : tr("Could not save messages"));
    if (problem != m_saveProblem) {
        m_saveProblem = problem;
        emit historyProblemChanged();
    }
    return ok;
}

void MessagesService::flushSave()
{
    if (m_saveTimer.isActive()) {
        m_saveTimer.stop();
        saveNow();
    }
}

QString MessagesService::historyProblem() const
{
    return !m_saveProblem.isEmpty() ? m_saveProblem : m_historyProblem;
}

void MessagesService::setAppActive(bool a)
{
    if (m_appActive == a)
        return;
    m_appActive = a;
    if (a && !m_open.isEmpty())
        markRead(m_open);
    emit appActiveChanged();
}

void MessagesService::setOpenConversation(const QString &key)
{
    if (m_open == key)
        return;
    m_open = key;
    if (!key.isEmpty() && m_appActive)
        markRead(key);
    emit openConversationChanged();
}

void MessagesService::setFilter(const QString &f)
{
    if (m_filter == f)
        return;
    m_filter = f;
    m_conversations->rebuild();
    emit filterChanged();
}

void MessagesService::setNowMs(qint64 n)
{
    m_nowMs = n;
    m_conversations->rebuild();
    emit changed();
}

QString MessagesService::keyFor(const QString &number) const { return m_store.keyFor(number); }

bool MessagesService::send(const QString &number, const QString &text)
{
    const QString t = text.trimmed();
    const QString n = MessageStore::normalize(number);
    if (t.isEmpty() || n.isEmpty() || !m_backend)
        return false;
    SmsMessage m;
    m.number = n;
    m.text = t;
    m.ts = nowMs();
    m.outgoing = true;
    m.status = SmsMessage::Sending;
    m.read = true;
    const QString id = m_store.add(m);
    const QString key = m_store.keyFor(n);
    m_store.markRead(key);
    commit();
    m_backend->send(id, n, t);
    return true;
}

void MessagesService::retry(const QString &id)
{
    const SmsMessage *m = m_store.find(id);
    if (!m || !m->outgoing || m->status != SmsMessage::Failed || !m_backend)
        return;
    const QString number = m->number, text = m->text;
    m_store.setStatus(id, SmsMessage::Sending);
    commit();
    m_backend->send(id, number, text);
}

void MessagesService::markRead(const QString &key)
{
    if (!m_store.markRead(key))
        return;
    // ModemManager has no read flag: the local store is the source of truth.
    closeNotification(key);
    commit(false);
}

void MessagesService::markUnread(const QString &key)
{
    if (m_store.markUnread(key))
        commit(false);
}

void MessagesService::deleteMessage(const QString &id)
{
    const SmsMessage *m = m_store.find(id);
    if (!m)
        return;
    const QString path = m->modemPath;
    m_store.remove(id);
    if (m_backend && !path.isEmpty())
        m_backend->remove(path);
    commit();
}

void MessagesService::deleteConversation(const QString &key)
{
    const QStringList paths = m_store.removeConversation(key);
    if (m_backend)
        for (const QString &p : paths)
            m_backend->remove(p);
    commit();
}

void MessagesService::setPinned(const QString &key, bool pinned)
{
    if (m_store.isPinned(key) == pinned)
        return;
    m_store.setPinned(key, pinned);
    commit(false);
}

QString MessagesService::displayName(const QString &key) const
{
    const QString n = m_contacts.nameFor(key);
    return n.isEmpty() ? MessageFormat::prettyNumber(key) : n;
}

bool MessagesService::isKnown(const QString &key) const { return !m_contacts.nameFor(key).isEmpty(); }

bool MessagesService::canReply(const QString &key) const
{
    for (const QChar c : key)
        if (c.isLetter())
            return false;
    return !key.isEmpty();
}

// Number of SMS parts a text needs: 160 / 153 GSM characters, 70 / 67 once any character needs UCS-2.
int MessagesService::smsSegments(const QString &text) const
{
    if (text.isEmpty())
        return 0;
    static const QString gsm = QStringLiteral("@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà^{}\\[~]|€");
    int units = 0;
    bool ucs2 = false;
    for (const QChar c : text) {
        if (!gsm.contains(c)) {
            ucs2 = true;
            break;
        }
        units += QStringLiteral("^{}\\[~]|€").contains(c) ? 2 : 1;
    }
    if (ucs2)
        units = int(text.size());
    const int single = ucs2 ? 70 : 160, multi = ucs2 ? 67 : 153;
    return units <= single ? 1 : (units + multi - 1) / multi;
}

QVariantList MessagesService::suggest(const QString &query) const { return m_contacts.search(query); }

void MessagesService::openLink(const QString &url) const
{
    const QUrl u(url);
    // Only what a text message can sensibly contain; no file: or custom schemes.
    if (u.scheme() == QLatin1String("http") || u.scheme() == QLatin1String("https") || u.scheme() == QLatin1String("tel"))
        QDesktopServices::openUrl(u);
}

void MessagesService::copyText(const QString &text) const
{
    if (QClipboard *c = QGuiApplication::clipboard())
        c->setText(text);
}

void MessagesService::reloadContacts()
{
    if (m_mock && m_contactsDir.isEmpty())
        return;
    m_contacts.loadDir(m_contactsDir.isEmpty() ? ContactBook::defaultDir() : m_contactsDir);
    m_conversations->rebuild();
    emit changed();
}

void MessagesService::simulateIncoming(const QString &number, const QString &text)
{
    if (auto *mb = mockBackend())
        mb->simulateIncoming(number, text, nowMs());
}

void MessagesService::onReceived(const QString &number, const QString &text, qint64 ts, const QString &modemPath)
{
    const QString n = MessageStore::normalize(number);
    const QString key = m_store.keyFor(n);
    const bool viewing = m_appActive && m_open == key;
    SmsMessage m;
    m.number = n;
    m.text = text;
    m.smscTs = ts;
    // Sort by when it reached us: the network clock may run ahead of ours, and a reply must never
    // sort above the message it answers. The network time stays in smscTs for de-duplication.
    m.ts = std::min(ts, nowMs());
    m.outgoing = false;
    m.status = SmsMessage::Received;
    m.read = viewing;
    m.modemPath = modemPath;
    const QString id = m_store.add(m);
    // New message or a replay of one we already hold: once it is safely on disk the modem copy
    // is redundant, and leaving it would fill the SIM / modem storage until nothing can arrive.
    auto dropModemCopy = [&]() {
        if (!modemPath.isEmpty() && m_backend)
            m_backend->remove(modemPath);
    };
    if (id.isEmpty()) {
        if (m_store.save())
            dropModemCopy();
        return;
    }
    if (commit()) {
        dropModemCopy();
        m_store.setModemPath(id, QString());
    }
    emit messageReceived(key, text);
    if (!viewing && !m_appActive)
        notify(key, text);
}

void MessagesService::notify(const QString &key, const QString &text)
{
    const QString name = displayName(key);
    QVariantMap hints {
        { QStringLiteral("desktop-entry"), QStringLiteral("org.tessera.Messages") },
        { QStringLiteral("category"), QStringLiteral("im.received") },
        { QStringLiteral("x-tessera-conversation"), key },
    };
    m_lastNotification = { { QStringLiteral("summary"), name }, { QStringLiteral("body"), text },
                           { QStringLiteral("key"), key }, { QStringLiteral("desktopEntry"), QStringLiteral("org.tessera.Messages") } };
    ++m_notificationCount;
    emit notificationPosted();
    if (m_mock)
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.Notifications"),
                                                       QStringLiteral("/org/freedesktop/Notifications"),
                                                       QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("Notify"));
    call << QStringLiteral("Messages") << m_notificationIds.value(key, 0u) << QStringLiteral("org.tessera.Messages") << name << text
         << QStringList { QStringLiteral("default"), tr("Open") } << hints << int(-1);
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher *cw) {
        cw->deleteLater();
        QDBusPendingReply<uint> r = *cw;
        if (!r.isError())
            m_notificationIds.insert(key, r.value());
    });
    if (!m_notifySignalsConnected) {
        m_notifySignalsConnected = true;
        bus.connect(QString(), QStringLiteral("/org/freedesktop/Notifications"), QStringLiteral("org.freedesktop.Notifications"),
                    QStringLiteral("ActionInvoked"), this, SLOT(onNotificationAction(uint,QString)));
        bus.connect(QString(), QStringLiteral("/org/freedesktop/Notifications"), QStringLiteral("org.freedesktop.Notifications"),
                    QStringLiteral("NotificationClosed"), this, SLOT(onNotificationClosed(uint,uint)));
    }
}

void MessagesService::onNotificationAction(uint id, const QString &action)
{
    if (action != QLatin1String("default"))
        return;
    for (auto it = m_notificationIds.cbegin(); it != m_notificationIds.cend(); ++it) {
        if (it.value() == id) {
            emit openRequested(it.key());
            return;
        }
    }
}

void MessagesService::onNotificationClosed(uint id, uint)
{
    for (auto it = m_notificationIds.begin(); it != m_notificationIds.end(); ++it) {
        if (it.value() == id) {
            m_notificationIds.erase(it);
            return;
        }
    }
}

void MessagesService::closeNotification(const QString &key)
{
    const uint id = m_notificationIds.take(key);
    if (id == 0 || m_mock)
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
                                                       QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("CloseNotification"));
    call << id;
    bus.asyncCall(call);
}
