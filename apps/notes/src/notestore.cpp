#include "notestore.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

namespace {

const QString kDefaultFolder = QStringLiteral("notes");

bool validId(const QString &id)
{
    static const QRegularExpression re(QStringLiteral("^[A-Za-z0-9_-]{1,64}$"));
    return re.match(id).hasMatch();
}

QLocale loc()
{
    return QLocale::c();
}

} // namespace

NoteStore::NoteStore(QObject *parent) : QAbstractListModel(parent)
{
    init();
}

NoteStore::NoteStore(const QString &root, QObject *parent) : QAbstractListModel(parent)
{
    m_root = root;
    load();
    rebuild();
}

void NoteStore::init()
{
    // TESSERA_APP_SHOT is set only by apps/tools/app-shot.sh; like TESSERA_MOCK=1 it selects
    // a throwaway seeded store, so edits do not persist in that mode.
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    if (m_mock) {
        m_fixedNow = QDateTime(QDate(2026, 6, 15), QTime(12, 0)).toMSecsSinceEpoch();
        m_tmp = std::make_unique<QTemporaryDir>();
        m_root = m_tmp->path();
        seedMock();
    } else {
        m_root = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera/notes");
    }
    load();
    rebuild();
}

qint64 NoteStore::now() const
{
    return m_fixedNow ? m_fixedNow : QDateTime::currentMSecsSinceEpoch();
}

QString NoteStore::newId() const
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces).remove(QLatin1Char('-')).left(12);
}

// ------------------------------------------------------------------ model

int NoteStore::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_view.size());
}

QHash<int, QByteArray> NoteStore::roleNames() const
{
    return { { IdRole, "noteId" },         { TitleRole, "title" },       { SnippetRole, "snippet" },
             { PreviewRole, "preview" },   { DateTextRole, "dateText" }, { PinnedRole, "pinned" },
             { SectionRole, "section" },   { FolderIdRole, "folderId" }, { FolderNameRole, "folderName" },
             { ModifiedRole, "modified" } };
}

QVariant NoteStore::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_view.size())
        return {};
    const int at = m_index.value(m_view.at(index.row()), -1);
    if (at < 0)
        return {};
    const Note &n = m_notes.at(at);
    switch (role) {
    case IdRole: return n.id;
    case TitleRole: return n.title;
    case SnippetRole: return n.snippet;
    case PreviewRole: return n.preview;
    case DateTextRole: return dateText(n.deleted ? n.deleted : n.modified);
    case PinnedRole: return n.pinned;
    case SectionRole: return sectionFor(n);
    case FolderIdRole: return n.folder;
    case FolderNameRole:
        for (const Folder &f : m_folders)
            if (f.id == n.folder)
                return f.name;
        return QString();
    case ModifiedRole: return n.modified;
    }
    return {};
}

QString NoteStore::dateText(qint64 ms) const
{
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(ms);
    const qint64 days = dt.date().daysTo(QDateTime::fromMSecsSinceEpoch(now()).date());
    if (days <= 0)
        return loc().toString(dt.time(), QStringLiteral("HH:mm"));
    if (days == 1)
        return QStringLiteral("Yesterday");
    if (days < 7)
        return loc().toString(dt.date(), QStringLiteral("dddd"));
    return loc().toString(dt.date(), QStringLiteral("d MMM yyyy"));
}

QString NoteStore::sectionFor(const Note &n) const
{
    if (n.deleted)
        return QString();
    if (n.pinned)
        return QStringLiteral("Pinned");
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(n.modified);
    const qint64 days = dt.date().daysTo(QDateTime::fromMSecsSinceEpoch(now()).date());
    if (days <= 0)
        return QStringLiteral("Today");
    if (days == 1)
        return QStringLiteral("Yesterday");
    if (days <= 7)
        return QStringLiteral("Previous 7 Days");
    if (days <= 30)
        return QStringLiteral("Previous 30 Days");
    return loc().toString(dt.date(), QStringLiteral("MMMM yyyy"));
}

void NoteStore::rebuild()
{
    const QStringList tokens = m_search.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
    QList<int> view;
    for (int i = 0; i < m_notes.size(); ++i) {
        const Note &n = m_notes.at(i);
        if (m_filter == QLatin1String("trash")) {
            if (!n.deleted)
                continue;
        } else {
            if (n.deleted)
                continue;
            if (m_filter != QLatin1String("all") && n.folder != m_filter)
                continue;
        }
        bool ok = true;
        for (const QString &t : tokens)
            if (!n.body.contains(t, Qt::CaseInsensitive))
                ok = false;
        if (ok)
            view << i;
    }
    std::stable_sort(view.begin(), view.end(), [this](int a, int b) {
        const Note &x = m_notes.at(a);
        const Note &y = m_notes.at(b);
        if (x.deleted || y.deleted)
            return x.deleted > y.deleted;
        if (x.pinned != y.pinned)
            return x.pinned;
        return x.modified > y.modified;
    });
    QStringList next;
    next.reserve(view.size());
    for (int i : view)
        next << m_notes.at(i).id;

    // Apply the difference as row removals / moves / insertions instead of a model reset:
    // a reset makes the ListView throw away its header (the search field would lose focus
    // on every keystroke) and its scroll position.
    const int before = int(m_view.size());
    m_index.clear();
    for (int i = 0; i < m_notes.size(); ++i)
        m_index.insert(m_notes.at(i).id, i);
    const QSet<QString> keep(next.begin(), next.end());
    for (int i = int(m_view.size()) - 1; i >= 0; --i) {
        if (keep.contains(m_view.at(i)))
            continue;
        beginRemoveRows({}, i, i);
        m_view.removeAt(i);
        endRemoveRows();
    }
    for (int i = 0; i < next.size(); ++i) {
        if (i < m_view.size() && m_view.at(i) == next.at(i))
            continue;
        const int j = i < m_view.size() ? int(m_view.indexOf(next.at(i), i)) : -1;
        if (j > i) {
            beginMoveRows({}, j, j, {}, i);
            m_view.move(j, i);
            endMoveRows();
        } else {
            beginInsertRows({}, i, i);
            m_view.insert(i, next.at(i));
            endInsertRows();
        }
    }
    if (!m_view.isEmpty())
        emit dataChanged(index(0), index(int(m_view.size()) - 1));
    if (before != m_view.size())
        emit countChanged();
    emit foldersChanged();
}

// ------------------------------------------------------------------ filter

void NoteStore::setFolder(const QString &id)
{
    const QString f = id.isEmpty() ? QStringLiteral("all") : id;
    if (f == m_filter)
        return;
    m_filter = f;
    emit folderChanged();
    rebuild();
}

QString NoteStore::folderName() const
{
    if (m_filter == QLatin1String("all"))
        return QStringLiteral("All Notes");
    if (m_filter == QLatin1String("trash"))
        return QStringLiteral("Recently Deleted");
    for (const Folder &f : m_folders)
        if (f.id == m_filter)
            return f.name;
    return QStringLiteral("Notes");
}

void NoteStore::setSearchText(const QString &text)
{
    if (text == m_search)
        return;
    m_search = text;
    emit searchTextChanged();
    rebuild();
}

QVariantList NoteStore::folders() const
{
    auto item = [](const QString &id, const QString &name, int count, const QString &kind) {
        return QVariantMap { { QStringLiteral("id"), id },
                             { QStringLiteral("name"), name },
                             { QStringLiteral("count"), count },
                             { QStringLiteral("kind"), kind } };
    };
    QVariantList out;
    out << item(QStringLiteral("all"), QStringLiteral("All Notes"), totalCount(), QStringLiteral("all"));
    for (const Folder &f : m_folders)
        out << item(f.id, f.name, notesIn(f.id), f.id == kDefaultFolder ? QStringLiteral("default") : QStringLiteral("folder"));
    int trashed = 0;
    for (const Note &n : m_notes)
        trashed += n.deleted ? 1 : 0;
    out << item(QStringLiteral("trash"), QStringLiteral("Recently Deleted"), trashed, QStringLiteral("trash"));
    return out;
}

int NoteStore::totalCount() const
{
    int c = 0;
    for (const Note &n : m_notes)
        c += n.deleted ? 0 : 1;
    return c;
}

QString NoteStore::nowLong() const
{
    return loc().toString(QDateTime::fromMSecsSinceEpoch(now()), QStringLiteral("d MMMM yyyy 'at' HH:mm"));
}

int NoteStore::notesIn(const QString &folderId) const
{
    int c = 0;
    for (const Note &n : m_notes)
        c += (!n.deleted && n.folder == folderId) ? 1 : 0;
    return c;
}

// ------------------------------------------------------------------ persistence

void NoteStore::setRootPath(const QString &path)
{
    if (path == m_root)
        return;
    m_root = path;
    emit rootPathChanged();
    load();
    rebuild();
}

void NoteStore::reload()
{
    load();
    rebuild();
}

void NoteStore::derive(Note &n) const
{
    n.title = m_ops.title(n.body);
    n.snippet = m_ops.snippet(n.body);
    QStringList lines;
    bool seenTitle = false;
    for (const QString &l : n.body.split(QLatin1Char('\n'))) {
        const QString s = m_ops.stripMarkers(l);
        if (s.isEmpty())
            continue;
        if (!seenTitle) {
            seenTitle = true;
            continue;
        }
        lines << s;
        if (lines.size() >= 6)
            break;
    }
    n.preview = lines.join(QLatin1Char('\n')).left(220);
}

void NoteStore::load()
{
    m_notes.clear();
    m_folders.clear();
    QDir().mkpath(m_root);
    const QDir dir(m_root);

    QJsonObject idx;
    {
        QFile f(dir.filePath(QStringLiteral("index.json")));
        if (f.open(QIODevice::ReadOnly)) {
            QJsonParseError err;
            const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &err);
            if (err.error == QJsonParseError::NoError && doc.isObject())
                idx = doc.object();
        }
    }
    for (const QJsonValue &v : idx.value(QStringLiteral("folders")).toArray()) {
        const QJsonObject o = v.toObject();
        const QString id = o.value(QStringLiteral("id")).toString();
        const QString name = o.value(QStringLiteral("name")).toString();
        if (validId(id) && !name.isEmpty() && !folderExists(id))
            m_folders << Folder { id, name };
    }
    if (!folderExists(kDefaultFolder))
        m_folders.prepend(Folder { kDefaultFolder, QStringLiteral("Notes") });

    QSet<QString> seen;
    auto readBody = [&](const QString &id, QString *out) {
        QFile f(dir.filePath(id + QStringLiteral(".md")));
        if (!f.open(QIODevice::ReadOnly))
            return false;
        *out = QString::fromUtf8(f.readAll());
        return true;
    };
    for (const QJsonValue &v : idx.value(QStringLiteral("notes")).toArray()) {
        const QJsonObject o = v.toObject();
        Note n;
        n.id = o.value(QStringLiteral("id")).toString();
        if (!validId(n.id) || seen.contains(n.id) || !readBody(n.id, &n.body))
            continue;
        seen << n.id;
        n.folder = o.value(QStringLiteral("folder")).toString();
        if (!folderExists(n.folder))
            n.folder = kDefaultFolder;
        n.pinned = o.value(QStringLiteral("pinned")).toBool();
        n.created = qint64(o.value(QStringLiteral("created")).toDouble());
        n.modified = qint64(o.value(QStringLiteral("modified")).toDouble());
        n.deleted = qint64(o.value(QStringLiteral("deleted")).toDouble());
        if (!n.modified)
            n.modified = QFileInfo(dir.filePath(n.id + QStringLiteral(".md"))).lastModified().toMSecsSinceEpoch();
        if (!n.created)
            n.created = n.modified;
        derive(n);
        m_notes << n;
    }
    // Markdown files nobody indexed (copied in by hand, or the index was lost).
    bool adopted = false;
    for (const QFileInfo &fi : dir.entryInfoList({ QStringLiteral("*.md") }, QDir::Files)) {
        const QString id = fi.completeBaseName();
        if (seen.contains(id) || !validId(id))
            continue;
        Note n;
        n.id = id;
        if (!readBody(id, &n.body))
            continue;
        n.folder = kDefaultFolder;
        n.created = fi.birthTime().isValid() ? fi.birthTime().toMSecsSinceEpoch() : fi.lastModified().toMSecsSinceEpoch();
        n.modified = fi.lastModified().toMSecsSinceEpoch();
        derive(n);
        m_notes << n;
        adopted = true;
    }
    if (adopted || !QFileInfo::exists(dir.filePath(QStringLiteral("index.json"))))
        writeIndex();
}

bool NoteStore::writeIndex() const
{
    QJsonArray folders;
    for (const Folder &f : m_folders)
        folders.append(QJsonObject { { QStringLiteral("id"), f.id }, { QStringLiteral("name"), f.name } });
    QJsonArray notes;
    for (const Note &n : m_notes)
        notes.append(QJsonObject { { QStringLiteral("id"), n.id },
                                   { QStringLiteral("folder"), n.folder },
                                   { QStringLiteral("pinned"), n.pinned },
                                   { QStringLiteral("created"), double(n.created) },
                                   { QStringLiteral("modified"), double(n.modified) },
                                   { QStringLiteral("deleted"), double(n.deleted) } });
    const QJsonObject root { { QStringLiteral("version"), 1 }, { QStringLiteral("folders"), folders }, { QStringLiteral("notes"), notes } };
    QDir().mkpath(m_root);
    QSaveFile f(QDir(m_root).filePath(QStringLiteral("index.json")));
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    return f.commit();
}

bool NoteStore::writeBody(const Note &n) const
{
    QDir().mkpath(m_root);
    QSaveFile f(QDir(m_root).filePath(n.id + QStringLiteral(".md")));
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(n.body.toUtf8());
    return f.commit();
}

bool NoteStore::folderExists(const QString &id) const
{
    for (const Folder &f : m_folders)
        if (f.id == id)
            return true;
    return false;
}

int NoteStore::indexOfNote(const QString &id) const
{
    for (int i = 0; i < m_notes.size(); ++i)
        if (m_notes.at(i).id == id)
            return i;
    return -1;
}

// ------------------------------------------------------------------ notes

QString NoteStore::createNote(const QString &folderId, const QString &bodyText)
{
    Note n;
    n.id = newId();
    QString f = folderId;
    if (f.isEmpty() || !folderExists(f))
        f = (folderExists(m_filter) ? m_filter : kDefaultFolder);
    n.folder = f;
    n.body = bodyText;
    n.created = n.modified = now();
    derive(n);
    writeBody(n);
    m_notes << n;
    writeIndex();
    rebuild();
    return n.id;
}

bool NoteStore::contains(const QString &id) const
{
    return indexOfNote(id) >= 0;
}

QString NoteStore::body(const QString &id) const
{
    const int i = indexOfNote(id);
    return i < 0 ? QString() : m_notes.at(i).body;
}

bool NoteStore::setBody(const QString &id, const QString &text)
{
    const int i = indexOfNote(id);
    if (i < 0)
        return false;
    Note &n = m_notes[i];
    if (n.body == text)
        return true;
    n.body = text;
    n.modified = now();
    derive(n);
    const bool ok = writeBody(n) && writeIndex();
    rebuild();
    return ok;
}

QVariantMap NoteStore::info(const QString &id) const
{
    const int i = indexOfNote(id);
    if (i < 0)
        return {};
    const Note &n = m_notes.at(i);
    QString fname;
    for (const Folder &f : m_folders)
        if (f.id == n.folder)
            fname = f.name;
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(n.modified);
    return { { QStringLiteral("id"), n.id },
             { QStringLiteral("title"), n.title },
             { QStringLiteral("pinned"), n.pinned },
             { QStringLiteral("folder"), n.folder },
             { QStringLiteral("folderName"), fname },
             { QStringLiteral("created"), n.created },
             { QStringLiteral("modified"), n.modified },
             { QStringLiteral("deleted"), n.deleted },
             { QStringLiteral("dateLong"), loc().toString(dt, QStringLiteral("d MMMM yyyy 'at' HH:mm")) } };
}

void NoteStore::setPinned(const QString &id, bool pinned)
{
    const int i = indexOfNote(id);
    if (i < 0 || m_notes.at(i).pinned == pinned)
        return;
    m_notes[i].pinned = pinned;
    writeIndex();
    rebuild();
}

void NoteStore::togglePinned(const QString &id)
{
    const int i = indexOfNote(id);
    if (i >= 0)
        setPinned(id, !m_notes.at(i).pinned);
}

void NoteStore::moveToFolder(const QString &id, const QString &folderId)
{
    const int i = indexOfNote(id);
    if (i < 0 || !folderExists(folderId) || m_notes.at(i).folder == folderId)
        return;
    m_notes[i].folder = folderId;
    writeIndex();
    rebuild();
}

void NoteStore::trash(const QString &id)
{
    const int i = indexOfNote(id);
    if (i < 0 || m_notes.at(i).deleted)
        return;
    m_notes[i].deleted = now();
    m_notes[i].pinned = false;
    writeIndex();
    rebuild();
}

void NoteStore::restore(const QString &id)
{
    const int i = indexOfNote(id);
    if (i < 0 || !m_notes.at(i).deleted)
        return;
    m_notes[i].deleted = 0;
    writeIndex();
    rebuild();
}

void NoteStore::remove(const QString &id)
{
    const int i = indexOfNote(id);
    if (i < 0)
        return;
    QFile::remove(QDir(m_root).filePath(id + QStringLiteral(".md")));
    m_notes.removeAt(i);
    writeIndex();
    rebuild();
}

bool NoteStore::removeIfEmpty(const QString &id)
{
    const int i = indexOfNote(id);
    if (i < 0 || !m_notes.at(i).body.trimmed().isEmpty())
        return false;
    remove(id);
    return true;
}

void NoteStore::emptyTrash()
{
    QStringList ids;
    for (const Note &n : m_notes)
        if (n.deleted)
            ids << n.id;
    for (const QString &id : ids) {
        QFile::remove(QDir(m_root).filePath(id + QStringLiteral(".md")));
        m_notes.removeAt(indexOfNote(id));
    }
    writeIndex();
    rebuild();
}

// ------------------------------------------------------------------ folders

QString NoteStore::createFolder(const QString &nameIn)
{
    const QString name = nameIn.simplified();
    if (name.isEmpty())
        return {};
    const QString id = QStringLiteral("f") + newId();
    m_folders << Folder { id, name };
    writeIndex();
    emit foldersChanged();
    return id;
}

void NoteStore::renameFolder(const QString &id, const QString &nameIn)
{
    const QString name = nameIn.simplified();
    if (name.isEmpty() || id == kDefaultFolder)
        return;
    for (Folder &f : m_folders) {
        if (f.id == id && f.name != name) {
            f.name = name;
            writeIndex();
            if (m_filter == id)
                emit folderChanged();
            rebuild();
            return;
        }
    }
}

void NoteStore::deleteFolder(const QString &id)
{
    if (id == kDefaultFolder || !folderExists(id))
        return;
    for (Note &n : m_notes) {
        if (n.folder == id) {
            n.folder = kDefaultFolder;
            if (!n.deleted) {
                n.deleted = now();
                n.pinned = false;
            }
        }
    }
    for (int i = 0; i < m_folders.size(); ++i) {
        if (m_folders.at(i).id == id) {
            m_folders.removeAt(i);
            break;
        }
    }
    if (m_filter == id) {
        m_filter = QStringLiteral("all");
        emit folderChanged();
    }
    writeIndex();
    rebuild();
}

// ------------------------------------------------------------------ mock

void NoteStore::resetMock()
{
    if (!m_mock)
        return;
    const QDir dir(m_root);
    for (const QString &f : dir.entryList(QDir::Files))
        QFile::remove(dir.filePath(f));
    seedMock();
    load();
    m_filter = QStringLiteral("all");
    m_search.clear();
    emit folderChanged();
    emit searchTextChanged();
    rebuild();
}

void NoteStore::seedMock()
{
    struct Seed {
        const char *id;
        const char *folder;
        bool pinned;
        qint64 minutesAgo;
        qint64 deletedMinutesAgo;
        const char *body;
    };
    const Seed seeds[] = {
        { "packing", "home", true, 35, 0,
          "Weekend trip packing\n- [x] Passport and tickets\n- [x] Phone charger\n- [ ] Rain jacket\n- [ ] Walking shoes\n- [ ] Book for the train\n" },
        { "sourdough", "home", true, 60 * 26, 0,
          "Sourdough notes\nFeed the starter twice a day until it **doubles** in four hours.\n\n# Schedule\n- 08:00 feed\n- 14:00 stretch and fold\n- 20:00 shape and chill\n\nBake at 240 degrees with steam for 20 minutes, then _lower the heat_.\n" },
        { "planning", "work", false, 90, 0,
          "Planning sync\n# Decisions\n- Ship the beta on the 24th\n- Freeze the strings on Friday\n\n# Follow-ups\n- [ ] Draft the release notes\n- [ ] Book the review room\n- [ ] Ask design for the final icons\n" },
        { "groceries", "notes", false, 60 * 5, 0,
          "Groceries\n- [ ] Oat milk\n- [ ] Lemons\n- [ ] Rye bread\n- [x] Coffee beans\n- [ ] Olive oil\n" },
        { "books", "reading", false, 60 * 24 * 3, 0,
          "Reading list\nThings people keep recommending:\n- The Overstory\n- A Pattern Language\n- Piranesi\n- Braiding Sweetgrass\n" },
        { "garden", "home", false, 60 * 24 * 12, 0,
          "Garden ideas\nMove the raspberries to the sunny fence and put **tomatoes** where the shade is lightest. Sketch the raised bed before buying timber.\n" },
        { "talk", "work", false, 60 * 24 * 40, 0,
          "Talk outline: small tools\nOpen with the story of the broken stapler.\n# Three points\n- Tools should disappear\n- Defaults are a promise\n- Ship the boring part first\n" },
        { "poem", "reading", false, 60 * 24 * 75, 0,
          "Lines for later\nThe kettle sings before the light comes in,\nand the whole house leans toward morning.\n" },
        { "old", "notes", false, 60 * 24 * 9, 60 * 3,
          "Old parking code\n4417 for the north garage, valid until the end of the month.\n" },
    };
    QDir().mkpath(m_root);
    const qint64 nowMs = now();
    QJsonArray notes;
    // TESSERA_MOCK_SCALE=N (performance runs): the seeds N times over, each copy a day older.
    const int scale = std::max(1, qEnvironmentVariableIntValue("TESSERA_MOCK_SCALE"));
    for (int k = 1; k <= scale; ++k)
    for (const Seed &s : seeds) {
        const QString id = k == 1 ? QString::fromLatin1(s.id) : QStringLiteral("%1-%2").arg(QLatin1String(s.id)).arg(k);
        const qint64 mod = nowMs - (s.minutesAgo + qint64(k - 1) * 60 * 24) * 60 * 1000;
        QSaveFile f(QDir(m_root).filePath(id + QStringLiteral(".md")));
        if (f.open(QIODevice::WriteOnly)) {
            f.write(QByteArray(s.body));
            f.commit();
        }
        notes.append(QJsonObject { { QStringLiteral("id"), id },
                                   { QStringLiteral("folder"), QString::fromLatin1(s.folder) },
                                   { QStringLiteral("pinned"), s.pinned && k == 1 },
                                   { QStringLiteral("created"), double(mod - 3600 * 1000) },
                                   { QStringLiteral("modified"), double(mod) },
                                   { QStringLiteral("deleted"), s.deletedMinutesAgo ? double(nowMs - s.deletedMinutesAgo * 60 * 1000) : 0.0 } });
    }
    const QJsonArray folders {
        QJsonObject { { QStringLiteral("id"), QStringLiteral("notes") }, { QStringLiteral("name"), QStringLiteral("Notes") } },
        QJsonObject { { QStringLiteral("id"), QStringLiteral("home") }, { QStringLiteral("name"), QStringLiteral("Home") } },
        QJsonObject { { QStringLiteral("id"), QStringLiteral("work") }, { QStringLiteral("name"), QStringLiteral("Work") } },
        QJsonObject { { QStringLiteral("id"), QStringLiteral("reading") }, { QStringLiteral("name"), QStringLiteral("Reading") } },
    };
    QSaveFile f(QDir(m_root).filePath(QStringLiteral("index.json")));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject { { QStringLiteral("version"), 1 }, { QStringLiteral("folders"), folders }, { QStringLiteral("notes"), notes } }).toJson());
        f.commit();
    }
}

QString NoteStore::viewMode() const
{
    QFile f(QDir(m_root).filePath(QStringLiteral("view-mode")));
    if (!f.open(QIODevice::ReadOnly))
        return QStringLiteral("list");
    return QString::fromUtf8(f.readAll()).trimmed() == QLatin1String("grid") ? QStringLiteral("grid") : QStringLiteral("list");
}

void NoteStore::setViewMode(const QString &mode)
{
    QDir().mkpath(m_root);
    QSaveFile f(QDir(m_root).filePath(QStringLiteral("view-mode")));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(mode == QLatin1String("grid") ? "grid" : "list");
        f.commit();
    }
}
