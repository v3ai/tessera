// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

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

    // Back to a fresh state (tests): "" reads TESSERA_MOCK_ANDROID again.
    void reset(const QString &state);

    int stepMs = 300;
    int bootMs = 1500;
    QString failNext;
    // Tests: with a path here a setup leaves the app store to be installed from it (like the
    // real helper), instead of Android coming with F-Droid already in it.
    QString storeApkPath;

    static QList<AndroidApp> fakeApps();

private:
    void step();
    QString takeFailure();

    QTimer m_setupTimer;
    QTimer m_bootTimer;
    int m_percent = 0;
    QString m_pendingVariant;
};
