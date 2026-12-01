// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusMessage>
#include <QHash>
#include <QObject>
#include <QRectF>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QDBusServiceWatcher;

// org.tessera.Auth1 (docs/specs/biometrics.md 3.3): the shell's authentication API for Settings, on
// the session bus at /org/tessera/Auth1. Passcode through PasscodeAuth, face through FaceAuth.
//
//  - every method fails with org.tessera.Auth1.Error.Locked while ShellState.locked
//  - tokens (VerifyPasscode): 128-bit random hex, bound to the caller's unique name, valid 300 s,
//    revoked when the phone locks or the caller leaves the bus. Bad token:
//    org.tessera.Auth1.Error.NotAuthorized
//  - enrolment: one session at a time, owned by the caller of EnrolBegin; EnrolProgress /
//    EnrolPreview / EnrolFinished are unicast to that owner only. Previews travel from the engine to
//    the shell (FaceAuth) and are relayed here, never stored
//  - Tessera extension (SV-4): EnrolBeginAlternate(token) enrols an alternate appearance
//
// Registered on the session bus by start() outside mock mode, when the process is the compositor.
// Tests register it on a private bus with registerOn().
class AuthService : public QObject, protected QDBusContext
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Auth1")
    Q_CLASSINFO("D-Bus Introspection", ""
        "  <interface name=\"org.tessera.Auth1\">\n"
        "    <method name=\"GetState\"><arg direction=\"out\" type=\"a{sv}\"/>"
        "<annotation name=\"org.qtproject.QtDBus.QtTypeName.Out0\" value=\"QVariantMap\"/></method>\n"
        "    <method name=\"VerifyPasscode\"><arg name=\"code\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"ok\" direction=\"out\" type=\"b\"/><arg name=\"token\" direction=\"out\" type=\"s\"/>"
        "<arg name=\"retryAfter\" direction=\"out\" type=\"i\"/></method>\n"
        "    <method name=\"ChangePasscode\"><arg name=\"oldCode\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"newCode\" direction=\"in\" type=\"s\"/><arg name=\"kind\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"ok\" direction=\"out\" type=\"b\"/><arg name=\"error\" direction=\"out\" type=\"s\"/></method>\n"
        "    <method name=\"SetPasscodeEnabled\"><arg name=\"token\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"on\" direction=\"in\" type=\"b\"/></method>\n"
        "    <method name=\"SetFaceOptions\"><arg name=\"token\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"opts\" direction=\"in\" type=\"a{sv}\"/>"
        "<annotation name=\"org.qtproject.QtDBus.QtTypeName.In1\" value=\"QVariantMap\"/></method>\n"
        "    <method name=\"ResetFace\"><arg name=\"token\" direction=\"in\" type=\"s\"/></method>\n"
        "    <method name=\"EnrolBegin\"><arg name=\"token\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"session\" direction=\"out\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolBeginAlternate\"><arg name=\"token\" direction=\"in\" type=\"s\"/>"
        "<arg name=\"session\" direction=\"out\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolNextScan\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolCancel\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <method name=\"EnrolCommit\"><arg name=\"session\" direction=\"in\" type=\"u\"/></method>\n"
        "    <signal name=\"StateChanged\"><arg name=\"state\" type=\"a{sv}\"/>"
        "<annotation name=\"org.qtproject.QtDBus.QtTypeName.Out0\" value=\"QVariantMap\"/></signal>\n"
        "    <signal name=\"EnrolProgress\"><arg name=\"session\" type=\"u\"/><arg name=\"scan\" type=\"u\"/>"
        "<arg name=\"ticks72\" type=\"ay\"/><arg name=\"guidance\" type=\"s\"/>"
        "<arg name=\"faceBox\" type=\"(dddd)\"/></signal>\n"
        "    <signal name=\"EnrolPreview\"><arg name=\"session\" type=\"u\"/><arg name=\"jpeg\" type=\"ay\"/></signal>\n"
        "    <signal name=\"EnrolFinished\"><arg name=\"session\" type=\"u\"/><arg name=\"ok\" type=\"b\"/>"
        "<arg name=\"reason\" type=\"s\"/></signal>\n"
        "  </interface>\n")
    Q_PROPERTY(bool onBus READ onBus NOTIFY onBusChanged)

public:
    static constexpr int kTokenLifetimeMs = 300000;

    static AuthService *instance();
    static AuthService *create(QQmlEngine *, QJSEngine *);

    // Production: export on the session bus unless mock or not the compositor. Idempotent.
    Q_INVOKABLE bool start();
    // Export on `bus` (claimName false: object only).
    bool registerOn(QDBusConnection bus, bool claimName = true);
    void unregister();
    bool onBus() const { return m_bus.isConnected(); }
    QDBusConnection bus() const { return m_bus; }

    // Tokens (public for tests).
    QString issueToken(const QString &owner);
    bool tokenValid(const QString &token, const QString &owner) const;
    int tokenCount() const { return int(m_tokens.size()); }
    void revokeAll();
    // The map GetState returns.
    QVariantMap state() const;

public Q_SLOTS:
    QVariantMap GetState();
    // Both answer with a delayed reply: (b ok, s token, i retryAfter) and (b ok, s error), as the
    // introspection data above says (out-parameters would not survive QML type registration).
    void VerifyPasscode(const QString &code);
    void ChangePasscode(const QString &oldCode, const QString &newCode, const QString &kind);
    void SetPasscodeEnabled(const QString &token, bool on);
    void SetFaceOptions(const QString &token, const QVariantMap &opts);
    void ResetFace(const QString &token);
    uint EnrolBegin(const QString &token);
    uint EnrolBeginAlternate(const QString &token);
    void EnrolNextScan(uint session);
    void EnrolCancel(uint session);
    void EnrolCommit(uint session);

Q_SIGNALS:
    void onBusChanged();

private:
    explicit AuthService(QObject *parent = nullptr);
    QString caller() const;
    bool refuseWhileLocked();
    bool requireToken(const QString &token);
    void fail(const QString &name, const QString &text);
    uint beginEnrol(const QString &token, bool alternate);
    bool ownsSession(uint session);
    void watchOwner(const QString &owner);
    void ownerLeft(const QString &owner);
    void sendTo(const QString &dest, const QString &name, const QVariantList &args);
    void scheduleStateChanged();
    void onEnrolProgress(uint session, uint scan, const QByteArray &ticks, const QString &guidance, const QRectF &box);
    void onEnrolPreview(uint session, const QByteArray &jpeg);
    void onEnrolFinished(uint session, bool ok, const QString &reason);

    struct Token {
        QString owner;
        qint64 expiresMs = 0;
    };
    QDBusConnection m_bus = QDBusConnection(QString());
    bool m_ownsName = false;
    QHash<QString, Token> m_tokens;
    QDBusServiceWatcher *m_watcher = nullptr;
    uint m_enrolSession = 0;
    QString m_enrolOwner;
    QTimer m_stateTimer;
};
