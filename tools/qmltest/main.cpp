// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-qmltest — QuickTest runner for module tests (tests/tst_*.qml).
// Defaults to the offscreen platform + mock services so it runs with no display.
//   tessera-qmltest -input modules/foo/tests/tst_foo.qml -import build/qml
#include <QtQuickTest>
#include <QQmlEngine>
#include <QQmlContext>
#include <QElapsedTimer>
#include <QDir>
#include <QCoreApplication>
#include <QTimer>

#include <atomic>
#include <cstdio>

#include "hardwarekeys.h"
#include "qtquirks.h"
#include "qtquirks.h"
#include "velocitytracker.h"

namespace {
// Qt-internal messages that say nothing about the code under test. ctest fails a test on any
// QWARN, so these are dropped before QtTest's handler sees them; everything else passes through.
//  - "QUnifiedTimer::stopAnimationDriver: driver is not running": QUnifiedTimer stops its
//    animation driver a second time when the last animation of a frame ends after the window's
//    render loop already stopped it. Seen only on very slow hosts (QEMU in the aarch64 package
//    check), in tests whose animations end around a window being destroyed or a frame skipped.
bool benignQtMessage(QtMsgType type, const QString &msg)
{
    return type == QtWarningMsg && msg == QLatin1String("QUnifiedTimer::stopAnimationDriver: driver is not running");
}

std::atomic<QtMessageHandler> g_next{nullptr};
thread_local bool t_inside = false;

void filterMessages(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    if (benignQtMessage(type, msg))
        return;
    const QtMessageHandler next = g_next.load();
    // QtTest's handler hands messages back to the one it replaced (possibly this one) once it
    // stopped logging: print those directly instead of going round in circles.
    if (t_inside || !next) {
        fprintf(stderr, "%s\n", qPrintable(qFormatLogMessage(type, ctx, msg)));
        return;
    }
    t_inside = true;
    next(type, ctx, msg);
    t_inside = false;
}

// QtTest installs its handler when the first TestCase starts, after the engine exists: put the
// filter back in front of whatever is installed now.
void keepFilterInFront()
{
    const QtMessageHandler prev = qInstallMessageHandler(filterMessages);
    if (prev != filterMessages)
        g_next.store(prev);
}
} // namespace

// `TestInput` in every test: replays input as a device delivers it. A touch panel stamps each
// report when it is written; reports made while the GUI thread is busy (a slow frame) arrive
// together afterwards, still carrying those times. QtTest stamps events when they are sent, so
// a test that wants the queue stamps the next event itself:
//   const t0 = TestInput.lastPointerTimestamp()      // after the press
//   TestInput.stampNextPointerEvent(t0 + 16); seq.move(...).commit()
class TestInput : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE double lastPointerTimestamp() const { return VelocityTracker::EventClock::lastTimestamp(); }
    Q_INVOKABLE void stampNextPointerEvent(double timestampMs) { VelocityTracker::EventClock::stampNextEventForTest(timestampMs); }
    // Keep the GUI thread busy (a frame that takes this long).
    Q_INVOKABLE void stall(int ms)
    {
        QElapsedTimer t;
        t.start();
        while (t.elapsed() < ms) { }
    }
};

class Setup : public QObject
{
    Q_OBJECT
public Q_SLOTS:
    void applicationAvailable()
    {
        HardwareKeys::instance()->install();
    }
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        const QString dir = qEnvironmentVariable("TESSERA_QML_DIR", QStringLiteral(TESSERA_BUILD_QML_DIR));
        engine->addImportPath(dir);
        engine->rootContext()->setContextProperty(QStringLiteral("TestInput"), new TestInput(engine));
        keepFilterInFront();
        auto *t = new QTimer(engine);
        t->setInterval(20);
        connect(t, &QTimer::timeout, this, keepFilterInFront);
        t->start();
    }
};

int main(int argc, char **argv)
{
    auto setDefault = [](const char *k, const char *v) {
        if (qEnvironmentVariableIsEmpty(k))
            qputenv(k, v);
    };
    tessera::applyQtQuirks();     // as on the phone
    tessera::applyQtQuirks();     // as on the phone
    setDefault("QT_QPA_PLATFORM", "offscreen");
    setDefault("TESSERA_MOCK", "1");
    setDefault("TESSERA_EPHEMERAL", "1");
    setDefault("QT_IM_MODULE", "qtvirtualkeyboard");
    // As in the shell: no QtVirtualKeyboard desktop panel window for fields focused before a Keyboard exists.
    setDefault("QT_VIRTUALKEYBOARD_DESKTOP_DISABLE", "1");
    setDefault("QT_QUICK_CONTROLS_STYLE", "Basic");
    Setup setup;
    return quick_test_main_with_setup(argc, argv, "tessera", nullptr, &setup);
}

#include "main.moc"
