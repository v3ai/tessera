// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QImage>
#include <QObject>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QQuickItem;
class QTemporaryDir;

// Launch images: a picture of each app's first screen, taken once the app has settled after a
// cold start, shown by the launch splash the next time the app is started, until its first
// real frame replaces it. The app seems to be there the moment its icon is tapped.
//
//   capture(item, appId, dark)   grab `item` (the app's surface view) and store it
//   source(appId, dark)          file URL of the stored image, empty if there is none
//
// One image per app and appearance (light / dark), half the device resolution, JPEG, written
// off the GUI thread to $XDG_CACHE_HOME/tessera/launch/ (mode 0600, directory 0700): the
// images show what the app showed, so they are as private as the app's own data and never
// leave the user's cache. remove(appId) forgets an app (uninstall), clear() everything.
// Under TESSERA_EPHEMERAL / mock they live in a temporary directory that goes with the shell.
// `enabled` (TESSERA_LAUNCH_SNAPSHOTS=0 turns it off) makes capture a no-op and source empty.
class LaunchSnapshots : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // Bumps whenever an image was stored or removed (bindings on source() re-evaluate).
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    static LaunchSnapshots *instance();
    static LaunchSnapshots *create(QQmlEngine *, QJSEngine *);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    int revision() const { return m_revision; }

    Q_INVOKABLE QUrl source(const QString &appId, bool dark) const;
    Q_INVOKABLE bool has(const QString &appId, bool dark) const;
    // False when nothing was grabbed (disabled, no item, no window, empty app id).
    // The picture is taken later, when the shell is at rest, and only if
    // the shell is not locked / in the switcher, `dark` still matches the appearance and, with
    // `windowId` >= 0, that window is still the active one and still belongs to `appId`.
    Q_INVOKABLE bool capture(QQuickItem *item, const QString &appId, bool dark, int windowId = -1);
    // Store an image directly (tests; capture() ends here).
    void store(const QString &appId, bool dark, const QImage &image);
    Q_INVOKABLE void remove(const QString &appId);
    Q_INVOKABLE void clear();
    QString directory() const;
    // Tests: wait until pending writes are on disk.
    void flush();

Q_SIGNALS:
    void enabledChanged();
    void revisionChanged();
    void stored(const QString &appId, bool dark);

private:
    explicit LaunchSnapshots(QObject *parent = nullptr);
    QString path(const QString &appId, bool dark) const;

    bool m_enabled = true;
    int m_revision = 0;
    mutable QString m_dir;
    QTemporaryDir *m_temp = nullptr;
    // What is on disk: key -> revision of its last write (cache busting for Image).
    mutable QHash<QString, int> m_known;
    int m_pending = 0;
};
