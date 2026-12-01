// SPDX-License-Identifier: GPL-3.0-or-later
#include "storageservice.h"

#include "appcatalog.h"
#include "common.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>

#include <algorithm>

namespace {

QVariantMap category(const QString &id, const QString &name, qint64 bytes, const QString &color)
{
    return {{QStringLiteral("id"), id}, {QStringLiteral("name"), name}, {QStringLiteral("bytes"), bytes}, {QStringLiteral("color"), color}};
}

StorageService::Result mockResult()
{
    StorageService::Result r;
    r.total = 128000000000LL;
    r.used = 44500000000LL;
    r.categories = {category(QStringLiteral("apps"), QStringLiteral("Apps"), 6200000000LL, QStringLiteral("blue")),
                    category(QStringLiteral("photos"), QStringLiteral("Photos"), 12800000000LL, QStringLiteral("orange")),
                    category(QStringLiteral("media"), QStringLiteral("Media"), 9400000000LL, QStringLiteral("pink")),
                    category(QStringLiteral("documents"), QStringLiteral("Documents"), 3100000000LL, QStringLiteral("green")),
                    category(QStringLiteral("system"), QStringLiteral("System"), 10600000000LL, QStringLiteral("gray")),
                    category(QStringLiteral("other"), QStringLiteral("Other"), 2400000000LL, QStringLiteral("teal"))};
    const QList<qint64> sizes = {412000000LL, 18000000LL, 1730000000LL, 2240000000LL, 96000000LL, 9000000LL, 61000000LL};
    const QStringList ids = AppCatalog::mockIds();
    for (int i = 0; i < ids.size(); ++i)
        r.apps << QVariantMap{{QStringLiteral("id"), ids[i]},
                              {QStringLiteral("name"), ids[i].section(QLatin1Char('.'), -1)},
                              {QStringLiteral("icon"), QString()},
                              {QStringLiteral("bytes"), sizes.value(i)}};
    std::sort(r.apps.begin(), r.apps.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("bytes")).toLongLong() > b.toMap().value(QStringLiteral("bytes")).toLongLong();
    });
    return r;
}

} // namespace

StorageService::StorageService(QObject *parent)
    : QObject(parent)
    , m_alive(std::make_shared<std::atomic_bool>(true))
{
}

StorageService::~StorageService()
{
    *m_alive = false;
}

qint64 StorageService::treeBytes(const QString &path)
{
    const QFileInfo root(path);
    if (!root.exists())
        return 0;
    if (!root.isDir())
        return root.size();
    qint64 sum = 0;
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::System | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        sum += it.fileInfo().size();
    }
    return sum;
}

StorageService::Input StorageService::defaultInput() const
{
    Input in;
    in.home = QDir::homePath();
    in.apps = AppCatalog::scan(QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation));
    return in;
}

StorageService::Result StorageService::compute(const Input &in)
{
    Result r;
    QStorageInfo st(in.root);
    r.total = st.bytesTotal();
    r.used = st.bytesTotal() - st.bytesAvailable();

    const QDir home(in.home);
    const auto sum = [&home](const QStringList &rel) {
        qint64 s = 0;
        for (const QString &p : rel)
            s += treeBytes(home.filePath(p));
        return s;
    };
    const qint64 photos = sum({QStringLiteral("Pictures"), QStringLiteral("DCIM")});
    const qint64 media = sum({QStringLiteral("Music"), QStringLiteral("Videos")});
    const qint64 docs = sum({QStringLiteral("Documents"), QStringLiteral("Downloads"), QStringLiteral("Desktop")});

    QStringList roots = in.dataRoots;
    if (roots.isEmpty())
        roots = {home.filePath(QStringLiteral(".local/share")), home.filePath(QStringLiteral(".cache")),
                 home.filePath(QStringLiteral(".config")), home.filePath(QStringLiteral(".var/app"))};
    qint64 appsTotal = 0;
    for (const QVariant &v : in.apps) {
        const QVariantMap a = v.toMap();
        const QString id = a.value(QStringLiteral("id")).toString();
        // Data folders named after the desktop id ("org.tessera.Notes") or its last part ("Notes").
        const QStringList names = {id, id.section(QLatin1Char('.'), -1)};
        qint64 bytes = 0;
        for (const QString &root : roots) {
            const QDir d(root);
            for (const QString &entry : d.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden))
                for (const QString &n : names)
                    if (entry.compare(n, Qt::CaseInsensitive) == 0) {
                        bytes += treeBytes(d.filePath(entry));
                        break;
                    }
        }
        appsTotal += bytes;
        QVariantMap out = a;
        out.insert(QStringLiteral("bytes"), bytes);
        r.apps << out;
    }
    std::sort(r.apps.begin(), r.apps.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("bytes")).toLongLong() > b.toMap().value(QStringLiteral("bytes")).toLongLong();
    });

    // Home on the same file system as root: what is not in home is the system.
    QStorageInfo homeFs(in.home);
    const qint64 homeBytes = treeBytes(in.home);
    const qint64 system = homeFs.rootPath() == st.rootPath() ? qMax<qint64>(0, r.used - homeBytes) : 0;
    const qint64 other = qMax<qint64>(0, r.used - system - appsTotal - photos - media - docs);
    r.categories = {category(QStringLiteral("apps"), QStringLiteral("Apps"), appsTotal, QStringLiteral("blue")),
                    category(QStringLiteral("photos"), QStringLiteral("Photos"), photos, QStringLiteral("orange")),
                    category(QStringLiteral("media"), QStringLiteral("Media"), media, QStringLiteral("pink")),
                    category(QStringLiteral("documents"), QStringLiteral("Documents"), docs, QStringLiteral("green")),
                    category(QStringLiteral("system"), QStringLiteral("System"), system, QStringLiteral("gray")),
                    category(QStringLiteral("other"), QStringLiteral("Other"), other, QStringLiteral("teal"))};
    return r;
}

void StorageService::refresh()
{
    if (settingsapp::mockMode() && !m_haveInput) {
        m_result = mockResult();
        m_ready = true;
        Q_EMIT changed();
        return;
    }
    m_ready = false;
    Q_EMIT changed();
    const Input in = m_haveInput ? m_input : defaultInput();
    const auto alive = m_alive;
    QThread *t = QThread::create([this, in, alive] {
        const Result r = compute(in);
        // Back on the main thread; the service may be gone by then.
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this, r, alive] {
            if (!*alive)
                return;
            m_result = r;
            m_ready = true;
            Q_EMIT changed();
        }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start(QThread::LowPriority);
}
