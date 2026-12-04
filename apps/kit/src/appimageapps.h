#pragma once
// AppImageApps - installing an AppImage from an app: Files (tapping one shows its card with
// "Install App", also offered in Open With) and Browser (a finished AppImage download offers
// Install). Runs `tessera-appimage install <path> --json` (tools/appimage); the shell's App
// Library and Home Screen pick the new app up by themselves.
//
// The program: $TESSERA_APPIMAGE_TOOL, else tessera-appimage next to this executable (build
// tree) or on PATH. Without it `available` is false and `statusText` says why. One install at a
// time: `installing` meanwhile, then installFinished(path, ok, message, appName).
//
// info(path) reads the AppImage's header here (no process): {appImage, arch, compatible,
// message}, so the card says at once when the file is built for another kind of computer.
//
// TESSERA_MOCK=1 (tests, screenshots): no program is run. An install takes `mockDelayMs`; it fails
// for names containing "broken"; names containing "x86_64" are built for PCs.
#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QProcess;

class AppImageApps : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool canInstall READ canInstall NOTIFY installingChanged)
    // One line for the UI: why installing is not possible, or "" when it is.
    Q_PROPERTY(QString statusText READ statusText CONSTANT)
    Q_PROPERTY(bool installing READ installing NOTIFY installingChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    explicit AppImageApps(QObject *parent = nullptr);
    AppImageApps(bool mock, const QString &tool, QObject *parent = nullptr);

    bool available() const { return m_mock || !m_tool.isEmpty(); }
    bool canInstall() const { return available() && !m_installing; }
    QString statusText() const;
    bool installing() const { return m_installing; }
    bool mock() const { return m_mock; }
    QString tool() const { return m_tool; }

    // An AppImage (by name, or by its header).
    Q_INVOKABLE bool isAppImage(const QString &path) const;
    Q_INVOKABLE QVariantMap info(const QString &path) const;
    // Asynchronous; false (and no signal) while an install runs or when the path is not an AppImage.
    Q_INVOKABLE bool install(const QString &path);

    int mockDelayMs = 900;

signals:
    void installingChanged();
    void installFinished(const QString &path, bool ok, const QString &message, const QString &appName);

private:
    void finish(const QString &path, bool ok, const QString &message, const QString &appName);
    static QString findTool();

    bool m_mock = false;
    QString m_tool;
    bool m_installing = false;
};
