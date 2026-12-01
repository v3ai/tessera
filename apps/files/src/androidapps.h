#pragma once
// AndroidApps - installing an Android package (.apk) through the shell's Android service:
// org.tessera.Android1 on the session bus, object /org/tessera/Android1 (modules/android):
//   property s State   "unsupported" | "not-installed" | "installing" | "stopped" | "starting" |
//                      "running" | "error"
//   method InstallApk(s path) -> (b ok, s message);  signal StateChanged(s state)
//
// Works without the service: `available` stays false and `statusText` says why. Only one install
// runs at a time; `installing` is true meanwhile and installFinished(path, ok, message) follows.
//
// TESSERA_MOCK=1 (tests, screenshots): an in-process stand-in. State "running" (or
// $TESSERA_FAKE_ANDROID_STATE); an install takes `mockDelayMs` and fails for names containing
// "broken". $TESSERA_ANDROID_BUS points the real client at another bus (tests).
#include <QDBusConnection>
#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

#include <QDBusMessage>
class QDBusServiceWatcher;

class AndroidApps : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // "" while unknown or when the service is absent.
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    // The service exists and supports Android apps on this phone.
    Q_PROPERTY(bool available READ available NOTIFY stateChanged)
    // An APK can be handed over now (Android is set up; it starts the session itself if stopped).
    Q_PROPERTY(bool canInstall READ canInstall NOTIFY stateChanged)
    // One line for the UI: why installing is not possible, or "" when it is.
    Q_PROPERTY(QString statusText READ statusText NOTIFY stateChanged)
    Q_PROPERTY(bool installing READ installing NOTIFY installingChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    explicit AndroidApps(QObject *parent = nullptr);
    // Explicit: mock or a real client on the bus at `busAddress` ("" = session bus).
    AndroidApps(bool mock, const QString &busAddress, QObject *parent = nullptr);
    ~AndroidApps() override;

    QString state() const { return m_state; }
    bool available() const;
    bool canInstall() const;
    QString statusText() const;
    bool installing() const { return m_installing; }
    bool mock() const { return m_mock; }

    // An Android package (by name or content type).
    Q_INVOKABLE bool isApk(const QString &path) const;
    // Asynchronous; false (and no signal) when an install is running or the path is not an APK.
    Q_INVOKABLE bool install(const QString &path);

    // Mock / test hooks.
    Q_INVOKABLE void setMockState(const QString &state);
    int mockDelayMs = 900;

signals:
    void stateChanged();
    void installingChanged();
    void installFinished(const QString &path, bool ok, const QString &message);

private Q_SLOTS:
    void onStateChanged(const QString &state);
    void onPropertiesChanged(const QDBusMessage &msg);

private:
    void init(bool mock, const QString &busAddress);
    void connectService();
    void serviceGone();
    void readState();
    void setState(const QString &s);
    void finish(const QString &path, bool ok, const QString &message);

    bool m_mock = false;
    bool m_private = false;
    QString m_connName;
    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watcher = nullptr;
    QString m_state;
    bool m_installing = false;
};
