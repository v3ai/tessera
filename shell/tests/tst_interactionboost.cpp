// SPDX-License-Identifier: GPL-3.0-or-later
// InteractionBoost: the right verbs reach a (fake) helper socket for touches and launches, are
// rate-limited, survive a helper that goes away and comes back, and nothing breaks without one.
#include <QDir>
#include <functional>
#include <QElapsedTimer>
#include <QPointingDevice>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QWindow>

#include "appmodel.h"
#include "interactionboost.h"
#include "shellstate.h"

#include <fcntl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

// A listening AF_UNIX socket standing in for tessera-boostd; collects the lines it receives.
class FakeHelper
{
public:
    explicit FakeHelper(const QString &path) : m_path(path) { listen(); }
    ~FakeHelper() { stop(); }

    void listen()
    {
        m_lfd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
        sockaddr_un a = {};
        a.sun_family = AF_UNIX;
        const QByteArray p = m_path.toLocal8Bit();
        memcpy(a.sun_path, p.constData(), size_t(p.size()));
        ::unlink(a.sun_path);
        if (::bind(m_lfd, reinterpret_cast<sockaddr *>(&a), sizeof a) != 0 || ::listen(m_lfd, 4) != 0)
            qFatal("fake helper cannot listen");
    }
    void stop()
    {
        if (m_cfd >= 0) ::close(m_cfd);
        if (m_lfd >= 0) ::close(m_lfd);
        m_cfd = m_lfd = -1;
        ::unlink(m_path.toLocal8Bit().constData());
    }
    // Everything received so far, as lines.
    QStringList poll()
    {
        if (m_cfd < 0 && m_lfd >= 0)
            m_cfd = ::accept4(m_lfd, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
        char buf[512];
        while (m_cfd >= 0) {
            const ssize_t r = ::read(m_cfd, buf, sizeof buf);
            if (r == 0) { // that client is gone: what it left unfinished is not a message
                const int nl = int(m_data.lastIndexOf('\n'));
                m_orphans += m_data.mid(nl + 1);
                m_data.truncate(nl + 1);
                ::close(m_cfd);
                m_cfd = ::accept4(m_lfd, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
                continue;
            }
            if (r < 0)
                break;
            m_data += QByteArray(buf, int(r));
        }
        QStringList lines;
        for (const QByteArray &l : m_data.split('\n'))
            if (!l.isEmpty())
                lines << QString::fromLatin1(l);
        return lines;
    }
    void clear() { poll(); m_data.clear(); }
    QByteArray orphans() const { return m_orphans; }

private:
    QString m_path;
    int m_lfd = -1, m_cfd = -1;
    QByteArray m_data, m_orphans;
};

// Lets a test decide what a write does (partial, broken pipe).
class HookedBoost : public InteractionBoost
{
public:
    using InteractionBoost::InteractionBoost;
    std::function<qint64(const char *, qint64)> hook;

protected:
    qint64 writeBytes(const char *data, qint64 len) override
    {
        return hook ? hook(data, len) : InteractionBoost::writeBytes(data, len);
    }
};

class TestInteractionBoost : public QObject
{
    Q_OBJECT

    QTemporaryDir m_dir;
    QString path() const { return m_dir.filePath(QStringLiteral("boost.sock")); }
    QPointingDevice *m_touch = nullptr;


private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_dir.isValid());
        m_touch = QTest::createTouchDevice();
    }
    void init() { ShellState::instance()->reset(); }

    void touchSendsTouchThenRelease()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(10000); // no renewal in this test
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);

        QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
        QTRY_COMPARE(helper.poll(), QStringList{"touch"});
        QVERIFY(boost.touching());
        // Moving sends nothing.
        for (int i = 0; i < 30; ++i)
            QTest::touchEvent(&w, m_touch).move(1, QPoint(10 + i, 10), &w);
        QCOMPARE(helper.poll(), QStringList{"touch"});
        QTest::touchEvent(&w, m_touch).release(1, QPoint(40, 10), &w);
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
        QVERIFY(!boost.touching());
    }

    void releaseOnlyWhenAllFingersAreUp()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(10000);
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);

        QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
        QTest::touchEvent(&w, m_touch).stationary(1).press(2, QPoint(50, 50), &w);
        QTest::touchEvent(&w, m_touch).release(1, QPoint(10, 10), &w).stationary(2);
        QTest::qWait(50);
        QCOMPARE(helper.poll(), QStringList{"touch"}); // one finger is still down
        QTest::touchEvent(&w, m_touch).release(2, QPoint(50, 50), &w);
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
    }

    void touchIsRenewedWhileHeldButNotPerMove()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(50);
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);

        QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
        for (int i = 0; i < 100; ++i) { // 100 moves over ~300 ms
            QTest::touchEvent(&w, m_touch).move(1, QPoint(10 + i % 20, 10), &w);
            QTest::qWait(3);
        }
        const QStringList mid = helper.poll();
        QVERIFY2(mid.size() >= 3 && mid.size() <= 12, qPrintable(QString::number(mid.size())));
        QVERIFY(mid.count("touch") == mid.size());
        QTest::touchEvent(&w, m_touch).release(1, QPoint(10, 10), &w);
        QTest::qWait(150); // the timer is stopped: nothing more after the release
        const QStringList all = helper.poll();
        QCOMPARE(all.last(), QStringLiteral("release"));
        QCOMPARE(all.count("release"), 1);
    }

    void realMouseCountsLikeATouch()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(10000);
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);
        QTest::mousePress(&w, Qt::LeftButton, {}, QPoint(5, 5));
        QTest::mouseRelease(&w, Qt::LeftButton, {}, QPoint(5, 5));
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
    }

    void launchAndIdleFollowTheLaunchState()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.connectShell(ShellState::instance(), nullptr);
        ShellState::instance()->setLaunchingAppId(QStringLiteral("org.example.notes"));
        QTRY_COMPARE(helper.poll(), QStringList{"launch"});
        ShellState::instance()->setLaunchingAppId(QString());
        QTRY_COMPARE(helper.poll(), (QStringList{"launch", "idle"}));
        // Clearing again (nothing launching) sends nothing.
        ShellState::instance()->setLaunchingAppId(QString());
        QCOMPARE(helper.poll().size(), 2);
    }

    void launchAnnouncedTwiceIsOneMessage()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.connectShell(ShellState::instance(), AppModel::instance());
        ShellState::instance()->setLaunchingAppId(QStringLiteral("a"));
        Q_EMIT AppModel::instance()->launched(QStringLiteral("a")); // process started, same moment
        QTest::qWait(30);
        QCOMPARE(helper.poll(), QStringList{"launch"});
        ShellState::instance()->setLaunchingAppId(QString());
    }

    void animatingIsClampedAndRateLimited()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.animating(300);
        boost.animating(300); // same frame
        boost.animating(300);
        QTRY_COMPARE(helper.poll(), QStringList{"animating 300"});
        QTest::qWait(120);
        boost.animating(999999);
        QTRY_COMPARE(helper.poll(), (QStringList{"animating 300", "animating 2000"}));
        QTest::qWait(120);
        boost.animating(-5);
        QTRY_COMPARE(helper.poll().last(), QStringLiteral("animating 1"));
    }

    void aFingerLeftStillIsNotRenewed()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(30);
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);
        QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
        QTest::qWait(300); // ten ticks, no event: the helper's own expiry ends the boost
        QCOMPARE(helper.poll(), QStringList{"touch"});
        QTest::touchEvent(&w, m_touch).move(1, QPoint(12, 10), &w);
        QTRY_COMPARE(helper.poll().size(), 2); // moving again renews
        QTest::touchEvent(&w, m_touch).release(1, QPoint(12, 10), &w);
    }

    void aTouchSequenceIsCappedEvenWhileMoving()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(20);
        boost.setMaxTouchMs(150);
        QWindow w;
        w.resize(100, 100);
        w.show();
        boost.install(&w);
        QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
        for (int i = 0; i < 60 && boost.touching(); ++i) {
            QTest::touchEvent(&w, m_touch).move(1, QPoint(10 + i % 5, 10), &w);
            QTest::qWait(10);
        }
        QVERIFY(!boost.touching()); // ended by the cap, though no TouchEnd came
        QTRY_COMPARE(helper.poll().last(), QStringLiteral("release"));
        const int n = helper.poll().size();
        QTest::touchEvent(&w, m_touch).release(1, QPoint(10, 10), &w); // the late TouchEnd
        QTest::qWait(60);
        QCOMPARE(helper.poll().size(), n); // no second release
    }

    void screenOffAndLockEndTheTouch()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.setRenewMs(10000);
        boost.connectShell(ShellState::instance(), nullptr);
        boost.touchBegan();
        ShellState::instance()->setProperty("screenOn", false);
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
        QVERIFY(!boost.touching());
        ShellState::instance()->setProperty("screenOn", true);
        helper.clear();
        ShellState::instance()->setProperty("locked", false); // (reset() leaves it locked)
        boost.touchBegan();
        ShellState::instance()->setProperty("locked", true);
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
        QVERIFY(!boost.touching());
        ShellState::instance()->setProperty("locked", false);
    }

    void aPartialWriteIsFinishedBeforeAnythingElse()
    {
        FakeHelper helper(path());
        HookedBoost boost(path());
        boost.setRenewMs(10000);
        int calls = 0;
        boost.hook = [&](const char *data, qint64 len) -> qint64 {
            // the first write takes 2 bytes only; later ones are normal
            return ::send(boost.fdForTest(), data, calls++ == 0 ? size_t(2) : size_t(len), MSG_NOSIGNAL | MSG_DONTWAIT);
        };
        boost.touchBegan(); // "to" written, "uch\n" pending
        boost.touchEnded(); // sends "uch\n" first, then "release\n"
        QTRY_COMPARE(helper.poll(), (QStringList{"touch", "release"}));
    }

    void aBrokenLinkNeverContinuesAFragment()
    {
        FakeHelper helper(path());
        HookedBoost boost(path());
        boost.setRenewMs(10000);
        int calls = 0;
        boost.hook = [&](const char *data, qint64 len) -> qint64 {
            const int n = calls++;
            if (n == 0)
                return ::send(boost.fdForTest(), data, 2, MSG_NOSIGNAL | MSG_DONTWAIT); // "to"
            if (n == 1) {
                errno = EPIPE; // finishing it fails: the link is gone
                return -1;
            }
            return ::send(boost.fdForTest(), data, size_t(len), MSG_NOSIGNAL | MSG_DONTWAIT);
        };
        boost.touchBegan();
        boost.touchEnded(); // reconnects and sends a whole "release", never "uch\nrelease"
        QTRY_COMPARE(helper.poll(), QStringList{"release"});
        QCOMPARE(helper.orphans(), QByteArray("to"));
    }

    void nothingBreaksWithoutAHelper()
    {
        QWindow w;
        w.resize(100, 100);
        w.show();
        for (const QString &p : {QString(), path(), QStringLiteral("/nonexistent/dir/x.sock"), QString(200, 'x')}) {
            InteractionBoost boost(p);
            boost.install(&w);
            boost.connectShell(ShellState::instance(), AppModel::instance());
            QTest::touchEvent(&w, m_touch).press(1, QPoint(10, 10), &w);
            QTest::touchEvent(&w, m_touch).release(1, QPoint(10, 10), &w);
            ShellState::instance()->setLaunchingAppId(QStringLiteral("x"));
            ShellState::instance()->setLaunchingAppId(QString());
            boost.animating(100);
            QVERIFY(!boost.connected());
            QCOMPARE(boost.sentCount(), 0);
        }
    }

    void defaultPathAndOffSwitch()
    {
        qunsetenv("TESSERA_BOOST_SOCKET");
        QCOMPARE(InteractionBoost::defaultSocketPath(), QStringLiteral("/run/tessera-boost.sock"));
        qputenv("TESSERA_BOOST_SOCKET", "off");
        QVERIFY(InteractionBoost::defaultSocketPath().isEmpty());
        qputenv("TESSERA_BOOST_SOCKET", "/tmp/x.sock");
        QCOMPARE(InteractionBoost::defaultSocketPath(), QStringLiteral("/tmp/x.sock"));
        qunsetenv("TESSERA_BOOST_SOCKET");
    }

    void reconnectsWhenTheHelperComesBack()
    {
        auto *helper = new FakeHelper(path());
        InteractionBoost boost(path());
        boost.setRetryMs(30);
        boost.touchBegan();
        QTRY_COMPARE(helper->poll(), QStringList{"touch"});
        boost.touchEnded();
        helper->poll();
        delete helper; // helper exits: socket closed and removed
        boost.launchStarted(); // dropped, no crash
        QTest::qWait(150);
        QVERIFY(!boost.connected());
        helper = new FakeHelper(path()); // restarted
        QTest::qWait(50);
        boost.launchFinished();
        boost.launchStarted();
        QTest::qWait(150);
        boost.touchBegan();
        QTRY_VERIFY(helper->poll().contains(QStringLiteral("touch")));
        boost.touchEnded();
        delete helper;
    }

    void sendIsFast()
    {
        FakeHelper helper(path());
        InteractionBoost boost(path());
        boost.touchBegan();
        boost.touchEnded();
        helper.clear();
        const int n = 2000;
        QElapsedTimer t;
        t.start();
        for (int i = 0; i < n; ++i) {
            boost.touchBegan();
            boost.touchEnded();
        }
        const double perMsgUs = double(t.nsecsElapsed()) / 1000.0 / (2 * n);
        qInfo("InteractionBoost: %.2f us per message (write to a unix socket, host)", perMsgUs);
        QVERIFY2(perMsgUs < 200.0, qPrintable(QString::number(perMsgUs)));
    }
};

QTEST_MAIN(TestInteractionBoost)
#include "tst_interactionboost.moc"
