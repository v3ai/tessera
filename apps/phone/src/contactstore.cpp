#include "contactstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QTimer>
#include <algorithm>

#include "phonenumber.h"

using phone::VCard;

ContactStore::ContactStore(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        QTimer::singleShot(150, this, &ContactStore::reload);   // coalesce bursts of writes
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

static QString sectionOf(const QString &name)
{
    const QString n = name.trimmed();
    if (n.isEmpty() || !n.at(0).isLetter())
        return QStringLiteral("#");
    return n.left(1).toUpper();
}

QVariant ContactStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_cards.size())
        return {};
    const VCard &c = m_cards.at(index.row());
    switch (role) {
    case Qt::UserRole + 1: return c.uid;
    case Qt::UserRole + 2: return c.name.isEmpty() ? c.numbers.value(0).number : c.name;
    case Qt::UserRole + 3: return c.numbers.value(0).number;
    case Qt::UserRole + 4: {
        QVariantList l;
        for (const auto &n : c.numbers)
            l << QVariantMap { { "label", n.label }, { "number", n.number } };
        return l;
    }
    case Qt::UserRole + 5: return sectionOf(c.name);
    }
    return {};
}

QHash<int, QByteArray> ContactStore::roleNames() const
{
    return { { Qt::UserRole + 1, "uid" }, { Qt::UserRole + 2, "name" }, { Qt::UserRole + 3, "number" },
             { Qt::UserRole + 4, "numbers" }, { Qt::UserRole + 5, "section" } };
}

void ContactStore::setDirectory(const QString &dir)
{
    if (dir == m_dir && !m_mock)
        return;
    m_mock = false;
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    m_dir = dir;
    reload();
    emit directoryChanged();
}

void ContactStore::reload()
{
    QList<VCard> cards;
    if (m_mock) {
        auto mk = [](const char *uid, const char *name, std::initializer_list<std::pair<const char *, const char *>> nums) {
            VCard c;
            c.uid = uid;
            c.name = name;
            for (const auto &n : nums)
                c.numbers.append(phone::VCardNumber { QString::fromLatin1(n.first), QString::fromLatin1(n.second) });
            return c;
        };
        cards = { mk("mock-mira", "Mira Okonkwo", { { "mobile", "+1 555 0142" }, { "work", "+1 555 0190" } }),
                  mk("mock-jonas", "Jonas Berg", { { "mobile", "+1 555 0178" } }),
                  mk("mock-dana", "Dana Whitlock", { { "work", "+1 555 0123" } }),
                  mk("mock-priya", "Priya Raman", { { "home", "+1 555 0166" } }),
                  mk("mock-tomas", "Tomas Kerr", { { "mobile", "+1 555 0107" } }),
                  mk("mock-lena", "Lena Fischer", { { "mobile", "+1 555 0134" }, { "home", "+1 555 0135" } }),
                  mk("mock-amir", "Amir Haddad", { { "mobile", "+1 555 0151" } }),
                  mk("mock-beatrix", "Beatrix Lund", { { "home", "+1 555 0112" } }),
                  mk("mock-chen", "Chen Wei", { { "mobile", "+1 555 0183" } }),
                  mk("mock-yuki", "Yuki Tanabe", { { "mobile", "+1 555 0129" } }) };
    } else if (!m_dir.isEmpty()) {
        const QDir d(m_dir);
        for (const QFileInfo &fi : d.entryInfoList({ "*.vcf" }, QDir::Files, QDir::Name)) {
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            for (VCard c : phone::parseVCards(QString::fromUtf8(f.readAll()))) {
                if (c.uid.isEmpty())
                    c.uid = fi.completeBaseName();
                cards << c;
            }
        }
    }
    setCards(cards);
    updateWatch();
}

// Watch the contacts directory, or the nearest ancestor that exists until it is created; the
// watch moves down to the directory itself as soon as it appears.
void ContactStore::updateWatch()
{
    if (m_mock || m_dir.isEmpty())
        return;
    QString p = QDir::cleanPath(QDir(m_dir).absolutePath());
    while (!QDir(p).exists() && p != QLatin1String("/"))
        p = QFileInfo(p).path();
    const QString want = QDir(p).canonicalPath();
    if (m_watcher.directories() == QStringList { want })
        return;
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    m_watcher.addPath(want);
}

void ContactStore::setCards(QList<VCard> cards)
{
    std::sort(cards.begin(), cards.end(), [](const VCard &a, const VCard &b) {
        const QString sa = sectionOf(a.name), sb = sectionOf(b.name);
        if (sa != sb)
            return sa == "#" ? false : sb == "#" ? true : sa < sb;
        return QString::localeAwareCompare(a.name, b.name) < 0;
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
        bool ok = needle.isEmpty() || c.name.contains(needle, Qt::CaseInsensitive);
        for (const auto &n : c.numbers)
            ok = ok || (!digits.isEmpty() && phone::digitsOnly(n.number).contains(digits));
        if (ok)
            shown << c;
    }
    // A reset (not incremental updates): the Kit's grouped list hands each row its index once, so
    // rows must be re-created when the set changes.
    beginResetModel();
    m_cards = shown;
    endResetModel();
    emit countChanged();
}

QVariantMap ContactStore::get(int row) const
{
    if (row < 0 || row >= m_cards.size())
        return {};
    const VCard &c = m_cards.at(row);
    QVariantList nums;
    for (const auto &n : c.numbers)
        nums << QVariantMap { { "label", n.label }, { "number", n.number } };
    return { { "uid", c.uid }, { "name", c.name }, { "number", c.numbers.value(0).number }, { "numbers", nums } };
}

QVariantMap ContactStore::contactFor(const QString &number) const
{
    for (const VCard &c : m_all)
        for (const auto &n : c.numbers)
            if (phone::sameNumber(n.number, number))
                return { { "uid", c.uid }, { "name", c.name }, { "number", n.number }, { "label", n.label } };
    return {};
}

QString ContactStore::nameFor(const QString &number) const
{
    return contactFor(number).value("name").toString();
}
