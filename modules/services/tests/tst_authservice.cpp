// SPDX-License-Identifier: GPL-3.0-or-later
// org.tessera.Auth1 (docs/specs/biometrics.md 3.3, 10.2) on a private dbus-daemon: refused while
// locked, tokens (issue, bound to the sender, expiry on the injected clock, revoked on lock and when
// the sender leaves), SetFaceOptions token rules, passcode off turns face off, ChangePasscode,
// unicast enrolment signals; and FaceAuth driving the real FaceEngine (fake camera and model)
// through the Auth1 owner's connection.
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "authservice.h"
#include "authstate.h"
#include "faceauth.h"
#include "faceengine.h"
#include "fakeface.h"
#include "passcodeauth.h"
#include "settingsstore.h"
#include "shellstate.h"

#include <pwd.h>
#include <unistd.h>

using namespace FakeFace;

class Sink : public QObject
{
    Q_OBJECT
public:
    QList<QDBusMessage> got;
    QStringList names() const
    {
        QStringList n;
        for (const QDBusMessage &m : got)
            n << m.member();
        return n;
    }
    int count(const QString &member, const QString &guidance = QString()) const
    {
        int c = 0;
        for (const QDBusMessage &m : got)
            if (m.member() == member && (guidance.isEmpty() || m.arguments().value(3).toString() == guidance))
                ++c;
        return c;
    }
public Q_SLOTS:
    void onMessage(const QDBusMessage &m) { got << m; }
};

class TestAuthService : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QTemporaryDir m_tmp;
    int m_conn = 0;

    QDBusConnection connect(const QString &name) { return QDBusConnection::connectToBus(m_address, name); }

    static QDBusMessage call(QDBusConnection c, const QString &method, const QVariantList &args = {})
    {
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.Auth1"), QStringLiteral("/org/tessera/Auth1"),
                                                        QStringLiteral("org.tessera.Auth1"), method);
        m.setArguments(args);
        return c.call(m, QDBus::BlockWithGui, 10000);
    }

    static QString tokenFor(QDBusConnection c)
    {
        const QDBusMessage r = call(c, QStringLiteral("VerifyPasscode"), {QStringLiteral("123456")});
        if (r.type() != QDBusMessage::ReplyMessage || !r.arguments().value(0).toBool())
            return {};
        return r.arguments().value(1).toString();
    }

    static void listen(QDBusConnection c, Sink *sink)
    {
        for (const char *name : {"EnrolProgress", "EnrolPreview", "EnrolFinished", "StateChanged"})
            QVERIFY(c.connect(QString(), QStringLiteral("/org/tessera/Auth1"), QStringLiteral("org.tessera.Auth1"),
                              QString::fromLatin1(name), sink, SLOT(onMessage(QDBusMessage))));
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QDBusConnection server = connect(QStringLiteral("as-server"));
        QVERIFY(server.isConnected());
        QVERIFY(AuthService::instance()->registerOn(server));
        QVERIFY(AuthService::instance()->onBus());
        FaceAuth::instance()->setBus(server);
    }

    void cleanupTestCase()
    {
        AuthService::instance()->unregister();
        for (const char *n : {"as-server", "as-client", "as-other", "as-engine"})
            QDBusConnection::disconnectFromBus(QString::fromLatin1(n));
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
        AuthClock::setOverride(-1, QString());
    }

    void init()
    {
        ShellState::instance()->reset(); // mock: unlocked
        FaceAuth::instance()->setBackendForTesting(QString());
        FaceAuth::instance()->resetForTesting();
        PasscodeAuth::instance()->reset();
        PasscodeAuth::instance()->setPasscodeSet(false);
        AuthClock::setOverride(1000LL * 3600 * 1000, QStringLiteral("boot-a"));
        FaceAuth::instance()->notePasscodeUnlock(); // the policy starts satisfied
        AuthService::instance()->revokeAll();
    }

    void cleanup()
    {
        ShellState::instance()->reset();
        FaceAuth::instance()->setBackendForTesting(QString());
        FaceAuth::instance()->resetForTesting();
        PasscodeAuth::instance()->setPasscodeSet(false);
    }

    void stateAndLocked()
    {
        QDBusConnection client = connect(QStringLiteral("as-client"));
        QDBusMessage r = call(client, QStringLiteral("GetState"));
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        const QVariantMap st = qdbus_cast<QVariantMap>(r.arguments().value(0));
        for (const char *k : {"passcodeEnabled", "passcodeKind", "passcodeLength", "formatKnown", "backend", "legacyRecord",
                              "failedAttempts", "retryAfter", "faceAvailable", "faceEnrolled", "faceEnabled",
                              "requireBlink", "openOnMatch", "faceNeedsReenrol"})
            QVERIFY2(st.contains(QString::fromLatin1(k)), k);
        QCOMPARE(st.value(QStringLiteral("backend")).toString(), QStringLiteral("mock"));
        QCOMPARE(st.value(QStringLiteral("passcodeLength")).toInt(), 6);

        ShellState::instance()->setProperty("locked", true);
        for (const QString &m : {QStringLiteral("GetState"), QStringLiteral("VerifyPasscode"), QStringLiteral("ResetFace")}) {
            const QVariantList args = m == QLatin1String("GetState") ? QVariantList() : QVariantList{QStringLiteral("123456")};
            r = call(client, m, args);
            QCOMPARE(r.errorName(), QStringLiteral("org.tessera.Auth1.Error.Locked"));
        }
        QCOMPARE(PasscodeAuth::instance()->failedAttempts(), 0); // nothing was checked
    }

    void verifyIssuesTokensBoundToTheCaller()
    {
        QDBusConnection client = connect(QStringLiteral("as-client"));
        QDBusConnection other = connect(QStringLiteral("as-other"));
        QDBusMessage r = call(client, QStringLiteral("VerifyPasscode"), {QStringLiteral("000000")});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(r.signature(), QStringLiteral("bsi"));
        QCOMPARE(r.arguments().value(0).toBool(), false);
        QCOMPARE(r.arguments().value(1).toString(), QString());
        QCOMPARE(PasscodeAuth::instance()->failedAttempts(), 1);

        const QString token = tokenFor(client);
        QVERIFY(QRegularExpression(QStringLiteral("^[0-9a-f]{32}$")).match(token).hasMatch());
        QCOMPARE(PasscodeAuth::instance()->failedAttempts(), 0);

        r = call(other, QStringLiteral("SetPasscodeEnabled"), {token, true});
        QCOMPARE(r.errorName(), QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));
        QVERIFY(!PasscodeAuth::instance()->passcodeSet());
        r = call(client, QStringLiteral("SetPasscodeEnabled"), {token, true});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QVERIFY(PasscodeAuth::instance()->passcodeSet());
        QVERIFY(tokenFor(client) != token); // a fresh token every time
    }

    void tokensExpireAndAreRevoked()
    {
        auto *svc = AuthService::instance();
        QDBusConnection client = connect(QStringLiteral("as-client"));
        const qint64 t0 = 1000LL * 3600 * 1000;
        QString token = tokenFor(client);
        AuthClock::setOverride(t0 + 299000, QStringLiteral("boot-a"));
        QCOMPARE(call(client, QStringLiteral("ResetFace"), {token}).type(), QDBusMessage::ReplyMessage);
        AuthClock::setOverride(t0 + 301000, QStringLiteral("boot-a"));
        QCOMPARE(call(client, QStringLiteral("ResetFace"), {token}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));

        token = tokenFor(client);
        QCOMPARE(svc->tokenCount(), 1);
        ShellState::instance()->setProperty("locked", true);
        ShellState::instance()->setProperty("locked", false);
        QCOMPARE(svc->tokenCount(), 0);
        QCOMPARE(call(client, QStringLiteral("ResetFace"), {token}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));

        {
            const QString name = QStringLiteral("as-leaving%1").arg(++m_conn);
            QDBusConnection leaving = connect(name);
            QVERIFY(!tokenFor(leaving).isEmpty());
            QCOMPARE(svc->tokenCount(), 1);
            QDBusConnection::disconnectFromBus(name);
        }
        QTRY_COMPARE(svc->tokenCount(), 0);
    }

    void faceOptionsTokenRules()
    {
        auto *face = FaceAuth::instance();
        QDBusConnection client = connect(QStringLiteral("as-client"));
        auto opts = [](const char *k, bool v) { return QVariant::fromValue(QVariantMap{{QString::fromLatin1(k), v}}); };
        // Raising protection needs no token.
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {QString(), opts("enabled", false)}).type(),
                 QDBusMessage::ReplyMessage);
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {QString(), opts("requireBlink", true)}).type(),
                 QDBusMessage::ReplyMessage);
        QVERIFY(face->requireBlink());
        // Lowering it does.
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {QString(), opts("requireBlink", false)}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {QString(), opts("enabled", true)}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));
        const QString token = tokenFor(client);
        // Enabling needs an enrolled face and a passcode.
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {token, opts("enabled", true)}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAllowed"));
        face->setMockEnrolled(true);
        PasscodeAuth::instance()->setPasscodeSet(true);
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {token, opts("enabled", true)}).type(),
                 QDBusMessage::ReplyMessage);
        QVERIFY(face->enabled());
        QCOMPARE(face->requireReason(), QStringLiteral("settings")); // until the next passcode unlock
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {token, opts("requireBlink", false)}).type(),
                 QDBusMessage::ReplyMessage);
        QVERIFY(!face->requireBlink());
        QCOMPARE(call(client, QStringLiteral("SetFaceOptions"), {token, opts("bogus", true)}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAllowed"));
    }

    void passcodeOffTurnsFaceOff()
    {
        auto *face = FaceAuth::instance();
        QDBusConnection client = connect(QStringLiteral("as-client"));
        face->setMockEnrolled(true);
        PasscodeAuth::instance()->setPasscodeSet(true);
        face->setEnabled(true);
        const QString token = tokenFor(client);
        QCOMPARE(call(client, QStringLiteral("SetPasscodeEnabled"), {token, false}).type(), QDBusMessage::ReplyMessage);
        QVERIFY(!PasscodeAuth::instance()->passcodeSet());
        QVERIFY(!face->enabled());
        QVERIFY(!face->enrolled()); // templates deleted
    }

    void changePasscode()
    {
        QDBusConnection client = connect(QStringLiteral("as-client"));
        QDBusMessage r = call(client, QStringLiteral("ChangePasscode"),
                              {QStringLiteral("000000"), QStringLiteral("2468"), QStringLiteral("digits")});
        QCOMPARE(r.signature(), QStringLiteral("bs"));
        QCOMPARE(r.arguments().value(0).toBool(), false);
        QCOMPARE(r.arguments().value(1).toString(), QStringLiteral("wrongOld"));
        r = call(client, QStringLiteral("ChangePasscode"),
                 {QStringLiteral("123456"), QStringLiteral("24680"), QStringLiteral("digits")});
        QCOMPARE(r.arguments().value(1).toString(), QStringLiteral("invalidNew"));
        r = call(client, QStringLiteral("ChangePasscode"),
                 {QStringLiteral("123456"), QStringLiteral("2468"), QStringLiteral("digits")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(PasscodeAuth::instance()->mockCode(), QStringLiteral("2468"));
        QCOMPARE(FaceAuth::instance()->requireReason(), QStringLiteral("settings"));
        r = call(client, QStringLiteral("ChangePasscode"),
                 {QStringLiteral("2468"), QStringLiteral("123456"), QStringLiteral("digits")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
    }

    // Settings' "Change Passcode" with a 4-digit code over org.tessera.Auth1, on the PAM backend
    // (real libpam, shipped service files, pam_unix replaced by the test module and the test build
    // of tessera-chauthtok): GetState then reports digits/4, and VerifyPasscode takes the new code.
    void changePasscodeToFourDigitsThroughPam()
    {
#ifndef TESSERA_TEST_PAM_DIR
        QSKIP("libpam without pam_start_confdir: no PAM test stack");
#else
        const struct passwd *pw = getpwuid(getuid());
        QVERIFY(pw);
        {
            QFile f(QStringLiteral(TESSERA_TEST_PAM_DIR "/passwords"));
            QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
            f.write(QByteArray(pw->pw_name) + ":147147\n");
        }
        auto *pa = PasscodeAuth::instance();
        PasscodeAuth::setPamConfDirForTesting(QStringLiteral(TESSERA_TEST_PAM_DIR "/pam.d"));
        pa->setBackendForTesting(QStringLiteral("pam"));
        pa->setHelperPathForTesting(QStringLiteral(TESSERA_TEST_CHAUTHTOK));
        pa->clearFormat();
        pa->setPasscodeSet(true);

        QDBusConnection client = connect(QStringLiteral("as-client"));
        auto state = [&] {
            const QDBusMessage r = call(client, QStringLiteral("GetState"));
            return qdbus_cast<QVariantMap>(r.arguments().value(0));
        };
        QCOMPARE(state().value(QStringLiteral("passcodeLength")).toInt(), 6);
        QCOMPARE(state().value(QStringLiteral("formatKnown")).toBool(), false);

        QDBusMessage r = call(client, QStringLiteral("ChangePasscode"),
                              {QStringLiteral("147147"), QStringLiteral("1234"), QStringLiteral("digits")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QCOMPARE(r.arguments().value(1).toString(), QString());
        const QVariantMap s = state();
        QCOMPARE(s.value(QStringLiteral("passcodeKind")).toString(), QStringLiteral("digits"));
        QCOMPARE(s.value(QStringLiteral("passcodeLength")).toInt(), 4);
        QCOMPARE(s.value(QStringLiteral("formatKnown")).toBool(), true);
        QCOMPARE(s.value(QStringLiteral("backend")).toString(), QStringLiteral("pam"));

        r = call(client, QStringLiteral("VerifyPasscode"), {QStringLiteral("147147")});
        QCOMPARE(r.arguments().value(0).toBool(), false);
        r = call(client, QStringLiteral("VerifyPasscode"), {QStringLiteral("1234")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        QVERIFY(!r.arguments().value(1).toString().isEmpty()); // the page token

        // back to the install password for the other cases
        r = call(client, QStringLiteral("ChangePasscode"),
                 {QStringLiteral("1234"), QStringLiteral("147147"), QStringLiteral("digits")});
        QCOMPARE(r.arguments().value(0).toBool(), true);
        PasscodeAuth::setPamConfDirForTesting(QString());
        pa->setHelperPathForTesting(QString());
        pa->setBackendForTesting(QStringLiteral("mock"));
        SettingsStore::instance()->setValue(QStringLiteral("passcodeFormat"),
                                            QVariantMap{{QStringLiteral("kind"), QStringLiteral("digits")},
                                                        {QStringLiteral("length"), 6}});
#endif
    }

    void enrolmentSignalsGoToTheOwnerOnly()
    {
        auto *face = FaceAuth::instance();
        QDBusConnection client = connect(QStringLiteral("as-client"));
        QDBusConnection other = connect(QStringLiteral("as-other"));
        Sink mine, theirs;
        listen(client, &mine);
        listen(other, &theirs);
        const QString token = tokenFor(client);
        QVERIFY(!token.isEmpty());
        QCOMPARE(call(client, QStringLiteral("EnrolBeginAlternate"), {token}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAllowed")); // nothing to extend yet
        QDBusMessage r = call(client, QStringLiteral("EnrolBegin"), {token});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        const uint session = r.arguments().value(0).toUInt();
        QVERIFY(session > 0);
        QCOMPARE(call(other, QStringLiteral("EnrolBegin"), {tokenFor(other)}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.Busy"));
        QTRY_COMPARE_WITH_TIMEOUT(mine.count(QStringLiteral("EnrolProgress"), QStringLiteral("scanComplete")), 1, 5000);
        QCOMPARE(call(other, QStringLiteral("EnrolNextScan"), {session}).errorName(),
                 QStringLiteral("org.tessera.Auth1.Error.NotAuthorized"));
        QCOMPARE(call(client, QStringLiteral("EnrolNextScan"), {session}).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE_WITH_TIMEOUT(mine.count(QStringLiteral("EnrolProgress"), QStringLiteral("scanComplete")), 2, 5000);
        QCOMPARE(call(client, QStringLiteral("EnrolCommit"), {session}).type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(mine.count(QStringLiteral("EnrolFinished")), 1);
        QVERIFY(mine.count(QStringLiteral("EnrolPreview")) > 0);
        for (const QDBusMessage &m : std::as_const(mine.got)) {
            if (m.member() == QLatin1String("EnrolProgress"))
                QCOMPARE(m.signature(), QStringLiteral("uuays(dddd)"));
            else if (m.member() == QLatin1String("EnrolPreview"))
                QCOMPARE(m.signature(), QStringLiteral("uay"));
        }
        QVERIFY(face->enrolled());
        QCOMPARE(face->requireReason(), QStringLiteral("settings"));
        QTest::qWait(50);
        QCOMPARE(theirs.count(QStringLiteral("EnrolProgress")) + theirs.count(QStringLiteral("EnrolPreview"))
                     + theirs.count(QStringLiteral("EnrolFinished")),
                 0);
        QVERIFY(theirs.count(QStringLiteral("StateChanged")) > 0); // broadcast to everybody
    }

    void enrolmentEndsWhenTheOwnerLeaves()
    {
        auto *face = FaceAuth::instance();
        const QString name = QStringLiteral("as-leaving%1").arg(++m_conn);
        QSignalSpy finished(face, &FaceAuth::enrolFinished);
        {
            QDBusConnection leaving = connect(name);
            const QDBusMessage r = call(leaving, QStringLiteral("EnrolBegin"), {tokenFor(leaving)});
            QVERIFY(r.arguments().value(0).toUInt() > 0);
            QVERIFY(face->enrolSession() > 0);
            QDBusConnection::disconnectFromBus(name);
        }
        QTRY_COMPARE(face->enrolSession(), 0u);
        QCOMPARE(finished.last().at(2).toString(), QStringLiteral("cancelled"));
    }

    void faceUnlockThroughTheEngine()
    {
        auto *face = FaceAuth::instance();
        const QString path = m_tmp.filePath(QStringLiteral("face/templates.json"));
        {
            TemplateFile f;
            f.modelSha256 = QStringLiteral("fakesha");
            f.replaceSet(0, {{1, QStringLiteral("centre"), 0, unit(0)}});
            QVERIFY(f.save(path));
        }
        FakeCamera camera;
        EngineConfig cfg;
        cfg.templatesPath = path;
        cfg.idleExitMs = 0;
        cfg.embedIntervalMs = 0;
        FaceEngine engine(&camera, std::make_unique<FakeModel>(), cfg);
        QDBusConnection engineBus = connect(QStringLiteral("as-engine"));
        QVERIFY(engine.registerOn(engineBus));

        face->setBackendForTesting(QStringLiteral("engine"));
        face->refreshInfo();
        QTRY_VERIFY(face->available());
        QVERIFY(face->enrolled());
        PasscodeAuth::instance()->setPasscodeSet(true);
        face->setEnabled(true);
        face->notePasscodeUnlock();
        ShellState::instance()->setProperty("locked", true);
        QTRY_VERIFY(face->allowed());

        auto feedUntil = [&](const QString &who, FaceAuth::State until) {
            for (int i = 0; i < 200 && face->state() != until; ++i) {
                if (camera.running())
                    camera.push(frame(who));
                QTest::qWait(20);
            }
            return face->state() == until;
        };
        QSignalSpy finished(face, &FaceAuth::scanFinished);
        QVERIFY(face->scan(QStringLiteral("tap")));
        QTRY_VERIFY(camera.running());
        QVERIFY(feedUntil(QStringLiteral("0"), FaceAuth::FaceMatched));
        QVERIFY(face->matched());
        QTRY_VERIFY(!camera.running());

        // A near miss, then the passcode: the engine learns the look (6.9).
        QVERIFY(face->scan(QStringLiteral("tap")));
        QTRY_VERIFY(camera.running());
        QVERIFY(feedUntil(QStringLiteral("near"), FaceAuth::FaceFailed));
        QCOMPARE(face->failedAttempts(), 1);
        face->notePasscodeUnlock();
        QTRY_COMPARE(engine.templates().adaptive.size(), 1);
        QCOMPARE(face->failedAttempts(), 0);

        // The daemon going away ends a running scan.
        QVERIFY(face->scan(QStringLiteral("tap")));
        QTRY_VERIFY(camera.running());
        engineBus.unregisterService(QStringLiteral("org.tessera.FaceEngine1"));
        QTRY_COMPARE(face->state(), FaceAuth::FaceError);
        QCOMPARE(finished.last().at(0).toString(), QStringLiteral("cameraError"));
        engine.CancelScan(0);
        engine.Release();
        engineBus.unregisterObject(QStringLiteral("/org/tessera/FaceEngine1"));
    }
};

QTEST_MAIN(TestAuthService)
#include "tst_authservice.moc"
