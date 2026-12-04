#include "filesbackend.h"

#include "fileops.h"

#include <QCryptographicHash>
#include <algorithm>
#include <QMetaObject>
#include <QDir>
#include <QDirIterator>
#include <QSet>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QProcess>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QUrl>
#include <QCoreApplication>
#include <QPointer>
#include <QThread>
#include <QTimeZone>

#ifdef FILES_HAVE_PDF
#include <QPdfDocument>
#endif

using namespace filesapp;

namespace {
constexpr int kMaxRecents = 40;

void writeFile(const QString &path, const QByteArray &data, const QDateTime &mtime)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    {
        QFile f(path);
        if (f.open(QIODevice::WriteOnly))
            f.write(data);
    }
    QFile f(path);                                  // set the time after the data is flushed and closed
    if (f.open(QIODevice::ReadWrite)) {
        f.setFileTime(mtime, QFileDevice::FileModificationTime);
        f.close();
    }
}

void writePicture(const QString &path, int hue, const QDateTime &mtime)
{
    QImage img(600, 420, QImage::Format_RGB32);
    QPainter p(&img);
    QLinearGradient g(0, 0, 0, img.height());
    g.setColorAt(0, QColor::fromHsv(hue % 360, 140, 250));
    g.setColorAt(1, QColor::fromHsv((hue + 50) % 360, 220, 150));
    p.fillRect(img.rect(), g);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor::fromHsv((hue + 180) % 360, 60, 255, 200));
    p.drawEllipse(QPointF(img.width() * 0.68, img.height() * 0.3), 52, 52);
    p.setBrush(QColor::fromHsv((hue + 20) % 360, 230, 90, 230));
    QPolygonF hills;
    hills << QPointF(0, 420) << QPointF(0, 300) << QPointF(160, 230) << QPointF(300, 310) << QPointF(450, 210)
          << QPointF(600, 300) << QPointF(600, 420);
    p.drawPolygon(hills);
    p.end();
    QDir().mkpath(QFileInfo(path).absolutePath());
    img.save(path, "PNG");
    QFile f(path);
    if (f.open(QIODevice::ReadWrite)) {
        f.setFileTime(mtime, QFileDevice::FileModificationTime);
        f.close();
    }
}

QByteArray miniPdf(const QString &title)
{
    const QByteArray stream = "BT /F1 24 Tf 72 700 Td (" + title.toLatin1() + ") Tj ET";
    QList<QByteArray> objs;
    objs << "<< /Type /Catalog /Pages 2 0 R >>"
         << "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"
         << "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>"
         << "<< /Length " + QByteArray::number(stream.size()) + " >>\nstream\n" + stream + "\nendstream"
         << "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>";
    QByteArray out = "%PDF-1.4\n";
    QList<int> offs;
    for (int i = 0; i < objs.size(); ++i) {
        offs << out.size();
        out += QByteArray::number(i + 1) + " 0 obj\n" + objs[i] + "\nendobj\n";
    }
    const int xref = out.size();
    out += "xref\n0 " + QByteArray::number(objs.size() + 1) + "\n0000000000 65535 f \n";
    for (int o : offs)
        out += QByteArray::number(o).rightJustified(10, '0') + " 00000 n \n";
    out += "trailer\n<< /Size " + QByteArray::number(objs.size() + 1) + " /Root 1 0 R >>\nstartxref\n"
           + QByteArray::number(xref) + "\n%%EOF\n";
    return out;
}

QVariantMap place(const QString &id, const QString &name, const QString &path, const QString &icon, const QString &color)
{
    return {{"id", id}, {"name", name}, {"path", path}, {"icon", icon}, {"color", color}};
}
} // namespace

FilesBackend::FilesBackend(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    if (m_mock) {
        m_tmp = std::make_unique<QTemporaryDir>();
        init(m_tmp->path() + QStringLiteral("/Phone"), QString(), QString());
    } else {
        init(QDir::homePath(), QStandardPaths::writableLocation(QStandardPaths::AppDataLocation), QString());
        // Items deleted more than 30 days ago go for good, at launch and off the UI thread. The
        // worker only gets copies; the result comes back through a guarded queued call.
        const QString files = trashPath(), info = infoDir();
        const QDateTime at = now();
        QPointer<FilesBackend> self(this);
        QThread *t = QThread::create([files, info, at, self] {
            if (purgeTrashDir(files, info, at, 30) > 0)
                QMetaObject::invokeMethod(qApp, [self] { if (self) self->bump(); }, Qt::QueuedConnection);
        });
        connect(t, &QThread::finished, t, &QObject::deleteLater);
        t->start(QThread::LowPriority);
    }
}

FilesBackend::FilesBackend(const QString &home, const QString &stateDir, const QString &trashDir, QObject *parent)
    : QObject(parent)
{
    init(home, stateDir, trashDir);
}

void FilesBackend::init(const QString &home, const QString &stateDir, const QString &trashDir)
{
    m_home = QDir::cleanPath(home);
    m_stateDir = stateDir;
    m_trashDir = trashDir;
    if (m_mock) {
        m_viewMode = QStringLiteral("icons");
        m_now = QDateTime(QDate(2026, 3, 14), QTime(18, 0), QTimeZone::UTC);
        seedMock();
        m_trashDir = QFileInfo(m_home).absolutePath() + QStringLiteral("/Trash");
        QDir().mkpath(m_trashDir);
        seedMockTrash();
        m_externalRoots = {QFileInfo(m_home).absolutePath() + QStringLiteral("/media")};
    } else {
        m_externalRoots = {QStringLiteral("/run/media/") + qEnvironmentVariable("USER"), QStringLiteral("/media/") + qEnvironmentVariable("USER"),
                           QStringLiteral("/run/media")};
        load();
    }
    m_cacheDir = m_mock ? QFileInfo(m_home).absolutePath() + QStringLiteral("/cache/pdf")
                        : QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/pdf");
    m_pdfRenderer = qEnvironmentVariable("TESSERA_FILES_PDFTOPPM");
    if (m_pdfRenderer.isEmpty() && !m_mock)
        m_pdfRenderer = QStandardPaths::findExecutable(QStringLiteral("pdftoppm"));
}

void FilesBackend::setPdfRenderer(const QString &path)
{
    if (path == m_pdfRenderer)
        return;
    m_pdfRenderer = path;
    emit prefsChanged();
}

void FilesBackend::seedMock()
{
    const QDateTime base(QDate(2026, 3, 14), QTime(9, 30), QTimeZone::UTC);
    auto t = [&](int days, int hour = 0) { return base.addDays(-days).addSecs(hour * 3600); };
    const QString h = m_home;
    auto text = [](const QString &s) { return s.toUtf8(); };

    writeFile(h + "/Documents/Trip plan.txt",
              text("Coast trip, April\n\nDay 1  Train to the harbour, check in, walk the old pier.\nDay 2  Ferry across, cycle the "
                   "dunes, dinner at the fish stall.\nDay 3  Lighthouse in the morning, back by the evening train.\n\nPack: rain jacket, "
                   "chargers, the small camera, a book.\n"), t(2));
    writeFile(h + "/Documents/Reading list.md",
              text("# Reading list\n\n- The Quiet Orchard\n- Maps of Small Rivers\n- A Field Guide to Clouds\n- Slow Machines\n\n"
                   "## Done\n\n- Winter Lanterns\n"), t(9));
    writeFile(h + "/Documents/Budget 2026.csv", text("month,income,spend\njan,2400,1910\nfeb,2400,2050\nmar,2450,1880\n"), t(5));
    writeFile(h + "/Documents/Handbook.pdf", miniPdf("Device handbook"), t(30));
    writeFile(h + "/Documents/Invoice March.pdf", miniPdf("Invoice March"), t(4));
    writeFile(h + "/Documents/Projects/Garden/plan.txt", text("Beds: north 3x1 m, south 2x2 m.\nPlant after the last frost.\n"), t(12));
    writeFile(h + "/Documents/Projects/Garden/seeds.csv", text("seed,qty\nbeans,40\nkale,25\nchives,10\n"), t(13));
    writeFile(h + "/Documents/Projects/notes.txt", text("Ideas to revisit next week.\n"), t(6));
    writeFile(h + "/Documents/Receipts/placeholder.txt", text("scan receipts here\n"), t(40));
    writeFile(h + "/Downloads/setup-guide.pdf", miniPdf("Setup guide"), t(1));
    writeFile(h + "/Downloads/photo-export.zip", QByteArray(48 * 1024, 'z'), t(3));
    writeFile(h + "/Downloads/episode-12.mp3", QByteArray(3 * 1024 * 1024, 'm'), t(7));
    writeFile(h + "/Downloads/firmware-notes.txt", text("Release notes\n- faster resume\n- battery fixes\n"), t(0, 2));
    // An AppImage ("Install App"); old enough to stay out of Recents.
    writeFile(h + "/Downloads/Trail Maps.AppImage", QByteArray("\x7f" "ELF\x02\x01\x01\x00AI\x02", 11) + QByteArray(64 * 1024, 'a'), t(45));
    writePicture(h + "/Pictures/Sunset.png", 20, t(3));
    writePicture(h + "/Pictures/Harbour.png", 200, t(8));
    writePicture(h + "/Pictures/Forest.png", 120, t(15));
    writePicture(h + "/Pictures/Dunes.png", 45, t(22));
    writePicture(h + "/Pictures/Screenshots/Screenshot 1.png", 280, t(1));
    writePicture(h + "/Pictures/Screenshots/Screenshot 2.png", 330, t(0, 5));
    writeFile(h + "/Music/mixtape.ogg", QByteArray(2 * 1024 * 1024, 'o'), t(60));
    writeFile(h + "/Music/Podcasts/.keep", QByteArray(), t(60));
    QDir().mkpath(h + "/Videos");
    writeFile(h + "/Videos/clip.mp4", QByteArray(5 * 1024 * 1024, 'v'), t(18));

    const QString sd = QFileInfo(h).absolutePath() + QStringLiteral("/media/SD Card");
    writeFile(sd + "/DCIM/IMG_0001.txt", text("placeholder\n"), t(50));
    writeFile(sd + "/Backups/backup.tar.gz", QByteArray(900 * 1024, 'b'), t(35));
    writePicture(sd + "/DCIM/Trip.png", 260, t(33));

    m_recents = {h + "/Documents/Trip plan.txt", h + "/Pictures/Sunset.png", h + "/Downloads/setup-guide.pdf",
                 h + "/Documents/Budget 2026.csv", h + "/Pictures/Harbour.png", h + "/Documents/Reading list.md"};
    m_favorites = {h + "/Documents/Projects", h + "/Pictures/Sunset.png", h + "/Documents/Trip plan.txt"};
}

void FilesBackend::seedMockTrash()
{
    // Two deleted items with their .trashinfo: one recent, one about to expire.
    const QString h = m_home;
    auto trashed = [&](const QString &original, int daysAgo, const QByteArray &data) {
        const QString in = m_trashDir + QLatin1Char('/') + QFileInfo(original).fileName();
        writeFile(in, data, m_now.addDays(-daysAgo));
        const QDateTime saved = m_now;
        m_now = saved.addDays(-daysAgo);
        writeTrashInfo(original, in);
        m_now = saved;
    };
    trashed(h + "/Documents/Old draft.txt", 3, "An early draft of the trip plan.\n");
    trashed(h + "/Documents/Projects/Shed/sketch.txt", 27, "Shed: 2 x 1.5 m, lean-to roof.\n");
}

QString FilesBackend::trashPath() const
{
    if (!m_trashDir.isEmpty())
        return m_trashDir;
    QString base = qEnvironmentVariable("XDG_DATA_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/share");
    return base + QStringLiteral("/Trash/files");
}

bool FilesBackend::pdfBuiltIn()
{
#ifdef FILES_HAVE_PDF
    return true;
#else
    return false;
#endif
}

bool FilesBackend::pdfSupported() const
{
#ifdef FILES_HAVE_PDF
    return true;
#else
    return !m_pdfRenderer.isEmpty();
#endif
}

// ----------------------------------------------------------------------------- places

QVariantList FilesBackend::places() const
{
    QVariantList out;
    out.append(place("home", QStringLiteral("On This Phone"), m_home, "home", "blue"));
    struct P { const char *id, *dir, *name, *icon, *color; };
    static const P dirs[] = {
        {"downloads", "Downloads", "Downloads", "arrow-down", "blue"},
        {"documents", "Documents", "Documents", "copy", "orange"},
        {"pictures", "Pictures", "Pictures", "camera", "green"},
        {"music", "Music", "Music", "bell", "pink"},
        {"videos", "Videos", "Videos", "calendar", "purple"},
    };
    for (const P &p : dirs) {
        const QString path = m_home + QLatin1Char('/') + QLatin1String(p.dir);
        if (QFileInfo(path).isDir())
            out.append(place(p.id, QLatin1String(p.name), path, p.icon, p.color));
    }
    return out;
}

QVariantList FilesBackend::externalLocations() const
{
    QVariantList out;
    QSet<QString> seen;
    for (const QString &root : m_externalRoots) {
        const auto dirs = QDir(root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QFileInfo &d : dirs) {
            const QString p = d.canonicalFilePath();
            if (seen.contains(p) || !d.isReadable())
                continue;
            seen.insert(p);
            out.append(place("ext:" + d.fileName(), d.fileName(), d.absoluteFilePath(), "tray", "gray"));
        }
    }
    return out;
}

// ----------------------------------------------------------------------------- recents, favorites

static QVariantMap describe(const QString &path)
{
    const QFileInfo fi(path);
    const QString kind = kindOf(path, fi.isDir());
    QVariantMap m;
    m["name"] = fi.fileName();
    m["path"] = path;
    m["isDir"] = fi.isDir();
    m["parentName"] = fi.dir().dirName();
    m["kind"] = kind;
    m["icon"] = iconForKind(kind);
    m["color"] = colorForKind(kind);
    m["detail"] = fi.isDir() ? fi.dir().dirName() : (fi.dir().dirName() + QStringLiteral(" · ") + formatSize(fi.size()));
    m["modifiedText"] = formatDate(fi.lastModified());
    return m;
}

QVariantList FilesBackend::recents() const
{
    // Opened files (with the time they were opened, else their mtime) and files modified in the
    // last 30 days in the standard folders; folders never; newest first; at most 200.
    struct E { QString path; qint64 time; };
    QList<E> all;
    QSet<QString> seen;
    for (const QString &p : m_recents) {
        const QFileInfo fi(p);
        if (!fi.exists() || fi.isDir() || seen.contains(p))
            continue;
        seen.insert(p);
        all.append({p, m_recentTimes.value(p, fi.lastModified().toMSecsSinceEpoch())});
    }
    const qint64 since = qMax(now().addDays(-30).toMSecsSinceEpoch(), m_recentsClearedAt);
    static const char *dirs[] = {"Documents", "Downloads", "Pictures", "Music", "Videos", "Desktop"};
    for (const char *d : dirs) {
        QDirIterator it(m_home + QLatin1Char('/') + QLatin1String(d), QDir::Files | QDir::NoDotAndDotDot,
                        QDirIterator::Subdirectories);
        int scanned = 0;
        while (it.hasNext() && ++scanned < 5000) {
            const QString p = QDir::cleanPath(it.next());
            const QFileInfo fi = it.fileInfo();
            if (fi.fileName().startsWith(QLatin1Char('.')) || seen.contains(p) || m_recentsHidden.contains(p))
                continue;
            const qint64 t = fi.lastModified().toMSecsSinceEpoch();
            if (t < since)
                continue;
            seen.insert(p);
            all.append({p, t});
        }
    }
    std::stable_sort(all.begin(), all.end(), [](const E &a, const E &b) { return a.time > b.time; });
    QVariantList out;
    for (const E &e : all) {
        if (out.size() >= 200)
            break;
        QVariantMap m = describe(e.path);
        const QDateTime t = QDateTime::fromMSecsSinceEpoch(e.time);
        m["time"] = e.time;
        m["group"] = groupFor(t);
        m["modifiedText"] = formatDate(t, now());
        out.append(m);
    }
    return out;
}

QVariantList FilesBackend::favorites() const
{
    QVariantList out;
    for (const QString &p : m_favorites) {
        if (QFileInfo::exists(p))
            out.append(describe(p));
    }
    return out;
}

bool FilesBackend::isFavorite(const QString &path) const
{
    return m_favorites.contains(QDir::cleanPath(path));
}

void FilesBackend::addRecent(const QString &path)
{
    const QString p = QDir::cleanPath(path);
    if (QFileInfo(p).isDir())
        return;
    m_recents.removeAll(p);
    m_recents.prepend(p);
    m_recentsHidden.remove(p);
    m_recentTimes.insert(p, now().toMSecsSinceEpoch());
    while (m_recents.size() > kMaxRecents)
        m_recentTimes.remove(m_recents.takeLast());
    save();
    bump();
}

void FilesBackend::removeRecent(const QString &path)
{
    // Also hides it from the "recently modified" part until it is opened again.
    const QString p = QDir::cleanPath(path);
    m_recents.removeAll(p);
    m_recentTimes.remove(p);
    m_recentsHidden.insert(p);
    save();
    bump();
}

void FilesBackend::clearRecents()
{
    m_recents.clear();
    m_recentTimes.clear();
    m_recentsHidden.clear();
    m_recentsClearedAt = now().toMSecsSinceEpoch();
    save();
    bump();
}

void FilesBackend::setFavorite(const QString &path, bool on)
{
    const QString p = QDir::cleanPath(path);
    if (on == m_favorites.contains(p))
        return;
    if (on)
        m_favorites.append(p);
    else
        m_favorites.removeAll(p);
    save();
    bump();
}

void FilesBackend::load()
{
    if (m_stateDir.isEmpty())
        return;
    QFile f(m_stateDir + QStringLiteral("/state.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : o.value("recents").toArray())
        m_recents.append(v.toString());
    for (const QJsonValue &v : o.value("favorites").toArray())
        m_favorites.append(v.toString());
    m_viewMode = o.value("viewMode").toString(m_viewMode);
    m_sortKey = o.value("sortKey").toString(m_sortKey);
    m_ascending = o.value("ascending").toBool(m_ascending);
    m_showHidden = o.value("showHidden").toBool(m_showHidden);
    m_showExtensions = o.value("showExtensions").toBool(m_showExtensions);
    m_recentSearches.clear();
    for (const QJsonValue &v : o.value("recentSearches").toArray())
        m_recentSearches << v.toString();
    m_recentsClearedAt = qint64(o.value("recentsClearedAt").toDouble());
    for (const QJsonValue &v : o.value("recentsHidden").toArray())
        m_recentsHidden.insert(v.toString());
    const QJsonObject times = o.value("recentTimes").toObject();
    for (auto it = times.begin(); it != times.end(); ++it)
        m_recentTimes.insert(it.key(), qint64(it.value().toDouble()));
}

void FilesBackend::save() const
{
    if (m_stateDir.isEmpty() || m_mock)
        return;
    QDir().mkpath(m_stateDir);
    QFile f(m_stateDir + QStringLiteral("/state.json"));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    f.write(QJsonDocument(QJsonObject{{"recents", QJsonArray::fromStringList(m_recents)},
                                      {"favorites", QJsonArray::fromStringList(m_favorites)},
                                      {"viewMode", m_viewMode}, {"sortKey", m_sortKey}, {"ascending", m_ascending},
                                      {"showHidden", m_showHidden}, {"showExtensions", m_showExtensions},
                                      {"recentSearches", QJsonArray::fromStringList(m_recentSearches)},
                                      {"recentsClearedAt", double(m_recentsClearedAt)},
                                      {"recentsHidden", QJsonArray::fromStringList(QStringList(m_recentsHidden.begin(), m_recentsHidden.end()))},
                                      {"recentTimes", [this] {
                                           QJsonObject t;
                                           for (auto it = m_recentTimes.begin(); it != m_recentTimes.end(); ++it)
                                               t.insert(it.key(), double(it.value()));
                                           return t;
                                       }()}}).toJson(QJsonDocument::Compact));
}

void FilesBackend::setViewMode(const QString &v)
{
    if (v == m_viewMode || (v != QLatin1String("list") && v != QLatin1String("icons")))
        return;
    m_viewMode = v;
    save();
    emit prefsChanged();
}

void FilesBackend::setSortKey(const QString &v)
{
    if (v == m_sortKey)
        return;
    m_sortKey = v;
    save();
    emit prefsChanged();
}

void FilesBackend::setAscending(bool v)
{
    if (v == m_ascending)
        return;
    m_ascending = v;
    save();
    emit prefsChanged();
}

void FilesBackend::setShowHidden(bool v)
{
    if (v == m_showHidden)
        return;
    m_showHidden = v;
    save();
    emit prefsChanged();
}

void FilesBackend::bump()
{
    ++m_revision;
    emit changed();
}

void FilesBackend::remap(const QString &from, const QString &to)
{
    // "" when `p` is gone, its new path when it moved, else unchanged.
    auto moved = [&](const QString &p) {
        if (p != from && !p.startsWith(from + QLatin1Char('/')))
            return p;
        return to.isEmpty() ? QString() : to + p.mid(from.size());
    };
    auto fix = [&](QStringList &list) {
        QStringList out;
        for (const QString &p : std::as_const(list))
            if (const QString n = moved(p); !n.isEmpty())
                out.append(n);
        list = out;
    };
    fix(m_recents);
    fix(m_favorites);
    // The time a recent was opened moves with it (else the moved file falls back to its mtime and
    // jumps in the Recents order), and so does "removed from Recents".
    QHash<QString, qint64> times;
    for (auto it = m_recentTimes.cbegin(); it != m_recentTimes.cend(); ++it)
        if (const QString n = moved(it.key()); !n.isEmpty())
            times.insert(n, it.value());
    m_recentTimes = times;
    QSet<QString> hidden;
    for (const QString &p : std::as_const(m_recentsHidden))
        if (const QString n = moved(p); !n.isEmpty())
            hidden.insert(n);
    m_recentsHidden = hidden;
}

// ----------------------------------------------------------------------------- operations

QString FilesBackend::finishOps(const QStringList &errors)
{
    save();
    bump();
    return errors.isEmpty() ? QString() : errors.first();
}

QString FilesBackend::makeFolder(const QString &parentDir, const QString &name)
{
    const OpResult r = filesapp::makeFolder(parentDir, name);
    return finishOps(r.ok ? QStringList() : QStringList{r.error});
}

QString FilesBackend::rename(const QString &path, const QString &newName)
{
    const OpResult r = filesapp::rename(QDir::cleanPath(path), newName);
    if (r.ok && r.path != QDir::cleanPath(path))
        remap(QDir::cleanPath(path), r.path);
    return finishOps(r.ok ? QStringList() : QStringList{r.error});
}

QString FilesBackend::duplicate(const QStringList &paths)
{
    QStringList errs;
    for (const QString &p : paths) {
        const OpResult r = filesapp::duplicate(p);
        if (!r.ok)
            errs << r.error;
    }
    return finishOps(errs);
}

QString FilesBackend::copy(const QStringList &paths, const QString &destDir)
{
    QStringList errs;
    for (const QString &p : paths) {
        const OpResult r = filesapp::copyTo(p, destDir);
        if (!r.ok)
            errs << r.error;
    }
    return finishOps(errs);
}

QString FilesBackend::move(const QStringList &paths, const QString &destDir)
{
    QStringList errs;
    for (const QString &p : paths) {
        const OpResult r = filesapp::moveTo(p, destDir);
        if (!r.ok)
            errs << r.error;
        else if (r.path != p)
            remap(QDir::cleanPath(p), r.path);
    }
    return finishOps(errs);
}

QString FilesBackend::trash(const QStringList &paths)
{
    QStringList errs;
    m_lastTrashed.clear();
    for (const QString &p : paths) {
        OpResult r;
        const QString original = QFileInfo(p).absoluteFilePath();
        if (m_trashDir.isEmpty()) {
            r = filesapp::trash(p);          // never falls back to deleting: the UI asks first (deletePermanently)
        } else {
            QDir().mkpath(m_trashDir);
            r = filesapp::moveTo(p, m_trashDir);
            if (r.ok)
                writeTrashInfo(original, r.path);
        }
        if (!r.ok) {
            errs << r.error;
        } else {
            m_lastTrashed.append({original, r.path});
            remap(QDir::cleanPath(p), QString());
        }
    }
    return finishOps(errs);
}

QString FilesBackend::deletePermanently(const QStringList &paths)
{
    QStringList errs;
    for (const QString &p : paths) {
        const OpResult r = filesapp::removePermanently(p);
        if (!r.ok)
            errs << r.error;
        else
            remap(QDir::cleanPath(p), QString());
    }
    return finishOps(errs);
}

// ----------------------------------------------------------------------------- queries

QVariantMap FilesBackend::fileInfo(const QString &path) const { return filesapp::info(path); }
QString FilesBackend::kindOf(const QString &path) const { return filesapp::kindOf(path, QFileInfo(path).isDir()); }
QString FilesBackend::baseName(const QString &path) const
{
    return path == m_home ? QStringLiteral("On This Phone") : QFileInfo(path).fileName();
}
QString FilesBackend::parentOf(const QString &path) const { return QFileInfo(path).absolutePath(); }
QUrl FilesBackend::fileUrl(const QString &path) const { return QUrl::fromLocalFile(path); }
bool FilesBackend::exists(const QString &path) const { return QFileInfo::exists(path); }

QString FilesBackend::displayPath(const QString &path) const
{
    if (path == m_home)
        return QStringLiteral("On This Phone");
    if (path.startsWith(m_home + QLatin1Char('/')))
        return QStringLiteral("On This Phone") + path.mid(m_home.size());
    return path;
}

QVariantMap FilesBackend::readText(const QString &path, int maxBytes) const
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {{"ok", false}, {"text", QString()}, {"truncated", false}};
    const QByteArray data = f.read(maxBytes + 1);
    const bool truncated = data.size() > maxBytes;
    return {{"ok", true}, {"text", QString::fromUtf8(data.left(maxBytes))}, {"truncated", truncated}};
}

bool FilesBackend::openExternally(const QString &path)
{
    m_lastOpened = path;
    emit opened(path);
    if (m_mock || m_dryRunOpen)
        return true;
    return QProcess::startDetached(QStringLiteral("xdg-open"), {path});
}

// ----------------------------------------------------------------------------- PDF

int FilesBackend::pdfPageCount(const QString &path) const
{
#ifdef FILES_HAVE_PDF
    QPdfDocument doc;
    if (doc.load(path) != QPdfDocument::Error::None)
        return 0;
    return doc.pageCount();
#else
    Q_UNUSED(path)
    return 0;
#endif
}

QUrl FilesBackend::pdfPage(const QString &path, int page, int width) const
{
#ifdef FILES_HAVE_PDF
    QPdfDocument doc;
    if (doc.load(path) != QPdfDocument::Error::None || page < 0 || page >= doc.pageCount())
        return {};
    const QFileInfo fi(path);
    const QString key = QString::fromLatin1(QCryptographicHash::hash((path + QString::number(fi.lastModified().toSecsSinceEpoch())
                                                                       + QString::number(width)).toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString out = m_cacheDir + QLatin1Char('/') + key + QLatin1Char('-') + QString::number(page) + QStringLiteral(".png");
    if (!QFileInfo::exists(out)) {
        const QSizeF sz = doc.pagePointSize(page);
        const int w = qMax(100, width);
        const QImage img = doc.render(page, QSize(w, int(w * sz.height() / qMax(1.0, sz.width()))));
        QDir().mkpath(m_cacheDir);
        if (img.isNull() || !img.save(out, "PNG"))
            return {};
    }
    return QUrl::fromLocalFile(out);
#else
    Q_UNUSED(path) Q_UNUSED(page) Q_UNUSED(width)
    return {};
#endif
}

bool FilesBackend::renderPdf(const QString &path, int width)
{
    if (m_pdfRenderer.isEmpty() || !QFileInfo(path).isFile())
        return false;
    const QFileInfo fi(path);
    const QString key = QString::fromLatin1(QCryptographicHash::hash((path + QString::number(fi.lastModified().toSecsSinceEpoch())
                                                                       + QString::number(fi.size()) + QString::number(width)).toUtf8(),
                                                                      QCryptographicHash::Sha1).toHex());
    const QString dir = m_cacheDir + QLatin1Char('/') + key;
    // pdftoppm names pages <prefix>-1.png or <prefix>-01.png (padded to the page count's width).
    const auto collect = [dir] {
        QDir d(dir);
        QFileInfoList files = d.entryInfoList({QStringLiteral("page-*.png")}, QDir::Files);
        const auto num = [](const QFileInfo &f) { return f.completeBaseName().section(QLatin1Char('-'), -1).toInt(); };
        std::sort(files.begin(), files.end(), [&num](const QFileInfo &a, const QFileInfo &b) { return num(a) < num(b); });
        QVariantList out;
        for (const QFileInfo &f : files)
            out << QUrl::fromLocalFile(f.absoluteFilePath());
        return out;
    };
    if (QFileInfo::exists(dir + QStringLiteral("/done"))) {
        const QVariantList pages = collect();
        QMetaObject::invokeMethod(this, [this, path, pages] { emit pdfRendered(path, pages); }, Qt::QueuedConnection);
        return true;
    }
    QDir(dir).removeRecursively();
    QDir().mkpath(dir);
    auto *proc = new QProcess(this);
    proc->setProgram(m_pdfRenderer);
    proc->setArguments({QStringLiteral("-png"), QStringLiteral("-scale-to-x"), QString::number(qMax(100, width)),
                        QStringLiteral("-scale-to-y"), QStringLiteral("-1"), QStringLiteral("-f"), QStringLiteral("1"),
                        QStringLiteral("-l"), QStringLiteral("20"), path, dir + QStringLiteral("/page")});
    connect(proc, &QProcess::finished, this, [this, proc, path, dir, collect](int code, QProcess::ExitStatus st) {
        proc->deleteLater();
        const QVariantList pages = (st == QProcess::NormalExit && code == 0) ? collect() : QVariantList();
        if (!pages.isEmpty()) {
            QFile done(dir + QStringLiteral("/done"));
            if (done.open(QIODevice::WriteOnly))
                done.close();
        }
        emit pdfRendered(path, pages);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, path](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;                       // finished() follows for the other errors
        proc->deleteLater();
        emit pdfRendered(path, {});
    });
    proc->start();
    return true;
}

// ----------------------------------------------------------------------------- global search (4.7)

static bool kindMatches(const QString &token, const QString &kind)
{
    if (token.isEmpty())
        return true;
    if (token == QLatin1String("documents"))
        return kind == QLatin1String("text") || kind == QLatin1String("pdf");
    if (token == QLatin1String("images"))
        return kind == QLatin1String("image");
    if (token == QLatin1String("pdfs"))
        return kind == QLatin1String("pdf");
    if (token == QLatin1String("audio"))
        return kind == QLatin1String("audio");
    if (token == QLatin1String("videos"))
        return kind == QLatin1String("video");
    if (token == QLatin1String("archives"))
        return kind == QLatin1String("archive");
    return false;
}

QVariantList FilesBackend::search(const QString &query, const QString &kindToken, int limit) const
{
    // Every location (the phone and removable media), names first: prefix > substring > a match in
    // the folder path. Hidden files and the trash are left out. At most `limit` results (400).
    const QString q = query.trimmed();
    if (q.isEmpty() && kindToken.isEmpty())
        return {};
    QStringList roots{m_home};
    for (const QVariant &v : externalLocations())
        roots << v.toMap().value("path").toString();
    struct Hit { QString path; int rank; };
    QList<Hit> hits;
    int scanned = 0;
    for (const QString &r : roots) {
        QDirIterator it(r, QDir::AllEntries | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext() && ++scanned < 50000) {
            const QString p = it.next();
            const QFileInfo fi = it.fileInfo();
            if (!m_trashDir.isEmpty() && p.startsWith(m_trashDir + QLatin1Char('/')))
                continue;
            const QString kind = filesapp::kindOf(p, fi.isDir());
            if (!kindToken.isEmpty() && (fi.isDir() || !kindMatches(kindToken, kind)))
                continue;
            int rank = 3;
            if (q.isEmpty())
                rank = 0;
            else if (fi.fileName().startsWith(q, Qt::CaseInsensitive))
                rank = 0;
            else if (fi.fileName().contains(q, Qt::CaseInsensitive))
                rank = 1;
            else if (QDir(r).relativeFilePath(fi.absolutePath()).contains(q, Qt::CaseInsensitive) && !fi.isDir())
                rank = 2;
            if (rank > 2)
                continue;
            hits.append({p, rank});
        }
    }
    std::stable_sort(hits.begin(), hits.end(), [&](const Hit &a, const Hit &b) {
        if (a.rank != b.rank)
            return a.rank < b.rank;
        return filesapp::compareNames(QFileInfo(a.path).fileName(), QFileInfo(b.path).fileName()) < 0;
    });
    QVariantList out;
    for (const Hit &h : hits) {
        if (out.size() >= limit)
            break;
        QVariantMap m = describe(h.path);
        // Where it lives: "Documents > Projects" (relative to its location; the location name at its root).
        QString where;
        for (const QString &r : roots) {
            if (h.path.startsWith(r + QLatin1Char('/'))) {
                where = QDir(r).relativeFilePath(QFileInfo(h.path).absolutePath());
                if (where == QLatin1String("."))
                    where = r == m_home ? QStringLiteral("On This Phone") : QFileInfo(r).fileName();
                break;
            }
        }
        m["detail"] = where.replace(QLatin1Char('/'), QStringLiteral(" > "));
        out.append(m);
    }
    return out;
}

void FilesBackend::addRecentSearch(const QString &text)
{
    const QString t = text.trimmed();
    if (t.isEmpty())
        return;
    m_recentSearches.removeAll(t);
    m_recentSearches.prepend(t);
    while (m_recentSearches.size() > 6)
        m_recentSearches.removeLast();
    save();
    emit recentSearchesChanged();
}

void FilesBackend::clearRecentSearches()
{
    m_recentSearches.clear();
    save();
    emit recentSearchesChanged();
}
