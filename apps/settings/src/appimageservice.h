// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QFileSystemWatcher;

// General > Downloaded Apps: the AppImages installed with tessera-appimage (tools/appimage; Files
// installs them). The list is read here from their meta.json files and follows installs and
// removals live; remove(id) runs `tessera-appimage remove <id>` ($TESSERA_APPIMAGE_TOOL, else
// next to this executable or on PATH), the same as the Home Screen's "Delete App".
//
// apps: [{id, name, version, icon, bytes, arch}] by name. Mock: two apps; a removal takes 300 ms.
class AppImageService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)
    Q_PROPERTY(int count READ count NOTIFY appsChanged)
    Q_PROPERTY(QString busyId READ busyId NOTIFY busyChanged)   // app being removed, "" = none

public:
    explicit AppImageService(QObject *parent = nullptr);

    QVariantList apps() const { return m_apps; }
    int count() const { return int(m_apps.size()); }
    QString busyId() const { return m_busy; }

    Q_INVOKABLE void refresh();
    // Asynchronous; false while another removal runs or for an unknown id.
    Q_INVOKABLE bool remove(const QString &id);
    // Tests: back to the two mock apps.
    Q_INVOKABLE void mockReset();

Q_SIGNALS:
    void appsChanged();
    void busyChanged();
    void removed(const QString &id, bool ok, const QString &message);

private:
    void finish(const QString &id, bool ok, const QString &message);
    void watch();

    bool m_mock = false;
    QString m_root;
    QString m_tool;
    QVariantList m_apps;
    QString m_busy;
    QFileSystemWatcher *m_watcher = nullptr;
};
