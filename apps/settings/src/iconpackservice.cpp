// SPDX-License-Identifier: GPL-3.0-or-later
#include "iconpackservice.h"

#include "common.h"
#include "prefsstore.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTimer>
#include <QXmlStreamReader>
#include <algorithm>
#include <utility>

namespace {

constexpr qint64 kMaxListing = 32 * 1024 * 1024; // the project's file list (JSON)
constexpr qint64 kMaxAppfilter = 8 * 1024 * 1024;
constexpr qint64 kMaxPicture = 4 * 1024 * 1024;
constexpr int kMaxSide = 4096;
constexpr int kSavedSide = 512; // larger than any icon on screen

const QString kKey = QStringLiteral("homescreen.iconPack");

// Vera's apps and the Android apps that do the same job, best first. A picture goes to one app only:
// the first in this list, so the apps a pack's authors surely drew come before the ones that often
// borrow another app's picture. The calendar is not here: its icon shows today's date.
struct Counterparts {
    const char *app;
    QList<const char *> packages;
};
const QList<Counterparts> &counterparts()
{
    static const QList<Counterparts> list = {
        {"org.tessera.Phone", {"com.google.android.dialer", "com.android.dialer", "com.android.phone"}},
        {"org.tessera.Messages", {"com.google.android.apps.messaging", "com.android.messaging", "com.android.mms"}},
        {"org.tessera.Settings", {"com.android.settings"}},
        {"org.tessera.Camera", {"com.android.camera2", "com.android.camera", "com.google.android.GoogleCamera"}},
        {"org.tessera.Photos", {"com.android.gallery3d", "com.sec.android.gallery3d", "com.miui.gallery",
                                "org.fossify.gallery", "com.google.android.apps.photos"}},
        {"org.tessera.Clock", {"com.android.deskclock", "com.google.android.deskclock"}},
        {"org.tessera.Calculator", {"com.android.calculator2", "com.google.android.calculator"}},
        {"org.tessera.Weather", {"com.google.android.apps.weather", "org.breezyweather", "com.sec.android.daemonapp"}},
        {"org.tessera.Files", {"com.android.documentsui", "com.google.android.documentsui", "me.zhanghai.android.files",
                               "com.google.android.apps.nbu.files"}},
        {"org.tessera.Browser", {"com.android.browser", "org.lineageos.jelly", "com.sec.android.app.sbrowser",
                                 "org.chromium.chrome", "com.android.chrome"}},
        {"org.tessera.Notes", {"com.miui.notes", "org.fossify.notes", "net.cozic.joplin", "com.google.android.keep"}},
        {"io.github.v3ai.music", {"com.android.music", "org.lineageos.twelve", "com.sec.android.app.music",
                                  "code.name.monkey.retromusic", "com.google.android.apps.youtube.music"}},
        {"org.tessera.Contacts", {"com.android.contacts", "com.google.android.contacts", "org.fossify.contacts"}},
        {"org.tessera.Reminders", {"org.tasks", "com.google.android.apps.tasks"}},
        {"org.tessera.Bash", {"com.termux", "com.android.terminal"}},
    };
    return list;
}

// Higher is better: the largest pictures of an Android project, 0 = not a picture that can be used.
int densityOf(const QString &path)
{
    const QString ext = QFileInfo(path).suffix();
    if (ext != QLatin1String("png") && ext != QLatin1String("webp"))
        return 0;
    const QString dir = QFileInfo(path).path().section(QLatin1Char('/'), -1);
    if (!dir.startsWith(QLatin1String("drawable")) && !dir.startsWith(QLatin1String("mipmap")))
        return 0;
    static const QStringList order = {QStringLiteral("ldpi"), QStringLiteral("mdpi"), QStringLiteral("hdpi"),
                                      QStringLiteral("xhdpi"), QStringLiteral("xxhdpi"), QStringLiteral("nodpi"),
                                      QStringLiteral("xxxhdpi")};
    const QStringList parts = dir.split(QLatin1Char('-'));
    for (int i = int(order.size()) - 1; i >= 0; --i)
        if (parts.contains(order.at(i)))
            return i + 2;
    return 1;
}

// Any picture as a PNG of at most kSavedSide; empty when it cannot be read.
QByteArray asPng(QByteArray data)
{
    QBuffer in(&data);
    in.open(QIODevice::ReadOnly);
    QImageReader reader(&in);
    reader.setAllocationLimit(128); // MB
    const QSize size = reader.size();
    if (!size.isValid() || size.width() > kMaxSide || size.height() > kMaxSide)
        return {};
    QImage img = reader.read();
    if (img.isNull())
        return {};
    if (qMax(img.width(), img.height()) > kSavedSide)
        img = img.scaled(kSavedSide, kSavedSide, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QByteArray out;
    QBuffer buf(&out);
    buf.open(QIODevice::WriteOnly);
    return img.save(&buf, "PNG") ? out : QByteArray();
}

QVariantList mockPacks()
{
    return {QVariantMap{{QStringLiteral("id"), QStringLiteral("line-icons-1")}, {QStringLiteral("name"), QStringLiteral("line-icons")},
                        {QStringLiteral("source"), QStringLiteral("example/line-icons")}, {QStringLiteral("count"), 12},
                        {QStringLiteral("bytes"), 184320.0}, {QStringLiteral("previews"), QStringList()}}};
}

} // namespace

IconPackService::IconPackService(QObject *parent)
    : QObject(parent)
    , m_mock(settingsapp::mockMode())
    , m_api(QStringLiteral("https://api.github.com"))
    , m_raw(QStringLiteral("https://raw.githubusercontent.com"))
{
    connect(PrefsStore::instance(), &PrefsStore::changed, this, &IconPackService::currentChanged);
    connect(this, &IconPackService::packsChanged, this, &IconPackService::currentChanged);
    if (m_mock) {
        m_packs = mockPacks();
        return;
    }
    const QString env = qEnvironmentVariable("TESSERA_ICON_PACKS");
    setRoot(env.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                                + QStringLiteral("/tessera/icon-packs")
                          : env);
}

IconPackService::~IconPackService() = default;

void IconPackService::setRoot(const QString &root)
{
    m_mock = false;
    m_root = root;
    refresh();
}

QString IconPackService::current() const
{
    const QString id = PrefsStore::instance()->value(kKey, QString()).toString();
    // A pack that is gone draws Vera's icons: say so.
    const bool there = std::any_of(m_packs.cbegin(), m_packs.cend(), [&id](const QVariant &p) {
        return p.toMap().value(QStringLiteral("id")).toString() == id;
    });
    return there ? id : QString();
}

QString IconPackService::currentName() const
{
    const QString id = current();
    for (const QVariant &p : m_packs)
        if (p.toMap().value(QStringLiteral("id")).toString() == id)
            return p.toMap().value(QStringLiteral("name")).toString();
    return QStringLiteral("Vera");
}

void IconPackService::refresh()
{
    if (m_mock)
        return;
    QVariantList packs;
    const QFileInfoList dirs = QDir(m_root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QFileInfo &dir : dirs) {
        QFile f(dir.filePath() + QStringLiteral("/pack.json"));
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QJsonObject meta = QJsonDocument::fromJson(f.read(64 * 1024)).object();
        const QFileInfoList pictures = QDir(dir.filePath()).entryInfoList({QStringLiteral("*.png"), QStringLiteral("*.svg")},
                                                                           QDir::Files, QDir::Name);
        if (pictures.isEmpty())
            continue;
        qint64 bytes = 0;
        for (const QFileInfo &p : pictures)
            bytes += p.size();
        QStringList previews;
        for (const char *app : {"org.tessera.Phone", "org.tessera.Messages", "org.tessera.Weather", "org.tessera.Settings"})
            for (const QFileInfo &p : pictures)
                if (p.completeBaseName() == QLatin1String(app))
                    previews << QUrl::fromLocalFile(p.filePath()).toString();
        packs << QVariantMap{{QStringLiteral("id"), dir.fileName()},
                             {QStringLiteral("name"), meta.value(QStringLiteral("name")).toString(dir.fileName())},
                             {QStringLiteral("source"), meta.value(QStringLiteral("source")).toString()},
                             {QStringLiteral("count"), int(pictures.size())},
                             {QStringLiteral("bytes"), double(bytes)},
                             {QStringLiteral("previews"), previews}};
    }
    if (packs != m_packs) {
        m_packs = packs;
        Q_EMIT packsChanged();
    }
}

void IconPackService::choose(const QString &id)
{
    if (id != current())
        PrefsStore::instance()->setValue(kKey, id);
}

void IconPackService::remove(const QString &id)
{
    const bool known = std::any_of(m_packs.cbegin(), m_packs.cend(), [&id](const QVariant &p) {
        return p.toMap().value(QStringLiteral("id")).toString() == id;
    });
    if (!known) // also keeps "" and ".." away from the folder
        return;
    if (current() == id)
        choose(QString());
    if (m_mock) {
        m_packs.removeIf([&id](const QVariant &p) { return p.toMap().value(QStringLiteral("id")).toString() == id; });
        Q_EMIT packsChanged();
        return;
    }
    QDir(m_root + QLatin1Char('/') + id).removeRecursively();
    refresh();
}

// ------------------------------------------------------------------ what was typed, what is in it

QString IconPackService::projectOf(const QString &source)
{
    static const QRegularExpression re(QStringLiteral(
        "\\A\\s*(?:(?:https?://)?(?:www\\.)?github\\.com/)?([A-Za-z0-9][A-Za-z0-9-]{0,38})/([A-Za-z0-9._-]{1,100}?)(?:\\.git)?(?:[/?#].*)?\\s*\\z"),
        QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(source);
    if (!m.hasMatch() || m.captured(2) == QLatin1String(".") || m.captured(2) == QLatin1String(".."))
        return {};
    return m.captured(1) + QLatin1Char('/') + m.captured(2);
}

QHash<QString, QString> IconPackService::veraPictures(const QStringList &files)
{
    static const QRegularExpression re(
        QStringLiteral("(?:\\A|/)((?:org\\.tessera|io\\.github\\.v3ai)\\.[A-Za-z0-9]+(?:-dark|-tinted)?)\\.(svg|png)\\z"));
    QHash<QString, QString> out;
    for (const QString &f : files) {
        const auto m = re.match(f);
        if (m.hasMatch() && (!out.contains(m.captured(1)) || m.captured(2) == QLatin1String("svg")))
            out.insert(m.captured(1), f);
    }
    return out;
}

QString IconPackService::appfilterPath(const QStringList &files)
{
    QString best;
    for (const QString &f : files) {
        if (f != QLatin1String("appfilter.xml") && !f.endsWith(QLatin1String("/appfilter.xml")))
            continue;
        if (best.isEmpty() || f.size() < best.size())
            best = f;
    }
    return best;
}

QHash<QString, QString> IconPackService::androidPictures(const QStringList &files, const QByteArray &appfilter)
{
    // <item component="ComponentInfo{package/activity}" drawable="name" />: the first one per package.
    QHash<QString, QString> drawables;
    QXmlStreamReader xml(appfilter);
    while (!xml.atEnd()) {
        if (xml.readNext() != QXmlStreamReader::StartElement || xml.name() != QLatin1String("item"))
            continue;
        const QString component = xml.attributes().value(QLatin1String("component")).toString();
        const QString drawable = xml.attributes().value(QLatin1String("drawable")).toString();
        const qsizetype open = component.indexOf(QLatin1Char('{')), slash = component.indexOf(QLatin1Char('/'));
        if (open < 0 || slash < open || drawable.isEmpty())
            continue;
        const QString package = component.mid(open + 1, slash - open - 1);
        if (!drawables.contains(package))
            drawables.insert(package, drawable);
    }
    QHash<QString, QString> pictures; // drawable -> its largest file
    QHash<QString, int> density;
    for (const QString &f : files) {
        const int d = densityOf(f);
        const QString name = QFileInfo(f).completeBaseName();
        if (d > density.value(name, 0)) {
            density.insert(name, d);
            pictures.insert(name, f);
        }
    }
    QHash<QString, QString> out;
    QStringList used;
    for (const Counterparts &c : counterparts()) {
        for (const char *package : c.packages) {
            const QString file = pictures.value(drawables.value(QLatin1String(package)));
            if (file.isEmpty())
                continue;
            if (!used.contains(file)) {
                used << file;
                out.insert(QLatin1String(c.app), file);
            }
            break; // the pack's answer for this app is another app's picture: keep Vera's own
        }
    }
    return out;
}

// ------------------------------------------------------------------ download

void IconPackService::install(const QString &source)
{
    if (m_busy)
        return;
    m_project = projectOf(source);
    if (m_project.isEmpty()) {
        setError(QStringLiteral("Enter a GitHub project, such as owner/name."));
        return;
    }
    setError(QString());
    m_busy = true;
    ++m_run;
    Q_EMIT busyChanged();
    if (m_mock) {
        QTimer::singleShot(300, this, [this, run = m_run] {
            if (run != m_run)
                return;
            if (m_project.endsWith(QLatin1String("/missing"))) {
                finish(QStringLiteral("There is no such project on GitHub."));
                return;
            }
            const QString name = m_project.section(QLatin1Char('/'), 1);
            m_packs.removeIf([&name](const QVariant &p) { return p.toMap().value(QStringLiteral("name")).toString() == name; });
            m_packs << QVariantMap{{QStringLiteral("id"), name + QStringLiteral("-2")}, {QStringLiteral("name"), name},
                                   {QStringLiteral("source"), m_project}, {QStringLiteral("count"), 11},
                                   {QStringLiteral("bytes"), 202752.0}, {QStringLiteral("previews"), QStringList()}};
            Q_EMIT packsChanged();
            choose(name + QStringLiteral("-2"));
            finish(QString());
        });
        return;
    }
    m_files.clear();
    QUrl listing = m_api;
    listing.setPath(QStringLiteral("/repos/") + m_project + QStringLiteral("/git/trees/HEAD"));
    listing.setQuery(QStringLiteral("recursive=1"));
    get(listing, kMaxListing, QStringLiteral("There is no such project on GitHub."), [this](const QByteArray &data) {
        QStringList files;
        const QJsonArray tree = QJsonDocument::fromJson(data).object().value(QStringLiteral("tree")).toArray();
        for (const QJsonValue &e : tree)
            if (e[QStringLiteral("type")].toString() == QLatin1String("blob"))
                files << e[QStringLiteral("path")].toString();
        const QHash<QString, QString> own = veraPictures(files);
        if (!own.isEmpty()) {
            fetchPictures(own);
            return;
        }
        const QString appfilter = appfilterPath(files);
        if (appfilter.isEmpty()) {
            finish(QStringLiteral("This project is not an icon pack."));
            return;
        }
        get(fileUrl(appfilter), kMaxAppfilter, QStringLiteral("The icon pack is incomplete."),
            [this, files](const QByteArray &xml) { fetchPictures(androidPictures(files, xml)); });
    });
}

QUrl IconPackService::fileUrl(const QString &path) const
{
    QUrl url = m_raw;
    url.setPath(QLatin1Char('/') + m_project + QStringLiteral("/HEAD/") + path, QUrl::DecodedMode);
    return url;
}

void IconPackService::get(const QUrl &url, qint64 maxBytes, const QString &missing, Done done)
{
    if (!m_net) {
        m_net = new QNetworkAccessManager(this);
        m_net->setTransferTimeout(20000);
    }
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("vera-settings"));
    QNetworkReply *reply = m_net->get(req);
    m_replies << reply;
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply, maxBytes](qint64 got, qint64 total) {
        if (got > maxBytes || total > maxBytes)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, missing, done, run = m_run] {
        reply->deleteLater();
        if (run != m_run || !m_busy)
            return; // cancelled, or another file of this pack failed
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (reply->error() == QNetworkReply::NoError)
            done(reply->readAll());
        else if (status == 404)
            finish(missing);
        else if (status == 403 || status == 429)
            finish(QStringLiteral("GitHub is busy. Try again in an hour."));
        else
            finish(QStringLiteral("The icon pack could not be downloaded. Check the connection and try again."));
    });
}

void IconPackService::fetchPictures(const QHash<QString, QString> &pictures)
{
    if (pictures.isEmpty()) {
        finish(QStringLiteral("This icon pack has no icons for Vera's apps."));
        return;
    }
    m_left = int(pictures.size());
    for (auto it = pictures.cbegin(); it != pictures.cend(); ++it) {
        const QString app = it.key();
        const bool svg = it.value().endsWith(QLatin1String(".svg"));
        get(fileUrl(it.value()), kMaxPicture, QStringLiteral("The icon pack is incomplete."), [this, app, svg](const QByteArray &data) {
            const QByteArray picture = svg ? (data.contains("<svg") ? data : QByteArray()) : asPng(data);
            if (!picture.isEmpty())
                m_files.insert(app + (svg ? QStringLiteral(".svg") : QStringLiteral(".png")), picture);
            if (--m_left == 0)
                save();
        });
    }
}

void IconPackService::save()
{
    if (m_files.isEmpty()) {
        finish(QStringLiteral("The icons of this pack cannot be read."));
        return;
    }
    const QString name = m_project.section(QLatin1Char('/'), 1);
    QStringList names = m_files.keys();
    names.sort();
    // The contents are part of the id: the shell caches icons by it, so a newer version needs a new one.
    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(m_project.toUtf8());
    for (const QString &n : std::as_const(names)) {
        hash.addData(n.toUtf8());
        hash.addData(m_files.value(n));
    }
    QString slug = name;
    slug.replace(QRegularExpression(QStringLiteral("\\A[^A-Za-z0-9]+")), QString());
    const QString id = (slug.isEmpty() ? QStringLiteral("pack") : slug) + QLatin1Char('-')
        + QString::fromLatin1(hash.result().toHex().left(10));

    const QString failed = QStringLiteral("The icon pack could not be saved. Is the storage full?");
    const QString target = m_root + QLatin1Char('/') + id;
    if (!QFileInfo::exists(target + QStringLiteral("/pack.json"))) {
        QDir().mkpath(m_root);
        QTemporaryDir tmp(m_root + QStringLiteral("/.new-XXXXXX")); // hidden: never listed
        if (!tmp.isValid()) {
            finish(failed);
            return;
        }
        m_files.insert(QStringLiteral("pack.json"),
                       QJsonDocument(QJsonObject{{QStringLiteral("name"), name}, {QStringLiteral("source"), m_project}}).toJson());
        for (auto it = m_files.cbegin(); it != m_files.cend(); ++it) {
            QFile f(tmp.filePath(it.key()));
            if (!f.open(QIODevice::WriteOnly) || f.write(it.value()) != it.value().size() || !f.flush()) {
                finish(failed);
                return;
            }
        }
        QDir(target).removeRecursively();
        if (!QDir().rename(tmp.path(), target)) {
            finish(failed);
            return;
        }
        tmp.setAutoRemove(false);
    }
    // Older versions of the same project make room.
    QStringList old;
    for (const QVariant &p : std::as_const(m_packs)) {
        const QVariantMap m = p.toMap();
        if (m.value(QStringLiteral("source")).toString() == m_project && m.value(QStringLiteral("id")).toString() != id)
            old << m.value(QStringLiteral("id")).toString();
    }
    refresh();
    choose(id);
    for (const QString &o : std::as_const(old))
        remove(o);
    finish(QString());
}

void IconPackService::cancel()
{
    if (m_busy)
        finish(QString());
}

void IconPackService::finish(const QString &error)
{
    ++m_run;
    m_busy = false;
    const QList<QPointer<QNetworkReply>> replies = std::exchange(m_replies, {});
    for (const QPointer<QNetworkReply> &r : replies)
        if (r && r->isRunning())
            r->abort();
    m_files.clear();
    setError(error);
    Q_EMIT busyChanged();
    Q_EMIT finished(error.isEmpty());
}

void IconPackService::setError(const QString &error)
{
    if (m_error == error)
        return;
    m_error = error;
    Q_EMIT errorChanged();
}

void IconPackService::mockReset()
{
    if (!m_mock)
        return;
    cancel();
    PrefsStore::instance()->remove(kKey);
    m_packs = mockPacks();
    setError(QString());
    Q_EMIT packsChanged();
}
