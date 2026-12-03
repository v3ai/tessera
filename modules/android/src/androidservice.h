// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QDBusContext>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>
#include <functional>

#include "androidbackend.h"

class QQmlEngine;
class QJSEngine;
class AndroidAdaptor;
class MockAndroidBackend;

// Android apps through Waydroid (docs/specs/android.md). QML singleton `Android`;
// owns org.tessera.Android1 at /org/tessera/Android1 on the session bus (not in
// mock mode). Policy on top of the backend:
//  - with the Android images in the system (tessera-android-images) nothing has to be set up
//    by the user: Waydroid is initialised at first boot, and if that did not happen the service
//    runs the same offline setup by itself once per session;
//  - the bundled store (F-Droid) has a launcher from the start and is installed into Android
//    the first time Android runs; opening it before that installs it first, then opens it;
//  - `enabled` (Settings) off: no session, launches are refused with a sentence;
//  - an Android app launch (AppModel `launched("waydroid.<pkg>")` or launchApp())
//    starts the session and keeps a pending launch for the splash;
//  - installApk/removeApp wait (queued, one at a time) for a running session;
//  - the session stops after idleStopMs without Android windows.
class AndroidService : public QObject, protected QDBusContext
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Android)
    QML_SINGLETON
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString variant READ variant NOTIFY variantChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorMessageChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(bool available READ available NOTIFY stateChanged)   // state != "unsupported"
    Q_PROPERTY(bool installed READ installed NOTIFY stateChanged)   // set up (stopped/starting/running/error with a variant)
    Q_PROPERTY(bool running READ running NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)             // installing or starting
    Q_PROPERTY(int setupPercent READ setupPercent NOTIFY setupProgressChanged)
    // Android apps are turned on (default; remembered). Off stops Android and refuses launches.
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // The Android system is part of the installed system: "vanilla" needs no download.
    Q_PROPERTY(bool bundled READ bundled NOTIFY stateChanged)
    // While starting: boot progress 0..100 (an estimate from the last boot) and what happens.
    Q_PROPERTY(int startPercent READ startPercent NOTIFY startProgressChanged)
    Q_PROPERTY(QString startMessage READ startMessage NOTIFY startProgressChanged)
    // The bundled app store: "" (nothing to do) | "installing" | "installed" | "failed".
    Q_PROPERTY(QString storeState READ storeState NOTIFY storeStateChanged)
    Q_PROPERTY(QString setupMessage READ setupMessage NOTIFY setupProgressChanged)
    Q_PROPERTY(QString storePackageName READ storePackage CONSTANT)
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)
    Q_PROPERTY(int appCount READ appCount NOTIFY appsChanged)
    Q_PROPERTY(int windowCount READ windowCount NOTIFY windowCountChanged)
    Q_PROPERTY(QString pendingLaunch READ pendingLaunch NOTIFY pendingLaunchChanged)
    Q_PROPERTY(QString pendingLabel READ pendingLabel NOTIFY pendingLaunchChanged)
    Q_PROPERTY(bool launchPending READ launchPending NOTIFY pendingLaunchChanged)
    Q_PROPERTY(int idleStopMs READ idleStopMs WRITE setIdleStopMs NOTIFY idleStopMsChanged)
    Q_PROPERTY(bool idleTimerActive READ idleTimerActive NOTIFY idleTimerActiveChanged)
    Q_PROPERTY(int queuedOperations READ queuedOperations NOTIFY queuedOperationsChanged)
    Q_PROPERTY(bool onBus READ onBus NOTIFY onBusChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    // Mock backend knobs (no effect on the real backend).
    Q_PROPERTY(int mockStepMs READ mockStepMs WRITE setMockStepMs NOTIFY mockChanged)
    Q_PROPERTY(int mockBootMs READ mockBootMs WRITE setMockBootMs NOTIFY mockChanged)
    Q_PROPERTY(QString mockFailNext READ mockFailNext WRITE setMockFailNext NOTIFY mockChanged)

public:
    using Done = AndroidBackend::Done;

    static constexpr int kDefaultIdleStopMs = 5 * 60 * 1000;
    static constexpr int kOperationTimeoutMs = 120 * 1000;
    static constexpr int kRelaunchGraceMs = 2000;
    static constexpr int kPendingExpiryMs = 20 * 1000;

    // Takes ownership of `backend`. Tests build their own; the app uses instance().
    explicit AndroidService(AndroidBackend *backend, QObject *parent = nullptr);
    ~AndroidService() override;

    static AndroidService *instance();
    static AndroidService *create(QQmlEngine *, QJSEngine *);

    QString state() const { return m_backend->state(); }
    QString variant() const { return m_backend->variant(); }
    QString errorMessage() const { return m_backend->errorMessage(); }
    QString statusText() const;
    bool available() const { return state() != u"unsupported"; }
    bool installed() const;
    bool running() const { return state() == u"running"; }
    bool busy() const { return state() == u"installing" || state() == u"starting"; }
    int setupPercent() const { return m_setupPercent; }
    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    bool bundled() const { return m_backend->bundledImages(); }
    int startPercent() const { return m_startPercent; }
    QString startMessage() const { return m_startMessage; }
    static QString disabledText();
    QString storeState() const { return m_storeState; }
    QString setupMessage() const { return m_setupMessage; }
    QVariantList apps() const;
    int appCount() const { return int(m_backend->apps().size()); }
    int windowCount() const { return m_windowCount; }
    QString pendingLaunch() const { return m_pending; }
    QString pendingLabel() const;
    bool launchPending() const { return !m_pending.isEmpty(); }
    int idleStopMs() const { return m_idleStopMs; }
    void setIdleStopMs(int ms);
    bool idleTimerActive() const { return m_idleTimer.isActive(); }
    int queuedOperations() const { return int(m_queue.size()) + (m_opRunning ? 1 : 0); }
    bool onBus() const { return m_onBus; }
    bool mock() const { return m_mock != nullptr; }
    int mockStepMs() const;
    void setMockStepMs(int ms);
    int mockBootMs() const;
    void setMockBootMs(int ms);
    QString mockFailNext() const;
    void setMockFailNext(const QString &message);

    AndroidBackend *backend() const { return m_backend; }
    QList<AndroidApp> appList() const { return m_backend->apps(); }

    // "vanilla" | "gapps". False (and nothing happens) for other values or when unsupported/busy.
    Q_INVOKABLE bool setup(const QString &variant);
    Q_INVOKABLE void startSession();
    Q_INVOKABLE void stopSession();
    // Launch an Android app by package, starting the session first if needed.
    Q_INVOKABLE void launchApp(const QString &packageName);
    Q_INVOKABLE void cancelPendingLaunch();
    // Results arrive as operationFinished("install" | "remove", arg, ok, message).
    Q_INVOKABLE void installApk(const QString &path);
    Q_INVOKABLE void removeApp(const QString &packageName);
    Q_INVOKABLE QVariantMap app(const QString &packageName) const;
    Q_INVOKABLE void refresh();
    // Install the bundled app store (F-Droid) from the APK the setup fetched, starting Android
    // for it if needed. Happens by itself after a setup; result: operationFinished("store", ...).
    Q_INVOKABLE bool installStore();
    // The package of the bundled store, and Tessera's own artwork for an Android package
    // ("" = the app's own icon).
    static QString storePackage();
    static QString iconOverride(const QString &packageName);
    // Mock only: back to a fresh backend state ("" = TESSERA_MOCK_ANDROID / "stopped"),
    // pending launch, queue and timers cleared, idleStopMs back to the default.
    Q_INVOKABLE void mockReset(const QString &state = QString());
    // Mock only: a first boot (Android set up from the packaged images, never started; the
    // store has its launcher but is installed when Android first runs).
    Q_INVOKABLE void mockFirstBoot();
    // Mock only: installing the store takes this long (screenshots of the splash meanwhile).
    Q_INVOKABLE void mockSetInstallMs(int ms);

    void installApk(const QString &path, Done done);
    void removeApp(const QString &packageName, Done done);

    bool registerOnBus(const QDBusConnection &bus);
    void unregisterFromBus();

    static bool isAndroidAppId(const QString &appId);
    static QString packageOf(const QString &appId);

Q_SIGNALS:
    void stateChanged();
    void variantChanged();
    void errorMessageChanged();
    void statusTextChanged();
    void setupProgressChanged();
    void setupProgress(int percent, const QString &message);
    void appsChanged();
    void windowCountChanged();
    void pendingLaunchChanged();
    void idleStopMsChanged();
    void idleTimerActiveChanged();
    void queuedOperationsChanged();
    void onBusChanged();
    void mockChanged();
    void operationFinished(const QString &operation, const QString &argument, bool ok, const QString &message);
    void storeStateChanged();
    void enabledChanged();
    void startProgressChanged();
    void launchFailed(const QString &packageName, const QString &message);
    void idleStopped();

private:
    friend class AndroidAdaptor;
    struct Op {
        std::function<void(Done)> run;
        Done done;
    };
    void enqueue(Op op);
    void pump();
    void failQueue(const QString &message);
    void onBackendState();
    void onAppLaunched(const QString &appId);
    void recountWindows();
    void updateIdle();
    void setPending(const QString &packageName, bool external);
    void emitPropertiesChanged();
    QString storeMarker() const;
    void setStoreState(const QString &s);
    void considerStore();
    void markStoreDone();
    void launchHeldStore();
    void failHeldStore(const QString &message);
    void considerAutoSetup();
    void updateStoreLauncher();
    QString disabledMarker() const;

    AndroidBackend *m_backend = nullptr;
    MockAndroidBackend *m_mock = nullptr;
    QString m_lastState;
    int m_setupPercent = 0;
    QString m_setupMessage;
    int m_windowCount = 0;
    QString m_pending;
    bool m_pendingExternal = false;
    QTimer m_relaunchTimer;
    QTimer m_pendingExpiry;
    int m_idleStopMs = kDefaultIdleStopMs;
    QTimer m_idleTimer;
    QList<Op> m_queue;
    bool m_opRunning = false;
    QString m_storeState;
    bool m_storeDone = false;      // installed once (or declined): never again by ourselves
    int m_storeAttempts = 0;
    QTimer m_storeTimer;
    bool m_storeQuery = false;     // asking Android whether the store is installed
    bool m_storeHeld = false;      // the pending launch is the store's and waits for its installation
    bool m_enabled = true;
    bool m_autoSetupTried = false; // once per session
    bool m_autoSetup = false;      // the setup that runs is ours, not the user's
    int m_startPercent = 0;
    QString m_startMessage;
    QTimer m_opTimeout;
    bool m_onBus = false;
    QDBusConnection m_bus{QString()};
    AndroidAdaptor *m_adaptor = nullptr;
};
