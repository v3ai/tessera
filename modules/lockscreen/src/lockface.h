// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Stand-in for services' FaceAuth (docs/specs/biometrics.md 3.5) while that singleton does not
// exist, and the fake every lock screen test and screenshot drives. Same property and method
// names as the spec. Backend "mock" in mock mode (scans resolve after mockLatencyMs with
// mockResult, no camera), "unavailable" otherwise. The policy is reduced to what the lock screen
// shows: forced reasons (requirePasscode, mockRequireReason), five failed attempts, a running
// passcode delay. Registered as "FaceAuth" in the core Registry when nothing else is.
class FaceAuthFake : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool enrolled READ enrolled NOTIFY changed)
    Q_PROPERTY(bool enabled MEMBER m_enabled NOTIFY changed)
    Q_PROPERTY(bool passcodeRequired READ passcodeRequired NOTIFY changed)
    Q_PROPERTY(QString requireReason READ requireReason NOTIFY changed)
    Q_PROPERTY(bool allowed READ allowed NOTIFY changed)
    Q_PROPERTY(State state READ state NOTIFY changed)
    Q_PROPERTY(bool scanning READ scanning NOTIFY changed)
    Q_PROPERTY(bool matched READ matched NOTIFY changed)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY changed)
    Q_PROPERTY(bool requireBlink MEMBER m_requireBlink NOTIFY changed)
    Q_PROPERTY(bool openOnMatch MEMBER m_openOnMatch NOTIFY changed)
    // mock-only test hooks
    Q_PROPERTY(bool mockEnrolled MEMBER m_mockEnrolled NOTIFY changed)
    Q_PROPERTY(bool mockAvailable MEMBER m_mockAvailable NOTIFY changed)
    Q_PROPERTY(QString mockResult MEMBER m_mockResult NOTIFY changed)
    Q_PROPERTY(int mockLatencyMs MEMBER m_mockLatencyMs NOTIFY changed)
    Q_PROPERTY(QString mockState MEMBER m_mockState NOTIFY changed)
    Q_PROPERTY(QString mockRequireReason MEMBER m_mockRequireReason NOTIFY changed)
    // Last scan reason ("wake" | "tap" | "pad" | "event"), for tests.
    Q_PROPERTY(QString lastReason MEMBER m_lastReason NOTIFY changed)
    Q_PROPERTY(int scanCount MEMBER m_scanCount NOTIFY changed)

public:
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

    explicit FaceAuthFake(QObject *parent = nullptr);

    QString backend() const { return m_backend; }
    bool available() const;
    bool enrolled() const { return m_mockEnrolled; }
    bool passcodeRequired() const { return !requireReason().isEmpty(); }
    QString requireReason() const;
    bool allowed() const;
    State state() const;
    bool scanning() const { return state() == FaceScanning || state() == FaceAwaitingBlink; }
    bool matched() const;
    int failedAttempts() const { return m_failed; }

    Q_INVOKABLE void scan(const QString &reason);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void notePasscodeUnlock();
    Q_INVOKABLE void noteUnlock(const QString &method);
    Q_INVOKABLE void requirePasscode(const QString &reason);
    // Back to the startup state (tests).
    Q_INVOKABLE void resetForTesting();

Q_SIGNALS:
    void changed();
    void scanFinished(const QString &result);

private:
    void setState(State s);
    void resolve();
    void finish(State s, const QString &result);

    QString m_backend;
    bool m_enabled = false;
    bool m_requireBlink = false;
    bool m_openOnMatch = false;
    bool m_mockEnrolled = false;
    bool m_mockAvailable = true;
    QString m_mockResult = QStringLiteral("match");
    int m_mockLatencyMs = 600;
    QString m_mockState;
    QString m_mockRequireReason;
    QString m_forced;
    QString m_lastReason;
    int m_scanCount = 0;
    int m_failed = 0;
    State m_state = FaceIdle;
    QTimer m_timer;
};

// The lock screen's view of face unlock: forwards to services' FaceAuth when that singleton
// exists, else to a FaceAuthFake. The state is a string (the enum key, e.g. "FaceMatched") so
// the lock screen does not depend on another module's enum values. Writable properties and
// the mock hooks are written through to the source.
class LockFace : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QObject *source READ source NOTIFY sourceChanged)
    // True when services' FaceAuth answers (false: the built-in fake).
    Q_PROPERTY(bool external READ external NOTIFY sourceChanged)
    Q_PROPERTY(QString backend READ backend NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool enrolled READ enrolled NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool passcodeRequired READ passcodeRequired NOTIFY changed)
    Q_PROPERTY(QString requireReason READ requireReason NOTIFY changed)
    Q_PROPERTY(bool allowed READ allowed NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(bool scanning READ scanning NOTIFY changed)
    Q_PROPERTY(bool matched READ matched NOTIFY changed)
    Q_PROPERTY(int failedAttempts READ failedAttempts NOTIFY changed)
    Q_PROPERTY(bool requireBlink READ requireBlink WRITE setRequireBlink NOTIFY changed)
    Q_PROPERTY(bool openOnMatch READ openOnMatch WRITE setOpenOnMatch NOTIFY changed)
    Q_PROPERTY(bool mockEnrolled READ mockEnrolled WRITE setMockEnrolled NOTIFY changed)
    Q_PROPERTY(bool mockAvailable READ mockAvailable WRITE setMockAvailable NOTIFY changed)
    Q_PROPERTY(QString mockResult READ mockResult WRITE setMockResult NOTIFY changed)
    Q_PROPERTY(int mockLatencyMs READ mockLatencyMs WRITE setMockLatencyMs NOTIFY changed)
    Q_PROPERTY(QString mockState READ mockState WRITE setMockState NOTIFY changed)
    Q_PROPERTY(QString mockRequireReason READ mockRequireReason WRITE setMockRequireReason NOTIFY changed)
    // Tests: the reason of the last scan that started ("wake" | "tap" | "pad" | "event") and the
    // number of scans started since resetForTesting(), whichever source runs them.
    Q_PROPERTY(QString lastReason READ lastReason NOTIFY changed)
    Q_PROPERTY(int scanCount READ scanCount NOTIFY changed)

public:
    static LockFace *instance();
    static LockFace *create(QQmlEngine *, QJSEngine *);

    QObject *source() const { return m_source; }
    bool external() const { return m_source && m_source != m_fake; }
    FaceAuthFake *fake() const { return m_fake; }
    // Use this source (nullptr: back to the fake). Public for tests.
    void setSource(QObject *source);

    QString backend() const;
    bool available() const;
    bool enrolled() const;
    bool enabled() const;
    void setEnabled(bool on);
    bool passcodeRequired() const;
    QString requireReason() const;
    bool allowed() const;
    QString state() const;
    bool scanning() const;
    bool matched() const;
    int failedAttempts() const;
    bool requireBlink() const;
    void setRequireBlink(bool on);
    bool openOnMatch() const;
    void setOpenOnMatch(bool on);
    bool mockEnrolled() const;
    void setMockEnrolled(bool on);
    bool mockAvailable() const;
    void setMockAvailable(bool on);
    QString mockResult() const;
    void setMockResult(const QString &r);
    int mockLatencyMs() const;
    void setMockLatencyMs(int ms);
    QString mockState() const;
    void setMockState(const QString &s);
    QString mockRequireReason() const;
    void setMockRequireReason(const QString &r);
    QString lastReason() const { return m_lastReason; }
    int scanCount() const { return m_scanCount; }

    Q_INVOKABLE void scan(const QString &reason);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void notePasscodeUnlock();
    Q_INVOKABLE void noteUnlock(const QString &method);
    Q_INVOKABLE void requirePasscode(const QString &reason);
    // Tests: the source (fake or services' FaceAuth) back to its startup state.
    Q_INVOKABLE void resetForTesting();

Q_SIGNALS:
    void changed();
    void sourceChanged();
    void scanFinished(const QString &result);

private Q_SLOTS:
    void onSourceChanged();
    void onScanFinished(const QString &result);

private:
    explicit LockFace(QObject *parent = nullptr);

    FaceAuthFake *m_fake = nullptr;
    QPointer<QObject> m_source;
    QList<QMetaObject::Connection> m_conns;
    bool m_wasScanning = false;
    QString m_lastReason;
    int m_scanCount = 0;
};
