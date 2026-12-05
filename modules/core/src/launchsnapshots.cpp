// SPDX-License-Identifier: GPL-3.0-or-later
#include "launchsnapshots.h"
#include "appwindowmodel.h"
#include "shellstate.h"

#include "readbackgate.h"
#include "session.h"

#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QUrlQuery>

namespace {
QString keyOf(const QString &appId, bool dark)
{
    // Desktop ids are file names already; anything else cannot leave the directory.
    QString safe = appId;
    static const QRegularExpression bad(QStringLiteral("[^A-Za-z0-9._-]"));
    safe.replace(bad, QStringLiteral("_"));
    if (safe.startsWith(QLatin1Char('.')))
        safe.prepend(QLatin1Char('_'));
    return safe + (dark ? QStringLiteral("-dark") : QStringLiteral("-light"));
}
}

LaunchSnapshots *LaunchSnapshots::instance()
{
    static LaunchSnapshots *self = new LaunchSnapshots(QCoreApplication::instance());
    return self;
}

LaunchSnapshots *LaunchSnapshots::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

LaunchSnapshots::LaunchSnapshots(QObject *parent)
    : QObject(parent)
    , m_enabled(qgetenv("TESSERA_LAUNCH_SNAPSHOTS") != "0")
{
}

void LaunchSnapshots::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    Q_EMIT enabledChanged();
    ++m_revision;
    Q_EMIT revisionChanged();
}

QString LaunchSnapshots::directory() const
{
    if (!m_dir.isEmpty())
        return m_dir;
    const Session *session = Session::instance();
    if (session->ephemeral() || session->mock()) {
        auto *self = const_cast<LaunchSnapshots *>(this);
        self->m_temp = new QTemporaryDir(QDir::tempPath() + QStringLiteral("/tessera-launch-XXXXXX"));
        m_dir = m_temp->path();
        connect(qApp, &QCoreApplication::aboutToQuit, self, [self] {
            self->flush();
            delete self->m_temp;
            self->m_temp = nullptr;
            self->m_dir.clear();
            self->m_known.clear();
        });
    } else {
        m_dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/tessera/launch");
        QDir().mkpath(m_dir);
        QFile::setPermissions(m_dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    }
    return m_dir;
}

QString LaunchSnapshots::path(const QString &appId, bool dark) const
{
    return directory() + QLatin1Char('/') + keyOf(appId, dark) + QStringLiteral(".jpg");
}

bool LaunchSnapshots::has(const QString &appId, bool dark) const
{
    if (!m_enabled || appId.isEmpty())
        return false;
    const QString key = keyOf(appId, dark);
    if (!m_known.contains(key)) // first question about this app: look on disk once
        m_known.insert(key, QFileInfo::exists(path(appId, dark)) ? 0 : -1);
    return m_known.value(key) >= 0;
}

QUrl LaunchSnapshots::source(const QString &appId, bool dark) const
{
    if (!has(appId, dark))
        return {};
    QUrl url = QUrl::fromLocalFile(path(appId, dark));
    // A rewritten file is a new source for Image (its cache is keyed by URL).
    url.setFragment(QString::number(m_known.value(keyOf(appId, dark))));
    return url;
}

bool LaunchSnapshots::capture(QQuickItem *item, const QString &appId, bool dark, int windowId)
{
    if (!m_enabled || !item || !item->window() || appId.isEmpty() || item->width() < 1 || item->height() < 1)
        return false;
    // The picture is taken when the shell is at rest (no finger down, nothing animating): the
    // readback stalls the render thread, and an app that was just sent home is still being
    // zoomed away. An item that is gone by then is not worth a picture, the next cold start takes it again.
    ReadbackGate *gate = ReadbackGate::instance();
    gate->watch(item->window());
    QPointer<QQuickItem> guard(item);
    gate->runWhenIdle(QStringLiteral("launchsnapshot:") + keyOf(appId, dark), [this, guard, appId, dark, windowId] {
        QQuickItem *it = guard;
        if (!m_enabled || !it || !it->window() || it->width() < 1 || it->height() < 1)
            return;
        // The request was made some time ago (up to the gate's starvation limit): what is on
        // screen now may be another app, the lock screen or the other appearance.
        auto *shell = ShellState::instance();
        if (shell->property("locked").toBool() || shell->property("switcherOpen").toBool()
            || shell->property("darkMode").toBool() != dark)
            return;
        if (windowId >= 0) {
            auto *windows = AppWindowModel::instance();
            if (windows->activeWindowId() != windowId
                || windows->window(windowId).value(QStringLiteral("appId")).toString() != appId)
                return;
        }
        // Half the device resolution: a quarter of the pixels to grab, write and decode, and it
        // is on screen for a fraction of a second, mostly while it is still zooming.
        const qreal dpr = it->window()->effectiveDevicePixelRatio();
        const QSize size = (it->size() * dpr / 2).toSize().expandedTo(QSize(1, 1));
        ReadbackGate::instance()->noteReadback();
        const QSharedPointer<QQuickItemGrabResult> grab = it->grabToImage(size);
        if (!grab)
            return;
        connect(grab.data(), &QQuickItemGrabResult::ready, this, [this, grab, appId, dark] {
            if (!grab->image().isNull())
                store(appId, dark, grab->image());
        });
    });
    return true;
}

void LaunchSnapshots::store(const QString &appId, bool dark, const QImage &image)
{
    if (!m_enabled || appId.isEmpty() || image.isNull())
        return;
    const QString file = path(appId, dark);
    ++m_pending;
    QThreadPool::globalInstance()->start([this, file, image, appId, dark] {
        QSaveFile out(file);
        bool ok = out.open(QIODevice::WriteOnly);
        if (ok) {
            out.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
            ok = image.convertToFormat(QImage::Format_RGB888).save(&out, "JPG", 82) && out.commit();
        }
        QMetaObject::invokeMethod(this, [this, ok, appId, dark] {
            --m_pending;
            if (!ok)
                return;
            m_known.insert(keyOf(appId, dark), ++m_revision);
            Q_EMIT revisionChanged();
            Q_EMIT stored(appId, dark);
        }, Qt::QueuedConnection);
    });
}

void LaunchSnapshots::flush()
{
    while (m_pending > 0)
        QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 50);
}

void LaunchSnapshots::remove(const QString &appId)
{
    for (bool dark : {false, true}) {
        QFile::remove(path(appId, dark));
        m_known.insert(keyOf(appId, dark), -1);
    }
    ++m_revision;
    Q_EMIT revisionChanged();
}

void LaunchSnapshots::clear()
{
    flush();
    QDir dir(directory());
    const QStringList files = dir.entryList({QStringLiteral("*.jpg")}, QDir::Files);
    for (const QString &f : files)
        dir.remove(f);
    m_known.clear();
    ++m_revision;
    Q_EMIT revisionChanged();
}
