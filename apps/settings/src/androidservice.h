// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

struct AndroidApp {
    QString package;
    QString label;
    QString desktopId;
};

// What the Android Apps page needs from the Android container. Implementations: a mock (deterministic,
// TESSERA_MOCK=1) and a client of org.tessera.Android1 (session bus, exported by modules/android inside
// the shell). States: "unsupported" | "not-installed" | "installing" | "stopped" | "starting" | "running" | "error".
class AndroidBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    // false while nothing owns org.tessera.Android1 (old shell, Android support not built in).
    virtual bool available() const = 0;
    virtual QString state() const = 0;
    virtual QString variant() const = 0;        // "vanilla" | "gapps" | ""
    // Why the state is "error", as a sentence for the user ("" otherwise or when unknown).
    virtual QString error() const { return QString(); }
    // Android apps are turned on (the default). Off: Android does not run and its apps do not open.
    virtual bool enabled() const { return true; }
    virtual void setEnabled(bool) {}
    // The Android system (without Google) is part of this phone's software: "vanilla" needs no download.
    virtual bool bundled() const { return false; }
    virtual QList<AndroidApp> apps() const = 0;
    // Each answers with finished(op, ok, message); op is "setup", "start", "stop", "remove", "install".
    virtual void setup(const QString &variant) = 0;
    virtual void startSession() = 0;
    virtual void stopSession() = 0;
    virtual void removeApp(const QString &package) = 0;
    virtual void installApk(const QString &path) = 0;
    virtual void refresh() = 0;
    // Mock only: jump to a state ("absent" = the service is not on the bus).
    virtual void reset(const QString &, const QString &) {}
    // Mock only: the setup that is running, or the next one, fails with this message.
    virtual void failSetup(const QString &) {}
    // Mock only: the Android system is / is not part of the phone's software.
    virtual void setBundled(bool) {}
Q_SIGNALS:
    void changed();
    void progress(int percent, const QString &message);
    void finished(const QString &op, bool ok, const QString &message);
};

std::unique_ptr<AndroidBackend> makeMockAndroidBackend();
std::unique_ptr<AndroidBackend> makeDbusAndroidBackend();

} // namespace settingsapp

// Settings > Android Apps. Graceful when the service is absent: available is false and every call is a
// no-op answered with finished(op, false, "Android apps unavailable").
class AndroidService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString variant READ variant NOTIFY changed)
    Q_PROPERTY(bool installed READ installed NOTIFY changed)       // stopped, starting, running (or error after setup)
    Q_PROPERTY(QVariantList apps READ apps NOTIFY changed)          // [{package, label, desktopId}] by label
    Q_PROPERTY(int progress READ progress NOTIFY progressChanged)   // 0..100 while installing
    Q_PROPERTY(QString progressMessage READ progressMessage NOTIFY progressChanged)
    Q_PROPERTY(QString busy READ busy NOTIFY changed)               // the operation in flight ("" = none)
    Q_PROPERTY(QString lastError READ lastError NOTIFY changed)
    // A setup that failed and left nothing installed: lastError says why, setup() tries again.
    Q_PROPERTY(bool setupFailed READ setupFailed NOTIFY changed)
    // Android apps are on (default). setEnabled(false) stops Android and keeps it from starting.
    Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
    // The Android system without Google is part of the phone's software: setting it up needs no download.
    Q_PROPERTY(bool bundled READ bundled NOTIFY changed)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    explicit AndroidService(QObject *parent = nullptr);
    // Tests: inject a backend.
    explicit AndroidService(std::unique_ptr<settingsapp::AndroidBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    QString state() const { return m_b->available() ? m_b->state() : QString(); }
    QString variant() const { return m_b->variant(); }
    bool installed() const;
    QVariantList apps() const;
    int progress() const { return m_progress; }
    QString progressMessage() const { return m_progressMessage; }
    QString busy() const { return m_busy; }
    QString lastError() const { return !m_error.isEmpty() ? m_error : m_b->available() ? m_b->error() : QString(); }
    bool setupFailed() const { return state() == QLatin1String("error") && !installed(); }
    bool enabled() const { return m_b->enabled(); }
    bool bundled() const { return m_b->available() && m_b->bundled(); }
    bool mock() const { return m_mock; }

    Q_INVOKABLE void setup(const QString &variant);
    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void setEnabled(bool on);
    Q_INVOKABLE void removeApp(const QString &package);
    Q_INVOKABLE void installApk(const QString &path);
    Q_INVOKABLE void refresh() { m_b->refresh(); }

    // Mock only (tests, screenshots): put the fake container into a state; "absent" = no service.
    Q_INVOKABLE void mockReset(const QString &state, const QString &variant = QString());
    Q_INVOKABLE void mockFailSetup(const QString &message);
    Q_INVOKABLE void mockSetBundled(bool bundled);
    settingsapp::AndroidBackend *backendForTests() const { return m_b.get(); }

Q_SIGNALS:
    void changed();
    void progressChanged();
    void finished(const QString &op, bool ok, const QString &message);

private:
    void init();
    bool begin(const QString &op);
    std::unique_ptr<settingsapp::AndroidBackend> m_b;
    QString m_busy;
    QString m_error;
    QString m_progressMessage;
    int m_progress = 0;
    bool m_mock = false;
};
