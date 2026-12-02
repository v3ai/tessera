// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-kit-bench - creation cost of QML components (Kit rows, cells, controls), measured as
// the GUI thread's CPU time so other load on the machine barely moves the numbers.
//
//   tessera-kit-bench apps/kit/perf/RowBench.qml [--n 300] [--reps 7]
//
// The file's root is an Item with `property var benches: [["label", component], ...]`. Each
// component is instantiated n times into the root (inside a 393 x 807 offscreen window, one
// frame rendered per batch), best of `reps` batches. Prints one line per bench:
//   <label>  create us/instance  render ms/batch  items/instance
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QJSValue>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtTest/QTest>

#include <algorithm>
#include <cstdio>
#include <ctime>

namespace {

double cpuMs()
{
    timespec ts{};
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
    return double(ts.tv_sec) * 1e3 + double(ts.tv_nsec) / 1e6;
}

int countItems(QQuickItem *item)
{
    int n = 1;
    for (QQuickItem *c : item->childItems())
        n += countItems(c);
    return n;
}

} // namespace

int main(int argc, char **argv)
{
    qputenv("QT_QPA_PLATFORM", qgetenv("QT_QPA_PLATFORM").isEmpty() ? "offscreen" : qgetenv("QT_QPA_PLATFORM"));
    qputenv("TESSERA_MOCK", "1");
    QGuiApplication app(argc, argv);
    QCommandLineParser p;
    p.addPositionalArgument(QStringLiteral("file"), QStringLiteral("QML file with `benches`"));
    p.addOption({QStringLiteral("n"), QStringLiteral("instances per batch"), QStringLiteral("n"), QStringLiteral("300")});
    p.addOption({QStringLiteral("reps"), QStringLiteral("batches (best one counts)"), QStringLiteral("reps"), QStringLiteral("7")});
    p.addOption({QStringLiteral("import"), QStringLiteral("QML import path"), QStringLiteral("dir")});
    p.process(app);
    if (p.positionalArguments().isEmpty())
        p.showHelp(2);
    const int n = std::max(1, p.value(QStringLiteral("n")).toInt());
    const int reps = std::max(1, p.value(QStringLiteral("reps")).toInt());

    QQmlEngine engine;
    if (p.isSet(QStringLiteral("import")))
        engine.addImportPath(p.value(QStringLiteral("import")));
    const QString envDir = qEnvironmentVariable("TESSERA_QML_DIR");
    if (!envDir.isEmpty())
        engine.addImportPath(envDir);
    QQmlComponent rootComp(&engine, QUrl::fromLocalFile(p.positionalArguments().first()));
    QObject *rootObj = rootComp.create();
    auto *root = qobject_cast<QQuickItem *>(rootObj);
    if (!root) {
        fprintf(stderr, "%s\n", qPrintable(rootComp.errorString()));
        return 3;
    }
    QQuickWindow win;
    win.resize(393, 807);
    root->setParentItem(win.contentItem());
    win.show();
    (void)QTest::qWaitForWindowExposed(&win);

    const QJSValue benches = engine.toScriptValue(root->property("benches"));
    const int count = benches.property(QStringLiteral("length")).toInt();
    for (int b = 0; b < count; ++b) {
        const QJSValue entry = benches.property(quint32(b));
        const QString label = entry.property(0).toString();
        auto *comp = qobject_cast<QQmlComponent *>(entry.property(1).toQObject());
        if (!comp) {
            fprintf(stderr, "bench %s: not a Component\n", qPrintable(label));
            return 2;
        }
        double bestCreate = 1e18;
        double bestRender = 1e18;
        int items = 0;
        for (int r = 0; r < reps + 1; ++r) {          // the first batch warms caches up
            QList<QQuickItem *> made;
            made.reserve(n);
            const double t0 = cpuMs();
            for (int i = 0; i < n; ++i) {
                QObject *o = comp->beginCreate(comp->creationContext() ? comp->creationContext() : engine.rootContext());
                auto *it = qobject_cast<QQuickItem *>(o);
                if (it) {
                    it->setParentItem(root);
                    it->setY(i % 20 * 44);
                }
                comp->completeCreate();
                if (it)
                    made.append(it);
            }
            const double t1 = cpuMs();
            win.grabWindow();                           // polish + sync + render once
            const double t2 = cpuMs();
            if (!made.isEmpty())
                items = countItems(made.first());
            qDeleteAll(made);
            QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
            if (r == 0)
                continue;
            bestCreate = std::min(bestCreate, (t1 - t0) * 1000.0 / n);
            bestRender = std::min(bestRender, t2 - t1);
        }
        printf("%-34s create %7.1f us   render %6.1f ms   items %d\n", qPrintable(label), bestCreate, bestRender, items);
        fflush(stdout);
    }
    delete rootObj;
    return 0;
}
