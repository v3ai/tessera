// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <functional>

// One launchable Android app (docs/specs/android.md section 6).
struct AndroidApp {
    QString packageName;  // "org.fdroid.fdroid"
    QString label;        // "F-Droid"
    QString desktopId;    // "waydroid.org.fdroid.fdroid"
    QString icon;         // icon name or absolute path ("" = none)
    QString color;        // mock tile colour ("" for real apps)
    bool operator==(const AndroidApp &o) const
    {
        return packageName == o.packageName && label == o.label && desktopId == o.desktopId && icon == o.icon
            && color == o.color;
    }
};

// What runs Android: Waydroid on the device (WaydroidBackend) or a fake state
// machine for tests and screenshots (MockAndroidBackend). The backend owns the
// state; AndroidService adds launch/idle/queue policy and the D-Bus surface.
//
// States: "unsupported" | "not-installed" | "installing" | "stopped" | "starting" | "running" | "error".
// Session operations (launchApp, installApk, removeApp) are only called by the
// service while the state is "running".
class AndroidBackend : public QObject
{
    Q_OBJECT

public:
    using Done = std::function<void(bool ok, const QString &message)>;

    explicit AndroidBackend(QObject *parent = nullptr) : QObject(parent) {}

    QString state() const { return m_state; }
    QString variant() const { return m_variant; }
    QString errorMessage() const { return m_error; }
    QList<AndroidApp> apps() const { return m_apps; }

    // Re-read the platform (executables, devices, images, session).
    virtual void probe() = 0;
    // Download and initialise the image ("vanilla" | "gapps"); progress through setupProgress.
    virtual void setup(const QString &variant) = 0;
    virtual void startSession() = 0;
    virtual void stopSession() = 0;
    virtual void launchApp(const QString &packageName) = 0;
    virtual void installApk(const QString &path, Done done) = 0;
    virtual void removeApp(const QString &packageName, Done done) = 0;
    // The shell is quitting: end what we started, do not wait.
    virtual void shutdown() {}
    // The app store APK to install into Android ("" = none there): the one the system image
    // package carries, or the one a setup downloaded.
    virtual QString storeApk() const { return QString(); }
    // The Android system images are part of the installed system (tessera-android-images):
    // setup("vanilla") needs no download.
    virtual bool bundledImages() const { return false; }
    // Is `packageName` installed in the running Android? The launcher list cannot tell while the
    // store's placeholder launcher (ensureLauncher) is there. Default: what apps() says.
    virtual void queryPackage(const QString &packageName, std::function<void(bool installed)> done)
    {
        bool found = false;
        for (const AndroidApp &a : m_apps)
            found = found || a.packageName == packageName;
        done(found);
    }
    // Make sure a launcher for `packageName` exists before Android has installed the app (the
    // bundled store: on the home screen from the first boot, installed when first opened).
    virtual void ensureLauncher(const QString &packageName, const QString &label)
    {
        Q_UNUSED(packageName)
        Q_UNUSED(label)
    }

Q_SIGNALS:
    void stateChanged();
    void variantChanged();
    void errorMessageChanged();
    void setupProgress(int percent, const QString &message);
    // While the state is "starting": how far the boot is (0..100, an estimate that only moves
    // forward) and what is happening.
    void startProgress(int percent, const QString &message);
    void appsChanged();

protected:
    void setState(const QString &state, const QString &error = QString())
    {
        const bool errChanged = m_error != error;
        m_error = error;
        if (errChanged)
            Q_EMIT errorMessageChanged();
        if (m_state == state)
            return;
        m_state = state;
        Q_EMIT stateChanged();
    }
    void setVariant(const QString &variant)
    {
        if (m_variant == variant)
            return;
        m_variant = variant;
        Q_EMIT variantChanged();
    }
    void setApps(const QList<AndroidApp> &apps)
    {
        if (m_apps == apps)
            return;
        m_apps = apps;
        Q_EMIT appsChanged();
    }

private:
    QString m_state = QStringLiteral("unsupported");
    QString m_variant;
    QString m_error;
    QList<AndroidApp> m_apps;
};
