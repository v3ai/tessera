// SPDX-License-Identifier: GPL-3.0-or-later
// AuthClient: the code rules, the mock (lockout table, enrolment script), and the org.tessera.Auth1 client
// against a fake Auth1 on a private session bus (its own dbus-daemon): state, verify / change, token
// errors, unicast enrolment signals, and falling back while the service is absent.
#include "authclient.h"
#include "passcodestore.h"

#include <QBuffer>
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QImage>
#include <QProcess>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QtTest>

using namespace settingsapp;

struct FaceBox {
    double x = 0, y = 0, w = 0, h = 0;
};
Q_DECLARE_METATYPE(FaceBox)
QDBusArgument &operator<<(QDBusArgument &a, const FaceBox &b)
{
    a.beginStructure();
    a << b.x << b.y << b.w << b.h;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, FaceBox &b)
{
    a.beginStructure();
    a >> b.x >> b.y >> b.w >> b.h;
    a.endStructure();
    return a;
}

static const QString kPath = QStringLiteral("/org/tessera/Auth1");
static const QString kIface = QStringLiteral("org.tessera.Auth1");

// org.tessera.Auth1 as docs/specs/biometrics.md 3.3 describes it (the shell's AuthService).
class FakeAuth1 : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Auth1")
public:
    explicit FakeAuth1(QDBusConnection bus)
        : m_bus(bus)
    {
    }
    QStringList calls;
    QString code = QStringLiteral("147147");
    QString token = QStringLiteral("0123456789abcdef0123456789abcdef");
    QString owner;                        // unique name of the enrolling client
    QVariantMap st{{"passcodeEnabled", true}, {"passcodeKind", "digits"}, {"passcodeLength", 6}, {"formatKnown", false},
                   {"backend", "pam"}, {"legacyRecord", false}, {"failedAttempts", 0}, {"retryAfter", 0},
                   {"faceAvailable", true}, {"faceEnrolled", false}, {"faceEnabled", false}, {"requireBlink", false},
                   {"openOnMatch", false}, {"faceNeedsReenrol", false}};

    void set(const QString &k, const QVariant &v)
    {
        st[k] = v;
        QDBusMessage s = QDBusMessage::createSignal(kPath, kIface, QStringLiteral("StateChanged"));
        s.setArguments({st});
        m_bus.send(s);
    }
    void progress(uint session, uint scan, int lit, const QString &guidance)
    {
        QByteArray ticks(72, 0);
        for (int i = 0; i < lit; ++i)
            ticks[i] = 1;
        unicast(QStringLiteral("EnrolProgress"), {session, scan, ticks, guidance, QVariant::fromValue(FaceBox{0.3, 0.2, 0.4, 0.5})});
    }
    void preview(uint session)
    {
        QImage img(32, 32, QImage::Format_RGB32);
        img.fill(Qt::darkCyan);
        QByteArray jpeg;
        QBuffer buf(&jpeg);
        buf.open(QIODevice::WriteOnly);
        img.save(&buf, "JPG");
        unicast(QStringLiteral("EnrolPreview"), {session, jpeg});
    }
    void finished(uint session, bool ok, const QString &reason) { unicast(QStringLiteral("EnrolFinished"), {session, ok, reason}); }

public Q_SLOTS:
    Q_SCRIPTABLE QVariantMap GetState()
    {
        calls << QStringLiteral("GetState");
        return st;
    }
    Q_SCRIPTABLE bool VerifyPasscode(const QString &c, QString &tok, int &retryAfter)
    {
        calls << "VerifyPasscode " + c;
        retryAfter = 0;
        if (c != code) {
            st["failedAttempts"] = st.value("failedAttempts").toInt() + 1;
            return false;
        }
        st["failedAttempts"] = 0;
        tok = token;
        return true;
    }
    Q_SCRIPTABLE bool ChangePasscode(const QString &oldCode, const QString &newCode, const QString &kind, QString &error)
    {
        calls << QStringLiteral("ChangePasscode %1 %2 %3").arg(oldCode, newCode, kind);
        if (oldCode != code) {
            error = QStringLiteral("wrongOld");
            return false;
        }
        code = newCode;
        st["passcodeKind"] = kind;
        st["passcodeLength"] = kind == QLatin1String("digits") ? int(newCode.size()) : 0;
        st["formatKnown"] = true;
        return true;
    }
    Q_SCRIPTABLE void SetPasscodeEnabled(const QString &tok, bool on)
    {
        calls << QStringLiteral("SetPasscodeEnabled %1").arg(on);
        if (!tokenOk(tok))
            return;
        set(QStringLiteral("passcodeEnabled"), on);
    }
    Q_SCRIPTABLE void SetFaceOptions(const QString &tok, const QVariantMap &opts)
    {
        calls << "SetFaceOptions " + QStringList(opts.keys()).join(QLatin1Char(','));
        const bool free = opts.size() == 1 && ((opts.contains("enabled") && !opts.value("enabled").toBool())
                                               || (opts.contains("requireBlink") && opts.value("requireBlink").toBool()));
        if (!free && !tokenOk(tok))
            return;
        for (auto it = opts.cbegin(); it != opts.cend(); ++it)
            st[it.key() == QLatin1String("enabled") ? QStringLiteral("faceEnabled") : it.key()] = it.value();
        set(QStringLiteral("requireBlink"), st.value("requireBlink"));
    }
    Q_SCRIPTABLE void ResetFace(const QString &tok)
    {
        calls << QStringLiteral("ResetFace");
        if (!tokenOk(tok))
            return;
        st["faceEnabled"] = false;
        set(QStringLiteral("faceEnrolled"), false);
    }
    Q_SCRIPTABLE uint EnrolBegin(const QString &tok)
    {
        calls << QStringLiteral("EnrolBegin");
        if (!tokenOk(tok))
            return 0;
        if (cameraBusy) {
            sendErrorReply(QStringLiteral("org.tessera.Auth1.Error.CameraBusy"), QStringLiteral("camera in use"));
            return 0;
        }
        owner = message().service();
        return 7;
    }
    Q_SCRIPTABLE void EnrolNextScan(uint session) { calls << QStringLiteral("EnrolNextScan %1").arg(session); }
    Q_SCRIPTABLE void EnrolCancel(uint session) { calls << QStringLiteral("EnrolCancel %1").arg(session); }
    Q_SCRIPTABLE void EnrolCommit(uint session)
    {
        calls << QStringLiteral("EnrolCommit %1").arg(session);
        st["faceEnrolled"] = true;
        set(QStringLiteral("faceEnabled"), true);
        finished(session, true, QString());
    }

public:
    bool cameraBusy = false;

private:
    bool tokenOk(const QString &tok)
    {
        if (tok == token)
            return true;
        sendErrorReply(QStringLiteral("org.tessera.Auth1.Error.InvalidToken"), QStringLiteral("token missing or expired"));
        return false;
    }
    // Enrolment signals go to the session owner only (3.3).
    void unicast(const QString &name, const QVariantList &args)
    {
        QDBusMessage s = QDBusMessage::createTargetedSignal(owner, kPath, kIface, name);
        s.setArguments(args);
        m_bus.send(s);
    }
    QDBusConnection m_bus;
};

class TstAuth : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;

private Q_SLOTS:
    // ---- rules shared by the sheet
    void codeRules()
    {
        QVERIFY(AuthClient::validNewCode("1357", "digits"));
        QVERIFY(AuthClient::validNewCode("135790", "digits"));
        QVERIFY(!AuthClient::validNewCode("13579", "digits"));       // digits: 4 or 6 only
        QVERIFY(AuthClient::validNewCode("13579", "custom"));
        QVERIFY(!AuthClient::validNewCode("135", "custom"));
        QVERIFY(!AuthClient::validNewCode(QString(33, QLatin1Char('1')), "custom"));
        QVERIFY(!AuthClient::validNewCode("12a4", "custom"));
        QVERIFY(!AuthClient::validNewCode("1357", "letters"));
        for (const char *weak : {"0000", "1234", "123456", "654321", "111111", "147147", "121212", "2580"})
            QVERIFY2(AuthClient::isWeakCode(weak), weak);
        for (const char *ok : {"135790", "7391", "246813", "90417"})
            QVERIFY2(!AuthClient::isWeakCode(ok), ok);
    }

    // ---- the mock (what the QML tests and screenshots use)
    void mockLockoutTable()
    {
        AuthClient c(makeMockAuthBackend(), nullptr);
        QCOMPARE(c.backend(), QStringLiteral("mock"));
        QVERIFY(c.needsAccountPassword());
        QSignalSpy spy(&c, &AuthClient::verifyFinished);
        const QList<int> expected{0, 0, 0, 0, 60};
        for (int i = 0; i < expected.size(); ++i) {
            c.verify(QStringLiteral("000000"));
            QTRY_COMPARE(spy.count(), i + 1);
            QCOMPARE(spy.last().at(0).toBool(), false);
            QCOMPARE(spy.last().at(1).toInt(), expected.at(i));
        }
        QCOMPARE(c.failedAttempts(), 5);
        QVERIFY(c.retryAfter() > 55 && c.retryAfter() <= 60);
        c.verify(QStringLiteral("123456"));             // even the right code waits
        QTRY_COMPARE(spy.count(), 6);
        QCOMPARE(spy.last().at(0).toBool(), false);
        QVERIFY(!c.hasToken());
    }

    void mockEnrolmentScript()
    {
        AuthClient c(makeMockAuthBackend(), nullptr);
        QSignalSpy act(&c, &AuthClient::actionFinished);
        c.setPasscodeEnabled(true);                      // needs the token
        QTRY_COMPARE(act.count(), 1);
        QCOMPARE(act.last().at(2).toString(), QStringLiteral("token"));
        c.verify(QStringLiteral("123456"));
        QTRY_VERIFY(c.hasToken());
        c.setPasscodeEnabled(true);
        QTRY_VERIFY(c.passcodeEnabled());
        c.enrolStart();
        QCOMPARE(c.enrolState(), QStringLiteral("starting"));
        QTRY_COMPARE(c.enrolState(), QStringLiteral("scanning"));
        QTRY_COMPARE(c.enrolGuidance(), QStringLiteral("noFace"));
        QTRY_VERIFY(c.previewSerial() > 0);
        QVERIFY(!c.preview().isNull());
        QTRY_COMPARE_WITH_TIMEOUT(c.enrolState(), QStringLiteral("scanDone"), 5000);
        QCOMPARE(c.enrolLit(), 72);
        c.enrolContinue();
        QCOMPARE(c.enrolScan(), 2);
        QCOMPARE(c.enrolLit(), 0);
        QTRY_COMPARE_WITH_TIMEOUT(c.enrolState(), QStringLiteral("done"), 5000);
        QVERIFY(c.faceEnrolled());
        QVERIFY(c.faceEnabled());
        QVERIFY(c.preview().isNull());                    // frames never outlive the enrolment
    }

    // ---- a shell without Auth1: the pbkdf2 record (PasscodeStore, memory-only in tests)
    void legacyRecordFallback()
    {
        PasscodeStore::instance()->clear();
        AuthClient c(makeLegacyAuthBackend(), nullptr);
        QCOMPARE(c.backend(), QStringLiteral("legacy"));
        QVERIFY(!c.needsAccountPassword());
        QVERIFY(!c.faceAvailable());
        QVERIFY(!c.passcodeEnabled());
        QSignalSpy chg(&c, &AuthClient::changeFinished);
        c.changeCode(QString(), QStringLiteral("2468"), QStringLiteral("digits"));      // turning it on
        QTRY_COMPARE_WITH_TIMEOUT(chg.count(), 1, 5000);
        QVERIFY(chg.last().at(0).toBool());
        QVERIFY(c.passcodeEnabled());
        QCOMPARE(c.passcodeLength(), 4);
        c.changeCode(QStringLiteral("1111"), QStringLiteral("135790"), QStringLiteral("digits"));
        QTRY_COMPARE_WITH_TIMEOUT(chg.count(), 2, 5000);
        QCOMPARE(chg.last().at(1).toString(), QStringLiteral("wrongOld"));
        c.changeCode(QStringLiteral("2468"), QStringLiteral("135790"), QStringLiteral("digits"));
        QTRY_COMPARE_WITH_TIMEOUT(chg.count(), 3, 5000);
        QVERIFY(chg.last().at(0).toBool());
        QCOMPARE(c.passcodeLength(), 6);
        QVERIFY(PasscodeStore::instance()->verifySync(QStringLiteral("135790")));
        QSignalSpy ver(&c, &AuthClient::verifyFinished);
        c.verify(QStringLiteral("135790"));
        QTRY_COMPARE_WITH_TIMEOUT(ver.count(), 1, 5000);
        QVERIFY(c.hasToken());
        QSignalSpy act(&c, &AuthClient::actionFinished);
        c.setPasscodeEnabled(false);
        QTRY_COMPARE(act.count(), 1);
        QVERIFY(act.last().at(1).toBool());
        QVERIFY(!c.passcodeEnabled());
        c.enrolStart();                                   // no face unlock without Auth1
        QTRY_COMPARE(c.enrolState(), QStringLiteral("failed"));
        QCOMPARE(c.enrolError(), QStringLiteral("unavailable"));
    }

    // ---- the D-Bus client
    void initTestCase()
    {
        const QString daemon = QStandardPaths::findExecutable(QStringLiteral("dbus-daemon"));
        if (daemon.isEmpty())
            QSKIP("dbus-daemon not installed");
        qDBusRegisterMetaType<FaceBox>();
        m_daemon.start(daemon, {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--nopidfile"), QStringLiteral("--print-address=1")});
        QVERIFY(m_daemon.waitForStarted());
        QTRY_VERIFY(m_daemon.canReadLine());
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        // Before the session bus is first used: the client talks to this daemon only.
        qputenv("DBUS_SESSION_BUS_ADDRESS", m_address.toUtf8());
        QVERIFY(QDBusConnection::sessionBus().isConnected());
    }
    void cleanupTestCase()
    {
        m_daemon.kill();
        m_daemon.waitForFinished();
    }

    void auth1Client()
    {
        QDBusConnection bus = QDBusConnection::connectToBus(m_address, QStringLiteral("fakeauth"));
        QVERIFY(bus.isConnected());
        FakeAuth1 fake(bus);

        // No Auth1 yet: the fallback answers (in the app that is the legacy record).
        AuthClient c(makeDbusAuthBackend(), makeMockAuthBackend());
        QTest::qWait(150);
        QCOMPARE(c.backend(), QStringLiteral("mock"));

        QVERIFY(bus.registerObject(kPath, &fake, QDBusConnection::ExportScriptableSlots));
        QVERIFY(bus.registerService(QStringLiteral("org.tessera.Auth1")));
        QTRY_COMPARE(c.backend(), QStringLiteral("pam"));
        QVERIFY(c.passcodeEnabled());
        QVERIFY(!c.formatKnown());
        QCOMPARE(c.passcodeLength(), 6);
        QVERIFY(c.faceAvailable());
        QVERIFY(c.needsAccountPassword());

        // VerifyPasscode -> (b, s, i)
        QSignalSpy ver(&c, &AuthClient::verifyFinished);
        c.verify(QStringLiteral("111111"));
        QCOMPARE(c.busy(), QStringLiteral("verify"));
        QTRY_COMPARE(ver.count(), 1);
        QCOMPARE(ver.last().at(0).toBool(), false);
        QVERIFY(!c.hasToken());
        QCOMPARE(c.busy(), QString());
        QTRY_COMPARE(c.failedAttempts(), 1);             // refreshed after the answer
        c.verify(QStringLiteral("147147"));
        QTRY_COMPARE(ver.count(), 2);
        QVERIFY(ver.last().at(0).toBool());
        QVERIFY(c.hasToken());

        // ChangePasscode -> (b, s); the format follows
        QSignalSpy chg(&c, &AuthClient::changeFinished);
        c.changeCode(QStringLiteral("000000"), QStringLiteral("2468"), QStringLiteral("digits"));
        QTRY_COMPARE(chg.count(), 1);
        QCOMPARE(chg.last().at(1).toString(), QStringLiteral("wrongOld"));
        c.changeCode(QStringLiteral("147147"), QStringLiteral("2468"), QStringLiteral("digits"));
        QTRY_COMPARE(chg.count(), 2);
        QVERIFY(chg.last().at(0).toBool());
        QTRY_COMPARE(c.passcodeLength(), 4);
        QVERIFY(c.formatKnown());
        QVERIFY(fake.calls.contains(QStringLiteral("ChangePasscode 147147 2468 digits")));

        // StateChanged(a{sv}) is followed without asking
        fake.set(QStringLiteral("legacyRecord"), true);
        QTRY_VERIFY(c.legacyRecord());

        // Token rules: turning face unlock on without the token is refused -> "token"
        QSignalSpy act(&c, &AuthClient::actionFinished);
        c.forgetToken();
        QVERIFY(c.faceOptionNeedsToken(QStringLiteral("requireBlink"), false));
        QVERIFY(!c.faceOptionNeedsToken(QStringLiteral("requireBlink"), true));
        QVERIFY(!c.faceOptionNeedsToken(QStringLiteral("enabled"), false));
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("SetFaceOptions.*failed.*InvalidToken")));
        c.setFaceOption(QStringLiteral("openOnMatch"), true);
        QTRY_COMPARE(act.count(), 1);
        QCOMPARE(act.last().at(0).toString(), QStringLiteral("faceOptions"));
        QCOMPARE(act.last().at(1).toBool(), false);
        QCOMPARE(act.last().at(2).toString(), QStringLiteral("token"));
        c.setFaceOption(QStringLiteral("requireBlink"), true);      // no token needed
        QTRY_COMPARE(act.count(), 2);
        QVERIFY(act.last().at(1).toBool());
        QTRY_VERIFY(c.requireBlink());

        // Enrolment: unicast signals, other sessions ignored, commit after the second scan
        c.verify(QStringLiteral("2468"));
        QTRY_VERIFY(c.hasToken());
        c.enrolStart();
        QTRY_COMPARE(c.enrolState(), QStringLiteral("scanning"));
        fake.preview(7);
        QTRY_COMPARE(c.previewSerial(), 1);
        QCOMPARE(c.preview().size(), QSize(32, 32));
        fake.progress(8, 1, 50, QStringLiteral("ok"));               // not ours
        fake.progress(7, 1, 36, QStringLiteral("stall:2"));
        QTRY_COMPARE(c.enrolLit(), 36);
        QCOMPARE(c.enrolGuidance(), QStringLiteral("stall:2"));
        fake.progress(7, 1, 72, QStringLiteral("scanComplete"));
        QTRY_COMPARE(c.enrolState(), QStringLiteral("scanDone"));
        c.enrolContinue();
        QTRY_VERIFY(fake.calls.contains(QStringLiteral("EnrolNextScan 7")));
        QCOMPARE(c.enrolLit(), 0);
        fake.progress(7, 2, 72, QStringLiteral("scanComplete"));
        QTRY_COMPARE(c.enrolState(), QStringLiteral("done"));
        QVERIFY(fake.calls.contains(QStringLiteral("EnrolCommit 7")));
        QTRY_VERIFY(c.faceEnrolled());
        QVERIFY(c.preview().isNull());

        // An engine error on EnrolBegin -> failed with the reason
        c.enrolReset();
        fake.cameraBusy = true;
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("EnrolBegin.*failed.*CameraBusy")));
        c.enrolStart();
        QTRY_COMPARE(c.enrolState(), QStringLiteral("failed"));
        QCOMPARE(c.enrolError(), QStringLiteral("cameraBusy"));
        // Cancel mid-scan reaches the engine
        fake.cameraBusy = false;
        c.enrolStart();
        QTRY_COMPARE(c.enrolState(), QStringLiteral("scanning"));
        c.enrolCancel();
        QCOMPARE(c.enrolState(), QStringLiteral("idle"));
        QTRY_VERIFY(fake.calls.contains(QStringLiteral("EnrolCancel 7")));

        // The service leaves (shell restart): back to the fallback
        QVERIFY(bus.unregisterService(QStringLiteral("org.tessera.Auth1")));
        QTRY_COMPARE(c.backend(), QStringLiteral("mock"));
        bus.unregisterObject(kPath);
        QDBusConnection::disconnectFromBus(QStringLiteral("fakeauth"));
    }
};

QTEST_GUILESS_MAIN(TstAuth)
#include "tst_auth.moc"
