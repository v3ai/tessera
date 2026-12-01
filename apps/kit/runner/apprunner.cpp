// SPDX-License-Identifier: GPL-3.0-or-later
#include "apprunner.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QWheelEvent>
#include <QtTest/QTest>

namespace {

QSize parseSize(const QString &s, const QSize &fallback)
{
    const QStringList p = s.split(QLatin1Char('x'));
    if (p.size() == 2 && p[0].toInt() > 0 && p[1].toInt() > 0)
        return QSize(p[0].toInt(), p[1].toInt());
    return fallback;
}

void setDefaultEnv(const char *k, const QByteArray &v)
{
    if (!qEnvironmentVariableIsSet(k))
        qputenv(k, v);
}

QObject *findByName(QObject *root, const QString &name)
{
    if (!root)
        return nullptr;
    if (root->objectName() == name)
        return root;
    if (auto *item = qobject_cast<QQuickItem *>(root)) {
        for (QQuickItem *c : item->childItems())
            if (QObject *o = findByName(c, name))
                return o;
    }
    for (QObject *c : root->children())
        if (QObject *o = findByName(c, name))
            return o;
    return nullptr;
}

QPoint pt(const QJsonValue &v)
{
    const QJsonArray a = v.toArray();
    return QPoint(qRound(a.at(0).toDouble()), qRound(a.at(1).toDouble()));
}

class Shot
{
public:
    Shot(QQuickWindow *w, const QString &outPath)
        : m_win(w)
        , m_out(outPath)
    {
    }

    bool save(const QString &name)
    {
        QString path = name;
        if (QFileInfo(path).isRelative())
            path = QFileInfo(m_out).absolutePath() + QLatin1Char('/') + name;
        QDir().mkpath(QFileInfo(path).absolutePath());
        QImage img = m_win->grabWindow();
        if (img.isNull() || !img.save(path)) {
            fprintf(stderr, "tessera-app: could not write %s\n", qPrintable(path));
            return false;
        }
        fprintf(stdout, "tessera-app: wrote %s (%dx%d)\n", qPrintable(path), img.width(), img.height());
        return true;
    }

    // Returns 0 on success, 6 on a failed expectation, 2 on a bad script.
    int run(const QJsonArray &steps)
    {
        for (const QJsonValue &sv : steps) {
            const QJsonObject s = sv.toObject();
            const int rc = step(s);
            if (rc)
                return rc;
        }
        return 0;
    }

private:
    QObject *target(const QJsonObject &o)
    {
        const QString name = o.value(QStringLiteral("objectName")).toString();
        QObject *obj = findByName(m_win->contentItem(), name);
        if (!obj)
            fprintf(stderr, "tessera-app: no object named '%s'\n", qPrintable(name));
        return obj;
    }

    void settle(int ms) { QTest::qWait(ms); }

    int step(const QJsonObject &s)
    {
        if (s.contains(QStringLiteral("wait"))) {
            settle(s.value(QStringLiteral("wait")).toInt());
        } else if (s.contains(QStringLiteral("tap"))) {
            const QPoint p = pt(s.value(QStringLiteral("tap")));
            QTest::mouseClick(m_win, Qt::LeftButton, {}, p, 30);
            settle(60);
        } else if (s.contains(QStringLiteral("longpress"))) {
            const QPoint p = pt(s.value(QStringLiteral("longpress")));
            QTest::mousePress(m_win, Qt::LeftButton, {}, p);
            settle(s.value(QStringLiteral("ms")).toInt(700));
            if (s.value(QStringLiteral("release")).toBool(false))
                QTest::mouseRelease(m_win, Qt::LeftButton, {}, p);
            settle(60);
        } else if (s.contains(QStringLiteral("drag"))) {
            const QJsonObject d = s.value(QStringLiteral("drag")).toObject();
            const QPoint a = pt(d.value(QStringLiteral("from")));
            const QPoint b = pt(d.value(QStringLiteral("to")));
            const int ms = d.value(QStringLiteral("ms")).toInt(300);
            const int n = qMax(6, ms / 16);
            QTest::mousePress(m_win, Qt::LeftButton, {}, a);
            for (int i = 1; i <= n; ++i) {
                const qreal t = qreal(i) / n;
                QTest::mouseMove(m_win, QPoint(qRound(a.x() + (b.x() - a.x()) * t), qRound(a.y() + (b.y() - a.y()) * t)));
                settle(ms / n);
            }
            if (d.value(QStringLiteral("release")).toBool(true))
                QTest::mouseRelease(m_win, Qt::LeftButton, {}, b);
            settle(60);
        } else if (s.contains(QStringLiteral("release"))) {
            QTest::mouseRelease(m_win, Qt::LeftButton, {}, pt(s.value(QStringLiteral("release"))));
            settle(60);
        } else if (s.contains(QStringLiteral("scroll"))) {
            const QJsonObject d = s.value(QStringLiteral("scroll")).toObject();
            const QPointF at = pt(d.value(QStringLiteral("at")));
            const int dy = d.value(QStringLiteral("dy")).toInt();
            QWheelEvent ev(at, m_win->mapToGlobal(at), QPoint(0, dy), QPoint(0, dy), Qt::NoButton, Qt::NoModifier,
                           Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(m_win, &ev);
            settle(120);
        } else if (s.contains(QStringLiteral("type"))) {
            for (const QChar c : s.value(QStringLiteral("type")).toString())
                QTest::keyClick(m_win, c.toLatin1());
            settle(60);
        } else if (s.contains(QStringLiteral("key"))) {
            static const QHash<QString, Qt::Key> keys = {
                {QStringLiteral("Return"), Qt::Key_Return}, {QStringLiteral("Escape"), Qt::Key_Escape},
                {QStringLiteral("Backspace"), Qt::Key_Backspace}, {QStringLiteral("Tab"), Qt::Key_Tab},
                {QStringLiteral("Up"), Qt::Key_Up}, {QStringLiteral("Down"), Qt::Key_Down},
            };
            QTest::keyClick(m_win, keys.value(s.value(QStringLiteral("key")).toString(), Qt::Key_unknown));
            settle(60);
        } else if (s.contains(QStringLiteral("set"))) {
            const QJsonObject d = s.value(QStringLiteral("set")).toObject();
            QObject *o = target(d);
            if (!o)
                return 2;
            o->setProperty(d.value(QStringLiteral("property")).toString().toUtf8().constData(),
                           d.value(QStringLiteral("value")).toVariant());
            settle(60);
        } else if (s.contains(QStringLiteral("call"))) {
            const QJsonObject d = s.value(QStringLiteral("call")).toObject();
            QObject *o = target(d);
            if (!o)
                return 2;
            const QByteArray method = d.value(QStringLiteral("method")).toString().toUtf8();
            const QJsonArray args = d.value(QStringLiteral("args")).toArray();
            // Up to 10 arguments, each passed as a QVariant (QML functions take var parameters).
            bool called = false;
            if (args.size() <= 10) {
                QVariant vals[10];
                QGenericArgument a[10];
                for (qsizetype i = 0; i < args.size(); ++i) {
                    vals[i] = args[i].toVariant();
                    a[i] = QGenericArgument("QVariant", &vals[i]);
                }
                called = QMetaObject::invokeMethod(o, method.constData(), Qt::DirectConnection, a[0], a[1], a[2], a[3],
                                                   a[4], a[5], a[6], a[7], a[8], a[9]);
            }
            if (!called) {
                fprintf(stderr, "tessera-app: cannot call %s\n", qPrintable(d.value(QStringLiteral("method")).toString()));
                return 2;
            }
            settle(60);
        } else if (s.contains(QStringLiteral("expect"))) {
            return expect(s.value(QStringLiteral("expect")).toObject());
        } else if (s.contains(QStringLiteral("shot"))) {
            if (!save(s.value(QStringLiteral("shot")).toString()))
                return 2;
        } else {
            fprintf(stderr, "tessera-app: unknown script step\n");
            return 2;
        }
        return 0;
    }

    int expect(const QJsonObject &e)
    {
        QObject *o = target(e);
        if (!o)
            return 6;
        const QString prop = e.value(QStringLiteral("property")).toString();
        const QVariant actual = o->property(prop.toUtf8().constData());
        bool ok = true;
        if (e.contains(QStringLiteral("value"))) {
            const QVariant want = e.value(QStringLiteral("value")).toVariant();
            if (want.typeId() == QMetaType::Double || want.typeId() == QMetaType::LongLong)
                ok = qAbs(actual.toDouble() - want.toDouble()) < 1e-3;
            else if (want.typeId() == QMetaType::Bool)
                ok = actual.toBool() == want.toBool();
            else
                ok = actual.toString() == want.toString();
        }
        if (e.contains(QStringLiteral("min")))
            ok = ok && actual.toDouble() >= e.value(QStringLiteral("min")).toDouble();
        if (e.contains(QStringLiteral("max")))
            ok = ok && actual.toDouble() <= e.value(QStringLiteral("max")).toDouble();
        if (e.contains(QStringLiteral("contains")))
            ok = ok && actual.toString().contains(e.value(QStringLiteral("contains")).toString());
        if (!ok)
            fprintf(stderr, "tessera-app: expectation failed: %s.%s is '%s'\n",
                    qPrintable(e.value(QStringLiteral("objectName")).toString()), qPrintable(prop),
                    qPrintable(actual.toString()));
        return ok ? 0 : 6;
    }

    QQuickWindow *m_win;
    QString m_out;
};

} // namespace

namespace tessera {

int runApp(int argc, char **argv, const AppInfo &info)
{
    QString shotPath = qEnvironmentVariable("TESSERA_APP_SHOT");
    if (!shotPath.isEmpty())
        shotPath = QFileInfo(shotPath).absoluteFilePath();
    const bool shot = !shotPath.isEmpty();
    if (shot) {
        // Headless by default: software Quick on the offscreen platform. Run under
        // Xvfb with QT_QPA_PLATFORM=xcb for the GL path (blur, shaders): apps/tools/app-shot.sh --gl
        setDefaultEnv("QT_QPA_PLATFORM", "offscreen");
        if (qgetenv("QT_QPA_PLATFORM") == "offscreen")
            setDefaultEnv("QT_QUICK_BACKEND", "software");
        setDefaultEnv("QT_SCALE_FACTOR", qEnvironmentVariable("TESSERA_APP_SHOT_SCALE", QStringLiteral("2")).toUtf8());
        setDefaultEnv("TESSERA_MOCK", "1");
        setDefaultEnv("QT_QUICK_CONTROLS_STYLE", "Basic");
    }

    // TESSERA_APP_SOFTWARE=1: Qt Quick software renderer (shm buffers) for hosts without EGL,
    // e.g. the offscreen nested compositor. The shell does not forward QT_QUICK_BACKEND.
    if (qEnvironmentVariableIntValue("TESSERA_APP_SOFTWARE") > 0)
        setDefaultEnv("QT_QUICK_BACKEND", "software");

    QGuiApplication app(argc, argv);
    app.setApplicationName(info.desktopId);
    app.setApplicationDisplayName(info.title);
    app.setDesktopFileName(info.desktopId);

    QQmlApplicationEngine engine;
    // Import paths. addImportPath() prepends, so add in reverse priority: the build tree
    // (applicationDirPath()/../qml), the installed prefix, then the explicit override last so it wins.
    engine.addImportPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../qml"));
#ifdef TESSERA_APP_INSTALL_QML_REL
    engine.addImportPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../" TESSERA_APP_INSTALL_QML_REL));
#endif
    const QString envDir = qEnvironmentVariable("TESSERA_QML_DIR");
    if (!envDir.isEmpty())
        engine.addImportPath(envDir);

    int loadFailed = 0;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [&] {
        loadFailed = 3;
        QCoreApplication::exit(3);
    });
    // Screenshot mode only: TESSERA_APP_SHOT_QML=<file.qml> loads that root instead of the app
    // (Kit demo scenes in apps/kit/screens/scenes, see apps/kit/screens/make-screens.sh).
    const QString sceneFile = shot ? qEnvironmentVariable("TESSERA_APP_SHOT_QML") : QString();
    if (!sceneFile.isEmpty())
        engine.load(QUrl::fromLocalFile(QFileInfo(sceneFile).absoluteFilePath()));
    else
        engine.loadFromModule(info.module, info.type);
    if (loadFailed || engine.rootObjects().isEmpty()) {
        fprintf(stderr, "tessera-app: could not load %s/%s\n", qPrintable(info.module), qPrintable(info.type));
        return 3;
    }
    if (!shot)
        return app.exec();

    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!win) {
        fprintf(stderr, "tessera-app: Main.qml root must be a Window (use Kit AppWindow)\n");
        return 3;
    }
    const QSize size = parseSize(qEnvironmentVariable("TESSERA_APP_SHOT_SIZE"), QSize(393, 807));
    win->setWidth(size.width());
    win->setHeight(size.height());
    win->setMinimumSize(size);
    win->setMaximumSize(size);
    win->show();

    int rc = 0;
    QTimer::singleShot(0, &app, [&] {
        (void)QTest::qWaitForWindowExposed(win, 5000);
        QTest::qWait(qEnvironmentVariableIntValue("TESSERA_APP_SHOT_DELAY") > 0
                         ? qEnvironmentVariableIntValue("TESSERA_APP_SHOT_DELAY")
                         : 700);
        Shot shotter(win, shotPath);
        QString script = qEnvironmentVariable("TESSERA_APP_SHOT_SCRIPT");
        if (script.startsWith(QLatin1Char('@'))) {
            QFile f(script.mid(1));
            script = f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
        }
        if (!script.trimmed().isEmpty()) {
            QJsonParseError err;
            const QJsonDocument doc = QJsonDocument::fromJson(script.toUtf8(), &err);
            if (err.error != QJsonParseError::NoError || !doc.isArray()) {
                fprintf(stderr, "tessera-app: bad TESSERA_APP_SHOT_SCRIPT: %s\n", qPrintable(err.errorString()));
                rc = 2;
                app.quit();
                return;
            }
            rc = shotter.run(doc.array());
        }
        if (rc == 0 && !shotter.save(shotPath))
            rc = 2;
        app.quit();
    });
    app.exec();
    return rc;
}

} // namespace tessera
