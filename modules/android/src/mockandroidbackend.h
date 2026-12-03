// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QSet>
#include <QTimer>

#include "androidbackend.h"

// TESSERA_MOCK=1: a fake Waydroid. Initial state from TESSERA_MOCK_ANDROID
// ("unsupported" | "not-installed" | "stopped" (default) | "running"). Setup
// advances 10 % per stepMs, boot takes bootMs, launching an app opens a mock
// window "waydroid.<package>". failNext makes the next setup/start fail.
class MockAndroidBackend : public AndroidBackend
{
    Q_OBJECT

public:
    explicit MockAndroidBackend(QObject *parent = nullptr);

    void probe() override {}
    void setup(const QString &variant) override;
    void startSession() override;
    void stopSession() override;
    void launchApp(const QString &packageName) override;
    void installApk(const QString &path, Done done) override;
    void removeApp(const QString &packageName, Done done) override;
    QString storeApk() const override { return storeApkPath; }
    bool bundledImages() const override { return bundled; }
    void queryPackage(const QString &packageName, std::function<void(bool installed)> done) override;
    void ensureLauncher(const QString &packageName, const QString &label) override;
    // A phone that has just booted for the first time: Android initialised from the packaged
    // images and never started, the store's APK there but not installed yet.
    void firstBoot();
    bool isPlaceholder(const QString &packageName) const { return m_placeholders.contains(packageName); }

    // Back to a fresh state (tests): "" reads TESSERA_MOCK_ANDROID again.
    void reset(const QString &state);

    int stepMs = 300;
    int bootMs = 1500;
    int installMs = 0; // how long installing the store takes (0 = at once)
    QString failNext;
    // Tests: with a path here a setup leaves the app store to be installed from it (like the
    // real helper), instead of Android coming with F-Droid already in it.
    QString storeApkPath;
    // Tests: the Android images are part of the system (setup("vanilla") is quick and offline).
    bool bundled = false;

    static QList<AndroidApp> fakeApps();

private:
    void step();
    QString takeFailure();

    QTimer m_setupTimer;
    QTimer m_bootTimer;
    QTimer m_bootTick;
    QSet<QString> m_placeholders; // launchers written ahead of the app (ensureLauncher)
    QElapsedTimer m_bootClock;
    int m_percent = 0;
    QString m_pendingVariant;
};
