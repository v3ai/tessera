#include "contactstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QTimer>
#include <algorithm>

#include "phonenumber.h"

using phone::VCard;

namespace {

enum Role { Uid = Qt::UserRole + 1, Name, Number, Numbers, Section, Lead, Bold, Org };

QList<VCard> readFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return phone::parseVCards(QString::fromUtf8(f.readAll()));
}

} // namespace

ContactStore::ContactStore(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        QTimer::singleShot(150, this, &ContactStore::reload);   // coalesce bursts of writes
    });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        QTimer::singleShot(150, this, &ContactStore::reload);
    });
    if (qEnvironmentVariableIsSet("TESSERA_MOCK")) {
        m_mock = true;
        reload();
        return;
    }
    const QString dataHome = qEnvironmentVariable("XDG_DATA_HOME", QDir::homePath() + "/.local/share");
    setDirectory(dataHome + "/tessera/contacts");
}

int ContactStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_cards.size());
}

QVariant ContactStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_cards.size())
        return {};
    const VCard &c = m_cards.at(index.row());
    switch (role) {
    case Uid: return c.uid;
    case Name: return c.name;
    case Number: return c.numbers.value(0).number;
    case Numbers: {
        QVariantList l;
        for (const auto &n : c.numbers)
            l << QVariantMap { { "label", n.label }, { "number", n.number } };
        return l;
    }
    case Section: return phone::sectionOf(c);
    // "Given " regular + "Family" bold; a card without a person's name shows the company in bold.
    case Lead: return c.family.isEmpty() || c.given.isEmpty() ? QString() : c.given;
    case Bold: return !c.family.isEmpty() ? c.family : !c.given.isEmpty() ? c.given : c.name;
    case Org: return c.org;
    }
    return {};
}

QHash<int, QByteArray> ContactStore::roleNames() const
{
    return { { Uid, "uid" }, { Name, "name" }, { Number, "number" }, { Numbers, "numbers" },
             { Section, "section" }, { Lead, "lead" }, { Bold, "bold" }, { Org, "org" } };
}

void ContactStore::setDirectory(const QString &dir)
{
    if (dir == m_dir && !m_mock)
        return;
    m_mock = false;
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    m_dir = dir;
    reload();
    emit directoryChanged();
}

QString ContactStore::mePath() const
{
    // contacts-me.vcf sits next to the contacts directory.
    return m_dir.isEmpty() ? QString() : QFileInfo(QDir::cleanPath(m_dir)).path() + "/contacts-me.vcf";
}

void ContactStore::reload()
{
    QList<VCard> cards;
    m_me = VCard();
    if (m_mock) {
        for (const VCard &c : readFile(QStringLiteral(":/qt/qml/TesseraApp/Phone/assets/mock-contacts.vcf"))) {
            if (c.uid == QLatin1String("me"))
                m_me = c;
            else
                cards << c;
        }
    } else if (!m_dir.isEmpty()) {
        const QDir d(m_dir);
        QSet<QString> seen;
        for (const QFileInfo &fi : d.entryInfoList({ "*.vcf" }, QDir::Files, QDir::Name)) {
            for (VCard c : readFile(fi.absoluteFilePath())) {
                if (c.uid.isEmpty())
                    c.uid = fi.completeBaseName();
                if (seen.contains(c.uid))
                    continue;   // duplicate UID: the first file by name wins (as in Contacts)
                seen.insert(c.uid);
                cards << c;
            }
        }
        const QList<VCard> me = readFile(mePath());
        if (!me.isEmpty())
            m_me = me.first();
    }
    setCards(cards);
    updateWatch();
}

// Watch the contacts directory, or the nearest ancestor that exists until it is created; the
// watch moves down to the directory itself as soon as it appears. The My Card file is watched too.
void ContactStore::updateWatch()
{
    if (m_mock || m_dir.isEmpty())
        return;
    QString p = QDir::cleanPath(QDir(m_dir).absolutePath());
    while (!QDir(p).exists() && p != QLatin1String("/"))
        p = QFileInfo(p).path();
    const QString want = QDir(p).canonicalPath();
    if (m_watcher.directories() != QStringList { want }) {
        if (!m_watcher.directories().isEmpty())
            m_watcher.removePaths(m_watcher.directories());
        m_watcher.addPath(want);
    }
    const QString me = mePath();
    if (QFileInfo::exists(me) && !m_watcher.files().contains(me))
        m_watcher.addPath(me);
}

void ContactStore::setCards(QList<VCard> cards)
{
    std::stable_sort(cards.begin(), cards.end(), [](const VCard &a, const VCard &b) {
        const QString sa = phone::sectionOf(a), sb = phone::sectionOf(b);
        if (sa != sb)
            return sa == "#" ? false : sb == "#" ? true : sa < sb;
        return QString::localeAwareCompare(phone::sortKey(a), phone::sortKey(b)) < 0;
    });
    m_all = cards;
    ++m_rev;
    applyFilter();
    emit revisionChanged();
}

void ContactStore::setFilter(const QString &f)
{
    if (f == m_filter)
        return;
    m_filter = f;
    applyFilter();
    emit filterChanged();
}

void ContactStore::applyFilter()
{
    const QString needle = m_filter.trimmed();
    const QString digits = phone::digitsOnly(needle);
    QList<VCard> shown;
    for (const VCard &c : std::as_const(m_all)) {
        bool ok = needle.isEmpty();
        for (const QString &s : { c.name, c.given, c.family, c.org, c.nickname })
            ok = ok || s.contains(needle, Qt::CaseInsensitive);
        for (const auto &e : c.emails)
            ok = ok || e.value.contains(needle, Qt::CaseInsensitive);
        for (const auto &n : c.numbers)
            ok = ok || (!digits.isEmpty() && phone::digitsOnly(n.number).contains(digits));
        if (ok)
            shown << c;
    }
    beginResetModel();
    m_cards = shown;
    endResetModel();
    emit countChanged();
}

QStringList ContactStore::sections() const
{
    QStringList out;
    for (const VCard &c : m_cards) {
        const QString s = phone::sectionOf(c);
        if (out.isEmpty() || out.last() != s)
            out << s;
    }
    return out;
}

int ContactStore::rowForSection(const QString &section) const
{
    for (int i = 0; i < m_cards.size(); ++i)
        if (phone::sectionOf(m_cards.at(i)) == section)
            return i;
    return -1;
}

QVariantMap ContactStore::toMap(const VCard &c)
{
    QVariantList nums, mails, addrs;
    for (const auto &n : c.numbers)
        nums << QVariantMap { { "label", n.label }, { "number", n.number } };
    for (const auto &e : c.emails)
        mails << QVariantMap { { "label", e.label }, { "value", e.value } };
    for (const auto &a : c.addresses)
        addrs << QVariantMap { { "label", a.label }, { "value", a.value } };
    return { { "uid", c.uid }, { "name", c.name }, { "given", c.given }, { "family", c.family },
             { "org", c.org }, { "title", c.title }, { "nickname", c.nickname },
             { "number", c.numbers.value(0).number }, { "numbers", nums }, { "emails", mails },
             { "addresses", addrs }, { "birthday", c.birthday }, { "note", c.note } };
}

QVariantMap ContactStore::me() const
{
    return m_me.isValid() ? toMap(m_me) : QVariantMap();
}

QVariantMap ContactStore::get(int row) const
{
    if (row < 0 || row >= m_cards.size())
        return {};
    return toMap(m_cards.at(row));
}

QVariantMap ContactStore::contact(const QString &uid) const
{
    if (uid.isEmpty())
        return {};
    for (const VCard &c : m_all)
        if (c.uid == uid)
            return toMap(c);
    if (m_me.isValid() && m_me.uid == uid)
        return toMap(m_me);
    return {};
}

QVariantMap ContactStore::contactFor(const QString &number) const
{
    const QString digits = phone::digitsOnly(number);
    const VCard *first = nullptr;
    const phone::VCardNumber *firstNum = nullptr;
    for (const VCard &c : m_all) {
        for (const auto &n : c.numbers) {
            if (!phone::sameNumber(n.number, number))
                continue;
            if (phone::digitsOnly(n.number) == digits)
                return { { "uid", c.uid }, { "name", c.name }, { "number", n.number }, { "label", n.label } };
            if (!first) {
                first = &c;
                firstNum = &n;
            }
        }
    }
    if (first)
        return { { "uid", first->uid }, { "name", first->name }, { "number", firstNum->number }, { "label", firstNum->label } };
    return {};
}

QString ContactStore::nameFor(const QString &number) const
{
    return contactFor(number).value("name").toString();
}
