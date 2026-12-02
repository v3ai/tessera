// SPDX-License-Identifier: GPL-3.0-or-later
#include "audio.h"

#include "hardwarekeys.h"
#include "registry.h"
#include "session.h"

#include <QJSEngine>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>

Audio *Audio::instance()
{
    static Audio *s = new Audio;
    return s;
}

Audio *Audio::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Audio::Audio(QObject *parent)
    : QObject(parent)
    , m_volume(0.5)
    , m_muted(false)
    , m_silentMode(false)
    , m_outputName(QStringLiteral("Speaker"))
    , m_step(1.0 / 16.0)
{
    Registry::instance()->registerObject(QStringLiteral("Audio"), this);
    connect(HardwareKeys::instance(), &HardwareKeys::volumeUp, this, &Audio::volumeUp);
    connect(HardwareKeys::instance(), &HardwareKeys::volumeDown, this, &Audio::volumeDown);

    // Volume changes are coalesced: a drag produces one tool call per 40 ms.
    m_pushTimer = new QTimer(this);
    m_pushTimer->setSingleShot(true);
    m_pushTimer->setInterval(40);
    connect(m_pushTimer, &QTimer::timeout, this, &Audio::pushVolume);
    m_refreshTimer = new QTimer(this);
    m_refreshTimer->setSingleShot(true);
    m_refreshTimer->setInterval(120);
    connect(m_refreshTimer, &QTimer::timeout, this, &Audio::refresh);

    if (!Session::instance()->mock())
        startReal();
}

void Audio::setVolume(qreal v)
{
    v = qBound<qreal>(0, v, 1);
    if (qFuzzyCompare(1 + v, 1 + m_volume))
        return;
    m_volume = v;
    Q_EMIT volumeChanged();
    if (m_backend == QLatin1String("wpctl") || m_backend == QLatin1String("pactl"))
        m_pushTimer->start();
}

void Audio::setMuted(bool m)
{
    if (m == m_muted)
        return;
    m_muted = m;
    Q_EMIT mutedChanged();
    const QString flag = m ? QStringLiteral("1") : QStringLiteral("0");
    if (m_backend == QLatin1String("wpctl"))
        runTool({QStringLiteral("set-mute"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), flag});
    else if (m_backend == QLatin1String("pactl"))
        runTool({QStringLiteral("set-sink-mute"), QStringLiteral("@DEFAULT_SINK@"), flag});
}

void Audio::setSilentMode(bool s)
{
    if (s == m_silentMode)
        return;
    m_silentMode = s;
    Q_EMIT silentModeChanged();
}

void Audio::volumeUp()
{
    setMuted(false);
    setVolume(m_volume + m_step);
}

void Audio::volumeDown()
{
    setVolume(m_volume - m_step);
}

// ---- real backend ----------------------------------------------------------

bool Audio::parseWpctlVolume(const QString &text, qreal *volume, bool *muted)
{
    static const QRegularExpression re(QStringLiteral(R"(Volume:\s*([0-9.]+))"));
    const auto m = re.match(text);
    if (!m.hasMatch())
        return false;
    *volume = qBound<qreal>(0, m.captured(1).toDouble(), 1);
    *muted = text.contains(QLatin1String("[MUTED]"));
    return true;
}

QVariantList Audio::parseWpctlSinks(const QString &status)
{
    // Lines of the "Sinks:" subsection look like
    //  " |  *   47. Built-in Audio Analog Stereo   [vol: 0.40]"
    // (tree drawing characters vary between wpctl versions).
    QVariantList out;
    bool in = false;
    static const QRegularExpression head(QStringLiteral(R"(^[^A-Za-z0-9]*([A-Za-z ]+):\s*$)"));
    static const QRegularExpression item(QStringLiteral(R"(^[^A-Za-z0-9*]*(\*)?\s*(\d+)\.\s+(.*?)(?:\s+\[vol:[^\]]*\])?\s*$)"));
    for (const QString &line : status.split(u'\n')) {
        const auto h = head.match(line);
        if (h.hasMatch()) {
            in = h.captured(1).trimmed() == QLatin1String("Sinks");
            continue;
        }
        if (!in)
            continue;
        const auto m = item.match(line);
        if (m.hasMatch())
            out.append(QVariantMap{{QStringLiteral("id"), m.captured(2)},
                                   {QStringLiteral("name"), m.captured(3).trimmed()},
                                   {QStringLiteral("active"), !m.captured(1).isEmpty()}});
    }
    return out;
}

QVariantList Audio::parsePactlSinks(const QString &shortList, const QString &defaultSink)
{
    // "47\talsa_output.platform-sound.stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING"
    QVariantList out;
    const QString def = defaultSink.trimmed();
    for (const QString &line : shortList.split(u'\n')) {
        const QStringList f = line.split(u'\t');
        if (f.size() < 2 || f.at(1).isEmpty())
            continue;
        out.append(QVariantMap{{QStringLiteral("id"), f.at(1)},
                               {QStringLiteral("name"), f.at(1)},
                               {QStringLiteral("active"), f.at(1) == def}});
    }
    return out;
}

bool Audio::subscribeEventMatters(const QString &events)
{
    // "Event 'change' on sink #47" (volume, mute, ports) and "... on server #-1" (default
    // sink) matter. Streams ("sink-input", "source-output"), clients, sources, modules and
    // cards come and go with every sound played and never change the output volume; each
    // refresh spawns two wpctl processes (each a full PipeWire registry sync).
    static const QRegularExpression re(QStringLiteral(R"(\bon (?:sink|server) #)"));
    return re.match(events).hasMatch();
}

void Audio::runTool(const QStringList &args, const std::function<void(const QString &)> &done)
{
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [p, done] {
        if (done)
            done(QString::fromUtf8(p->readAllStandardOutput()));
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [p, done](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            if (done)
                done(QString());
            p->deleteLater();
        }
    });
    p->start(m_program, args);
}

void Audio::startReal()
{
    if (m_subscribe) {
        m_subscribe->disconnect(this);
        m_subscribe->kill();
        m_subscribe->waitForFinished(500);
        delete m_subscribe;
        m_subscribe = nullptr;
    }
    QString wpctl = qEnvironmentVariable("TESSERA_WPCTL");
    if (wpctl.isEmpty())
        wpctl = QStandardPaths::findExecutable(QStringLiteral("wpctl"));
    QString pactl = qEnvironmentVariable("TESSERA_PACTL");
    if (pactl.isEmpty())
        pactl = QStandardPaths::findExecutable(QStringLiteral("pactl"));
    if (!wpctl.isEmpty()) {
        m_backend = QStringLiteral("wpctl");
        m_program = wpctl;
    } else if (!pactl.isEmpty()) {
        m_backend = QStringLiteral("pactl");
        m_program = pactl;
    } else {
        m_backend = QStringLiteral("none");
        m_program.clear();
    }
    m_outputs.clear();
    Q_EMIT backendChanged();
    Q_EMIT outputsChanged();
    if (m_backend == QLatin1String("none")) {
        m_outputName.clear();
        Q_EMIT outputNameChanged();
        return;
    }
    refresh();
    m_subscribeFailures = 0;
    watchChanges(pactl);
}

void Audio::watchChanges(const QString &pactl)
{
    // pactl subscribe works on PipeWire (pipewire-pulse) and reports external
    // changes (other apps, headset buttons) without polling.
    if (pactl.isEmpty())
        return;
    m_pactl = pactl;
    if (!m_subscribeRestart) {
        m_subscribeRestart = new QTimer(this);
        m_subscribeRestart->setSingleShot(true);
        connect(m_subscribeRestart, &QTimer::timeout, this, [this] {
            watchChanges(m_pactl);
            refresh();   // pick up whatever changed while we were blind
        });
    }
    m_subscribeRestart->stop();
    if (m_subscribe) {
        m_subscribe->disconnect(this);
        m_subscribe->kill();
        m_subscribe->waitForFinished(500);
        delete m_subscribe;
        m_subscribe = nullptr;
    }
    m_subscribe = new QProcess(this);
    // pipewire-pulse restarting (or crashing) ends `pactl subscribe`; restart
    // it with backoff (1 s, then 5 s) so external changes keep syncing.
    auto scheduleRestart = [this] {
        if (m_subscribeRestart->isActive())
            return;
        m_subscribeRestart->start(m_subscribeFailures == 0 ? 1000 : 5000);
        ++m_subscribeFailures;
    };
    connect(m_subscribe, &QProcess::finished, this, scheduleRestart);
    connect(m_subscribe, &QProcess::errorOccurred, this, [scheduleRestart](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            scheduleRestart();
    });
    connect(m_subscribe, &QProcess::readyReadStandardOutput, this, [this] {
        m_subscribeFailures = 0;
        const QString s = QString::fromUtf8(m_subscribe->readAllStandardOutput());
        if (!m_pushing && subscribeEventMatters(s))
            m_refreshTimer->start();
    });
    m_subscribe->start(pactl, {QStringLiteral("subscribe")});
}

void Audio::applyState(qreal v, bool muted)
{
    if (!qFuzzyCompare(1 + v, 1 + m_volume)) {
        m_volume = v;
        Q_EMIT volumeChanged();
    }
    if (muted != m_muted) {
        m_muted = muted;
        Q_EMIT mutedChanged();
    }
}

void Audio::applyOutputs(const QVariantList &o)
{
    if (o != m_outputs) {
        m_outputs = o;
        Q_EMIT outputsChanged();
    }
    for (const QVariant &v : o) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("active")).toBool() && m.value(QStringLiteral("name")).toString() != m_outputName) {
            m_outputName = m.value(QStringLiteral("name")).toString();
            Q_EMIT outputNameChanged();
        }
    }
}

void Audio::refresh()
{
    if (m_backend == QLatin1String("wpctl")) {
        runTool({QStringLiteral("get-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@")}, [this](const QString &t) {
            qreal v;
            bool mu;
            if (!m_pushTimer->isActive() && parseWpctlVolume(t, &v, &mu))
                applyState(v, mu);
        });
        runTool({QStringLiteral("status")}, [this](const QString &t) { applyOutputs(parseWpctlSinks(t)); });
    } else if (m_backend == QLatin1String("pactl")) {
        runTool({QStringLiteral("get-sink-volume"), QStringLiteral("@DEFAULT_SINK@")}, [this](const QString &t) {
            static const QRegularExpression re(QStringLiteral(R"((\d+)%)"));
            const auto m = re.match(t);
            if (m.hasMatch() && !m_pushTimer->isActive())
                applyState(qBound<qreal>(0, m.captured(1).toInt() / 100.0, 1), m_muted);
        });
        runTool({QStringLiteral("get-sink-mute"), QStringLiteral("@DEFAULT_SINK@")}, [this](const QString &t) {
            if (t.contains(QLatin1String("yes")) || t.contains(QLatin1String("no")))
                applyState(m_volume, t.contains(QLatin1String("yes")));
        });
        runTool({QStringLiteral("get-default-sink")}, [this](const QString &def) {
            runTool({QStringLiteral("list"), QStringLiteral("short"), QStringLiteral("sinks")},
                    [this, def](const QString &t) { applyOutputs(parsePactlSinks(t, def)); });
        });
    }
}

void Audio::pushVolume()
{
    m_pushing = true;
    QTimer::singleShot(400, this, [this] { m_pushing = false; });
    if (m_backend == QLatin1String("wpctl"))
        runTool({QStringLiteral("set-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), QString::number(m_volume, 'f', 3)});
    else if (m_backend == QLatin1String("pactl"))
        runTool({QStringLiteral("set-sink-volume"), QStringLiteral("@DEFAULT_SINK@"),
                 QStringLiteral("%1%").arg(qRound(m_volume * 100))});
}

void Audio::setOutput(const QString &id)
{
    if (id.isEmpty())
        return;
    if (m_backend == QLatin1String("wpctl"))
        runTool({QStringLiteral("set-default"), id}, [this](const QString &) { refresh(); });
    else if (m_backend == QLatin1String("pactl"))
        runTool({QStringLiteral("set-default-sink"), id}, [this](const QString &) { refresh(); });
}
