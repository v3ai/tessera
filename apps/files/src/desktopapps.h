#pragma once
// DesktopApps - "Open With": the installed desktop applications (freedesktop .desktop files) that
// declare the file's MIME type, and launching one of them with the file.
//
// Sources: $XDG_DATA_HOME and $XDG_DATA_DIRS (applications/, first id wins), mimeapps.list in
// $XDG_CONFIG_HOME, $XDG_CONFIG_DIRS and the data dirs ([Default Applications] first,
// [Added Associations] count as handlers, [Removed Associations] hide them). Hidden=true, Terminal
// apps, a TryExec that is not installed and the Files app itself are left out.
//
// TESSERA_MOCK=1: a fixed set of generic apps written to a temp dir, and launches are recorded
// (lastLaunch) instead of started.
#include <QObject>
#include <QStringList>
#include <QTemporaryDir>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>
#include <memory>

class DesktopApps : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString lastLaunch READ lastLaunch NOTIFY launched)

public:
    explicit DesktopApps(QObject *parent = nullptr);

    struct Entry {
        QString id;            // "org.example.Viewer.desktop" without ".desktop"
        QString file;          // absolute path of the .desktop file
        QString name;
        QString icon;          // Icon= value
        QString exec;
        QStringList mimeTypes;
        bool hidden = false;
        bool noDisplay = false;
        bool terminal = false;
        QString tryExec;
    };

    // The file's MIME type name ("application/pdf").
    Q_INVOKABLE QString mimeTypeOf(const QString &path) const;
    // [{id, name, icon, iconUrl, isDefault}] for the file: the default app first, then apps that
    // declare the exact type, then those taking a parent type (text/markdown -> text/plain), by name.
    Q_INVOKABLE QVariantList appsFor(const QString &path) const;
    // Starts the app with the file. False when the id is unknown or nothing could be started.
    Q_INVOKABLE bool launch(const QString &appId, const QString &path);
    QString lastLaunch() const { return m_lastLaunch; }

    // Exec= with field codes expanded for one file (freedesktop Desktop Entry spec): %f %F the path,
    // %u %U its file URL, %i "--icon <Icon>", %c the name, %k the desktop file, %% a percent;
    // deprecated codes dropped. No file code at all: the path is appended. Empty on a quoting error.
    static QStringList expandExec(const Entry &e, const QString &path);
    static Entry parseDesktopFile(const QString &file, const QString &id);

    // Test hooks: where .desktop files and mimeapps.list are looked up, and dry-run launches.
    void setDataDirs(const QStringList &dirs) { m_dataDirs = dirs; }
    void setConfigDirs(const QStringList &dirs) { m_configDirs = dirs; }
    void setDryRun(bool on) { m_dryRun = on; }
    void setOwnId(const QString &id) { m_ownId = id; }

signals:
    void launched();

private:
    QList<Entry> entries() const;
    void writeMockApps();
    static QString resolveIcon(const QString &icon, const QStringList &dataDirs);

    std::unique_ptr<QTemporaryDir> m_mockDir;
    QStringList m_dataDirs, m_configDirs;
    QString m_ownId = QStringLiteral("org.tessera.Files");
    QString m_lastLaunch;
    bool m_dryRun = false;
};
