// SPDX-License-Identifier: GPL-3.0-or-later
// AppSuspender: background apps that opted in are stopped after the delay and continued when
// they are needed; under memory pressure the least recently used background app is closed.
// The window list, kill(2), /proc/meminfo and the close are replaced, except in the one test
// that stops and continues a real child process.
#include <QFile>
#include <QProcess>
#include <QSignalSpy>
#include <QTest>

#include "appprewarmer.h"
#include "appsuspender.h"
#include "processreaper.h"
#include "session.h"
#include "shellstate.h"

#include <csignal>

using Win = AppSuspender::Win;

class TestAppSuspender : public QObject
{
    Q_OBJECT

    AppSuspender::Windows m_windows;
    QList<QPair<qint64, int>> m_signals;
    QList<int> m_closed;
    qint64 m_available = 4 * 1024 * 1024;

    static Win win(int id, qint64 pid, const QString &appId, bool suspendable = true, int root = -1)
    {
        Win w;
        w.id = id;
        w.root = root < 0 ? id : root;
        w.pid = pid;
        w.appId = appId;
        w.suspendable = suspendable;
        return w;
    }

    void wire(AppSuspender &s)
    {
        s.setLister([this] { return m_windows; });
        s.setSignaller([this](qint64 pid, int sig) {
            m_signals << qMakePair(pid, sig);
            return 0;
        });
        s.setCloser([this](int id) { m_closed << id; });
        s.setMemoryReader([this] { return m_available; });
        s.setFreezeDelayMs(60);
        s.setLowMemoryKb(1024 * 1024);
    }

    static QChar processState(qint64 pid)
    {
        QFile f(QStringLiteral("/proc/%1/stat").arg(pid));
        if (!f.open(QIODevice::ReadOnly))
            return QLatin1Char('?');
        const QByteArray stat = f.readAll();
        return QLatin1Char(stat.at(stat.lastIndexOf(')') + 2));
    }

private Q_SLOTS:
    void init()
    {
        ShellState::instance()->reset();
        ShellState::instance()->setProperty("locked", false);
        ShellState::instance()->setProperty("screenOn", true);
        m_windows = {};
        m_signals.clear();
        m_closed.clear();
        m_available = 4 * 1024 * 1024;
    }

    void cleanup() { AppPrewarmer::instance()->setSuspended(false); }

    void freezesHiddenAppsAfterTheDelay()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        // Notes on screen, Contacts and Music (no opt-in) behind it.
        m_windows.list = {win(1, 101, QStringLiteral("notes")), win(2, 102, QStringLiteral("contacts")),
                          win(3, 103, QStringLiteral("music"), false)};
        m_windows.activeRoot = 1;
        s.evaluate();
        QVERIFY(m_signals.isEmpty()); // not before the delay
        QTRY_COMPARE(s.frozenCount(), 1);
        QVERIFY(s.isFrozen(102));
        QCOMPARE(m_signals, (QList<QPair<qint64, int>>{{102, SIGSTOP}}));
        QTest::qWait(150);
        QCOMPARE(m_signals.size(), 1); // the app on screen and Music keep running

        // Switching to Contacts continues it at once and Notes gets its own delay.
        m_windows.activeRoot = 2;
        s.evaluate();
        QVERIFY(!s.isFrozen(102));
        QCOMPARE(m_signals.last(), qMakePair(qint64(102), int(SIGCONT)));
        QTRY_VERIFY(s.isFrozen(101));
    }

    void dialogsBelongToTheirApp()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        // The active window is a dialog (root 1) of the app: its process is in sight.
        m_windows.list = {win(5, 101, QStringLiteral("notes"), true, 1), win(1, 101, QStringLiteral("notes")),
                          win(2, 102, QStringLiteral("contacts"))};
        m_windows.activeRoot = 1;
        s.evaluate();
        QTRY_VERIFY(s.isFrozen(102));
        QTest::qWait(120);
        QVERIFY(!s.isFrozen(101));
    }

    void homeLockAndScreenOffHideEverything()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        m_windows.list = {win(1, 101, QStringLiteral("notes"))};
        m_windows.activeRoot = 1;
        s.evaluate();
        QTest::qWait(120);
        QVERIFY(!s.isFrozen(101));
        ShellState::instance()->setProperty("locked", true); // evaluate() through the signal
        QTRY_VERIFY(s.isFrozen(101));
        ShellState::instance()->setProperty("locked", false);
        QVERIFY(!s.isFrozen(101));
        m_windows.activeRoot = -1; // home
        s.evaluate();
        QTRY_VERIFY(s.isFrozen(101));
    }

    void switcherLaunchAndGoneWindowsContinue()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        m_windows.list = {win(1, 101, QStringLiteral("notes")), win(2, 102, QStringLiteral("contacts"))};
        s.evaluate();
        QTRY_COMPARE(s.frozenCount(), 2);
        // The switcher shows every card: they may be closed or picked.
        ShellState::instance()->setProperty("switcherOpen", true);
        QCOMPARE(s.frozenCount(), 0);
        ShellState::instance()->setProperty("switcherOpen", false);
        QTRY_COMPARE(s.frozenCount(), 2);
        // A second launch of Contacts (a URL to forward): only that app runs again.
        s.thawApp(QStringLiteral("contacts"));
        QVERIFY(!s.isFrozen(102));
        QVERIFY(s.isFrozen(101));
        // A window that went away: its process is continued (a pending SIGTERM gets through).
        m_signals.clear();
        m_windows.list.removeFirst();
        s.evaluate();
        QCOMPARE(m_signals, (QList<QPair<qint64, int>>{{101, SIGCONT}}));
        QVERIFY(!s.isFrozen(101));
    }

    void turningItOffContinuesEverything()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        m_windows.list = {win(1, 101, QStringLiteral("notes"))};
        s.evaluate();
        QTRY_VERIFY(s.isFrozen(101));
        s.setFreezing(false);
        QVERIFY(!s.isFrozen(101));
        QTest::qWait(150);
        QCOMPARE(s.frozenCount(), 0);
        {
            AppSuspender scoped(nullptr, nullptr);
            wire(scoped);
            m_signals.clear();
            scoped.evaluate();
            QTRY_VERIFY(scoped.isFrozen(101));
        }
        QCOMPARE(m_signals.last(), qMakePair(qint64(101), int(SIGCONT))); // the destructor
    }

    void neverTheShellOrSharedProcesses()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        m_windows.list = {win(1, QCoreApplication::applicationPid(), QStringLiteral("self")), win(2, 1, QStringLiteral("init")),
                          win(3, 0, QStringLiteral("mock")), win(4, 104, QStringLiteral("x11"), false)};
        s.evaluate();
        QTest::qWait(200);
        QVERIFY(m_signals.isEmpty());
    }

    void stopsAndContinuesARealProcess()
    {
        QProcess child;
        child.start(QStringLiteral("sleep"), {QStringLiteral("30")});
        QVERIFY(child.waitForStarted());
        const qint64 pid = child.processId();
        {
            AppSuspender s(nullptr, nullptr);
            wire(s);
            s.setSignaller(nullptr); // real signals, and the start-time check
            m_windows.list = {win(1, pid, QStringLiteral("notes"))};
            s.evaluate();
            QTRY_VERIFY(s.isFrozen(pid));
            QTRY_COMPARE(processState(pid), QLatin1Char('T'));
            m_windows.activeRoot = 1;
            s.evaluate();
            QTRY_VERIFY(processState(pid) != QLatin1Char('T'));
        }
        child.kill();
        QVERIFY(child.waitForFinished(5000));
    }

    void lowMemoryClosesTheOldestBackgroundApp()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        QSignalSpy trimmed(&s, &AppSuspender::trimmed);
        // Most recently used first; 1 is on screen.
        m_windows.list = {win(1, 101, QStringLiteral("notes")), win(2, 102, QStringLiteral("contacts")),
                          win(3, 103, QStringLiteral("music"), false), win(4, 104, QStringLiteral("photos")),
                          win(5, 105, QStringLiteral("weather"))};
        m_windows.activeRoot = 1;
        s.evaluate();
        QTRY_COMPARE(s.frozenCount(), 3);
        QCOMPARE(s.checkMemory(), -1); // plenty
        QVERIFY(!AppPrewarmer::instance()->suspended());

        m_available = 900 * 1024; // below the limit
        m_signals.clear();
        QCOMPARE(s.checkMemory(), 5);
        QCOMPARE(m_closed, (QList<int>{5}));
        QCOMPARE(trimmed.size(), 1);
        QCOMPARE(trimmed.first().at(1).toString(), QStringLiteral("weather"));
        // Continued first, so it can answer the close; and the idle app host is given up.
        QCOMPARE(m_signals, (QList<QPair<qint64, int>>{{105, SIGCONT}}));
        QVERIFY(AppPrewarmer::instance()->suspended());
        m_windows.list.removeLast();
        s.evaluate();

        // One per check, never the app on screen, never the two most recent background apps.
        QCOMPARE(s.checkMemory(), 4);
        m_windows.list.removeLast();
        s.evaluate();
        QCOMPARE(s.checkMemory(), -1);
        QCOMPARE(m_closed, (QList<int>{5, 4}));

        m_available = 4 * 1024 * 1024;
        QCOMPARE(s.checkMemory(), -1);
        QVERIFY(!AppPrewarmer::instance()->suspended());
    }

    void criticalMemoryKills()
    {
        AppSuspender s(nullptr, nullptr);
        wire(s);
        s.setKeepRecent(0);
        m_windows.list = {win(1, 101, QStringLiteral("notes")), win(2, 102, QStringLiteral("music"), false)};
        m_windows.activeRoot = 1;
        m_available = 300 * 1024; // less than half the limit: no time to wait for a close
        QCOMPARE(s.checkMemory(), 2);
        QVERIFY(m_closed.isEmpty());
        QCOMPARE(m_signals, (QList<QPair<qint64, int>>{{102, SIGKILL}}));
        // No limit, no policy.
        s.setLowMemoryKb(0);
        QCOMPARE(s.checkMemory(), -1);
    }
};

QTEST_MAIN(TestAppSuspender)
#include "tst_appsuspender.moc"
