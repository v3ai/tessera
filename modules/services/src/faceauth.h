// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QDBusMessage>
#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QQmlEngine;
class QJSEngine;
class QDBusServiceWatcher;

// Face unlock policy and scan orchestration (docs/specs/biometrics.md 3.5, 5, 7, 9).
//
//  - backend "mock" (TESSERA_MOCK: scripted results, mock hooks below), "engine" (tessera-faced over
//    the session bus, org.tessera.FaceEngine1) or "unavailable" (no session bus)
//  - policy (5.1): the passcode is required after a boot, 48 h without any unlock, 156 h without the
//    passcode unless face unlocked in the last 4 h, 5 failed face attempts, the power menu
//    (lockdown), face settings changes, templates of another model and a running passcode delay.
//    Clocks: CLOCK_BOOTTIME + boot id in auth-state.json (AuthState), never the wall clock
//  - triggers: screen on while locked (one automatic scan per wake), scan("tap"|"pad"); cancels on
//    screen off, unlock, a call and the power menu. A wake scan is skipped while the proximity
//    sensor reports near (Display.holdProximity keeps it claimed while locked; SV-5)
//  - engine lifecycle: Prepare() when the phone locks, Release() 30 s after an unlock
//  - enrolment for AuthService (Auth1): enrolBegin/NextScan/Commit/Cancel, progress relayed as
//    Qt signals; the mock scripts an enrolment (ticks fill over 2 s per scan, gradient preview)
//
// Registered in Registry as "FaceAuth".
class FaceAuth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool enrolled READ enrolled NOTIFY enrolledChanged)
    Q_PROPERTY(bool needsReenrol READ needsReenrol NOTIFY enrolledChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY optionsChanged)
    Q_PROPERTY(bool requireBlink READ requireBlink WRITE setRequireBlink NOTIFY optionsChanged)
    Q_PROPERTY(bool openOnMatch READ openOnMatch WRITE setOpenOnMatch NOTIFY optionsChanged)
    Q_PROPERTY(bool passcodeRequired READ passcodeRequired NOTIFY policyChanged)
    Q_PROPERTY(QString requireReason READ requireReason NOTIFY policyChanged)
    Q_PROPERTY(bool allowed READ allowed NOTIFY policyChanged)
    Q_PROPERTY(State state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY stateChanged)
    Q_PROPERTY(bool matched READ matched NOTIFY stateChanged)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY policyChanged)
    // The reason of the scan running or last run ("wake" | "event" | "tap" | "pad").
    Q_PROPERTY(QString scanReason READ scanReason NOTIFY stateChanged)
    // Mock-only test hooks (ignored by the engine backend).
    Q_PROPERTY(bool mockEnrolled READ mockEnrolled WRITE setMockEnrolled NOTIFY enrolledChanged)
    Q_PROPERTY(bool mockAvailable READ mockAvailable WRITE setMockAvailable NOTIFY availableChanged)
    Q_PROPERTY(QString mockResult MEMBER m_mockResult NOTIFY mockChanged) // match|nomatch|noface|dark|busy|hang
    Q_PROPERTY(int mockLatencyMs MEMBER m_mockLatencyMs NOTIFY mockChanged)
    // Forces `state` (screenshots): a state name ("FaceMatched") or number; "" / -1 = off.
    Q_PROPERTY(QVariant mockState READ mockState WRITE setMockState NOTIFY stateChanged)
    // Forces `requireReason` (screenshots); "" = off.
    Q_PROPERTY(QString mockRequireReason READ mockRequireReason WRITE setMockRequireReason NOTIFY policyChanged)

public:
    // Value names carry a prefix so they never shadow Item enums (AGENTS.md pitfall).
    enum State {
        FaceIdle,
        FaceScanning,
        FaceAwaitingBlink,
        FaceMatched,
        FaceFailed,
        FaceNoFace,
        FaceTooDark,
        FaceCameraBusy,
        FaceError
    };
    Q_ENUM(State)

    // Policy constants (5.1). One place to change them.
    static constexpr qint64 kIdleMaxH = 48;
    static constexpr qint64 kPasscodeMaxAgeH = 156;
    static constexpr qint64 kFaceRecentH = 4;
    static constexpr int kMaxFailures = 5;
    static constexpr int kReleaseAfterUnlockMs = 30000;

    static FaceAuth *instance();
    static FaceAuth *create(QQmlEngine *, QJSEngine *);

    QString backend() const { return m_backend; }
    bool available() const;
    bool enrolled() const;
    bool needsReenrol() const { return m_backend == QLatin1String("engine") && m_info.value(QStringLiteral("needsReenrol")).toBool(); }
    bool enabled() const;
    void setEnabled(bool on);
    bool requireBlink() const;
    void setRequireBlink(bool on);
    bool openOnMatch() const;
    void setOpenOnMatch(bool on);
    bool passcodeRequired() const { return !requireReason().isEmpty(); }
    QString requireReason() const;
    bool allowed() const;
    State state() const;
    bool scanning() const { return state() == FaceScanning || state() == FaceAwaitingBlink; }
    bool matched() const;
    int failedAttempts() const;
    QString scanReason() const { return m_scanReason; }
    bool mockEnrolled() const { return m_mockEnrolled; }
    void setMockEnrolled(bool on);
    bool mockAvailable() const { return m_mockAvailable; }
    void setMockAvailable(bool on);
    QVariant mockState() const { return m_mockState; }
    void setMockState(const QVariant &s);
    QString mockRequireReason() const { return m_mockRequireReason; }
    void setMockRequireReason(const QString &r);

    // The policy reason for the given facts (pure; 5.1). Clocks in ms of one boot; < 0 = never.
    struct Facts {
        bool sameBoot = false;       // the clocks belong to this boot
        qint64 now = 0;
        qint64 lastPasscode = -1;
        qint64 lastAny = -1;
        qint64 lastFace = -1;
        int faceFailures = 0;
        QString forced;              // "lockdown" | "settings" | ""
        bool modelMismatch = false;
        bool lockout = false;
    };
    static QString reasonFor(const Facts &f);

    // Start a scan: "wake" | "event" | "tap" | "pad". No-op unless allowed, locked and the screen is
    // on (a "wake" scan may start just before the screen turns on). Returns whether one started.
    Q_INVOKABLE bool scan(const QString &reason = QStringLiteral("tap"));
    Q_INVOKABLE void cancel();
    // The lock screen after a correct passcode: clears failures and forced reasons, stamps the
    // passcode clock, and offers the last failed scan as an adaptive template (6.9).
    Q_INVOKABLE void notePasscodeUnlock();
    // "face" | "passcode" | "none". Unlocks without a note are inferred (matched -> face, passcode set
    // -> passcode, else none).
    Q_INVOKABLE void noteUnlock(const QString &method);
    // "lockdown" | "settings" (until the next passcode unlock).
    Q_INVOKABLE void requirePasscode(const QString &reason);
    // Tests: fix CLOCK_BOOTTIME and the boot id (ms < 0 / "" restore the real ones).
    Q_INVOKABLE void setClockForTesting(double ms, const QString &bootId);
    // Tests: back to defaults (mock hooks, state, options, AuthState cleared).
    Q_INVOKABLE void resetForTesting();
    // Re-read the policy (time passes; called on lock/wake and every minute while locked).
    Q_INVOKABLE void refresh();

    // Engine client. Tests point it at a private bus; AuthService uses the same connection so the
    // engine sees the Auth1 owner as the caller.
    void setBus(const QDBusConnection &bus);
    // Tests: drive the engine client although the session is mock ("" = back to the default).
    void setBackendForTesting(const QString &backend);
    QDBusConnection bus() const { return m_bus; }
    QVariantMap engineInfo() const { return m_info; }
    void refreshInfo();

    // What to ask the engine when the phone locks (it starts the daemon): nothing unless the user
    // turned face unlock on; GetInfo while nothing is known yet; Prepare when enrolled.
    enum EngineAction { EngineNothing, EngineGetInfo, EnginePrepare };
    // prewarm = face.prewarm (LiveSettings, a performance-tier default): off, the engine is not
    // prepared at lock and starts with the first scan instead (less memory and CPU while locked).
    static EngineAction wakeAction(bool enabled, bool haveInfo, bool enrolled, bool prewarm = true);

    // Enrolment (AuthService). The callback gets the session id (0 = refused, error says why:
    // "unavailable" | "busy" | "notEnrolled" | "engine").
    void enrolBegin(const QString &previewDest, bool alternate,
                    std::function<void(uint session, const QString &error)> done);
    void enrolNextScan(uint session);
    void enrolCommit(uint session);
    void enrolCancel(uint session);
    uint enrolSession() const { return m_enrolSession; }
    // Deletes the templates and turns face unlock off (ResetFace, passcode turned off).
    void resetFace();

Q_SIGNALS:
    void availableChanged();
    void enrolledChanged();
    void optionsChanged();
    void policyChanged();
    void stateChanged();
    void mockChanged();
    void scanFinished(const QString &result);
    void enrolProgress(uint session, uint scan, const QByteArray &ticks72, const QString &guidance,
                       const QRectF &faceBox);
    void enrolPreview(uint session, const QByteArray &jpeg);
    void enrolFinished(uint session, bool ok, const QString &reason);
    // Anything Auth1 GetState reports changed.
    void authStateChanged();

private Q_SLOTS:
    // Engine signals (QDBusMessage slots: accepted by every QtDBus version, see DBusSignal).
    void onEngineScanState(const QDBusMessage &msg);
    void onEngineScanResult(const QDBusMessage &msg);
    void onEnginePrepared(const QDBusMessage &msg);
    void onEngineEnrolProgress(const QDBusMessage &msg);
    void onEngineEnrolPreview(const QDBusMessage &msg);
    void onEngineEnrolFinished(const QDBusMessage &msg);

private:
    explicit FaceAuth(QObject *parent = nullptr);
    QVariantMap options() const;
    void setOption(const QString &key, bool on);
    void setState(State s);
    void finish(const QString &result);
    void onLockedChanged();
    void onScreenOnChanged();
    void onCallStateChanged();
    void onPowerMenuChanged();
    void updateProximityHold();
    bool proximityNear() const;
    bool callBusy() const;
    void recordUnlock(const QString &method);
    void connectEngine();
    void callEngine(const QString &method, const QVariantList &args = {},
                    std::function<void(const QDBusMessage &)> done = {});
    void mockScan();
    void mockEnrolTick();
    QByteArray mockPreview() const;

    QString m_backend;
    QDBusConnection m_bus = QDBusConnection(QString());
    bool m_engineConnected = false;
    QDBusServiceWatcher *m_engineWatcher = nullptr;
    QVariantMap m_info;
    State m_state = FaceIdle;
    QString m_scanReason;
    bool m_autoScanDone = false;      // one automatic scan per wake
    QString m_lastWakeReason;
    uint m_engineScanId = 0;
    bool m_engineScanPending = false;
    uint m_lastFailedScanId = 0;
    qint64 m_lastFailedAt = -1;
    bool m_notedSinceLock = false;   // the lock screen said how it unlocked
    bool m_mockEnrolled = false;
    bool m_mockAvailable = true;
    QString m_mockResult = QStringLiteral("match");
    int m_mockLatencyMs = 600;
    QVariant m_mockState;
    QString m_mockRequireReason;
    QTimer m_mockTimer;
    QTimer m_scanGuard;     // engine scans: a crashed daemon still ends the scan
    QTimer m_releaseTimer;  // Release() 30 s after an unlock
    QTimer m_policyTimer;   // re-evaluate the time rules while locked
    QString m_lastReason;
    // Enrolment
    uint m_enrolSession = 0;
    uint m_nextMockSession = 1;
    bool m_enrolAlternate = false;
    int m_mockEnrolScan = 0;
    int m_mockEnrolTicks = 0;
    bool m_mockEnrolWaiting = false;
    QTimer m_mockEnrolTimer;
};
