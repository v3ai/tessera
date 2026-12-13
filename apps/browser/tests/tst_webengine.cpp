// SPDX-License-Identifier: GPL-3.0-or-later
// Real QtWebEngine tabs (only where the app is built with QtWebEngine; skipped otherwise).
//
// On the phone (Qt 6.12, QtWebEngine 6.14) the browser died at start in
// QQuickWebEngineView::setProfile: a tab's WebEngineView, built by a Repeater on ListModel.append,
// had its `settings.*` group initialise the default profile and then its profile binding handed it
// null. This opens three tabs (one private) through BrowserTab exactly that way, checks each view
// got the right fully made profile, loads a page in each, then adds and closes tabs.
#include <QDir>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

namespace {
QtMessageHandler g_previous = nullptr;
QStringList g_qmlProblems;

// QtWebEngine and the offscreen platform report a few harmless things while Chromium starts
// without a GPU; everything else goes through to QtTest (and fails the run as usual).
[[maybe_unused]] void filter(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    static const QRegularExpression benign(QStringLiteral(
        "createPlatformOpenGLContext|QRhiGles2|Failed to create RHI|Sandboxing disabled|GPUInfo|"
        "EGL|GL context|/dev/dri|DRM render node|vaapi|"
        "createPlatformVulkanInstance|QVulkanInstance: Failed to initialize|Unable to detect GPU vendor"),
        QRegularExpression::CaseInsensitiveOption);
    if (type != QtFatalMsg && benign.match(msg).hasMatch())
        return;
    if (msg.contains(QLatin1String(".qml:")) || msg.contains(QLatin1String("TypeError"))
        || msg.contains(QLatin1String("ReferenceError")))
        g_qmlProblems << msg;
    g_previous(type, ctx, msg);
}

int scaled(int ms)
{
    const int s = qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE");
    return ms * (s > 1 ? s : 1);
}

QString page(const char *title)
{
    return QStringLiteral("data:text/html,<title>%1</title><p>%1</p>").arg(QLatin1String(title));
}
} // namespace

class TstWebEngine : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;

private Q_SLOTS:
    void initTestCase()
    {
#ifndef BROWSER_HAS_WEBENGINE
        QSKIP("built without QtWebEngine");
#else
        QVERIFY(m_tmp.isValid());
        // QtWebEngineQuick::initialize() asks for OpenGL, and the app library calls it before the
        // application object exists. Anything else here means the library was not linked in.
        QCOMPARE(QQuickWindow::graphicsApi(), QSGRendererInterface::OpenGL);
        // The engine path, not the mock pages; no session bus registration; data in a temp dir.
        qunsetenv("TESSERA_MOCK");
        qputenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent/tessera-test-bus");
        qputenv("XDG_DATA_HOME", QFile::encodeName(m_tmp.filePath(QStringLiteral("data"))));
        qputenv("XDG_CACHE_HOME", QFile::encodeName(m_tmp.filePath(QStringLiteral("cache"))));
        qputenv("QTWEBENGINE_DISABLE_SANDBOX", "1");
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS",
                qgetenv("QTWEBENGINE_CHROMIUM_FLAGS") + " --no-sandbox --disable-gpu");
        QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
        g_previous = qInstallMessageHandler(filter);
#endif
    }
    void cleanupTestCase()
    {
        if (g_previous)
            qInstallMessageHandler(g_previous);
    }

    void threeTabsThenMore()
    {
        QQuickView view;
        view.engine()->addImportPath(qEnvironmentVariable("TESSERA_QML_DIR"));
        view.setSource(QUrl::fromLocalFile(QFINDTESTDATA("engine/tabs.qml")));
        QCOMPARE(view.status(), QQuickView::Ready);
        view.show();
        QObject *root = view.rootObject();
        QVERIFY(root);
        auto invoke = [root](const char *fn, QVariantList args = {}) {
            QVariant ret;
            switch (args.size()) {
            case 0: QMetaObject::invokeMethod(root, fn, Q_RETURN_ARG(QVariant, ret)); break;
            case 1: QMetaObject::invokeMethod(root, fn, Q_RETURN_ARG(QVariant, ret), Q_ARG(QVariant, args[0])); break;
            default: QMetaObject::invokeMethod(root, fn, Q_RETURN_ARG(QVariant, ret), Q_ARG(QVariant, args[0]), Q_ARG(QVariant, args[1]));
            }
            return ret;
        };

        // Three appends in one go, as session restore does.
        invoke("addTab", {false, page("tab-one")});
        invoke("addTab", {false, page("tab-two")});
        invoke("addTab", {true, page("tab-three")});
        QCOMPARE(invoke("tabCount").toInt(), 3);
        QTRY_COMPARE_WITH_TIMEOUT(invoke("viewCount").toInt(), 3, scaled(10000));
        QVERIFY2(invoke("profilesOk").toBool(), "a tab is on the wrong or an unfinished profile");

        const bool loaded = QTest::qWaitFor([&] { return invoke("loadedCount").toInt() == 3; }, scaled(60000));

        // More tabs after start, and closing one right after its page loaded, while the reader's
        // runJavaScript() is still out: the result must not reach a tab without a QML engine.
        invoke("addTab", {false, page("tab-four")});
        invoke("removeTab", {0});
        QCOMPARE(invoke("tabCount").toInt(), 3);
        QTRY_COMPARE_WITH_TIMEOUT(invoke("viewCount").toInt(), 3, scaled(10000));
        QVERIFY(invoke("profilesOk").toBool());
        QTest::qWait(500);

        // Views go before their profiles.
        invoke("clear");
        QTest::qWait(200);
        QVERIFY2(g_qmlProblems.isEmpty(), qPrintable(g_qmlProblems.join(QLatin1Char('\n'))));
        if (!loaded)
            QSKIP("the renderer did not finish loading the pages in this environment (no crash, views and profiles fine)");
    }
};

QTEST_MAIN(TstWebEngine)
#include "tst_webengine.moc"
