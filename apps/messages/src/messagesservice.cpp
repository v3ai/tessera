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
#include <QProcess>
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
QString clockTime(const QDateTime &t)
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
        return clockTime(t);
    if (days == 1)
        return QObject::tr("Yesterday");
    if (days < 7)
        return QLocale().dayName(t.date().dayOfWeek(), QLocale::LongFormat);
    return t.date().year() == n.date().year() ? QLocale().toString(t.date(), QStringLiteral("d MMM"))
                                              : QLocale().toString(t.date(), QStringLiteral("d MMM yyyy"));
}

// Spec 5.3: "Today 09:41", "Yesterday 21:03", "Tuesday 08:15", "12 Nov 2026 at 18:00"; the day
// part is drawn semibold, the time regular.
QString headerDay(qint64 ts, qint64 now)
{
    const QDateTime t = QDateTime::fromMSecsSinceEpoch(ts), n = QDateTime::fromMSecsSinceEpoch(now);
    const int days = t.date().daysTo(n.date());
    if (days <= 0)
        return QObject::tr("Today");
    if (days == 1)
        return QObject::tr("Yesterday");
    if (days < 7)
        return QLocale().dayName(t.date().dayOfWeek(), QLocale::LongFormat);
    return QObject::tr("%1 at").arg(QLocale().toString(t.date(), QStringLiteral("d MMM yyyy")));
}

QString timeOfDay(qint64 ts) { return clockTime(QDateTime::fromMSecsSinceEpoch(ts)); }

QString headerTime(qint64 ts, qint64 now)
{
    return headerDay(ts, now) + QLatin1Char(' ') + timeOfDay(ts);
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
             { KnownRole, "known" }, { MutedRole, "muted" }, { DraftRole, "draft" } };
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
    case MutedRole: return i.muted;
    case DraftRole: return i.draft;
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
        it.muted = st.isMuted(key);
        it.draft = st.draft(key).simplified();
        // Pinned conversations live in the avatar grid above the list (spec 5.2), not in it.
        if (!filtering && it.pinned)
            continue;
        if (filtering) {
            // Name / number only: matching message texts are listed separately (searchMessages).
            const QString digits = MessageStore::normalize(f);
            const bool numberQuery = !digits.isEmpty() && !f.at(0).isLetter();
            const bool hit = it.name.contains(f, Qt::CaseInsensitive) || (numberQuery && key.contains(digits))
                             || it.number.contains(f, Qt::CaseInsensitive);
            if (!hit)
                continue;
        }
        it.timeLabel = MessageFormat::listTime(it.ts, now);
        it.group = filtering ? QObject::tr("Conversations") : QString();
        out.append(it);
    }
    std::stable_sort(out.begin(), out.end(), [](const Item &a, const Item &b) { return a.ts > b.ts; });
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
            || o.timeLabel != n.timeLabel || o.known != n.known || o.muted != n.muted || o.draft != n.draft) {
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
             { EndsRunRole, "endsRun" }, { StatusLabelRole, "statusLabel" }, { HeaderDayRole, "headerDay" },
             { HeaderClockRole, "headerClock" }, { TimeLabelRole, "timeLabel" } };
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
    case HeaderDayRole: return i.headerDay;
    case HeaderClockRole: return i.headerClock;
    case TimeLabelRole: return i.timeLabel;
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
    constexpr qint64 headerGap = 15LL * 60 * 1000;     // spec 5.3 (est.)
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
        it.timeLabel = MessageFormat::timeOfDay(m.ts);
        const bool newHeader = i == 0 || m.ts - th[i - 1].ts >= headerGap
                               || QDateTime::fromMSecsSinceEpoch(m.ts).date() != QDateTime::fromMSecsSinceEpoch(th[i - 1].ts).date();
        if (newHeader) {
            it.headerDay = MessageFormat::headerDay(m.ts, now);
            it.headerClock = MessageFormat::timeOfDay(m.ts);
            it.header = it.headerDay + QLatin1Char(' ') + it.headerClock;
        }
        const bool joinPrev = i > 0 && !newHeader && th[i - 1].outgoing == m.outgoing && m.ts - th[i - 1].ts < runGap;
        const bool joinNext = i + 1 < th.size() && th[i + 1].outgoing == m.outgoing && th[i + 1].ts - m.ts < runGap
                              && th[i + 1].ts - m.ts < headerGap
                              && QDateTime::fromMSecsSinceEpoch(th[i + 1].ts).date() == QDateTime::fromMSecsSinceEpoch(m.ts).date();
        it.startsRun = !joinPrev;
        it.endsRun = !joinNext;
        if (m.outgoing) {
            if (m.status == SmsMessage::Failed)
                it.statusLabel = QObject::tr("Not Delivered");
            else if (i == lastOut) {
                it.statusLabel = m.status == SmsMessage::Sending   ? QObject::tr("Sending\u2026")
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
                || o.statusLabel != n.statusLabel || o.text != n.text || o.timeLabel != n.timeLabel) {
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

QVariantList MessagesService::suggest(const QString &query, int limit) const { return m_contacts.search(query, limit); }

void MessagesService::openLink(const QString &url)
{
    const QUrl u(url);
    // Only what a text message can sensibly contain plus the app routes of spec 2.6 (tel: to
    // Phone, x-tessera-contact: to Contacts, mailto:); no file: or other custom schemes.
    static const QStringList allowed { QStringLiteral("http"), QStringLiteral("https"), QStringLiteral("tel"),
                                       QStringLiteral("mailto"), QStringLiteral("x-tessera-contact") };
    if (!allowed.contains(u.scheme()))
        return;
    m_lastOpened = url;
    emit lastOpenedChanged();
    if (!m_mock)
        QDesktopServices::openUrl(u);
}

void MessagesService::copyText(const QString &text)
{
    m_lastOpened = QStringLiteral("copy:") + text;
    emit lastOpenedChanged();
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

QVariantList MessagesService::pinnedConversations() const
{
    QVariantList out;
    for (const QString &key : m_store.pinned()) {
        if (m_store.thread(key).isEmpty())
            continue;
        out.append(QVariantMap { { QStringLiteral("key"), key }, { QStringLiteral("name"), displayName(key) },
                                 { QStringLiteral("known"), isKnown(key) }, { QStringLiteral("unread"), m_store.unread(key) },
                                 { QStringLiteral("muted"), m_store.isMuted(key) } });
    }
    return out;
}

void MessagesService::setMuted(const QString &key, bool muted)
{
    if (m_store.isMuted(key) == muted)
        return;
    m_store.setMuted(key, muted);
    commit(false);
}

void MessagesService::setDraft(const QString &key, const QString &text)
{
    if (key.isEmpty() || !m_store.setDraft(key, text))
        return;
    commit(false);
}

QVariantList MessagesService::preview(const QString &key, int count) const
{
    const QList<SmsMessage> th = m_store.thread(key);
    QVariantList out;
    for (qsizetype i = std::max<qsizetype>(0, th.size() - count); i < th.size(); ++i)
        out.append(QVariantMap { { QStringLiteral("text"), th[i].text }, { QStringLiteral("outgoing"), th[i].outgoing } });
    return out;
}

QVariantList MessagesService::searchMessages(const QString &query, int limit) const
{
    const QString q = query.trimmed();
    QVariantList out;
    if (q.isEmpty())
        return out;
    struct Hit { SmsMessage m; int at; };
    QList<Hit> hits;
    for (const QString &key : m_store.keys())
        for (const SmsMessage &m : m_store.thread(key)) {
            const int at = int(m.text.indexOf(q, 0, Qt::CaseInsensitive));
            if (at >= 0)
                hits.append({ m, at });
        }
    std::stable_sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) { return a.m.ts > b.m.ts; });
    const qint64 now = nowMs();
    for (const Hit &h : std::as_const(hits)) {
        // A window of text around the match, with the match in bold.
        const QString text = h.m.text.simplified();
        const int at = int(text.indexOf(q, 0, Qt::CaseInsensitive));
        const int from = std::max(0, at - 24);
        const QString before = (from > 0 ? QStringLiteral("…") : QString()) + text.mid(from, at - from);
        const QString snippet = before.toHtmlEscaped() + QStringLiteral("<b>") + text.mid(at, q.size()).toHtmlEscaped()
                                + QStringLiteral("</b>") + text.mid(at + q.size()).toHtmlEscaped();
        out.append(QVariantMap { { QStringLiteral("key"), h.m.key }, { QStringLiteral("id"), h.m.id },
                                 { QStringLiteral("name"), displayName(h.m.key) }, { QStringLiteral("known"), isKnown(h.m.key) },
                                 { QStringLiteral("dateLabel"), MessageFormat::listTime(h.m.ts, now) },
                                 { QStringLiteral("snippet"), snippet } });
        if (out.size() >= limit)
            break;
    }
    return out;
}

QVariantMap MessagesService::contactInfo(const QString &key) const
{
    QVariantMap c = m_contacts.contactFor(key);
    const bool known = !c.isEmpty();
    if (!known) {
        c.insert(QStringLiteral("uid"), QString());
        c.insert(QStringLiteral("name"), MessageFormat::prettyNumber(key));
        c.insert(QStringLiteral("number"), key);
        c.insert(QStringLiteral("label"), QString());
    }
    c.insert(QStringLiteral("known"), known);
    c.insert(QStringLiteral("key"), key);
    return c;
}

int MessagesService::otherUnreadConversations(const QString &key) const
{
    int n = 0;
    for (const QString &k : m_store.keys())
        if (k != key && m_store.unread(k) > 0)
            ++n;
    return n;
}

QVariantMap MessagesService::resolveRecipient(const QString &text) const
{
    const QString t = text.trimmed();
    QVariantMap r { { QStringLiteral("text"), t }, { QStringLiteral("number"), QString() },
                    { QStringLiteral("name"), QString() }, { QStringLiteral("valid"), false } };
    if (t.isEmpty())
        return r;
    static const QRegularExpression numberLike(QStringLiteral("^\\+?[0-9][0-9 ()\\-./]*$"));
    if (numberLike.match(t).hasMatch()) {
        const QString n = MessageStore::normalize(t);
        const QVariantMap c = m_contacts.contactFor(n);
        r[QStringLiteral("number")] = n;
        r[QStringLiteral("name")] = c.value(QStringLiteral("name")).toString();
        r[QStringLiteral("valid")] = n.size() >= 3;
        return r;
    }
    // A name: the first matching contact number (mobile first, as listed on the card).
    const QVariantList hits = m_contacts.search(t, 1);
    if (!hits.isEmpty()) {
        const QVariantMap c = hits.first().toMap();
        r[QStringLiteral("number")] = MessageStore::normalize(c.value(QStringLiteral("number")).toString());
        r[QStringLiteral("name")] = c.value(QStringLiteral("name")).toString();
        r[QStringLiteral("valid")] = true;
    }
    return r;
}

QVariantMap MessagesService::parseSmsUri(const QString &uri) const
{
    QVariantMap out { { QStringLiteral("numbers"), QStringList() }, { QStringLiteral("body"), QString() } };
    QString rest;
    if (uri.startsWith(QLatin1String("sms:"), Qt::CaseInsensitive))
        rest = uri.mid(4);
    else if (uri.startsWith(QLatin1String("smsto:"), Qt::CaseInsensitive))
        rest = uri.mid(6);
    else
        return out;
    if (rest.startsWith(QLatin1String("//")))
        rest = rest.mid(2);
    QString query;
    const int q = int(rest.indexOf(QLatin1Char('?')));
    if (q >= 0) {
        query = rest.mid(q + 1);
        rest = rest.left(q);
    }
    QStringList numbers;
    for (const QString &part : rest.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
        const QString n = MessageStore::normalize(QUrl::fromPercentEncoding(part.toUtf8()));
        if (!n.isEmpty())
            numbers << n;
    }
    out[QStringLiteral("numbers")] = numbers;
    for (const QString &kv : query.split(QLatin1Char('&'), Qt::SkipEmptyParts)) {
        const int eq = int(kv.indexOf(QLatin1Char('=')));
        if (eq > 0 && kv.left(eq).compare(QLatin1String("body"), Qt::CaseInsensitive) == 0)
            out[QStringLiteral("body")] = QUrl::fromPercentEncoding(kv.mid(eq + 1).toUtf8());
    }
    return out;
}

QString MessagesService::launchArgument() const
{
    QStringList args = QCoreApplication::arguments().mid(1);
    const QString extra = qEnvironmentVariable("TESSERA_APP_ARGS");
    if (!extra.isEmpty())
        args += QProcess::splitCommand(extra);
    for (const QString &a : std::as_const(args)) {
        if (a.startsWith(QLatin1String("--conversation=")) || a.startsWith(QLatin1String("sms:"), Qt::CaseInsensitive)
            || a.startsWith(QLatin1String("smsto:"), Qt::CaseInsensitive))
            return a;
    }
    return QString();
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
    if (m_store.isMuted(key))
        return;     // "Hide Alerts"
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
