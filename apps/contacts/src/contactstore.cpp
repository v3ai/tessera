#include "contactstore.h"
#include "kitcollation.h"

#include <QClipboard>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QLocale>
#include <QProcess>
#include <QUrlQuery>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <QUuid>
#include <algorithm>

using vcard::Contact;

namespace {

bool mockRequested()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

QString safeFileName(const QString &s)
{
    QString out;
    for (const QChar c : s)
        out += (c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_') || c == QLatin1Char('.')) ? c : QLatin1Char('_');
    while (out.startsWith(QLatin1Char('.')))
        out.remove(0, 1);
    return out.isEmpty() ? QStringLiteral("contact") : out;
}

QString nowRev() { return QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd'T'HHmmss'Z'")); }

// The shared fictional address book (same file in Messages and Phone, see README "Mock mode").
// One card is the owner ("X-TESSERA-MOCK:me"); every number is a 555 number.
const char kMockBook[] = ":/qt/qml/TesseraApp/Contacts/assets/mock-contacts.vcf";

}  // namespace

// ------------------------------------------------------------------------------------------------

ContactStore::ContactStore(QObject *parent)
    : QAbstractListModel(parent)
{
    m_rescan.setSingleShot(true);
    m_rescan.setInterval(200);
    connect(&m_rescan, &QTimer::timeout, this, &ContactStore::rescan);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &ContactStore::scheduleRescan);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &ContactStore::scheduleRescan);
    useDefaults();
}

QString ContactStore::defaultDirectory()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera/contacts");
}

void ContactStore::useDefaults()
{
    if (mockRequested())
        loadMock();
    else
        setDirectory(defaultDirectory());
}

QString ContactStore::mePath() const
{
    if (m_dir.isEmpty())
        return {};
    return QFileInfo(m_dir).absolutePath() + QStringLiteral("/contacts-me.vcf");
}

QString ContactStore::pathFor(const QString &uid) const
{
    return m_dir + QLatin1Char('/') + safeFileName(uid) + QStringLiteral(".vcf");
}

// ------------------------------------------------------------------------------------------------ model

int ContactStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_view.size();
}

QHash<int, QByteArray> ContactStore::roleNames() const
{
    return {{UidRole, "uid"}, {NameRole, "name"}, {LeadRole, "lead"}, {BoldRole, "bold"},
            {SectionRole, "section"}, {SubtitleRole, "subtitle"}, {HasPhoneRole, "hasPhone"}};
}

QVariant ContactStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_view.size())
        return {};
    const Entry &e = m_all.value(m_view.at(index.row()));
    const Contact &c = e.c;
    switch (role) {
    case UidRole: return c.uid;
    case NameRole: case Qt::DisplayRole: return c.displayName();
    case LeadRole:
        if (!c.family.isEmpty())
            return QStringList({c.prefix, c.given, c.middle}).join(QLatin1Char(' ')).simplified();
        return QString();
    case BoldRole:
        if (!c.family.isEmpty())
            return QStringList({c.family, c.suffix}).join(QLatin1Char(' ')).simplified();
        return c.displayName();
    case SectionRole: return e.section;
    case SubtitleRole:
        if (!c.org.isEmpty() && c.displayName() != c.org)
            return c.org;
        return c.phones.isEmpty() ? QString() : c.phones.first().value;
    case HasPhoneRole: return !c.phones.isEmpty();
    }
    return {};
}

// ------------------------------------------------------------------------------------------------ view

QString ContactStore::sectionOf(const QString &key)
{
    if (key.isEmpty())
        return QStringLiteral("#");
    const QString d = key.left(1).normalized(QString::NormalizationForm_D);
    const QChar c = d.isEmpty() ? QChar() : d.at(0).toUpper();
    return (c >= QLatin1Char('A') && c <= QLatin1Char('Z')) ? QString(c) : QStringLiteral("#");
}

bool ContactStore::matches(const Entry &e, const QString &needle, const QString &digits) const
{
    if (needle.isEmpty())
        return true;
    const Contact &c = e.c;
    auto has = [&](const QString &s) { return s.contains(needle, Qt::CaseInsensitive); };
    if (has(c.displayName()) || has(c.nickname) || has(c.org))
        return true;
    for (const auto &t : c.emails)
        if (has(t.value))
            return true;
    for (const auto &t : c.phones) {
        if (has(t.value))
            return true;
        if (digits.size() >= 2) {
            QString d;
            for (const QChar ch : t.value)
                if (ch.isDigit())
                    d += ch;
            if (d.contains(digits))
                return true;
        }
    }
    return false;
}

void ContactStore::rebuildAll(const QString &touched)
{
    // Sort every contact: letter sections A-Z first, "#" last, then by key in natural order
    // (KitCollation: numbers by value without ICU, also under the phone's C.UTF-8 locale).
    for (auto it = m_all.begin(); it != m_all.end(); ++it) {
        it->sortKey = it->c.sortKey();
        it->section = sectionOf(it->sortKey);
    }
    m_order = m_all.keys();
    std::sort(m_order.begin(), m_order.end(), [&](const QString &a, const QString &b) {
        const Entry &x = m_all[a], &y = m_all[b];
        if (x.section != y.section) {
            if (x.section == QLatin1String("#")) return false;
            if (y.section == QLatin1String("#")) return true;
            return x.section < y.section;
        }
        const int r = KitCollation::naturalCompare(x.sortKey, y.sortKey);
        return r != 0 ? r < 0 : a < b;
    });
    applyView(touched);
    emit totalCountChanged();
}

void ContactStore::applyView(const QString &touched)
{
    const QString needle = m_filter.trimmed();
    QString digits;
    bool numeric = !needle.isEmpty();
    for (const QChar ch : needle) {
        if (ch.isDigit())
            digits += ch;
        else if (!QStringLiteral(" +-()").contains(ch))
            numeric = false;
    }
    if (!numeric)
        digits.clear();     // only match digits when the query looks like a number

    QStringList next;
    for (const QString &uid : std::as_const(m_order))
        if (matches(m_all[uid], needle, digits))
            next << uid;

    const int oldCount = m_view.size();
    // Never reset the model: the list keeps its header (search field with focus) and scroll
    // position. Remove what is gone (or moved), then insert what is new, in runs.
    const QSet<QString> keep(next.cbegin(), next.cend());
    for (int i = m_view.size() - 1; i >= 0;) {
        if (keep.contains(m_view.at(i)) && m_view.at(i) != touched) {
            --i;
            continue;
        }
        int first = i;
        while (first > 0 && (!keep.contains(m_view.at(first - 1)) || m_view.at(first - 1) == touched))
            --first;
        beginRemoveRows({}, first, i);
        m_view.erase(m_view.begin() + first, m_view.begin() + i + 1);
        endRemoveRows();
        i = first - 1;
    }
    const QSet<QString> have(m_view.cbegin(), m_view.cend());
    for (int i = 0; i < next.size();) {
        if (have.contains(next.at(i))) {
            ++i;
            continue;
        }
        int last = i;
        while (last + 1 < next.size() && !have.contains(next.at(last + 1)))
            ++last;
        beginInsertRows({}, i, last);
        for (int k = i; k <= last; ++k)
            m_view.insert(k, next.at(k));
        endInsertRows();
        i = last + 1;
    }
    if (!m_view.isEmpty())
        emit dataChanged(index(0), index(m_view.size() - 1));

    QStringList secs;
    for (const QString &uid : std::as_const(m_view)) {
        const QString &s = m_all[uid].section;
        if (secs.isEmpty() || secs.last() != s)
            secs << s;
    }
    if (secs != m_sections) {
        m_sections = secs;
        emit sectionsChanged();
    }
    if (oldCount != m_view.size())
        emit countChanged();
}

void ContactStore::setFilter(const QString &f)
{
    if (f == m_filter)
        return;
    m_filter = f;
    applyView();
    emit filterChanged();
}

int ContactStore::indexOfSection(const QString &letter) const
{
    for (int i = 0; i < m_view.size(); ++i)
        if (m_all[m_view.at(i)].section == letter)
            return i;
    return -1;
}

QStringList ContactStore::phoneTypes() const { return {QStringLiteral("mobile"), QStringLiteral("home"), QStringLiteral("work"), QStringLiteral("fax"), QStringLiteral("other")}; }
QStringList ContactStore::addressTypes() const { return {QStringLiteral("home"), QStringLiteral("work"), QStringLiteral("other")}; }

// ------------------------------------------------------------------------------------------------ loading

void ContactStore::setDirectory(const QString &dir)
{
    m_mock = false;
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    m_dir = dir;
    emit directoryChanged();
    reload();
}

void ContactStore::loadMock()
{
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    m_dir.clear();
    m_mock = true;
    m_all.clear();
    m_paths.clear();
    m_meContact = Contact();
    QFile book(QString::fromLatin1(kMockBook));
    if (!book.open(QIODevice::ReadOnly))
        qWarning("contacts: mock address book %s is missing", kMockBook);
    const QList<Contact> cards = vcard::parse(book.readAll());
    for (Contact c : cards) {
        if (c.extra.contains(QStringLiteral("X-TESSERA-MOCK:me"))) {
            c.extra.clear();
            c.uid = QStringLiteral("me");
            c.fn = c.displayName();
            m_meContact = c;
            continue;
        }
        c.rev = QStringLiteral("20260101T120000Z");
        m_all.insert(c.uid, {c, {}, {}});
    }
    // TESSERA_MOCK_SCALE=N (performance runs): the book N times over, "Family 2", "Family 3", ...
    const int scale = std::max(1, qEnvironmentVariableIntValue("TESSERA_MOCK_SCALE"));
    if (scale > 1) {
        const QList<Entry> base = m_all.values();
        for (int k = 2; k <= scale; ++k) {
            for (Entry e : base) {
                e.c.uid += QStringLiteral("-%1").arg(k);
                Contact &c = e.c;
                if (!c.family.isEmpty())
                    c.family += QStringLiteral(" %1").arg(k);
                else if (!c.given.isEmpty())
                    c.given += QStringLiteral(" %1").arg(k);
                c.fn = c.displayName();
                m_all.insert(c.uid, e);
            }
        }
    }

    emit directoryChanged();
    emit meChanged();
    rebuildAll();
}

QString ContactStore::signature() const
{
    QStringList parts;
    const QFileInfoList files = QDir(m_dir).entryInfoList({QStringLiteral("*.vcf")}, QDir::Files, QDir::Name);
    for (const QFileInfo &fi : files)
        parts << fi.fileName() + QLatin1Char(':') + QString::number(fi.size()) + QLatin1Char(':')
                     + QString::number(fi.lastModified().toMSecsSinceEpoch());
    return parts.join(QLatin1Char('|'));
}

void ContactStore::reload()
{
    if (m_dir.isEmpty() && !m_mock) {
        m_all.clear();
        m_paths.clear();
        m_meContact = Contact();
        emit meChanged();
        rebuildAll();
        return;
    }
    if (m_dir.isEmpty())
        return;     // mock data is already in memory
    m_all.clear();
    m_paths.clear();
    m_locked.clear();
    const QFileInfoList files = QDir(m_dir).entryInfoList({QStringLiteral("*.vcf")}, QDir::Files, QDir::Name);
    for (const QFileInfo &fi : files) {
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QByteArray data = f.readAll();
        f.close();
        QList<Contact> cards = vcard::parse(data);
        if (cards.isEmpty())
            continue;
        const bool multi = cards.size() > 1;
        bool splitOk = multi;
        for (int i = 0; i < cards.size(); ++i) {
            Contact c = cards.at(i);
            if (c.uid.isEmpty() || (multi && c.uid == QLatin1String("me")))
                c.uid = multi ? fi.completeBaseName() + QLatin1Char('-') + QString::number(i + 1) : fi.completeBaseName();
            if (m_all.contains(c.uid)) {
                qWarning("contacts: %s: uid %s already used by %s, card skipped", qPrintable(fi.fileName()), qPrintable(c.uid),
                         qPrintable(QFileInfo(m_paths.value(c.uid)).fileName()));
                continue;       // duplicate uid in two files: the first (by name) wins
            }
            QString path = fi.absoluteFilePath();
            if (multi) {
                // One card per file: the writer rewrites a whole file, so a shared multi-card file
                // is split on load (the original is kept as <name>.vcf.orig, never deleted).
                path = pathFor(c.uid);
                QSaveFile out(path);
                if (QFile::exists(path) || !out.open(QIODevice::WriteOnly) || out.write(vcard::serialize(c)) < 0 || !out.commit()) {
                    splitOk = false;
                    path = fi.absoluteFilePath();
                }
            }
            m_paths.insert(c.uid, path);
            m_all.insert(c.uid, {c, {}, {}});
            if (multi && path == fi.absoluteFilePath())
                m_locked.insert(c.uid);     // could not split: read-only, so the other cards survive
        }
        if (multi && splitOk)
            QFile::rename(fi.absoluteFilePath(), fi.absoluteFilePath() + QStringLiteral(".orig"));
    }
    m_meContact = Contact();
    QFile mf(mePath());
    if (mf.open(QIODevice::ReadOnly)) {
        const QList<Contact> cards = vcard::parse(mf.readAll());
        if (!cards.isEmpty()) {
            m_meContact = cards.first();
            m_meContact.uid = QStringLiteral("me");
        }
    }
    emit meChanged();
    m_signature = signature();
    if (QDir(m_dir).exists())
        m_watcher.addPath(m_dir);
    else if (QDir(QFileInfo(m_dir).absolutePath()).exists())
        m_watcher.addPath(QFileInfo(m_dir).absolutePath());
    rebuildAll();
}

void ContactStore::scheduleRescan() { m_rescan.start(); }

void ContactStore::rescan()
{
    if (m_dir.isEmpty())
        return;
    const QString sig = signature();
    if (QDir(m_dir).exists() && !m_watcher.directories().contains(m_dir))
        m_watcher.addPath(m_dir);
    if (sig == m_signature)
        return;     // our own write
    reload();
    emit changedExternally();
}

// ------------------------------------------------------------------------------------------------ editing

QVariantMap ContactStore::me() const
{
    QVariantMap m = vcard::toMap(m_meContact);
    m.insert(QStringLiteral("uid"), QStringLiteral("me"));
    return m;
}

QVariantMap ContactStore::contact(const QString &uid) const
{
    if (uid == QLatin1String("me"))
        return me();
    const auto it = m_all.constFind(uid);
    return it == m_all.constEnd() ? QVariantMap() : vcard::toMap(it->c);
}

QVariantMap ContactStore::blank() const
{
    return vcard::toMap(Contact());
}

bool ContactStore::writeContact(const Contact &c)
{
    if (m_dir.isEmpty())
        return true;        // memory only
    if (!QDir().mkpath(m_dir))
        return false;
    if (m_locked.contains(c.uid))
        return false;
    const QString path = m_paths.value(c.uid, pathFor(c.uid));
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(vcard::serialize(c));
    if (!f.commit())
        return false;
    m_paths.insert(c.uid, path);
    return true;
}

QString ContactStore::save(const QVariantMap &map)
{
    Contact c = vcard::fromMap(map);
    if (c.isEmpty())
        return {};
    if (c.uid.isEmpty() || c.uid == QLatin1String("me"))
        c.uid = QUuid::createUuid().toString(QUuid::WithoutBraces);
    if (!m_mock)
        c.rev = nowRev();
    c.fn = c.displayName();
    if (!writeContact(c))
        return {};
    m_all.insert(c.uid, {c, {}, {}});
    if (!m_dir.isEmpty())
        m_signature = signature();
    rebuildAll(c.uid);
    return c.uid;
}

bool ContactStore::remove(const QString &uid)
{
    if (!m_all.contains(uid))
        return false;
    if (m_locked.contains(uid))
        return false;
    if (!m_dir.isEmpty()) {
        const QString path = m_paths.value(uid, pathFor(uid));
        if (QFile::exists(path) && !QFile::remove(path))
            return false;
    }
    m_all.remove(uid);
    m_paths.remove(uid);
    if (!m_dir.isEmpty())
        m_signature = signature();
    rebuildAll();
    return true;
}

void ContactStore::saveMe(const QVariantMap &map)
{
    Contact c = vcard::fromMap(map);
    c.uid = QStringLiteral("me");
    c.fn = c.displayName();
    if (!m_mock)
        c.rev = nowRev();
    if (c.isEmpty()) {
        m_meContact = Contact();
        if (!m_dir.isEmpty())
            QFile::remove(mePath());
    } else {
        m_meContact = c;
        if (!m_dir.isEmpty()) {
            QDir().mkpath(QFileInfo(mePath()).absolutePath());
            QSaveFile f(mePath());
            if (f.open(QIODevice::WriteOnly)) {
                Contact w = c;
                w.uid = QStringLiteral("me");
                f.write(vcard::serialize(w));
                f.commit();
            }
        }
    }
    emit meChanged();
}

// ------------------------------------------------------------------------------------------------ import / export

QString ContactStore::exportDirectory() const
{
    if (m_mock) {
        if (!m_mockTmp)
            m_mockTmp = std::make_unique<QTemporaryDir>(QDir::tempPath() + QStringLiteral("/tessera-contacts-mock-XXXXXX"));
        return m_mockTmp->path();
    }
    QString d = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    if (d.isEmpty())
        d = QDir::homePath();
    return d;
}

QVariantList ContactStore::importCandidates() const
{
    QStringList dirs;
    if (m_mock) {
        // A sample file so the flow can be exercised without touching the home directory.
        const QString d = exportDirectory();
        QDir().mkpath(d);
        QFile f(d + QStringLiteral("/Sample contacts.vcf"));
        if (!f.exists() && f.open(QIODevice::WriteOnly)) {
            Contact a, b;
            a.given = QStringLiteral("Imogen"); a.family = QStringLiteral("Frost");
            a.phones.append({QStringLiteral("mobile"), QStringLiteral("+1 555 0171")});
            b.given = QStringLiteral("Jules"); b.family = QStringLiteral("Marlowe");
            b.emails.append({QStringLiteral("work"), QStringLiteral("jules@marlowe.example")});
            f.write(vcard::serialize({a, b}));
        }
        dirs << d;
    } else {
        for (auto loc : {QStandardPaths::DownloadLocation, QStandardPaths::DocumentsLocation, QStandardPaths::HomeLocation}) {
            const QString d = QStandardPaths::writableLocation(loc);
            if (!d.isEmpty() && !dirs.contains(d))
                dirs << d;
        }
    }
    QVariantList out;
    for (const QString &d : std::as_const(dirs)) {
        const QFileInfoList files = QDir(d).entryInfoList({QStringLiteral("*.vcf"), QStringLiteral("*.VCF")}, QDir::Files, QDir::Name | QDir::IgnoreCase);
        for (const QFileInfo &fi : files) {
            if (out.size() >= 40)
                return out;
            out << QVariantMap{{QStringLiteral("path"), fi.absoluteFilePath()}, {QStringLiteral("name"), fi.fileName()},
                               {QStringLiteral("folder"), QDir(d).dirName()}};
        }
    }
    return out;
}

int ContactStore::importFile(const QString &pathIn)
{
    QString path = pathIn;
    if (path.startsWith(QLatin1String("file:")))
        path = QUrl(path).toLocalFile();
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QList<Contact> cards = vcard::parse(f.readAll());
    int n = 0;
    for (Contact c : cards) {
        if (c.isEmpty())
            continue;
        // The same uid replaces the contact it came from (re-importing an export is idempotent).
        QVariantMap m = vcard::toMap(c);
        if (c.uid.isEmpty())
            m.remove(QStringLiteral("uid"));
        if (!save(m).isEmpty())
            ++n;
    }
    return n;
}

QString ContactStore::writeExport(const QString &name, const QByteArray &data)
{
    const QString dir = exportDirectory();
    if (!QDir().mkpath(dir))
        return {};
    const QString path = dir + QLatin1Char('/') + name;
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return {};
    f.write(data);
    return f.commit() ? path : QString();
}

QString ContactStore::exportAll()
{
    QList<Contact> all;
    for (const QString &uid : std::as_const(m_order))
        all << m_all[uid].c;
    return writeExport(QStringLiteral("Contacts.vcf"), vcard::serialize(all));
}

QString ContactStore::exportContact(const QString &uid)
{
    const Contact c = uid == QLatin1String("me") ? m_meContact : m_all.value(uid).c;
    if (c.isEmpty())
        return {};
    Contact w = c;
    if (w.uid == QLatin1String("me"))
        w.uid = QUuid::createUuid().toString(QUuid::WithoutBraces);
    return writeExport(safeFileName(c.displayName()) + QStringLiteral(".vcf"), vcard::serialize(w));
}

// ------------------------------------------------------------------------------------------------ side effects

bool ContactStore::openUri(const QString &uri)
{
    m_lastOpened = uri;
    emit lastOpenedChanged();
    // Mock mode records the request; TESSERA_CONTACTS_NOHANDLER=1 simulates a device without handlers.
    const bool ok = m_mock ? !qEnvironmentVariableIsSet("TESSERA_CONTACTS_NOHANDLER") : QDesktopServices::openUrl(QUrl(uri));
    if (!ok)
        emit openFailed(uri);
    return ok;
}

void ContactStore::copyText(const QString &text)
{
    m_lastOpened = QStringLiteral("copy:") + text;
    emit lastOpenedChanged();
    if (!m_mock && QGuiApplication::clipboard())
        QGuiApplication::clipboard()->setText(text);
}

QString ContactStore::formatBirthday(const QString &b) const
{
    const bool noYear = b.startsWith(QLatin1String("--"));
    const QStringList p = b.split(QLatin1Char('-'), Qt::SkipEmptyParts);
    if (p.size() < 2)
        return {};
    const int month = p.at(p.size() - 2).toInt();
    const int day = p.last().toInt();
    if (month < 1 || month > 12)
        return {};
    const QString md = QString::number(day) + QLatin1Char(' ') + QLocale::c().monthName(month, QLocale::LongFormat);
    return noYear ? md : md + QLatin1Char(' ') + p.first();
}

QVariantMap ContactStore::parseContactUri(const QString &uri) const
{
    QVariantMap r { { QStringLiteral("action"), QString() }, { QStringLiteral("uid"), QString() },
                    { QStringLiteral("tel"), QString() }, { QStringLiteral("name"), QString() } };
    static const QString scheme = QStringLiteral("x-tessera-contact:");
    if (!uri.startsWith(scheme, Qt::CaseInsensitive))
        return r;
    QString rest = uri.mid(scheme.size());
    while (rest.startsWith(QLatin1Char('/')))
        rest.remove(0, 1);
    const int q = rest.indexOf(QLatin1Char('?'));
    const QString path = QUrl::fromPercentEncoding((q < 0 ? rest : rest.left(q)).toUtf8());
    const QUrlQuery query(q < 0 ? QString() : rest.mid(q + 1));
    const auto value = [&](const QString &k) {
        return query.queryItemValue(k, QUrl::FullyDecoded).replace(QLatin1Char('+'), QLatin1Char(' ')).trimmed();
    };
    // A '+' in a number survives only percent-encoded (%2B); a leading space is a decoded '+'.
    const auto number = [&](const QString &k) {
        const QString raw = query.queryItemValue(k, QUrl::FullyDecoded);
        return raw.startsWith(QLatin1Char(' ')) ? QLatin1Char('+') + raw.trimmed() : raw.trimmed();
    };
    if (path == QLatin1String("new")) {
        r[QStringLiteral("action")] = QStringLiteral("new");
        r[QStringLiteral("tel")] = number(QStringLiteral("tel"));
        r[QStringLiteral("name")] = value(QStringLiteral("name"));
    } else if (path == QLatin1String("add")) {
        r[QStringLiteral("action")] = QStringLiteral("add");
        r[QStringLiteral("tel")] = number(QStringLiteral("tel"));
    } else if (!path.isEmpty()) {
        r[QStringLiteral("uid")] = path;
        r[QStringLiteral("action")] = value(QStringLiteral("edit")) == QLatin1String("1") ? QStringLiteral("edit") : QStringLiteral("show");
    }
    return r;
}

QString ContactStore::launchArgument() const
{
    QStringList args = QCoreApplication::arguments().mid(1);
    const QString extra = qEnvironmentVariable("TESSERA_APP_ARGS");
    if (!extra.isEmpty())
        args += QProcess::splitCommand(extra);
    for (const QString &a : std::as_const(args))
        if (a.startsWith(QLatin1String("x-tessera-contact:"), Qt::CaseInsensitive))
            return a;
    return QString();
}
