// SPDX-License-Identifier: GPL-3.0-or-later
#include "apprunner.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QPainterPath>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QWheelEvent>
#include <QtTest/QTest>

#include <algorithm>
#include <cmath>
#include <ctime>
#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <functional>
#include <poll.h>
#include <sys/prctl.h>
#include <tuple>
#include <unistd.h>

#include <QFont>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QQmlComponent>
#include <QRegularExpression>
#include <QSocketNotifier>
#include <QTextLayout>

namespace {

// ---------------------------------------------------------------------------------------- perf
// TESSERA_APP_PERF=1: startup timing (printed once the first frame is on screen) and frame
// statistics for script sections ({"perf":"begin"} ... {"perf":"end","label":"x"}). Output lines
// start with "tessera-perf: " followed by one JSON object. The render loop is forced to "basic"
// so polish, sync and render all run on the GUI thread: its CPU time between two frameSwapped
// signals is the whole cost of a frame (input, timers, animations, delegates, render).
bool perfEnabled()
{
    static const bool on = qEnvironmentVariableIntValue("TESSERA_APP_PERF") > 0;
    return on;
}

// ms since the process was exec'd, from /proc (10 ms resolution; -1 if unknown).
double msSinceExec()
{
    QFile stat(QStringLiteral("/proc/self/stat"));
    QFile up(QStringLiteral("/proc/uptime"));
    if (!stat.open(QIODevice::ReadOnly) || !up.open(QIODevice::ReadOnly))
        return -1;
    const QByteArray s = stat.readAll();
    const qsizetype close = s.lastIndexOf(')');
    if (close < 0)
        return -1;
    const QList<QByteArray> f = s.mid(close + 2).split(' ');
    // Field 22 (starttime) is index 19 after "pid (comm) ".
    if (f.size() < 20)
        return -1;
    const double startTicks = f.at(19).toDouble();
    const double uptime = up.readAll().split(' ').value(0).toDouble();
    return (uptime - startTicks / double(sysconf(_SC_CLK_TCK))) * 1000.0;
}

qint64 rssKb()
{
    QFile f(QStringLiteral("/proc/self/status"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    for (const QByteArray &l : f.readAll().split('\n'))
        if (l.startsWith("VmRSS:"))
            return l.mid(6).trimmed().split(' ').value(0).toLongLong();
    return -1;
}

void printPerf(const QJsonObject &o)
{
    fprintf(stderr, "tessera-perf: %s\n", QJsonDocument(o).toJson(QJsonDocument::Compact).constData());
    fflush(stderr);
}

double round2(double v) { return std::round(v * 100) / 100; }

// CPU time of the whole process (all threads: GL driver, image decoders, ...), in ms.
double processCpuMs()
{
    timespec ts{};
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return double(ts.tv_sec) * 1e3 + double(ts.tv_nsec) / 1e6;
}

// Items below `item` (itself included), and how many of each QML type / C++ class.
int countItems(QQuickItem *item, QHash<QByteArray, int> *types, int *hidden)
{
    if (!item)
        return 0;
    int n = 1;
    if (hidden && !item->isVisible())
        ++*hidden;
    if (types) {
        QByteArray name = item->metaObject()->className();
        if (const qsizetype cut = name.indexOf("_QMLTYPE_"); cut > 0)
            name.truncate(cut);
        ++(*types)[name];
    }
    const QList<QQuickItem *> children = item->childItems();
    for (QQuickItem *c : children)
        n += countItems(c, types, hidden);
    return n;
}

// The hidden subtrees of a window: roots (an invisible item whose parent is visible) with their
// size, largest first.
void hiddenRoots(QQuickItem *item, QList<QPair<int, QString>> *out)
{
    const QList<QQuickItem *> children = item->childItems();
    for (QQuickItem *c : children) {
        if (c->isVisible()) {
            hiddenRoots(c, out);
            continue;
        }
        QByteArray name = c->metaObject()->className();
        if (const qsizetype cut = name.indexOf("_QMLTYPE_"); cut > 0)
            name.truncate(cut);
        out->append({countItems(c, nullptr, nullptr),
                     QString::fromLatin1(name) + (c->objectName().isEmpty() ? QString() : QStringLiteral(" \"%1\"").arg(c->objectName()))});
    }
}

class PerfMeter : public QObject
{
public:
    PerfMeter(QQuickWindow *win, const QElapsedTimer &sinceMain, double execToMain)
        : m_sinceMain(sinceMain)
        , m_execToMain(execToMain)
        , m_window(win)
    {
        m_clock.start();
        m_status = QStringLiteral("/proc/self/task/%1/status").arg(gettid());
        // The buffer swap is left out of the frame work: on the desktop GL stack it is a copy of
        // the window image to the X server, which says nothing about the phone.
        connect(win, &QQuickWindow::afterRendering, this, [this] { m_renderedCpu = threadCpuMs(); },
                Qt::DirectConnection);
        // Phase marks of the basic loop: animations + input (frame start .. afterAnimating),
        // polish (.. beforeSynchronizing), sync (.. afterSynchronizing), render (.. afterRendering).
        connect(win, &QQuickWindow::afterAnimating, this, [this] { m_animatedCpu = threadCpuMs(); },
                Qt::DirectConnection);
        connect(win, &QQuickWindow::beforeSynchronizing, this, [this] { m_polishedCpu = threadCpuMs(); },
                Qt::DirectConnection);
        connect(win, &QQuickWindow::afterSynchronizing, this, [this] { m_syncedCpu = threadCpuMs(); },
                Qt::DirectConnection);
        connect(win, &QQuickWindow::frameSwapped, this, [this] { onFrame(); }, Qt::DirectConnection);
    }

    // cpuBase: process CPU time to leave out of the startup line (a host's prewarming).
    void startup(double loadedMs, const double marks[3], double cpuBase = 0)
    {
        m_cpuBase = cpuBase;
        m_marks[0] = marks[0];
        m_marks[1] = marks[1];
        m_marks[2] = marks[2];
        m_loadedMs = loadedMs;
        m_waitFirstFrame = true;
    }

    void begin()
    {
        m_frames.clear();
        m_swapMs = 0;
        m_phase[0] = m_phase[1] = m_phase[2] = m_phase[3] = 0;
        m_beginNs = m_clock.nsecsElapsed();
        m_beginCpu = threadCpuMs();
        m_lastFrameCpu = m_beginCpu;
        m_beginProcessCpu = processCpuMs();
        m_beginSwitches = voluntarySwitches();
        m_recording = true;
    }

    // Prints the section's statistics. Frame work = CPU time of the GUI thread from the end of
    // one frame's swap to the end of the next frame's rendering (input, timers, animations,
    // delegate creation, polish, sync, render commands; busyMs / cpuPct leave the swaps out
    // too, swapMs is their total). The phone is ~4x slower per core than a desktop host, so 4 ms here is
    // about one 16.7 ms frame there ("framesOver4ms" ~ frames it would drop).
    void end(const QString &label)
    {
        m_recording = false;
        const double wall = double(m_clock.nsecsElapsed() - m_beginNs) / 1e6;
        const double busy = threadCpuMs() - m_beginCpu - m_swapMs;
        QList<double> f = m_frames;
        std::sort(f.begin(), f.end());
        double sum = 0;
        int over4 = 0;
        int over8 = 0;
        for (double v : f) {
            sum += v;
            over4 += v > 4.0;
            over8 += v > 8.0;
        }
        const auto pct = [&](double q) {
            return f.isEmpty() ? 0.0 : f.at(std::min<qsizetype>(f.size() - 1, qsizetype(q * double(f.size()))));
        };
        QJsonObject o;
        o[QStringLiteral("label")] = label;
        o[QStringLiteral("wallMs")] = std::round(wall);
        o[QStringLiteral("frames")] = int(f.size());
        o[QStringLiteral("busyMs")] = round2(busy);
        o[QStringLiteral("frameMeanMs")] = f.isEmpty() ? 0.0 : round2(sum / double(f.size()));
        o[QStringLiteral("frameP50Ms")] = round2(pct(0.5));
        o[QStringLiteral("frameP95Ms")] = round2(pct(0.95));
        o[QStringLiteral("frameMaxMs")] = f.isEmpty() ? 0.0 : round2(f.last());
        o[QStringLiteral("framesOver4ms")] = over4;
        o[QStringLiteral("framesOver8ms")] = over8;
        o[QStringLiteral("swapMs")] = round2(m_swapMs);
        const double nf = f.isEmpty() ? 1.0 : double(f.size());
        o[QStringLiteral("animInputMs")] = round2(m_phase[0] / nf);   // per frame
        o[QStringLiteral("polishMs")] = round2(m_phase[1] / nf);
        o[QStringLiteral("syncMs")] = round2(m_phase[2] / nf);
        o[QStringLiteral("renderMs")] = round2(m_phase[3] / nf);
        o[QStringLiteral("wakeupsPerS")] =
            wall > 0 ? std::round(double(voluntarySwitches() - m_beginSwitches) * 1000.0 / wall) : 0.0;
        o[QStringLiteral("cpuPct")] = wall > 0 ? std::round(busy / wall * 1000) / 10 : 0.0;
        o[QStringLiteral("processCpuMs")] = round2(processCpuMs() - m_beginProcessCpu);
        o[QStringLiteral("rssKb")] = rssKb();
        printPerf(o);
    }

private:
    static double threadCpuMs()
    {
        timespec ts{};
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
        return double(ts.tv_sec) * 1e3 + double(ts.tv_nsec) / 1e6;
    }

    // Times the GUI thread went to sleep (poll) = its wakeups.
    qint64 voluntarySwitches() const
    {
        QFile f(m_status);
        if (!f.open(QIODevice::ReadOnly))
            return 0;
        for (const QByteArray &l : f.readAll().split('\n'))
            if (l.startsWith("voluntary_ctxt_switches:"))
                return l.mid(24).trimmed().toLongLong();
        return 0;
    }

    void onFrame()
    {
        if (m_waitFirstFrame) {
            m_waitFirstFrame = false;
            QJsonObject o;
            o[QStringLiteral("label")] = QStringLiteral("startup");
            o[QStringLiteral("execToMainMs")] = std::round(m_execToMain);
            o[QStringLiteral("mainToLoadedMs")] = std::round(m_loadedMs * 10) / 10;
            o[QStringLiteral("mainToFirstFrameMs")] = std::round(double(m_sinceMain.nsecsElapsed()) / 1e5) / 10;
            o[QStringLiteral("processCpuMs")] = round2(processCpuMs() - m_cpuBase);
            o[QStringLiteral("prewarmed")] = m_cpuBase > 0;
            // Process CPU time at the phase marks (load independent, unlike the wall clock):
            // QGuiApplication constructed, engine ready, Main.qml created.
            o[QStringLiteral("cpuAtAppMs")] = round2(m_marks[0]);
            o[QStringLiteral("cpuAtEngineMs")] = round2(m_marks[1]);
            o[QStringLiteral("cpuAtLoadedMs")] = round2(m_marks[2]);
            o[QStringLiteral("rssKb")] = rssKb();
            // What the first screen is made of: the number of items in the window, and with
            // TESSERA_APP_PERF_TREE=1 the 25 most frequent types (what to make lazy or cheaper).
            QHash<QByteArray, int> types;
            const bool tree = qEnvironmentVariableIntValue("TESSERA_APP_PERF_TREE") > 0;
            // "hiddenItems": built for the first frame although not visible in it (other tabs,
            // closed sheets, pages below): candidates for KitSettings.startupDone.
            int hidden = 0;
            o[QStringLiteral("items")] = countItems(m_window->contentItem(), tree ? &types : nullptr, &hidden);
            o[QStringLiteral("hiddenItems")] = hidden;
            printPerf(o);
            if (tree) {
                QList<QPair<int, QByteArray>> sorted;
                for (auto it = types.cbegin(); it != types.cend(); ++it)
                    sorted.append({it.value(), it.key()});
                std::sort(sorted.begin(), sorted.end(), std::greater<>());
                for (qsizetype i = 0; i < std::min<qsizetype>(25, sorted.size()); ++i)
                    fprintf(stderr, "tessera-perf-tree: %5d %s\n", sorted[i].first, sorted[i].second.constData());
                QList<QPair<int, QString>> roots;
                hiddenRoots(m_window->contentItem(), &roots);
                std::sort(roots.begin(), roots.end(), std::greater<>());
                for (qsizetype i = 0; i < std::min<qsizetype>(12, roots.size()); ++i)
                    fprintf(stderr, "tessera-perf-hidden: %5d %s\n", roots[i].first, qPrintable(roots[i].second));
            }
            // TESSERA_APP_PERF_EXIT=1: startup measurement only, leave right after the first frame.
            const int exitMode = qEnvironmentVariableIntValue("TESSERA_APP_PERF_EXIT");
            if (exitMode == 1)
                ::_exit(0);
            // "content": the app is done starting when it stops producing frames (data loaded,
            // placeholders replaced, images decoded, entry animations over): the last frame
            // before 300 ms of quiet, looked for during 5 s. "interactiveMs" is when the GUI
            // thread first had nothing left to do after the first frame (it could take a touch).
            m_contentWatch = true;
            m_lastFrameMs = double(m_sinceMain.nsecsElapsed()) / 1e6;
            m_frameCount = 1;
            QMetaObject::invokeMethod(this, [this, exitMode] {
                auto *idle = new QTimer(this);
                idle->setSingleShot(true);
                connect(idle, &QTimer::timeout, this, [this] { m_interactiveMs = double(m_sinceMain.nsecsElapsed()) / 1e6; });
                idle->start(0);
                auto *quiet = new QTimer(this);
                quiet->setInterval(50);
                connect(quiet, &QTimer::timeout, this, [this, quiet, exitMode] {
                    const double now = double(m_sinceMain.nsecsElapsed()) / 1e6;
                    if (now - m_lastFrameMs < 300 && now < m_loadedMs + 5000)
                        return;
                    quiet->stop();
                    m_contentWatch = false;
                    QJsonObject c;
                    c[QStringLiteral("label")] = QStringLiteral("content");
                    c[QStringLiteral("mainToContentMs")] = std::round(m_lastFrameMs * 10) / 10;
                    c[QStringLiteral("interactiveMs")] = std::round(m_interactiveMs * 10) / 10;
                    c[QStringLiteral("startupFrames")] = m_frameCount;
                    c[QStringLiteral("settled")] = now - m_lastFrameMs >= 300;
                    c[QStringLiteral("processCpuMs")] = round2(processCpuMs() - m_cpuBase);
                    c[QStringLiteral("rssKb")] = rssKb();
                    printPerf(c);
                    if (exitMode == 2)
                        ::_exit(0);
                });
                quiet->start();
            }, Qt::QueuedConnection);
        } else if (m_contentWatch) {
            m_lastFrameMs = double(m_sinceMain.nsecsElapsed()) / 1e6;
            ++m_frameCount;
        }
        if (!m_recording)
            return;
        const double now = threadCpuMs();
        const double rendered = m_renderedCpu > m_lastFrameCpu ? m_renderedCpu : now;
        m_frames.append(rendered - m_lastFrameCpu);
        if (m_animatedCpu >= m_lastFrameCpu && m_polishedCpu >= m_animatedCpu && m_syncedCpu >= m_polishedCpu
            && rendered >= m_syncedCpu) {
            m_phase[0] += m_animatedCpu - m_lastFrameCpu;
            m_phase[1] += m_polishedCpu - m_animatedCpu;
            m_phase[2] += m_syncedCpu - m_polishedCpu;
            m_phase[3] += rendered - m_syncedCpu;
        }
        m_swapMs += now - rendered;
        m_lastFrameCpu = now;
    }

    const QElapsedTimer &m_sinceMain;
    double m_execToMain;
    QString m_status;
    QElapsedTimer m_clock;
    qint64 m_beginNs = 0;
    double m_beginCpu = 0;
    double m_lastFrameCpu = 0;
    double m_renderedCpu = 0;
    double m_animatedCpu = 0;
    double m_polishedCpu = 0;
    double m_syncedCpu = 0;
    double m_phase[4] = {0, 0, 0, 0};
    double m_swapMs = 0;
    double m_beginProcessCpu = 0;
    qint64 m_beginSwitches = 0;
    bool m_recording = false;
    bool m_waitFirstFrame = false;
    double m_loadedMs = 0;
    double m_marks[3] = {0, 0, 0};
    double m_cpuBase = 0;
    QQuickWindow *m_window = nullptr;
    bool m_contentWatch = false;
    double m_lastFrameMs = 0;
    double m_interactiveMs = 0;
    int m_frameCount = 0;
    QList<double> m_frames;
};

PerfMeter *g_perf = nullptr;

void pause(int ms)
{
    if (!g_perf) {
        QTest::qWait(ms);
        return;
    }
    // Perf mode: block in the event loop (qWait polls and sleeps, which would count as work
    // and quantize frames to its 10 ms naps).
    QEventLoop loop;
    QTimer::singleShot(ms, Qt::PreciseTimer, &loop, &QEventLoop::quit);
    loop.exec();
}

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

// Qt 6.12.1 only: its V4 JIT miscompiles hot JS functions; run them in the interpreter. The same
// rule as the shell's (modules/core/src/qtquirks.h, which has the details); a host the shell
// starts inherits it, this covers one started on its own.
void applyQtQuirks()
{
    if (qstrcmp(qVersion(), "6.12.1") == 0)
        setDefaultEnv("QV4_FORCE_INTERPRETER", "1");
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

// ------------------------------------------------------------------------------ phone chrome
// TESSERA_APP_SHOT_CHROME=1 (app-shot.sh --phone): the screenshot shows the shell's status bar and
// home indicator over the app, as on the phone, so a reviewer sees what the app keeps clear of
// them. Plain shapes in the style the app reports (KitSettings.statusBarStyle): a clock, signal
// bars and a battery in the top 44 pt, the 134 x 5 pt indicator 8 pt above the bottom edge.
QPointer<QQmlEngine> g_engine;

bool chromeEnabled()
{
    return qEnvironmentVariableIntValue("TESSERA_APP_SHOT_CHROME") > 0;
}

void paintPhoneChrome(QImage &img, qreal scale)
{
    bool darkContent = true;
    if (g_engine) {
        if (QObject *s = g_engine->singletonInstance<QObject *>(QStringLiteral("Tessera.Kit"), QStringLiteral("KitSettings"))) {
            const QString style = s->property("statusBarStyle").toString();
            darkContent = style.isEmpty() ? !s->property("dark").toBool() : style == QLatin1String("dark");
        }
    }
    const QColor fg = darkContent ? QColor(0, 0, 0) : QColor(255, 255, 255);
    const qreal w = img.width() / scale;
    const qreal h = img.height() / scale;
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    // The painter already maps by the image's device pixel ratio (set by some grab paths).
    const qreal s = scale / img.devicePixelRatio();
    p.scale(s, s);
    // Clock, left ear.
    QFont f(QStringLiteral("Inter"));
    f.setPixelSize(16);
    f.setWeight(QFont::DemiBold);
    p.setFont(f);
    p.setPen(fg);
    p.drawText(QRectF(28, 0, 80, 44), Qt::AlignVCenter | Qt::AlignHCenter, QStringLiteral("9:41"));
    // Signal bars and battery, right ear.
    p.setPen(Qt::NoPen);
    p.setBrush(fg);
    const qreal base = 22 + 5.5;
    for (int i = 0; i < 4; ++i) {
        const qreal bh = 4 + i * 2.33;
        p.drawRoundedRect(QRectF(w - 104 + i * 4.6, base - bh, 3, bh), 1, 1);
    }
    QColor rim = fg;
    rim.setAlphaF(0.35);
    p.setPen(QPen(rim, 1));
    p.setBrush(Qt::NoBrush);
    const QRectF body(w - 52, 16, 24.5, 12);
    p.drawRoundedRect(body, 3.5, 3.5);
    p.setPen(Qt::NoPen);
    p.setBrush(fg);
    p.drawRoundedRect(body.adjusted(1.5, 1.5, -6, -1.5), 2, 2);
    QColor nub = fg;
    nub.setAlphaF(0.4);
    p.setBrush(nub);
    p.drawRoundedRect(QRectF(body.right() + 1, 20, 1.5, 4), 0.75, 0.75);
    // Home indicator.
    p.setBrush(fg);
    p.drawRoundedRect(QRectF((w - 134) / 2, h - 8 - 5, 134, 5), 2.5, 2.5);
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
        if (!img.isNull() && chromeEnabled() && m_win->width() > 0)
            paintPhoneChrome(img, qreal(img.width()) / m_win->width());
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

    void settle(int ms) { pause(ms); }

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
        } else if (s.contains(QStringLiteral("perf"))) {
            // {"perf":"begin"} ... {"perf":"end","label":"x"}: frame statistics (TESSERA_APP_PERF=1).
            if (g_perf) {
                if (s.value(QStringLiteral("perf")).toString() == QLatin1String("begin"))
                    g_perf->begin();
                else
                    g_perf->end(s.value(QStringLiteral("label")).toString());
            }
        } else if (s.contains(QStringLiteral("flick"))) {
            // {"flick":{"objectName":"n","vx":0,"vy":-4000}}: Flickable.flick() with that velocity.
            const QJsonObject d = s.value(QStringLiteral("flick")).toObject();
            QObject *o = target(d);
            if (!o || !QMetaObject::invokeMethod(o, "flick", Q_ARG(qreal, d.value(QStringLiteral("vx")).toDouble()),
                                                 Q_ARG(qreal, d.value(QStringLiteral("vy")).toDouble())))
                return 2;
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

// Import paths. addImportPath() prepends, so add in reverse priority: the build tree
// (applicationDirPath()/../qml), the installed prefix, then the explicit override last so it wins.
void addImportPaths(QQmlEngine &engine)
{
    engine.addImportPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../qml"));
#ifdef TESSERA_APP_INSTALL_QML_REL
    engine.addImportPath(QCoreApplication::applicationDirPath() + QStringLiteral("/../" TESSERA_APP_INSTALL_QML_REL));
#endif
    const QString envDir = qEnvironmentVariable("TESSERA_QML_DIR");
    if (!envDir.isEmpty())
        engine.addImportPath(envDir);
}

} // namespace

namespace tessera {

int runApp(int argc, char **argv, const AppInfo &info)
{
    QElapsedTimer sinceMain;
    sinceMain.start();
    const double execToMain = perfEnabled() ? msSinceExec() : -1;
    if (perfEnabled()) {
        setDefaultEnv("QSG_RENDER_LOOP", "basic");
    }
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
    applyQtQuirks();

    double marks[3] = {0, 0, 0};
    QGuiApplication app(argc, argv);
    marks[0] = processCpuMs();
    app.setApplicationName(info.desktopId);
    app.setApplicationDisplayName(info.title);
    app.setDesktopFileName(info.desktopId);
    app.setProperty(kExecutableProperty, QCoreApplication::applicationFilePath());

    QQmlApplicationEngine engine;
    g_engine = &engine;
    addImportPaths(engine);

    marks[1] = processCpuMs();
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
    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (perfEnabled() && win) {
        g_perf = new PerfMeter(win, sinceMain, execToMain);
        marks[2] = processCpuMs();
        g_perf->startup(double(sinceMain.nsecsElapsed()) / 1e6, marks);
    }
    if (!shot)
        return app.exec();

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
        pause(qEnvironmentVariableIntValue("TESSERA_APP_SHOT_DELAY") > 0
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

// ---------------------------------------------------------------------------------------- host
namespace {

constexpr int kMaxHostArgs = 62;
int g_hostArgc = 1;
char *g_hostArgv[kMaxHostArgs + 2] = {nullptr};

bool inputPending(int fd)
{
    pollfd p{fd, POLLIN | POLLHUP, 0};
    return ::poll(&p, 1, 0) > 0;
}

// A screen like the first one of most apps, created once and thrown away: the first
// instantiation of a type pays for its property caches, binding lookups, metatypes and the
// text layout machinery; the app's own first page then costs about half.
const char kWarmScene[] = R"(
import QtQuick
import Tessera.Kit
Item {
    width: 393; height: 851
    NavigationStack {
        anchors.fill: parent
        initialItem: Component {
            Page {
                title: "Warm"
                trailing: NavButton { iconName: "plus" }
                InsetGroupedList {
                    anchors.fill: parent
                    ListSection {
                        header: "Header"
                        footer: "Footer"
                        ListRow { title: "Title"; subtitle: "Subtitle"; value: "Value"; chevron: true; iconName: "info" }
                        ListRow { title: "Switch"; showSwitch: true }
                    }
                }
            }
        }
    }
    Column {
        KitButton { text: "Button" }
        KitButton { text: "Plain"; style: "plain"; iconName: "plus" }
        SearchField { width: 300 }
        KitText { text: "Text" }
        Avatar { name: "A B" }
        SegmentedControl { }
        TabBar { }
    }
}
)";

// Everything an app needs that does not depend on which app it is. `stop` is polled between
// the steps: a launch that arrives while the host is still warming up is served at once.
void prewarm(QQmlEngine &engine, const std::function<bool()> &stop)
{
    // 1. The Kit module: plugin, type registration, the singletons (KitTheme reads the
    //    settings and builds the text styles).
    for (const char *name : {"KitSettings", "KitTheme", "KitMotion"}) {
        if (stop())
            return;
        (void)engine.singletonInstance<QObject *>(QStringLiteral("Tessera.Kit"), QLatin1String(name));
    }
    // 2. The compilation units of the Kit types (resolved and linked, nothing instantiated).
    const QStringList types = QStringLiteral(TESSERA_KIT_TYPES).split(QLatin1Char(':'), Qt::SkipEmptyParts);
    for (const QString &type : types) {
        if (stop())
            return;
        QQmlComponent c(&engine);
        c.loadFromModule(QStringLiteral("Tessera.Kit"), type);
    }
    if (stop())
        return;
    // 3. Fonts: family matching, the font files and the shaper for the text styles in use.
    QObject *theme = engine.singletonInstance<QObject *>(QStringLiteral("Tessera.Kit"), QStringLiteral("KitTheme"));
    const QString family = theme ? theme->property("fontFamily").toString() : QString();
    const QString display = theme ? theme->property("displayFontFamily").toString() : QString();
    const QString sample = QStringLiteral("Hamburgefonstiv 0123456789");
    for (const auto &[fam, size, weight] : {std::tuple{family, 17, QFont::Normal}, std::tuple{family, 17, QFont::DemiBold},
                                            std::tuple{family, 13, QFont::Normal}, std::tuple{family, 15, QFont::Normal},
                                            std::tuple{display, 34, QFont::Bold}, std::tuple{display, 22, QFont::Bold}}) {
        if (stop())
            return;
        QFont f(fam);
        f.setPixelSize(size);
        f.setWeight(weight);
        QTextLayout layout(sample, f);
        layout.beginLayout();
        (void)layout.createLine();
        layout.endLayout();
    }
    if (stop())
        return;
    if (qgetenv("TESSERA_APPHOST_SCENE") != "0") {
        QQmlComponent c(&engine);
        c.setData(kWarmScene, QUrl(QStringLiteral("qrc:/tessera/apphost/Warm.qml")));
        delete c.create();
    }
    if (stop())
        return;
    // 5. The GL driver (libEGL, the DRI driver and its relocations) and the shader cache index.
#if QT_CONFIG(opengl)
    if (qgetenv("QT_QUICK_BACKEND") != "software" && qgetenv("TESSERA_APPHOST_GL") != "0"
        && QGuiApplication::platformName() != QLatin1String("offscreen")
        && QGuiApplication::platformName() != QLatin1String("minimal")) {
        QOffscreenSurface surface;
        surface.create();
        QOpenGLContext context;
        if (context.create() && context.makeCurrent(&surface))
            context.doneCurrent();
    }
#endif
}

// The launch message: false when it is not one this host may serve.
bool parseLaunch(const QByteArray &line, tessera::AppInfo *info, QStringList *argv)
{
    const QJsonObject o = QJsonDocument::fromJson(line).object();
    info->module = o.value(QStringLiteral("module")).toString();
    info->desktopId = o.value(QStringLiteral("desktopId")).toString();
    info->title = o.value(QStringLiteral("title")).toString();
    const QJsonArray args = o.value(QStringLiteral("argv")).toArray();
    for (const QJsonValue &v : args)
        argv->append(v.toString());
    // Only app modules, by name: nothing in the message is a path the engine would load.
    static const QRegularExpression module(QStringLiteral("^TesseraApp\\.[A-Za-z][A-Za-z0-9]*$"));
    static const QRegularExpression id(QStringLiteral("^[A-Za-z0-9._-]+$"));
    return module.match(info->module).hasMatch() && id.match(info->desktopId).hasMatch() && !argv->isEmpty()
           && !argv->first().isEmpty() && argv->size() <= kMaxHostArgs;
}

// Process identity of the app: argv as Qt sees it, /proc/<pid>/comm and /proc/<pid>/cmdline.
void becomeProcess(const QStringList &argv, char *area, size_t areaSize)
{
    int n = 0;
    for (const QString &a : argv)
        g_hostArgv[n++] = ::strdup(a.toLocal8Bit().constData());
    g_hostArgv[n] = nullptr;
    g_hostArgc = n;
    const QByteArray name = QFileInfo(argv.first()).fileName().toLocal8Bit();
    ::prctl(PR_SET_NAME, name.constData(), 0, 0, 0);
    if (area && areaSize > 1) {
        QByteArray cmdline;
        for (const QString &a : argv)
            cmdline += a.toLocal8Bit() + '\0';
        ::memset(area, 0, areaSize);
        ::memcpy(area, cmdline.constData(), std::min(size_t(cmdline.size()), areaSize - 1));
    }
}

} // namespace

namespace tessera {

int runHost(int argc, char **argv)
{
    QElapsedTimer sinceMain;
    sinceMain.start();
    const double execToMain = perfEnabled() ? msSinceExec() : -1;
    if (perfEnabled())
        setDefaultEnv("QSG_RENDER_LOOP", "basic");
    if (qEnvironmentVariableIntValue("TESSERA_APP_SOFTWARE") > 0)
        setDefaultEnv("QT_QUICK_BACKEND", "software");
    applyQtQuirks();

    // The kernel's argument area (contiguous), rewritten when the host becomes an app; the
    // launcher pads the command line so that it is large enough.
    char *area = argc > 0 ? argv[0] : nullptr;
    const size_t areaSize = argc > 0 ? size_t(argv[argc - 1] + ::strlen(argv[argc - 1]) + 1 - argv[0]) : 0;
    const int controlFd = ::dup(STDIN_FILENO);
    {
        // The app must not read the control pipe as its standard input.
        const int null = ::open("/dev/null", O_RDONLY | O_CLOEXEC);
        if (null >= 0) {
            ::dup2(null, STDIN_FILENO);
            ::close(null);
        }
        ::fcntl(controlFd, F_SETFD, FD_CLOEXEC);
    }

    // Qt keeps a reference to argc and the argv pointer: both are replaced at the hand-over.
    g_hostArgv[0] = ::strdup(argc > 0 ? argv[0] : "tessera-apphost");
    QGuiApplication app(g_hostArgc, g_hostArgv);
    QQmlApplicationEngine engine;
    g_engine = &engine;
    addImportPaths(engine);

    int rc = 0;
    QByteArray buffer;
    QSocketNotifier notifier(controlFd, QSocketNotifier::Read);
    QElapsedTimer sinceHandover;
    const auto takeOver = [&] {
        char chunk[4096];
        const ssize_t n = ::read(controlFd, chunk, sizeof chunk);
        if (n < 0 && (errno == EINTR || errno == EAGAIN))
            return;
        if (n > 0)
            buffer.append(chunk, n);
        const qsizetype eol = buffer.indexOf('\n');
        if (eol < 0 && n > 0 && buffer.size() < 65536)
            return; // more to come
        notifier.setEnabled(false);
        ::close(controlFd);
        if (eol < 0) { // end of input without a launch: the shell is gone, or does not need us
            QCoreApplication::exit(0);
            return;
        }
        sinceHandover.start();
        AppInfo info;
        QStringList args;
        if (!parseLaunch(buffer.left(eol), &info, &args)) {
            fprintf(stderr, "tessera-apphost: refused a malformed launch message\n");
            rc = 2;
            QCoreApplication::exit(2);
            return;
        }
        becomeProcess(args, area, areaSize);
        app.setApplicationName(info.desktopId);
        app.setApplicationDisplayName(info.title);
        app.setDesktopFileName(info.desktopId);
        app.setProperty(kExecutableProperty, args.first());
        const double cpu = processCpuMs();
        engine.loadFromModule(info.module, info.type);
        if (engine.rootObjects().isEmpty()) {
            fprintf(stderr, "tessera-app: could not load %s/%s\n", qPrintable(info.module), qPrintable(info.type));
            rc = 3;
            QCoreApplication::exit(3);
            return;
        }
        auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        if (perfEnabled() && win) {
            // Times count from the hand-over; the phase marks are the CPU spent since then.
            const double marks[3] = {0, 0, processCpuMs() - cpu};
            g_perf = new PerfMeter(win, sinceHandover, execToMain);
            g_perf->startup(double(sinceHandover.nsecsElapsed()) / 1e6, marks, cpu);
        }
    };
    QObject::connect(&notifier, &QSocketNotifier::activated, &app, takeOver);

    prewarm(engine, [controlFd] { return inputPending(controlFd); });
    if (perfEnabled() || qEnvironmentVariableIntValue("TESSERA_APPHOST_VERBOSE") > 0) {
        fprintf(stderr, "tessera-apphost: ready after %lld ms, %.1f ms CPU, RSS %lld kB\n",
                static_cast<long long>(sinceMain.elapsed()), processCpuMs(), static_cast<long long>(rssKb()));
        fflush(stderr);
    }
    const int execRc = app.exec();
    return rc ? rc : execRc;
}

} // namespace tessera
