// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-shot — render the shell or any module component to a PNG, headless.
// See `tessera-shot --help` and docs/TESTING.md.
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QStandardPaths>
#include <QTimer>
#include <QtTest/QTest>

#include "qtquirks.h"

#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "hardwarekeys.h"
#include "session.h"
#include "shellstate.h"

namespace {

const char *kUsage = R"USAGE(Usage: tessera-shot [options]

Render the whole shell or a single module component to PNG without a display.

  --component <c>     "shell" (default), "Tessera.<Module>/<Type>", or a .qml file
  --out <file.png>    output path (default /tmp/tessera-shot.png)
  --size <WxH>        logical size in points (default: device profile, 393x851)
  --scale <s>         device pixel ratio of the PNG (default 2). The profile's own
                      scale gives exactly its panel size (reference: 1080 px wide)
  --dark | --light    appearance (ShellState.darkMode)
  --state <json>      ShellState overrides, e.g. '{"ccOpen":true,"locked":false}'
  --set <json>        singleton overrides: '{"Battery":{"level":0.15}}' (bare names
                      are Tessera.Services) or '{"Tessera.Notifications/NotificationStore":{...}}'
  --props <json>      initial properties of the component root
  --windows <ids>     comma list of mock app windows to open (last = foreground),
                      e.g. "browser,notes" (short ids get org.tessera.mock. prefixed)
  --backdrop <b>      component mode: wallpaper (default) | none | <colour>
  --implicit          component mode: use the component's implicit size, centred
  --after-ms <n>      wait before capturing (default 400) so animations settle
  --script <json|file> simulated input steps (see below); runs after --after-ms
  --show-touches      draw touch points
  --show-cutout       draw the device profile's camera cutout (notch, waterdrop, punch-hole) in black
  --device <name>     device profile (reference = default, a profile name, auto, or .json)
  --backend <b>       auto (default) | xvfb | software | native
                        auto:     xvfb if Xvfb is installed, else software
                                  (QT_QPA_PLATFORM is ignored; the choice is printed)
                        xvfb:     private Xvfb + GLX (llvmpipe) - real shaders/blur.
                                  Not pixel-deterministic: compare with a fuzz
                                  (compare -metric AE -fuzz 2%) or use software
                        software: offscreen QPA + Qt Quick software renderer (no
                                  blur; deterministic, use it for golden images)
                        native:   whatever QT_QPA_PLATFORM says (opt-in only)
  --real              do not force TESSERA_MOCK=1 / fake time
  --strict            exit 4 if any warning was printed
  --help

Script: a JSON array of steps (coordinates in logical points):
  {"wait": 300}
  {"tap": [x, y]}
  {"drag": {"from": [x, y], "to": [x, y], "ms": 300, "steps": 20, "hold": 0, "release": true}}
  {"press": [x, y]}  {"move": [x, y], "ms": 200}  {"release": [x, y]}
  {"key": "power" | "volumeUp" | "volumeDown" | "home", "action": "click" | "press" | "release"}
  {"state": {"ccOpen": false}}
  {"launch": "org.tessera.mock.notes"}
  {"shot": "/tmp/step.png"}
  {"js": "NotificationStore.notify('Mail', 'Hi', 'Lunch?', 'mail-unread', '')",
   "imports": ["Tessera.Notifications"]}     run JS (Tessera.Core/Services are imported)
  {"expect": {"foregroundAppId": "", "appVisible": false}}   ShellState values
  {"expectSingleton": {"Battery": {"level": 0.82}}}          like --set keys
  {"expectWindows": 0}                                       AppWindowModel.count
  Add "mouse": true to a pointer step to use the mouse instead of touch.
  A failed expect writes --out (for debugging) and exits 6.
Exit codes: 0 ok, 2 bad arguments, 3 QML load error, 4 warnings with --strict,
5 capture failed, 6 expect failed.
)USAGE";

struct Options {
    QString component = QStringLiteral("shell");
    QString out = QStringLiteral("/tmp/tessera-shot.png");
    QSize size;
    double scale = 2.0;
    int dark = -1;
    QString state, singletons, props, windows, script, device;
    QString backdrop = QStringLiteral("wallpaper");
    QString backend = QStringLiteral("auto");
    bool implicit = false;
    bool showTouches = false;
    bool showCutout = false;
    bool real = false;
    bool strict = false;
    int afterMs = 400;
};

pid_t g_xvfb = 0;
int g_warnings = 0;
QStringList g_warningTexts; // the first few, repeated in the --strict failure
// When rendering at the device's own scale, crop to its panel size (393 pt *
// 2.75 rounds to 1081 px; the FP4 panel is 1080 px, exactly like on hardware).
QSize g_cropTo;
QtMessageHandler g_prevHandler = nullptr;

void killXvfb()
{
    if (g_xvfb > 0) {
        kill(g_xvfb, SIGTERM);
        waitpid(g_xvfb, nullptr, 0);
        g_xvfb = 0;
    }
}

void messageHandler(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    // Alpine's Qt (6.12) prints "Member X of the object Y overrides a member
    // of the base object" for two components; it must not fail --strict there.
    // Nothing else is allow-listed.
    const bool upstreamNoise = type == QtWarningMsg
        && (msg.contains(QLatin1String("Member contentWidth of the object PopupList_QMLTYPE"))
            || msg.contains(QLatin1String("Member enabled of the object PowerSlider_QMLTYPE")));
    if (!upstreamNoise && (type == QtWarningMsg || type == QtCriticalMsg || type == QtFatalMsg)) {
        if (++g_warnings <= 5)
            g_warningTexts << msg;
    }
    if (g_prevHandler)
        g_prevHandler(type, ctx, msg);
}

// Leave without running Qt's teardown: the xcb connection must not notice the
// private X server going away (Qt would turn that into exit(1)). Xvfb gets
// SIGTERM and cleans up its own lock files.
[[noreturn]] void terminate(int code)
{
    fflush(stdout);
    fflush(stderr);
    if (g_xvfb > 0)
        kill(g_xvfb, SIGTERM);
    _exit(code);
}

[[noreturn]] void fail(int code, const QString &msg)
{
    fprintf(stderr, "tessera-shot: %s\n", qPrintable(msg));
    terminate(code);
}

QImage grab(QQuickWindow *window)
{
    QImage img = window->grabWindow();
    if (g_cropTo.isValid() && !img.isNull() && (img.width() > g_cropTo.width() || img.height() > g_cropTo.height()))
        img = img.copy(0, 0, qMin(img.width(), g_cropTo.width()), qMin(img.height(), g_cropTo.height()));
    return img;
}

bool saveImage(const QImage &img, const QString &path)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    return !img.isNull() && img.save(path);
}

QString startXvfb(int w, int h)
{
    const QString xvfb = QStandardPaths::findExecutable(QStringLiteral("Xvfb"));
    if (xvfb.isEmpty())
        return {};
    int fds[2];
    if (pipe(fds) != 0)
        return {};
    const QByteArray bin = xvfb.toLocal8Bit();
    const QByteArray fdArg = QByteArray::number(fds[1]);
    const QByteArray screen = QByteArray::number(w) + 'x' + QByteArray::number(h) + "x24";
    const pid_t pid = fork();
    if (pid == 0) {
        prctl(PR_SET_PDEATHSIG, SIGTERM);
        close(fds[0]);
        const int devnull = open("/dev/null", O_RDWR);
        dup2(devnull, 0);
        dup2(devnull, 1);
        dup2(devnull, 2);
        execl(bin.constData(), "Xvfb", "-displayfd", fdArg.constData(), "-screen", "0", screen.constData(),
              "-nolisten", "tcp", "-noreset", "+extension", "GLX", static_cast<char *>(nullptr));
        _exit(127);
    }
    close(fds[1]);
    if (pid < 0) {
        close(fds[0]);
        return {};
    }
    g_xvfb = pid;
    std::atexit(killXvfb);
    QByteArray num;
    pollfd pfd{fds[0], POLLIN, 0};
    while (poll(&pfd, 1, 10000) > 0) {
        char c;
        if (read(fds[0], &c, 1) != 1 || c == '\n')
            break;
        num.append(c);
    }
    close(fds[0]);
    if (num.isEmpty()) {
        killXvfb();
        return {};
    }
    return QStringLiteral(":") + QString::fromLatin1(num);
}

QJsonDocument parseJsonArg(const QString &arg, const char *what)
{
    QByteArray data = arg.toUtf8();
    if (!arg.trimmed().startsWith(QLatin1Char('{')) && !arg.trimmed().startsWith(QLatin1Char('['))) {
        QFile f(arg);
        if (!f.open(QIODevice::ReadOnly))
            fail(2, QStringLiteral("cannot read %1 file %2").arg(QLatin1String(what), arg));
        data = f.readAll();
    }
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError)
        fail(2, QStringLiteral("invalid %1 JSON: %2").arg(QLatin1String(what), err.errorString()));
    return doc;
}

Options parseArgs(int argc, char **argv)
{
    Options o;
    for (int i = 1; i < argc; ++i) {
        QString a = QString::fromLocal8Bit(argv[i]);
        QString val;
        bool hasInline = false;
        const int eq = a.indexOf(QLatin1Char('='));
        if (a.startsWith(QLatin1String("--")) && eq > 0) {
            val = a.mid(eq + 1);
            a = a.left(eq);
            hasInline = true;
        }
        auto next = [&]() -> QString {
            if (hasInline)
                return val;
            if (i + 1 >= argc)
                fail(2, QStringLiteral("%1 needs a value").arg(a));
            return QString::fromLocal8Bit(argv[++i]);
        };
        if (a == QLatin1String("--help") || a == QLatin1String("-h")) {
            fputs(kUsage, stdout);
            std::exit(0);
        } else if (a == QLatin1String("--component")) o.component = next();
        else if (a == QLatin1String("--out")) o.out = next();
        else if (a == QLatin1String("--size")) {
            const QStringList wh = next().split(QLatin1Char('x'));
            if (wh.size() != 2)
                fail(2, QStringLiteral("--size must be WxH"));
            o.size = QSize(wh[0].toInt(), wh[1].toInt());
        } else if (a == QLatin1String("--scale")) o.scale = next().toDouble();
        else if (a == QLatin1String("--dark")) o.dark = 1;
        else if (a == QLatin1String("--light")) o.dark = 0;
        else if (a == QLatin1String("--state")) o.state = next();
        else if (a == QLatin1String("--set") || a == QLatin1String("--services")) o.singletons = next();
        else if (a == QLatin1String("--props")) o.props = next();
        else if (a == QLatin1String("--windows")) o.windows = next();
        else if (a == QLatin1String("--backdrop")) o.backdrop = next();
        else if (a == QLatin1String("--implicit")) o.implicit = true;
        else if (a == QLatin1String("--after-ms")) o.afterMs = next().toInt();
        else if (a == QLatin1String("--script")) o.script = next();
        else if (a == QLatin1String("--show-touches")) o.showTouches = true;
        else if (a == QLatin1String("--show-cutout")) o.showCutout = true;
        else if (a == QLatin1String("--device")) o.device = next();
        else if (a == QLatin1String("--backend")) o.backend = next();
        else if (a == QLatin1String("--real")) o.real = true;
        else if (a == QLatin1String("--strict")) o.strict = true;
        else
            fail(2, QStringLiteral("unknown option %1 (see --help)").arg(a));
    }
    if (o.scale <= 0)
        fail(2, QStringLiteral("--scale must be > 0"));
    return o;
}

void setDefaultEnv(const char *k, const QByteArray &v)
{
    if (qEnvironmentVariableIsEmpty(k))
        qputenv(k, v);
}

QString qmlImportDir()
{
    const QString env = qEnvironmentVariable("TESSERA_QML_DIR");
    if (!env.isEmpty())
        return env;
    const QString rel = QCoreApplication::applicationDirPath() + QStringLiteral("/../qml");
    if (QFileInfo::exists(rel + QStringLiteral("/Tessera/Core/qmldir")))
        return QDir::cleanPath(rel);
    const QString installed = QStringLiteral(TESSERA_INSTALL_QML_DIR);
    if (QFileInfo::exists(installed + QStringLiteral("/Tessera/Core/qmldir"))
        && !QFileInfo::exists(QStringLiteral(TESSERA_BUILD_QML_DIR "/Tessera/Core/qmldir")))
        return installed;
    return QStringLiteral(TESSERA_BUILD_QML_DIR);
}

QObject *resolveSingleton(QQmlEngine &engine, const QString &key)
{
    QString uri = QStringLiteral("Tessera.Services");
    QString type = key;
    const int slash = key.lastIndexOf(QLatin1Char('/'));
    if (slash > 0) {
        uri = key.left(slash);
        type = key.mid(slash + 1);
    }
    QQmlComponent c(&engine);
    c.setData(QStringLiteral("import QtQuick\nimport %1\nQtObject { property QtObject target: %2 }\n").arg(uri, type).toUtf8(),
              QUrl(QStringLiteral("qrc:/tessera-shot/singleton.qml")));
    QObject *holder = c.create();
    if (!holder)
        fail(2, QStringLiteral("cannot resolve singleton %1: %2").arg(key, c.errorString()));
    QObject *target = holder->property("target").value<QObject *>();
    holder->deleteLater();
    if (!target)
        fail(2, QStringLiteral("singleton %1 not found").arg(key));
    return target;
}

void applyObject(QObject *obj, const QJsonObject &values, const QString &what)
{
    for (auto it = values.begin(); it != values.end(); ++it) {
        const QByteArray name = it.key().toUtf8();
        if (obj->metaObject()->indexOfProperty(name.constData()) < 0 && !obj->property(name.constData()).isValid())
            fail(2, QStringLiteral("%1 has no property '%2'").arg(what, it.key()));
        obj->setProperty(name.constData(), it.value().toVariant());
    }
}

class ScriptRunner : public QObject
{
public:
    ScriptRunner(QQuickWindow *window, const QJsonArray &steps, std::function<void(int)> done,
                 std::function<QObject *(const QString &)> singleton, std::function<void()> onExpectFailed,
                 std::function<void(const QString &, const QStringList &)> evalJs)
        : m_window(window), m_steps(steps), m_done(std::move(done)), m_singleton(std::move(singleton)),
          m_expectFailed(std::move(onExpectFailed)), m_evalJs(std::move(evalJs))
    {
        m_touch = QTest::createTouchDevice();
    }
    void start() { QTimer::singleShot(0, this, [this] { next(); }); }

private:
    static bool matches(const QVariant &actual, const QJsonValue &expected)
    {
        if (expected.isDouble())
            return actual.canConvert<double>() && qAbs(actual.toDouble() - expected.toDouble()) < 1e-6;
        if (expected.isBool())
            return actual.typeId() == QMetaType::Bool && actual.toBool() == expected.toBool();
        if (expected.isString())
            return actual.toString() == expected.toString();
        return QJsonValue::fromVariant(actual) == expected;
    }
    static QString show(const QVariant &v)
    {
        const QJsonValue j = QJsonValue::fromVariant(v);
        return j.isString() ? QStringLiteral("\"%1\"").arg(j.toString())
                            : QString::fromUtf8(QJsonDocument(QJsonArray{j}).toJson(QJsonDocument::Compact)).mid(1).chopped(1);
    }
    // Compare `values` against obj's properties; on mismatch print all and exit 6.
    void expectProps(QObject *obj, const QJsonObject &values, const QString &what)
    {
        QStringList errors;
        for (auto it = values.begin(); it != values.end(); ++it) {
            const QByteArray name = it.key().toUtf8();
            if (obj->metaObject()->indexOfProperty(name.constData()) < 0)
                fail(2, QStringLiteral("expect: %1 has no property '%2'").arg(what, it.key()));
            const QVariant actual = obj->property(name.constData());
            if (!matches(actual, it.value()))
                errors << QStringLiteral("%1.%2 is %3, expected %4")
                              .arg(what, it.key(), show(actual), show(it.value().toVariant()));
        }
        if (!errors.isEmpty()) {
            if (m_expectFailed)
                m_expectFailed();
            fail(6, QStringLiteral("expect failed (step %1): %2").arg(m_index).arg(errors.join(QStringLiteral("; "))));
        }
    }

    QPoint pt(const QJsonValue &v) const
    {
        const QJsonArray a = v.toArray();
        return QPoint(qRound(a.at(0).toDouble()), qRound(a.at(1).toDouble()));
    }
    void press(const QPoint &p, bool mouse)
    {
        if (mouse)
            QTest::mousePress(m_window, Qt::LeftButton, {}, p);
        else
            QTest::touchEvent(m_window, m_touch).press(0, p, m_window);
        m_last = p;
    }
    void moveTo(const QPoint &p, bool mouse)
    {
        if (mouse)
            QTest::mouseMove(m_window, p);
        else
            QTest::touchEvent(m_window, m_touch).move(0, p, m_window);
        m_last = p;
    }
    void release(const QPoint &p, bool mouse)
    {
        if (mouse)
            QTest::mouseRelease(m_window, Qt::LeftButton, {}, p);
        else
            QTest::touchEvent(m_window, m_touch).release(0, p, m_window);
    }
    // Interpolated move from m_last to `to` over `ms` with `steps` events, then `then`.
    void animateMove(const QPoint &to, int ms, int steps, bool mouse, std::function<void()> then)
    {
        const QPoint from = m_last;
        steps = qMax(1, steps);
        const int interval = qMax(1, ms / steps);
        auto *timer = new QTimer(this);
        auto i = std::make_shared<int>(0);
        connect(timer, &QTimer::timeout, this, [=, this] {
            ++*i;
            const double t = double(*i) / steps;
            moveTo(QPoint(qRound(from.x() + (to.x() - from.x()) * t), qRound(from.y() + (to.y() - from.y()) * t)), mouse);
            if (*i >= steps) {
                timer->deleteLater();
                then();
            }
        });
        timer->start(interval);
    }

    void next()
    {
        if (m_index >= m_steps.size()) {
            m_done(0);
            return;
        }
        const QJsonObject s = m_steps.at(m_index++).toObject();
        const bool mouse = s.value(QStringLiteral("mouse")).toBool();
        auto cont = [this](int delay = 16) { QTimer::singleShot(delay, this, [this] { next(); }); };

        if (s.contains(QStringLiteral("wait"))) {
            cont(s.value(QStringLiteral("wait")).toInt());
        } else if (s.contains(QStringLiteral("tap"))) {
            const QPoint p = pt(s.value(QStringLiteral("tap")));
            press(p, mouse);
            QTimer::singleShot(60, this, [=, this] { release(p, mouse); cont(); });
        } else if (s.contains(QStringLiteral("press"))) {
            press(pt(s.value(QStringLiteral("press"))), mouse);
            cont();
        } else if (s.contains(QStringLiteral("move"))) {
            animateMove(pt(s.value(QStringLiteral("move"))), s.value(QStringLiteral("ms")).toInt(200),
                        s.value(QStringLiteral("steps")).toInt(12), mouse, [=] { cont(); });
        } else if (s.contains(QStringLiteral("release"))) {
            release(s.value(QStringLiteral("release")).isArray() ? pt(s.value(QStringLiteral("release"))) : m_last, mouse);
            cont();
        } else if (s.contains(QStringLiteral("drag"))) {
            const QJsonObject d = s.value(QStringLiteral("drag")).toObject();
            const bool m = mouse || d.value(QStringLiteral("mouse")).toBool();
            const QPoint to = pt(d.value(QStringLiteral("to")));
            const int hold = d.value(QStringLiteral("hold")).toInt(0);
            const bool rel = d.value(QStringLiteral("release")).toBool(true);
            press(pt(d.value(QStringLiteral("from"))), m);
            animateMove(to, d.value(QStringLiteral("ms")).toInt(300), d.value(QStringLiteral("steps")).toInt(20), m, [=, this] {
                QTimer::singleShot(hold, this, [=, this] {
                    if (rel)
                        release(to, m);
                    cont();
                });
            });
        } else if (s.contains(QStringLiteral("key"))) {
            const QString key = s.value(QStringLiteral("key")).toString();
            const QString action = s.value(QStringLiteral("action")).toString(QStringLiteral("click"));
            if (action == QLatin1String("press"))
                HardwareKeys::instance()->simulate(key, true);
            else if (action == QLatin1String("release"))
                HardwareKeys::instance()->simulate(key, false);
            else
                HardwareKeys::instance()->click(key);
            cont();
        } else if (s.contains(QStringLiteral("state"))) {
            const QStringList unknown = ShellState::instance()->apply(s.value(QStringLiteral("state")).toObject().toVariantMap());
            if (!unknown.isEmpty())
                fail(2, QStringLiteral("unknown ShellState properties: %1").arg(unknown.join(QStringLiteral(", "))));
            cont();
        } else if (s.contains(QStringLiteral("launch"))) {
            AppModel::instance()->launch(s.value(QStringLiteral("launch")).toString());
            cont();
        } else if (s.contains(QStringLiteral("js"))) {
            QStringList imports;
            for (const QJsonValue &v : s.value(QStringLiteral("imports")).toArray())
                imports << v.toString();
            m_evalJs(s.value(QStringLiteral("js")).toString(), imports);
            cont();
        } else if (s.contains(QStringLiteral("expect"))) {
            expectProps(ShellState::instance(), s.value(QStringLiteral("expect")).toObject(), QStringLiteral("ShellState"));
            cont();
        } else if (s.contains(QStringLiteral("expectSingleton"))) {
            const QJsonObject all = s.value(QStringLiteral("expectSingleton")).toObject();
            for (auto it = all.begin(); it != all.end(); ++it)
                expectProps(m_singleton(it.key()), it.value().toObject(), it.key());
            cont();
        } else if (s.contains(QStringLiteral("expectWindows"))) {
            QJsonObject count;
            count.insert(QStringLiteral("count"), s.value(QStringLiteral("expectWindows")));
            expectProps(AppWindowModel::instance(), count, QStringLiteral("AppWindowModel"));
            cont();
        } else if (s.contains(QStringLiteral("shot"))) {
            const QString path = s.value(QStringLiteral("shot")).toString();
            const QImage img = grab(m_window);
            if (!saveImage(img, path))
                fail(5, QStringLiteral("could not capture %1").arg(path));
            printf("tessera-shot: wrote %s (%dx%d)\n", qPrintable(path), img.width(), img.height());
            cont();
        } else {
            fail(2, QStringLiteral("unknown script step: %1")
                        .arg(QString::fromUtf8(QJsonDocument(s).toJson(QJsonDocument::Compact))));
        }
    }

    QPointer<QQuickWindow> m_window;
    QJsonArray m_steps;
    std::function<void(int)> m_done;
    std::function<QObject *(const QString &)> m_singleton;
    std::function<void()> m_expectFailed;
    std::function<void(const QString &, const QStringList &)> m_evalJs;
    QPointingDevice *m_touch = nullptr;
    QPoint m_last;
    int m_index = 0;
};

} // namespace

int main(int argc, char **argv)
{
    const Options o = parseArgs(argc, argv);

    // ---- environment (must precede QGuiApplication) -----------------------
    if (!o.real) {
        qputenv("TESSERA_MOCK", "1");
        setDefaultEnv("TESSERA_FAKE_TIME", "2026-06-01T10:30:00");
    }
    qputenv("TESSERA_EPHEMERAL", "1");
    if (!o.device.isEmpty())
        qputenv("TESSERA_DEVICE", o.device.toLocal8Bit());
    if (o.showTouches)
        qputenv("TESSERA_SHOW_TOUCHES", "1");
    setDefaultEnv("QT_IM_MODULE", "qtvirtualkeyboard");
    setDefaultEnv("QT_VIRTUALKEYBOARD_DESKTOP_DISABLE", "1");
    setDefaultEnv("QT_QUICK_CONTROLS_STYLE", "Basic");
    qputenv("QT_SCALE_FACTOR", QByteArray::number(o.scale));
    qputenv("QT_SCALE_FACTOR_ROUNDING_POLICY", "PassThrough");
    qputenv("QSG_RENDER_LOOP", "basic");

    QSize size = o.size;
    if (!size.isValid()) {
        const QVariantMap dev = Session::instance()->device();
        size = QSize(dev.value(QStringLiteral("logicalWidth"), 393).toInt(), dev.value(QStringLiteral("logicalHeight"), 851).toInt());
    }

    // Device-exact output: at the profile's own scale, crop to the panel size.
    {
        const QVariantMap dev = Session::instance()->device();
        const double devScale = dev.value(QStringLiteral("scale")).toDouble();
        const QSize panel(dev.value(QStringLiteral("physicalWidth")).toInt(), dev.value(QStringLiteral("physicalHeight")).toInt());
        if (!o.size.isValid() && devScale > 0 && qAbs(devScale - o.scale) < 1e-6 && !panel.isEmpty())
            g_cropTo = panel;
    }

    // auto never follows QT_QPA_PLATFORM (test.sh exports offscreen, phones
    // often export wayland globally): native is opt-in only.
    QString backend = o.backend;
    if (backend == QLatin1String("auto"))
        backend = QStandardPaths::findExecutable(QStringLiteral("Xvfb")).isEmpty() ? QStringLiteral("software")
                                                                                   : QStringLiteral("xvfb");
    if (backend == QLatin1String("native")) {
        const QByteArray qpa = qgetenv("QT_QPA_PLATFORM");
        if ((qpa.startsWith("wayland") && qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY"))
            || (qpa.startsWith("xcb") && qEnvironmentVariableIsEmpty("DISPLAY"))
            || (qpa.isEmpty() && qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY") && qEnvironmentVariableIsEmpty("DISPLAY")))
            fail(2, QStringLiteral("--backend native: QT_QPA_PLATFORM=%1 has no display to connect to; "
                                   "use --backend xvfb or --backend software")
                        .arg(qpa.isEmpty() ? QStringLiteral("(unset)") : QString::fromLocal8Bit(qpa)));
    }
    if (backend == QLatin1String("xvfb")) {
        const int pw = qMax(1024, int(std::ceil(size.width() * o.scale)) + 64);
        const int ph = qMax(768, int(std::ceil(size.height() * o.scale)) + 64);
        const QString display = startXvfb(pw, ph);
        if (display.isEmpty()) {
            fprintf(stderr, "tessera-shot: Xvfb failed to start, falling back to the software renderer\n");
            backend = QStringLiteral("software");
        } else {
            qputenv("DISPLAY", display.toLocal8Bit());
            qputenv("QT_QPA_PLATFORM", "xcb");
            qunsetenv("WAYLAND_DISPLAY");
        }
    }
    if (backend == QLatin1String("software")) {
        qputenv("QT_QPA_PLATFORM", "offscreen");
        qputenv("QT_QUICK_BACKEND", "software");
    } else if (backend != QLatin1String("xvfb") && backend != QLatin1String("native")) {
        fail(2, QStringLiteral("unknown backend %1").arg(backend));
    }
    fprintf(stderr, "tessera-shot: backend %s\n", qPrintable(backend));

    g_prevHandler = qInstallMessageHandler(messageHandler);
    tessera::applyQtQuirks();
    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("tessera-shot"));

    // ---- state ---------------------------------------------------------------
    ShellState *state = ShellState::instance();
    state->reset();
    if (o.dark >= 0)
        state->setProperty("darkMode", o.dark == 1);
    if (!o.state.isEmpty()) {
        const QStringList unknown = state->apply(parseJsonArg(o.state, "--state").object().toVariantMap());
        if (!unknown.isEmpty())
            fail(2, QStringLiteral("unknown ShellState properties: %1").arg(unknown.join(QStringLiteral(", "))));
    }
    HardwareKeys::instance()->install();

    QQmlEngine engine;
    engine.addImportPath(qmlImportDir());
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QCoreApplication::quit);

    if (!o.singletons.isEmpty()) {
        const QJsonObject all = parseJsonArg(o.singletons, "--set").object();
        for (auto it = all.begin(); it != all.end(); ++it)
            applyObject(resolveSingleton(engine, it.key()), it.value().toObject(), it.key());
    }
    if (!o.windows.isEmpty()) {
        for (QString id : o.windows.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
            id = id.trimmed();
            if (!id.contains(QLatin1Char('.')))
                id.prepend(QStringLiteral("org.tessera.mock."));
            AppWindowModel::instance()->addMockWindow(id);
        }
    }

    // ---- host window ---------------------------------------------------------
    const bool shellMode = o.component == QLatin1String("shell");
    QQmlComponent hostComponent(&engine, QUrl(QStringLiteral("qrc:/tessera-shot/ShotHost.qml")));
    QObject *hostObj = hostComponent.createWithInitialProperties(
        {{QStringLiteral("width"), size.width()},
         {QStringLiteral("height"), size.height()},
         {QStringLiteral("showCutout"), o.showCutout},
         {QStringLiteral("backdropMode"), shellMode ? QStringLiteral("shell") : o.backdrop}});
    auto *window = qobject_cast<QQuickWindow *>(hostObj);
    if (!window)
        fail(3, QStringLiteral("host window failed: %1").arg(hostComponent.errorString()));
    auto *backdropArea = window->property("backdropArea").value<QQuickItem *>();
    auto *contentArea = window->property("contentArea").value<QQuickItem *>();

    auto place = [&](QObject *obj, QQuickItem *parent, bool fill) {
        QMetaObject::invokeMethod(window, "place", Q_ARG(QVariant, QVariant::fromValue(obj)),
                                  Q_ARG(QVariant, QVariant::fromValue(parent)), Q_ARG(QVariant, fill));
    };

    if (!shellMode && o.backdrop == QLatin1String("wallpaper")) {
        QQmlComponent wp(&engine);
        wp.loadFromModule("Tessera.Wallpaper", "Wallpaper");
        if (QObject *w = wp.isReady() ? wp.create() : nullptr)
            place(w, backdropArea, true);
        else
            fprintf(stderr, "tessera-shot: no Tessera.Wallpaper (%s); using black\n", qPrintable(wp.errorString()));
    }

    QQmlComponent comp(&engine);
    if (shellMode) {
        comp.loadFromModule("Tessera.Shell", "Main");
    } else if (o.component.endsWith(QLatin1String(".qml"))) {
        comp.loadUrl(QUrl::fromLocalFile(QFileInfo(o.component).absoluteFilePath()));
    } else {
        const int slash = o.component.lastIndexOf(QLatin1Char('/'));
        if (slash <= 0)
            fail(2, QStringLiteral("--component must be shell, Uri/Type or a .qml file"));
        comp.loadFromModule(o.component.left(slash), o.component.mid(slash + 1));
    }
    if (!comp.isReady())
        fail(3, QStringLiteral("cannot load %1:\n%2").arg(o.component, comp.errorString()));
    QVariantMap initial;
    if (!o.props.isEmpty())
        initial = parseJsonArg(o.props, "--props").object().toVariantMap();
    QObject *root = comp.createWithInitialProperties(initial, engine.rootContext());
    if (!root || !qobject_cast<QQuickItem *>(root))
        fail(3, QStringLiteral("%1 did not create an Item: %2").arg(o.component, comp.errorString()));
    place(root, contentArea, !o.implicit);

    // ---- capture -------------------------------------------------------------
    QJsonArray steps;
    if (!o.script.isEmpty())
        steps = parseJsonArg(o.script, "--script").array();

    auto finish = [&](int) {
        const QImage img = grab(window);
        if (!saveImage(img, o.out))
            fail(5, QStringLiteral("could not capture %1").arg(o.out));
        const auto api = window->rendererInterface()->graphicsApi();
        const char *apiName = api == QSGRendererInterface::Software ? "software"
                              : api == QSGRendererInterface::OpenGL ? "opengl"
                              : api == QSGRendererInterface::Vulkan ? "vulkan" : "other";
        printf("tessera-shot: wrote %s (%dx%d px, backend %s, renderer %s)\n", qPrintable(o.out), img.width(),
               img.height(), qPrintable(backend), apiName);
        fflush(stdout);
        if (o.strict && g_warnings > 0)
            fail(4, QStringLiteral("%1 warning(s) printed (--strict), first:\n  %2")
                        .arg(g_warnings).arg(g_warningTexts.join(QStringLiteral("\n  "))));
        QCoreApplication::exit(0);
    };

    auto singleton = [&engine](const QString &key) { return resolveSingleton(engine, key); };
    auto saveForDebugging = [&] {
        if (saveImage(grab(window), o.out))
            fprintf(stderr, "tessera-shot: wrote %s (state at the failed expect)\n", qPrintable(o.out));
    };
    auto evalJs = [&engine](const QString &js, const QStringList &imports) {
        QString src = QStringLiteral("import QtQuick\nimport Tessera.Core\nimport Tessera.Services\n");
        for (const QString &uri : imports)
            src += QStringLiteral("import %1\n").arg(uri);
        src += QStringLiteral("QtObject { function run() {\n%1\n} }\n").arg(js);
        QQmlComponent c(&engine);
        c.setData(src.toUtf8(), QUrl(QStringLiteral("qrc:/tessera-shot/js-step.qml")));
        QObject *obj = c.create();
        if (!obj)
            fail(2, QStringLiteral("js step failed to compile: %1").arg(c.errorString()));
        QMetaObject::invokeMethod(obj, "run");
        obj->deleteLater();
    };
    auto *runner = new ScriptRunner(window, steps, finish, singleton, saveForDebugging, evalJs);
    bool started = false;
    QObject::connect(window, &QQuickWindow::frameSwapped, &app, [&] {
        if (started)
            return;
        started = true;
        QTimer::singleShot(o.afterMs, &app, [runner] { runner->start(); });
    });
    // Safety net: some platforms do not report frameSwapped for unexposed windows.
    QTimer::singleShot(o.afterMs + 5000, &app, [&] {
        if (!started) {
            started = true;
            runner->start();
        }
    });
    window->show();
    const int rc = app.exec();
    terminate(rc);
}
