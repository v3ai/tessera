// SPDX-License-Identifier: GPL-3.0-or-later
#include "appimageservice.h"

#include "appimagestore.h"
#include "common.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>
#include <algorithm>

namespace {

QVariantList mockApps()
{
    return {
        QVariantMap{{QStringLiteral("id"), QStringLiteral("io.example.Music")}, {QStringLiteral("name"), QStringLiteral("music")},
                    {QStringLiteral("version"), QStringLiteral("1.4.22")}, {QStringLiteral("icon"), QString()},
                    {QStringLiteral("bytes"), 232556089.0}, {QStringLiteral("arch"), QStringLiteral("aarch64")}},
        QVariantMap{{QStringLiteral("id"), QStringLiteral("org.example.Sketch")}, {QStringLiteral("name"), QStringLiteral("Sketch Pad")},
                    {QStringLiteral("version"), QString()}, {QStringLiteral("icon"), QString()},
                    {QStringLiteral("bytes"), 48300000.0}, {QStringLiteral("arch"), QStringLiteral("aarch64")}},
    };
}

} // namespace

AppImageService::AppImageService(QObject *parent) : QObject(parent), m_mock(settingsapp::mockMode())
{
    if (m_mock) {
        m_apps = mockApps();
        return;
    }
    m_root = AppImageStore().root();
    m_tool = qEnvironmentVariable("TESSERA_APPIMAGE_TOOL");
    if (m_tool.isEmpty())
        m_tool = QStandardPaths::findExecutable(QStringLiteral("tessera-appimage"), {QCoreApplication::applicationDirPath()});
    if (m_tool.isEmpty())
        m_tool = QStringLiteral("tessera-appimage");
    refresh();
    watch();
}

void AppImageService::watch()
{
    m_watcher = new QFileSystemWatcher(this);
    // The root may not exist before the first install: watch its parent until it does.
    auto rewatch = [this] {
        const QStringList old = m_watcher->directories();
        if (!old.isEmpty())
            m_watcher->removePaths(old);
        QDir().exists(m_root) ? m_watcher->addPath(m_root) : m_watcher->addPath(QFileInfo(m_root).absolutePath());
    };
    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this, rewatch] {
        rewatch();
        refresh();
    });
    QDir().mkpath(QFileInfo(m_root).absolutePath());
    rewatch();
}

void AppImageService::refresh()
{
    if (m_mock)
        return;
    QVariantList apps;
    const QList<QJsonObject> all = AppImageStore().list();
    for (const QJsonObject &m : all) {
        apps << QVariantMap{{QStringLiteral("id"), m.value(QStringLiteral("id")).toString()},
                            {QStringLiteral("name"), m.value(QStringLiteral("name")).toString()},
                            {QStringLiteral("version"), m.value(QStringLiteral("version")).toString()},
                            {QStringLiteral("icon"), m.value(QStringLiteral("icon")).toString()},
                            {QStringLiteral("bytes"), m.value(QStringLiteral("bytes")).toDouble()},
                            {QStringLiteral("arch"), m.value(QStringLiteral("arch")).toString()}};
    }
    std::sort(apps.begin(), apps.end(), [](const QVariant &a, const QVariant &b) {
        return QString::localeAwareCompare(a.toMap().value(QStringLiteral("name")).toString().toCaseFolded(),
                                           b.toMap().value(QStringLiteral("name")).toString().toCaseFolded()) < 0;
    });
    if (apps != m_apps) {
        m_apps = apps;
        Q_EMIT appsChanged();
    }
}

bool AppImageService::remove(const QString &id)
{
    if (!m_busy.isEmpty())
        return false;
    const bool known = std::any_of(m_apps.cbegin(), m_apps.cend(),
                                   [&id](const QVariant &a) { return a.toMap().value(QStringLiteral("id")).toString() == id; });
    if (!known)
        return false;
    m_busy = id;
    Q_EMIT busyChanged();
    if (m_mock) {
        QTimer::singleShot(300, this, [this, id] {
            QVariantList left;
            for (const QVariant &a : std::as_const(m_apps))
                if (a.toMap().value(QStringLiteral("id")).toString() != id)
                    left << a;
            m_apps = left;
            Q_EMIT appsChanged();
            finish(id, true, QString());
        });
        return true;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, id](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        const bool ok = status == QProcess::NormalExit && code == 0;
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed().section(QLatin1Char('\n'), -1);
        refresh();
        finish(id, ok, ok ? QString() : (err.isEmpty() ? QStringLiteral("The app could not be deleted.") : err));
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, id](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        proc->deleteLater();
        finish(id, false, QStringLiteral("tessera-appimage could not be started."));
    });
    proc->start(m_tool, {QStringLiteral("remove"), id});
    return true;
}

void AppImageService::finish(const QString &id, bool ok, const QString &message)
{
    m_busy.clear();
    Q_EMIT busyChanged();
    Q_EMIT removed(id, ok, message);
}

void AppImageService::mockReset()
{
    if (!m_mock)
        return;
    m_apps = mockApps();
    Q_EMIT appsChanged();
}
