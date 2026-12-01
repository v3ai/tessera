#include "desktopapps.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QLocale>
#include <QMimeDatabase>
#include <QProcess>
#include <QSet>
#include <QStandardPaths>
#include <QTextStream>
#include <QUrl>
#include <algorithm>

namespace {

QStringList envDirs(const char *var, const QStringList &fallback)
{
    QStringList out;
    const QString v = qEnvironmentVariable(var);
    for (const QString &d : v.split(QLatin1Char(':'), Qt::SkipEmptyParts))
        out << d;
    return out.isEmpty() ? fallback : out;
}

// Desktop Entry string value escapes: \s \n \t \r \\ (and \; inside lists, handled by splitList).
QString unescape(const QString &v)
{
    QString out;
    out.reserve(v.size());
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size()) {
            const QChar n = v.at(++i);
            if (n == QLatin1Char('s')) out += QLatin1Char(' ');
            else if (n == QLatin1Char('n')) out += QLatin1Char('\n');
            else if (n == QLatin1Char('t')) out += QLatin1Char('\t');
            else if (n == QLatin1Char('r')) out += QLatin1Char('\r');
            else if (n == QLatin1Char('\\')) out += QLatin1Char('\\');
            else { out += QLatin1Char('\\'); out += n; }
        } else {
            out += c;
        }
    }
    return out;
}

QStringList splitList(const QString &v)
{
    QStringList out;
    QString cur;
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size() && v.at(i + 1) == QLatin1Char(';')) {
            cur += QLatin1Char(';');
            ++i;
        } else if (c == QLatin1Char(';')) {
            if (!cur.trimmed().isEmpty())
                out << cur.trimmed();
            cur.clear();
        } else {
            cur += c;
        }
    }
    if (!cur.trimmed().isEmpty())
        out << cur.trimmed();
    return out;
}

// Splits an Exec value into arguments: whitespace separated, "double quoted" arguments with
// \" \` \$ \\ escapes. Returns false on an unterminated quote.
bool splitExec(const QString &exec, QStringList *args)
{
    QString cur;
    bool inQuote = false, have = false;
    for (int i = 0; i < exec.size(); ++i) {
        const QChar c = exec.at(i);
        if (inQuote) {
            if (c == QLatin1Char('\\') && i + 1 < exec.size()) {
                cur += exec.at(++i);
            } else if (c == QLatin1Char('"')) {
                inQuote = false;
            } else {
                cur += c;
            }
        } else if (c == QLatin1Char('"')) {
            inQuote = true;
            have = true;
        } else if (c.isSpace()) {
            if (have || !cur.isEmpty())
                *args << cur;
            cur.clear();
            have = false;
        } else {
            cur += c;
        }
    }
    if (inQuote)
        return false;
    if (have || !cur.isEmpty())
        *args << cur;
    return true;
}

struct MimeApps {
    QHash<QString, QStringList> defaults, added, removed;   // mime -> desktop ids (with .desktop)
};

void readMimeApps(const QString &file, MimeApps *m)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    QTextStream in(&f);
    QHash<QString, QStringList> *section = nullptr;
    // Earlier files win: only fill what an earlier file did not set.
    QSet<QString> seenHere;
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        if (line.startsWith(QLatin1Char('['))) {
            if (line == QLatin1String("[Default Applications]")) section = &m->defaults;
            else if (line == QLatin1String("[Added Associations]")) section = &m->added;
            else if (line == QLatin1String("[Removed Associations]")) section = &m->removed;
            else section = nullptr;
            continue;
        }
        const int eq = line.indexOf(QLatin1Char('='));
        if (!section || eq <= 0)
            continue;
        const QString mime = line.left(eq).trimmed();
        const QStringList ids = splitList(line.mid(eq + 1));
        QStringList &list = (*section)[mime];
        for (const QString &id : ids)
            if (!list.contains(id))
                list << id;
    }
}

bool executableExists(const QString &prog)
{
    if (prog.isEmpty())
        return false;
    if (QFileInfo(prog).isAbsolute())
        return QFileInfo(prog).isExecutable();
    return !QStandardPaths::findExecutable(prog).isEmpty();
}

} // namespace

DesktopApps::DesktopApps(QObject *parent) : QObject(parent)
{
    const QString home = QDir::homePath();
    const QString dataHome = qEnvironmentVariable("XDG_DATA_HOME", home + QStringLiteral("/.local/share"));
    const QString configHome = qEnvironmentVariable("XDG_CONFIG_HOME", home + QStringLiteral("/.config"));
    m_dataDirs = QStringList{dataHome} + envDirs("XDG_DATA_DIRS", {QStringLiteral("/usr/local/share"), QStringLiteral("/usr/share")});
    m_configDirs = QStringList{configHome} + envDirs("XDG_CONFIG_DIRS", {QStringLiteral("/etc/xdg")});
    if (qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT"))
        writeMockApps();
}

void DesktopApps::writeMockApps()
{
    m_mockDir = std::make_unique<QTemporaryDir>();
    if (!m_mockDir->isValid())
        return;
    const QString root = m_mockDir->path();
    const QString apps = root + QStringLiteral("/share/applications");
    QDir().mkpath(apps);
    struct A { const char *id, *name, *icon, *exec, *mime; };
    // Generic, made-up apps: deterministic lists for tests and screenshots.
    static const A mock[] = {
        {"org.example.DocumentViewer", "Document Viewer", "document-viewer", "document-viewer %U", "application/pdf;"},
        {"org.example.TextEditor", "Text Editor", "text-editor", "text-editor %F", "text/plain;text/markdown;text/csv;"},
        {"org.example.ImageViewer", "Image Viewer", "image-viewer", "image-viewer %f", "image/png;image/jpeg;"},
        {"org.example.MediaPlayer", "Media Player", "media-player", "media-player --play %U", "audio/mpeg;audio/ogg;video/mp4;"},
        {"org.example.ArchiveManager", "Archive Manager", "archive-manager", "archive-manager %f", "application/zip;application/x-compressed-tar;"},
        {"org.example.Printer", "Print", "printer", "print-file %f", "application/pdf;image/png;"},
    };
    for (const A &a : mock) {
        QFile f(apps + QLatin1Char('/') + QLatin1String(a.id) + QStringLiteral(".desktop"));
        if (!f.open(QIODevice::WriteOnly | QIODevice::Text))
            continue;
        QTextStream out(&f);
        out << "[Desktop Entry]\nType=Application\nName=" << a.name << "\nIcon=" << a.icon << "\nExec=" << a.exec
            << "\nMimeType=" << a.mime << "\n";
    }
    QFile list(apps + QStringLiteral("/mimeapps.list"));
    if (list.open(QIODevice::WriteOnly | QIODevice::Text))
        list.write("[Default Applications]\napplication/pdf=org.example.DocumentViewer.desktop\n");
    m_dataDirs = {root + QStringLiteral("/share")};
    m_configDirs = {root + QStringLiteral("/config")};
    m_dryRun = true;
}

DesktopApps::Entry DesktopApps::parseDesktopFile(const QString &file, const QString &id)
{
    Entry e;
    e.id = id;
    e.file = file;
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return e;
    const QString lang = QLocale().name();                  // "de_DE"
    const QString shortLang = lang.section(QLatin1Char('_'), 0, 0);
    QString name, nameLang, nameShort;
    QTextStream in(&f);
    bool inEntry = false;
    QString type;
    while (!in.atEnd()) {
        const QString line = in.readLine();
        const QString t = line.trimmed();
        if (t.isEmpty() || t.startsWith(QLatin1Char('#')))
            continue;
        if (t.startsWith(QLatin1Char('['))) {
            inEntry = t == QLatin1String("[Desktop Entry]");
            continue;
        }
        if (!inEntry)
            continue;
        const int eq = t.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        const QString key = t.left(eq).trimmed();
        const QString value = t.mid(eq + 1).trimmed();
        if (key == QLatin1String("Name")) name = unescape(value);
        else if (key == QStringLiteral("Name[%1]").arg(lang)) nameLang = unescape(value);
        else if (key == QStringLiteral("Name[%1]").arg(shortLang)) nameShort = unescape(value);
        else if (key == QLatin1String("Icon")) e.icon = unescape(value);
        else if (key == QLatin1String("Exec")) e.exec = unescape(value);
        else if (key == QLatin1String("TryExec")) e.tryExec = unescape(value);
        else if (key == QLatin1String("MimeType")) e.mimeTypes = splitList(value);
        else if (key == QLatin1String("Hidden")) e.hidden = value == QLatin1String("true");
        else if (key == QLatin1String("NoDisplay")) e.noDisplay = value == QLatin1String("true");
        else if (key == QLatin1String("Terminal")) e.terminal = value == QLatin1String("true");
        else if (key == QLatin1String("Type")) type = value;
    }
    e.name = !nameLang.isEmpty() ? nameLang : (!nameShort.isEmpty() ? nameShort : name);
    if (type != QLatin1String("Application"))
        e.hidden = true;
    return e;
}

QList<DesktopApps::Entry> DesktopApps::entries() const
{
    QList<Entry> out;
    QSet<QString> seen;
    for (const QString &dir : m_dataDirs) {
        const QString appsDir = dir + QStringLiteral("/applications");
        if (!QFileInfo(appsDir).isDir())
            continue;
        QDirIterator it(appsDir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
        QStringList files;
        while (it.hasNext())
            files << it.next();
        std::sort(files.begin(), files.end());
        for (const QString &file : files) {
            // Desktop file id: the path below applications/ with '/' turned into '-'.
            QString id = QDir(appsDir).relativeFilePath(file);
            id.replace(QLatin1Char('/'), QLatin1Char('-'));
            id.chop(int(qstrlen(".desktop")));
            if (seen.contains(id))
                continue;   // a higher-priority directory already has this id (it may hide it)
            seen.insert(id);
            out << parseDesktopFile(file, id);
        }
    }
    return out;
}

QString DesktopApps::mimeTypeOf(const QString &path) const
{
    return QMimeDatabase().mimeTypeForFile(path).name();
}

QString DesktopApps::resolveIcon(const QString &icon, const QStringList &dataDirs)
{
    if (icon.isEmpty())
        return QString();
    if (QFileInfo(icon).isAbsolute())
        return QFileInfo::exists(icon) ? QUrl::fromLocalFile(icon).toString() : QString();
    static const char *sizes[] = {"scalable", "256x256", "192x192", "128x128", "96x96", "64x64", "48x48"};
    for (const QString &dir : dataDirs) {
        for (const char *size : sizes) {
            for (const char *ext : {".svg", ".png"}) {
                const QString p = QStringLiteral("%1/icons/hicolor/%2/apps/%3%4").arg(dir, QLatin1String(size), icon, QLatin1String(ext));
                if (QFileInfo::exists(p))
                    return QUrl::fromLocalFile(p).toString();
            }
        }
        for (const char *ext : {".svg", ".png"}) {
            const QString p = QStringLiteral("%1/pixmaps/%2%3").arg(dir, icon, QLatin1String(ext));
            if (QFileInfo::exists(p))
                return QUrl::fromLocalFile(p).toString();
        }
    }
    return QString();
}

QVariantList DesktopApps::appsFor(const QString &path) const
{
    QMimeDatabase db;
    const QMimeType mime = db.mimeTypeForFile(path);
    if (!mime.isValid())
        return {};
    // The type itself first, then its ancestors (text/markdown -> text/plain): rank = position.
    QStringList chain{mime.name()};
    for (const QString &a : mime.allAncestors())
        if (a != QLatin1String("application/octet-stream") && !chain.contains(a))
            chain << a;
    auto canonical = [&db](const QString &m) {
        const QMimeType t = db.mimeTypeForName(m);
        return t.isValid() ? t.name() : m;
    };

    MimeApps assoc;
    for (const QString &d : m_configDirs)
        readMimeApps(d + QStringLiteral("/mimeapps.list"), &assoc);
    for (const QString &d : m_dataDirs)
        readMimeApps(d + QStringLiteral("/applications/mimeapps.list"), &assoc);

    auto bareId = [](const QString &id) { return id.endsWith(QLatin1String(".desktop")) ? id.chopped(8) : id; };
    QSet<QString> removed;
    for (const QString &m : chain)
        for (const QString &id : assoc.removed.value(m))
            removed.insert(bareId(id));

    QList<Entry> usable;
    QSet<QString> usableIds;
    for (const Entry &e : entries()) {
        if (e.hidden || e.terminal || e.exec.isEmpty() || e.id == m_ownId || removed.contains(e.id))
            continue;
        if (!e.tryExec.isEmpty() && !executableExists(e.tryExec))
            continue;
        usable << e;
        usableIds.insert(e.id);
    }
    // The default: the first listed app that is installed and usable (nearest type first).
    QString defaultId;
    for (const QString &m : chain) {
        for (const QString &id : assoc.defaults.value(m)) {
            if (usableIds.contains(bareId(id))) {
                defaultId = bareId(id);
                break;
            }
        }
        if (!defaultId.isEmpty())
            break;
    }

    struct Hit { Entry e; int rank; };
    QList<Hit> hits;
    for (const Entry &e : std::as_const(usable)) {
        int rank = -1;
        for (const QString &m : e.mimeTypes) {
            const int i = int(chain.indexOf(canonical(m)));
            if (i >= 0 && (rank < 0 || i < rank))
                rank = i;
        }
        for (int i = 0; i < chain.size(); ++i) {
            const QStringList added = assoc.added.value(chain.at(i));
            if (added.contains(e.id + QStringLiteral(".desktop")) && (rank < 0 || i < rank))
                rank = i;
        }
        if (e.id == defaultId)
            rank = -2;
        else if (rank < 0)
            continue;
        hits << Hit{e, rank};
    }
    std::sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) {
        if (a.rank != b.rank)
            return a.rank < b.rank;
        return QString::localeAwareCompare(a.e.name, b.e.name) < 0;
    });
    QVariantList out;
    for (const Hit &h : hits) {
        out << QVariantMap{{QStringLiteral("id"), h.e.id},
                           {QStringLiteral("name"), h.e.name.isEmpty() ? h.e.id : h.e.name},
                           {QStringLiteral("icon"), h.e.icon},
                           {QStringLiteral("iconUrl"), resolveIcon(h.e.icon, m_dataDirs)},
                           {QStringLiteral("isDefault"), h.rank == -2}};
    }
    return out;
}

QStringList DesktopApps::expandExec(const Entry &e, const QString &path)
{
    QStringList raw;
    if (!splitExec(e.exec, &raw) || raw.isEmpty())
        return {};
    const QString url = QUrl::fromLocalFile(path).toString();
    QStringList out;
    bool usedFile = false;
    for (const QString &arg : raw) {
        // Codes that stand for whole arguments.
        if (arg == QLatin1String("%f") || arg == QLatin1String("%F")) { out << path; usedFile = true; continue; }
        if (arg == QLatin1String("%u") || arg == QLatin1String("%U")) { out << url; usedFile = true; continue; }
        if (arg == QLatin1String("%i")) {
            if (!e.icon.isEmpty())
                out << QStringLiteral("--icon") << e.icon;
            continue;
        }
        QString s;
        bool dropped = false;
        for (int i = 0; i < arg.size(); ++i) {
            const QChar c = arg.at(i);
            if (c != QLatin1Char('%') || i + 1 >= arg.size()) {
                s += c;
                continue;
            }
            const QChar code = arg.at(++i);
            switch (code.unicode()) {
            case '%': s += QLatin1Char('%'); break;
            case 'f': case 'F': s += path; usedFile = true; break;
            case 'u': case 'U': s += url; usedFile = true; break;
            case 'c': s += e.name; break;
            case 'k': s += e.file; break;
            default: dropped = true; break;   // %d %D %n %N %v %m and unknown codes
            }
        }
        if (!(dropped && s.isEmpty()))
            out << s;
    }
    if (!usedFile)
        out << path;
    return out;
}

bool DesktopApps::launch(const QString &appId, const QString &path)
{
    for (const Entry &e : entries()) {
        if (e.id != appId)
            continue;
        const QStringList args = expandExec(e, path);
        if (args.isEmpty())
            return false;
        m_lastLaunch = appId + QLatin1Char('|') + args.join(QLatin1Char(' '));
        emit launched();
        if (m_dryRun)
            return true;
        return QProcess::startDetached(args.first(), args.mid(1), QDir::homePath());
    }
    return false;
}
