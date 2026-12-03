// SPDX-License-Identifier: GPL-3.0-or-later
// The shell crashed intermittently ~2 s after start (SIGSEGV at 0x20 in QQmlConnections::
// connectSignalsToMethods <- QQmlObjectCreator::finalize <- incubate <- IncubationController::
// timerEvent) while the deferred slots were created; it went away with the incremental GC off
// (IncubationController::configureGarbageCollector). The crash itself only reproduces in the
// whole shell under load: shell/tests/stress-boot.sh (ctest shell.stress_boot, label stress).
//
// This test pins the setting and exercises the controller: trees full of Connections with
// function handlers (and an asynchronous Loader) are created in 1 ms slices, over and over,
// with JavaScript garbage churned between the slices, and some are cleared while still
// incubating. A crash or an incubation error fails it. TESSERA_TEST_TIMEOUT_SCALE shrinks the
// rounds under emulation.
#include <QElapsedTimer>
#include <QJSEngine>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQmlIncubator>
#include <QTimer>
#include <QtTest>

#include "incubationcontroller.h"

namespace {

QByteArray treeQml(int children)
{
    QByteArray q = "import QtQuick\nItem {\n id: root\n property int n: 0\n"
                   " property var junk: ({})\n";
    q += " Connections { target: root; function onNChanged() { root.junk = ({ a: n }) }\n"
         "   function onWidthChanged() { } function onHeightChanged() { } }\n";
    for (int i = 0; i < children; ++i) {
        q += " Item { id: c" + QByteArray::number(i) + "; property var payload: ({ i: " + QByteArray::number(i)
            + ", s: 'x" + QByteArray::number(i) + "', arr: [1, 2, 3] })\n"
            "   Connections { target: root; function onNChanged() { c" + QByteArray::number(i)
            + ".payload = ({ n: root.n }) }\n"
            "     function onWidthChanged() { c" + QByteArray::number(i) + ".x = root.width }\n"
            "     function onHeightChanged() { } }\n"
            "   Connections { target: c" + QByteArray::number(i) + "; function onXChanged() { }\n"
            "     function onYChanged() { } function onVisibleChanged() { } }\n }\n";
    }
    // As the shell's slots: an asynchronous Loader whose item holds more Connections.
    q += " Loader { id: ld; asynchronous: true\n  sourceComponent: Component { Item { id: inner\n"
         "    property var p: ({ a: 1 })\n"
         "    Connections { target: root; function onNChanged() { inner.p = ({ b: root.n }) }\n"
         "      function onWidthChanged() { } }\n"
         "    Connections { target: ld; function onItemChanged() { } function onProgressChanged() { } }\n"
         "  } } }\n";
    q += "}\n";
    return q;
}

} // namespace

class TestIncubation : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase() { IncubationController::configureGarbageCollector(); }

    void gcIsNotIncremental()
    {
        QCOMPARE(qEnvironmentVariable("QV4_GC_TIMELIMIT"), QStringLiteral("0"));
    }

    void createAndDestroyUnderGarbageChurn()
    {
        QQmlEngine engine;
        auto *ctrl = new IncubationController(&engine);
        ctrl->setSliceMs(1);
        engine.setIncubationController(ctrl);
        QJSEngine *js = &engine;

        QQmlComponent comp(&engine);
        comp.setData(treeQml(24), QUrl(QStringLiteral("qrc:/stress/Tree.qml")));
        QVERIFY2(comp.isReady(), qPrintable(comp.errorString()));

        // Garbage between the slices: a zero timer interleaves with the controller's.
        QTimer churn;
        churn.setInterval(0);
        connect(&churn, &QTimer::timeout, this, [js] {
            js->evaluate(QStringLiteral("(function(){ var a = []; for (var i = 0; i < 3000; ++i)"
                                        " a.push({ k: i, s: 'v' + i, o: [i, i + 1] }); return a.length })()"));
        });
        if (!qEnvironmentVariableIsSet("QV4_MM_AGGRESSIVE_GC"))
            churn.start();

        const int scale = qMax(1, qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE"));
        const int rounds = qEnvironmentVariableIntValue("TESSERA_INCUBATION_ROUNDS") > 0
            ? qEnvironmentVariableIntValue("TESSERA_INCUBATION_ROUNDS") : 120 / scale;
        int created = 0, destroyed = 0;
        for (int r = 0; r < rounds; ++r) {
            QList<QQmlIncubator *> incubators;
            for (int k = 0; k < 4; ++k) {
                auto *inc = new QQmlIncubator(QQmlIncubator::Asynchronous);
                comp.create(*inc);
                incubators << inc;
            }
            QElapsedTimer t;
            t.start();
            while (t.elapsed() < 4000) {
                bool allDone = true;
                for (QQmlIncubator *inc : std::as_const(incubators))
                    allDone = allDone && !inc->isLoading();
                if (allDone)
                    break;
                QTest::qWait(1);
                // Every third round, tear one down while it is still incubating.
                if (r % 3 == 0 && incubators.constFirst()->isLoading()) {
                    incubators.constFirst()->clear();
                    ++destroyed;
                }
            }
            for (QQmlIncubator *inc : std::as_const(incubators)) {
                QVERIFY2(!inc->isError(), "incubation error");
                if (inc->isReady()) {
                    ++created;
                    // The handlers must be live: change root.n and let every Connections run.
                    QObject *root = inc->object();
                    root->setProperty("n", r + 1);
                    root->setProperty("width", r + 10);
                }
                delete inc; // deletes the object
            }
            QTest::qWait(0);
        }
        churn.stop();
        QVERIFY(created > rounds / 2);
        QVERIFY(ctrl->slices() > rounds);
        qInfo("created %d, cleared mid-incubation %d, slices %d", created, destroyed, ctrl->slices());
    }
};

QTEST_MAIN(TestIncubation)
#include "tst_incubation.moc"
