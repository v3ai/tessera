// SPDX-License-Identifier: GPL-3.0-or-later
#include "shelllauncher.h"

#include "appmodel.h"
#include "session.h"

#include <QDir>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QUrl>

namespace {
const QString kService = QStringLiteral("org.tessera.Shell");
const QString kPath = QStringLiteral("/org/tessera/Launcher");
} // namespace

ShellLauncher::ShellLauncher(QObject *parent)
    : QObject(parent)
{
}

ShellLauncher::~ShellLauncher()
{
    unregister();
}

void ShellLauncher::setExported(bool on)
{
    if (m_exported == on)
        return;
    m_exported = on;
    Q_EMIT exportedChanged();
    updateRegistration();
}

void ShellLauncher::updateRegistration()
{
    // Mock runs (tests, screenshots, dev) never touch the developer's real bus.
    const bool want = m_exported && !Session::instance()->mock();
    if (want && !m_registered)
        registerOn(QDBusConnection::sessionBus());
    else if (!want && m_registered)
        unregister();
}

bool ShellLauncher::registerOn(const QDBusConnection &connection)
{
    unregister();
    QDBusConnection bus(connection);
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject(kPath, this, QDBusConnection::ExportScriptableSlots)) {
        qWarning("tessera: could not export %s", qPrintable(kPath));
        return false;
    }
    if (!bus.registerService(kService)) {
        qWarning("tessera: could not own %s (another shell running?)", qPrintable(kService));
        bus.unregisterObject(kPath);
        return false;
    }
    m_busName = bus.name();
    m_registered = true;
    Q_EMIT registeredChanged();
    return true;
}

void ShellLauncher::unregister()
{
    if (!m_registered)
        return;
    QDBusConnection bus(m_busName);
    if (bus.isConnected()) {
        bus.unregisterObject(kPath);
        bus.unregisterService(kService);
    }
    m_busName.clear();
    m_registered = false;
    Q_EMIT registeredChanged();
}

QString ShellLauncher::normalizedUri(const QString &uri)
{
    const QString u = uri.trimmed();
    if (u.isEmpty() || u.size() > kMaxUriLength || u.startsWith(QLatin1Char('-')))
        return {};
    for (const QChar c : u)
        if (c.unicode() < 0x20 || c.unicode() == 0x7f)
            return {};
    if (u.startsWith(QLatin1Char('/')))
        return QUrl::fromLocalFile(QDir::cleanPath(u)).toString(QUrl::FullyEncoded);
    const QUrl url(u, QUrl::StrictMode);
    if (!url.isValid() || url.scheme().isEmpty() || url.scheme().size() < 2)
        return {}; // relative paths and "C:"-style junk
    if (url.isLocalFile() && !QDir::isAbsolutePath(url.toLocalFile()))
        return {};
    return u;
}

QStringList ShellLauncher::mimeCandidates(const QString &uri)
{
    const QString u = normalizedUri(uri);
    if (u.isEmpty())
        return {};
    const QUrl url(u);
    QStringList out;
    if (!url.isLocalFile()) {
        out << QStringLiteral("x-scheme-handler/") + url.scheme().toLower();
        return out;
    }
    QMimeDatabase db;
    const QString path = url.toLocalFile();
    const QMimeType type = QFileInfo(path).isFile() ? db.mimeTypeForFile(path)
                                                    : db.mimeTypeForFile(path, QMimeDatabase::MatchExtension);
    if (!type.isValid() || type.isDefault())
        return {};
    out << type.name() << type.aliases() << type.allAncestors();
    const QString major = type.name().section(QLatin1Char('/'), 0, 0);
    out << major + QStringLiteral("/*");
    out.removeDuplicates();
    out.removeAll(QStringLiteral("application/octet-stream"));
    return out;
}

QString ShellLauncher::HandlerFor(const QString &uri)
{
    AppModel *apps = AppModel::instance();
    for (const QString &mime : mimeCandidates(uri)) {
        const QString id = apps->handlerFor(mime);
        if (!id.isEmpty())
            return id;
    }
    return {};
}

bool ShellLauncher::Launch(const QString &appId)
{
    if (appId.isEmpty() || appId.size() > 255 || AppModel::instance()->indexOf(appId) < 0)
        return false;
    Q_EMIT launchRequested(appId, QString());
    return AppModel::instance()->launch(appId);
}

bool ShellLauncher::OpenUriWith(const QString &appId, const QString &uri)
{
    const QString u = normalizedUri(uri);
    if (u.isEmpty() || appId.isEmpty() || AppModel::instance()->indexOf(appId) < 0)
        return false;
    Q_EMIT launchRequested(appId, u);
    return AppModel::instance()->launchWithUrl(appId, u);
}

QString ShellLauncher::OpenUri(const QString &uri)
{
    const QString id = HandlerFor(uri);
    if (id.isEmpty() || !OpenUriWith(id, uri))
        return {};
    return id;
}
