// SPDX-License-Identifier: GPL-3.0-or-later
#include "esimservice.h"

#include "common.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QClipboard>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QProcess>
#include <QQmlEngine>
#include <QQueue>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <functional>
#include <signal.h>

using namespace settingsapp;

// Never logs activation or confirmation codes: whoever has one can take the number.
Q_LOGGING_CATEGORY(lcEsim, "tessera.esim", QtInfoMsg)

namespace settingsapp {

QString EsimProfile::title() const
{
    for (const QString &s : {nickname, provider, plan})
        if (!s.trimmed().isEmpty())
            return s.trimmed();
    return QStringLiteral("eSIM");
}

bool validEsimServer(const QString &server)
{
    static const QRegularExpression ok(QStringLiteral(
        "^(?=.{4,253}$)[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+(:[0-9]{1,5})?$"));
    return ok.match(server).hasMatch();
}

bool validMatchingId(const QString &id)
{
    static const QRegularExpression ok(QStringLiteral("^[A-Za-z0-9-]{0,255}$"));
    return ok.match(id).hasMatch();
}

ActivationCode parseActivationCode(const QString &text)
{
    ActivationCode out;
    if (text.size() > 1024)
        return out;
    QString s = text;
    static const QRegularExpression space(QStringLiteral("\\s+"));
    s.remove(space);
    if (s.startsWith(QLatin1String("LPA:"), Qt::CaseInsensitive))
        s = s.mid(4);
    if (!s.contains(QLatin1Char('$')))
        s = QUrl::fromPercentEncoding(s.toUtf8());
    const QStringList parts = s.split(QLatin1Char('$'));
    if (parts.size() < 2 || parts.at(0) != QLatin1String("1"))
        return out;
    out.server = parts.at(1);
    out.matchingId = parts.value(2);
    out.confirmationRequired = parts.value(4) == QLatin1String("1");
    out.valid = validEsimServer(out.server) && validMatchingId(out.matchingId);
    return out;
}

QString esimErrorText(const QString &fn, const QString &detail)
{
    const QString d = detail.toLower();
    if (fn == QLatin1String("activation_code") || fn == QLatin1String("matching_id") || fn == QLatin1String("smdp"))
        return QStringLiteral("This is not a valid eSIM code. Check it with your carrier.");
    if (d.contains(QLatin1String("http transport failed")))
        return QStringLiteral("Could not reach the carrier. Connect to Wi-Fi and try again.");
    if (d.contains(QLatin1String("iccid_already_exists")))
        return QStringLiteral("This eSIM is already on this phone.");
    if (d.contains(QLatin1String("insufficient_memory")))
        return QStringLiteral("There is no room for another eSIM. Delete one you no longer use.");
    if (d.contains(QLatin1String("ppr_not_allowed")) || d.contains(QLatin1String("disallowed by policy")))
        return QStringLiteral("The carrier does not allow this.");
    if (fn == QLatin1String("es10b_authenticate_server"))
        return QStringLiteral("The eSIM chip did not accept the carrier's server.");
    if (fn.startsWith(QLatin1String("es9p_"))) {
        // The carrier's own words ("The Profile has already been downloaded", ...), when it gave any.
        static const QStringList noise{QStringLiteral("unknown"), QStringLiteral("not json"), QStringLiteral("not object"),
                                       QStringLiteral("http status code error"), QStringLiteral("critical object missing")};
        const QString plain = detail.simplified();
        if (!plain.isEmpty() && !noise.contains(d.trimmed()))
            return QStringLiteral("The carrier refused: ") + plain.left(160);
        return QStringLiteral("The carrier did not accept this eSIM code. It may already have been used.");
    }
    if (fn == QLatin1String("es10b_load_bound_profile_package"))
        return QStringLiteral("The eSIM could not be installed. Ask your carrier for a new code.");
    return QStringLiteral("The eSIM chip did not answer. Try again.");
}

double esimStepProgress(const QString &step)
{
    // "es8p_meatadata_parse" is lpac's own spelling.
    static const QHash<QString, double> steps{
        {QStringLiteral("es10a_get_euicc_configured_addresses"), 0.05},
        {QStringLiteral("es10b_get_euicc_challenge_and_info"), 0.1},
        {QStringLiteral("es9p_initiate_authentication"), 0.2},
        {QStringLiteral("es10b_authenticate_server"), 0.3},
        {QStringLiteral("es9p_authenticate_client"), 0.4},
        {QStringLiteral("es8p_meatadata_parse"), 0.5},
        {QStringLiteral("es8p_metadata_parse"), 0.5},
        {QStringLiteral("es10b_prepare_download"), 0.55},
        {QStringLiteral("es9p_get_bound_profile_package"), 0.65},
        {QStringLiteral("es10b_load_bound_profile_package"), 0.8},
    };
    return steps.value(step, -1);
}

static QString bareIccid(QString s)
{
    while (s.endsWith(QLatin1Char('F'), Qt::CaseInsensitive))
        s.chop(1);
    return s;
}

int pickEsimSlot(const QList<SimSlot> &sims, const QString &iccid)
{
    if (sims.size() < 2)
        return 0;
    for (int i = 0; i < sims.size(); ++i)
        if (sims.at(i).type == SimSlot::Esim)
            return i + 1;
    const QString want = bareIccid(iccid);
    int other = 0, others = 0;
    for (int i = 0; i < sims.size(); ++i) {
        if (!want.isEmpty() && bareIccid(sims.at(i).iccid) == want)
            return i + 1;
        if (sims.at(i).type != SimSlot::Physical) {
            other = i + 1;
            ++others;
        }
    }
    return others == 1 ? other : 0;
}

int pickPhysicalSlot(const QList<SimSlot> &sims, int esimSlot)
{
    for (int i = 0; i < sims.size(); ++i)
        if (i + 1 != esimSlot && sims.at(i).present && sims.at(i).type != SimSlot::Esim)
            return i + 1;
    return 0;
}

} // namespace settingsapp

namespace {

// ---------------------------------------------------------------- mock

// One carrier's eSIM is installed and off. Codes: matching id "USED" is refused, "CONFIRM" asks for the
// confirmation code 1234, anything else adds "Harbor Mobile".
class MockEsim : public EsimBackend
{
public:
    MockEsim() { m_profiles = {{QStringLiteral("8931000000000000011"), QString(), QStringLiteral("Vera Travel"), QStringLiteral("Europe 10 GB"), false}}; }

    void refresh(int) override
    {
        QTimer::singleShot(100, this, [this] {
            Q_EMIT chipFound(Ready, QStringLiteral("89049032000000000000000000012345"));
            Q_EMIT profilesRead(m_profiles);
        });
    }
    void download(const QString &, const QString &matchingId, const QString &confirmation, const QString &) override
    {
        Q_EMIT progress(0.2);
        QTimer::singleShot(100, this, [this, matchingId, confirmation] {
            if (matchingId == QLatin1String("USED")) {
                done(QStringLiteral("download"), esimErrorText(QStringLiteral("es9p_authenticate_client"), QString()));
            } else if (matchingId == QLatin1String("CONFIRM") && confirmation.isEmpty()) {
                Q_EMIT finished(QStringLiteral("download"), false, QString(), true);
            } else if (matchingId == QLatin1String("CONFIRM") && confirmation != QLatin1String("1234")) {
                done(QStringLiteral("download"), esimErrorText(QStringLiteral("es9p_get_bound_profile_package"), QStringLiteral("Confirmation Code is refused")));
            } else {
                m_waiting = true;
                Q_EMIT progress(0.5);
                Q_EMIT preview(kNew);
            }
        });
    }
    void answerPreview(bool accept) override
    {
        if (!m_waiting)
            return;
        m_waiting = false;
        if (!accept) {
            done(QStringLiteral("download"), QString(), false);
            return;
        }
        Q_EMIT progress(0.8);
        QTimer::singleShot(150, this, [this] {
            if (std::none_of(m_profiles.cbegin(), m_profiles.cend(), [](const EsimProfile &p) { return p.iccid == kNew.iccid; }))
                m_profiles << kNew;
            done(QStringLiteral("download"));
        });
    }
    void cancel() override { answerPreview(false); }
    void enable(const QString &iccid) override
    {
        for (EsimProfile &p : m_profiles)
            p.enabled = p.iccid == iccid;
        later(QStringLiteral("enable"));
    }
    void disable(const QString &iccid) override
    {
        for (EsimProfile &p : m_profiles)
            if (p.iccid == iccid)
                p.enabled = false;
        later(QStringLiteral("disable"));
    }
    void remove(const QString &iccid, bool) override
    {
        m_profiles.removeIf([&](const EsimProfile &p) { return p.iccid == iccid; });
        later(QStringLiteral("remove"));
    }
    void rename(const QString &iccid, const QString &name) override
    {
        for (EsimProfile &p : m_profiles)
            if (p.iccid == iccid)
                p.nickname = name;
        later(QStringLiteral("rename"));
    }

private:
    void later(const QString &op)
    {
        QTimer::singleShot(100, this, [this, op] { done(op); });
    }
    void done(const QString &op) { done(op, QString(), true); }
    void done(const QString &op, const QString &error, bool ok = false)
    {
        Q_EMIT profilesRead(m_profiles);
        Q_EMIT finished(op, ok, error, false);
    }
    inline static const EsimProfile kNew{QStringLiteral("8931000000000000029"), QString(), QStringLiteral("Harbor Mobile"),
                                         QStringLiteral("Unlimited"), false};
    QList<EsimProfile> m_profiles;
    bool m_waiting = false;
};

// ---------------------------------------------------------------- lpac

// Runs `lpac <args>`, one process at a time. Every line lpac prints is one JSON object:
//   {"type":"progress","payload":{"code":0,"message":"<step>","data":...}}   while it works
//   {"type":"lpa","payload":{"code":0,"message":"success","data":...}}       the result (code != 0: failed step)
//
// Driver: "qmi_qrtr" talks to the modem over QRTR sockets, which need no privileges. lpac's "qmi" and "mbim"
// drivers are never probed: they move the modem to the slot they are asked about, which would cut off
// the SIM in use just by looking, and their device nodes belong to root. $LPAC_APDU overrides the
// driver (and its own variables then say which slot), for card readers and development.
class LpacEsim : public EsimBackend
{
public:
    LpacEsim(const QString &tool, int settleMs)
        : m_tool(tool)
        , m_settleMs(settleMs)
    {
        if (m_tool.isEmpty())
            m_tool = qEnvironmentVariable("TESSERA_LPAC");
        if (m_tool.isEmpty())
            m_tool = QStandardPaths::findExecutable(QStringLiteral("lpac"));
        m_ownDriver = qEnvironmentVariableIsSet("LPAC_APDU");
        m_watchdog.setSingleShot(true);
        connect(&m_watchdog, &QTimer::timeout, this, [this] { onTimeout(); });
    }
    // Let a running command end: killing one while it writes can leave a half-installed profile.
    ~LpacEsim() override
    {
        m_queue.clear();
        if (!m_proc)
            return;
        m_proc->disconnect(this);
        if (m_previewing)
            m_proc->write("n\n");
        else if (m_downloading && !m_loading)
            ::kill(pid_t(m_proc->processId()), SIGINT);
        m_proc->closeWriteChannel();
        if (!m_proc->waitForFinished(m_loading ? 20000 : 5000)) {
            m_proc->kill();
            m_proc->waitForFinished(1000);
        }
    }

    void refresh(int slotHint) override
    {
        if (m_tool.isEmpty()) {
            Q_EMIT chipFound(NoTool, QString());
            return;
        }
        QList<int> order;
        if (m_ownDriver)
            order = {0};
        else
            for (int s : {m_slot, slotHint, 1, 2})
                if (s > 0 && !order.contains(s))
                    order << s;
        // A chip that was there a moment ago is restarting (slot or profile switch): ask again.
        probe(order, order, m_slot > 0 ? 3 : 1);
    }

    void download(const QString &server, const QString &matchingId, const QString &confirmation, const QString &imei) override
    {
        QStringList args{QStringLiteral("profile"), QStringLiteral("download"), QStringLiteral("-p"), QStringLiteral("-s"), server};
        if (!matchingId.isEmpty())
            args << QStringLiteral("-m") << matchingId;
        if (!confirmation.isEmpty())
            args << QStringLiteral("-c") << confirmation;
        static const QRegularExpression digits(QStringLiteral("^[0-9]{14,16}$"));
        if (digits.match(imei).hasMatch())
            args << QStringLiteral("-i") << imei;
        m_downloading = true;
        m_cancelled = false;
        m_offered = {};
        run(args, kDownloadMs, [this, asked = !confirmation.isEmpty()](const Reply &r) {
            m_downloading = m_previewing = m_loading = false;
            if (r.ok) {
                settle(QStringLiteral("download"));
                return;
            }
            // The step before the download fails on the phone when the carrier wants a code it did not get.
            const bool needsCode = !asked && !m_cancelled
                && (r.message == QLatin1String("confirmation_code") || r.message == QLatin1String("es10b_prepare_download"));
            const bool cancelled = m_cancelled || r.message == QLatin1String("cancelled");
            Q_EMIT finished(QStringLiteral("download"), false,
                            needsCode || cancelled ? QString() : esimErrorText(r.message, r.data.toString()), needsCode);
        });
    }
    void answerPreview(bool accept) override
    {
        if (!m_previewing || !m_proc)
            return;
        m_previewing = false;
        m_cancelled = !accept;
        m_proc->write(accept ? "y\n" : "n\n");
        m_watchdog.start(kDownloadMs);
    }
    void cancel() override
    {
        if (!m_downloading || m_loading)
            return;
        if (m_previewing) {
            answerPreview(false);
            return;
        }
        m_cancelled = true;
        if (m_proc && m_proc->processId() > 0)
            ::kill(pid_t(m_proc->processId()), SIGINT);   // lpac ends the session with the carrier, then exits
    }
    void enable(const QString &iccid) override { toggle(QStringLiteral("enable"), iccid, [this] { settle(QStringLiteral("enable")); }); }
    void disable(const QString &iccid) override { toggle(QStringLiteral("disable"), iccid, [this] { settle(QStringLiteral("disable")); }); }
    void remove(const QString &iccid, bool enabled) override
    {
        const auto erase = [this, iccid] {
            run({QStringLiteral("profile"), QStringLiteral("delete"), iccid}, kCommandMs, [this](const Reply &r) {
                if (r.ok)
                    settle(QStringLiteral("remove"));
                else
                    fail(QStringLiteral("remove"), r);
            });
        };
        if (enabled)
            toggle(QStringLiteral("disable"), iccid, [this, erase] { QTimer::singleShot(m_settleMs, this, erase); }, QStringLiteral("remove"));
        else
            erase();
    }
    void rename(const QString &iccid, const QString &name) override
    {
        run({QStringLiteral("profile"), QStringLiteral("nickname"), iccid, name}, kCommandMs, [this](const Reply &r) {
            if (r.ok)
                readProfiles(1, [this] { Q_EMIT finished(QStringLiteral("rename"), true, QString(), false); });
            else
                fail(QStringLiteral("rename"), r);
        });
    }

private:
    static constexpr int kCommandMs = 30000;
    static constexpr int kDownloadMs = 120000;     // between two signs of life
    static constexpr int kPreviewMs = 300000;      // the user reads the question

    struct Reply {
        bool ok = false;
        QString message;       // the step that failed
        QJsonValue data;
    };
    using Then = std::function<void(const Reply &)>;
    struct Job {
        QStringList args;
        int timeoutMs;
        Then then;
        int slot;
    };

    // Ask each slot for the chip's EID until one answers.
    void probe(QList<int> order, const QList<int> &all, int rounds)
    {
        if (order.isEmpty() && rounds > 1) {
            QTimer::singleShot(2 * m_settleMs, this, [this, all, rounds] { probe(all, all, rounds - 1); });
            return;
        }
        if (order.isEmpty()) {
            m_slot = 0;
            qCInfo(lcEsim) << "no eSIM chip answers";
            Q_EMIT chipFound(NoChip, QString());
            return;
        }
        const int slot = order.takeFirst();
        run({QStringLiteral("chip"), QStringLiteral("info")}, kCommandMs, [this, order, all, rounds, slot](const Reply &r) {
            const QString eid = r.data.toObject().value(QLatin1String("eidValue")).toString();
            if (!r.ok || eid.isEmpty()) {
                probe(order, all, rounds);
                return;
            }
            if (m_slot != slot)
                qCInfo(lcEsim) << "eSIM chip found, modem slot" << slot;
            m_slot = slot;
            readProfiles(1, [this, eid] {
                Q_EMIT chipFound(Ready, eid);
                if (m_unreported)
                    report();
            });
        }, slot);
    }
    void readProfiles(int attempts, const std::function<void()> &then)
    {
        run({QStringLiteral("profile"), QStringLiteral("list")}, kCommandMs, [this, attempts, then](const Reply &r) {
            if (!r.ok && attempts > 1) {
                QTimer::singleShot(m_settleMs, this, [this, attempts, then] { readProfiles(attempts - 1, then); });
                return;
            }
            if (r.ok) {
                QList<EsimProfile> out;
                for (const QJsonValue &v : r.data.toArray()) {
                    const QJsonObject o = v.toObject();
                    const auto text = [&o](const char *key) { return o.value(QLatin1String(key)).toString(); };
                    const QString cls = text("profileClass");
                    if (text("iccid").isEmpty() || cls == QLatin1String("test") || cls == QLatin1String("provisioning"))
                        continue;                      // not lines: factory and bootstrap profiles
                    out << EsimProfile{text("iccid"), text("profileNickname"), text("serviceProviderName"), text("profileName"),
                                       text("profileState") == QLatin1String("enabled")};
                }
                Q_EMIT profilesRead(out);
            }
            then();
        });
    }
    // Switch a profile and let the modem re-read the card (refresh flag 1: lpac's default is off). Some chips
    // reject the flag, so an unexplained failure is tried once more without it.
    void toggle(const QString &verb, const QString &iccid, const std::function<void()> &then, const QString &op = QString())
    {
        const QString name = op.isEmpty() ? verb : op;
        run({QStringLiteral("profile"), verb, iccid, QStringLiteral("1")}, kCommandMs, [this, verb, iccid, then, name](const Reply &r) {
            if (r.ok) {
                then();
                return;
            }
            const QString why = r.data.toString();
            if (why != QLatin1String("unknown") && !why.startsWith(QLatin1String("internal error"))) {
                fail(name, r);
                return;
            }
            run({QStringLiteral("profile"), verb, iccid, QStringLiteral("0")}, kCommandMs, [this, then, name](const Reply &r2) {
                if (r2.ok)
                    then();
                else
                    fail(name, r2);
            });
        });
    }
    // After a change: wait for the card to restart, re-read the profiles, then tell the carrier.
    void settle(const QString &op)
    {
        QTimer::singleShot(m_settleMs, this, [this, op] {
            readProfiles(4, [this, op] {
                Q_EMIT finished(op, true, QString(), false);
                report();
            });
        });
    }
    // SGP.22 notifications: the carrier learns what was installed, switched and deleted (without the "deleted"
    // one it will not hand the eSIM out again). The chip keeps those that could not be sent (offline, the
    // modem restarting); the next refresh or change sends them.
    void report()
    {
        m_unreported = true;
        run({QStringLiteral("notification"), QStringLiteral("process"), QStringLiteral("-a"), QStringLiteral("-r")}, kCommandMs, [this](const Reply &r) {
            m_unreported = !r.ok;
            if (!r.ok)
                qCInfo(lcEsim) << "carrier not told yet:" << r.message;
        });
    }
    void fail(const QString &op, const Reply &r) { Q_EMIT finished(op, false, esimErrorText(r.message, r.data.toString()), false); }

    void run(const QStringList &args, int timeoutMs, const Then &then, int slot = -1)
    {
        m_queue.enqueue({args, timeoutMs, then, slot});
        next();
    }
    void next()
    {
        if (m_proc || m_queue.isEmpty())
            return;
        m_job = m_queue.dequeue();
        m_reply = {};
        m_buffer.clear();
        m_replied = false;
        m_proc = new QProcess(this);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        if (!m_ownDriver) {
            env.insert(QStringLiteral("LPAC_APDU"), QStringLiteral("qmi_qrtr"));
            env.insert(QStringLiteral("LPAC_APDU_QMI_UIM_SLOT"), QString::number(qMax(1, m_job.slot > 0 ? m_job.slot : m_slot)));
        }
        if (!env.contains(QStringLiteral("LPAC_HTTP")))
            env.insert(QStringLiteral("LPAC_HTTP"), QStringLiteral("curl"));
        m_proc->setProcessEnvironment(env);
        connect(m_proc, &QProcess::readyReadStandardOutput, this, [this] { read(); });
        connect(m_proc, &QProcess::finished, this, [this] {
            read();
            end();
        });
        connect(m_proc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart)
                end();
        });
        m_watchdog.start(m_job.timeoutMs);
        m_armed.start();
        m_proc->start(m_tool, m_job.args);
    }
    void read()
    {
        if (!m_proc)
            return;
        m_buffer += m_proc->readAllStandardOutput();
        for (qsizetype nl = m_buffer.indexOf('\n'); nl >= 0; nl = m_buffer.indexOf('\n')) {
            const QByteArray line = m_buffer.left(nl);
            m_buffer.remove(0, nl + 1);
            const QJsonObject o = QJsonDocument::fromJson(line).object();
            const QJsonObject p = o.value(QLatin1String("payload")).toObject();
            const QString type = o.value(QLatin1String("type")).toString();
            const QString message = p.value(QLatin1String("message")).toString();
            if (type == QLatin1String("lpa")) {
                m_replied = true;
                m_reply.ok = p.value(QLatin1String("code")).toInt(-1) == 0;
                m_reply.message = message;
                m_reply.data = p.value(QLatin1String("data"));
            } else if (type == QLatin1String("progress") && !m_replied) {
                step(message, p.value(QLatin1String("data")));
            }
        }
        if (!m_previewing) {
            m_watchdog.start(m_job.timeoutMs);
            m_armed.start();
        }
    }
    void step(const QString &message, const QJsonValue &data)
    {
        if (!m_downloading)
            return;
        if (message == QLatin1String("preview")) {
            m_previewing = true;
            m_watchdog.start(kPreviewMs);
            m_armed.start();
            if (m_cancelled)
                answerPreview(false);
            else
                Q_EMIT preview(m_offered);
            return;
        }
        if (data.isObject() && (message == QLatin1String("es8p_meatadata_parse") || message == QLatin1String("es8p_metadata_parse"))) {
            const QJsonObject o = data.toObject();
            m_offered = {o.value(QLatin1String("iccid")).toString(), QString(), o.value(QLatin1String("serviceProviderName")).toString(),
                         o.value(QLatin1String("profileName")).toString(), false};
        }
        m_loading = message == QLatin1String("es10b_load_bound_profile_package");
        const double v = esimStepProgress(message);
        if (v >= 0)
            Q_EMIT progress(v);
    }
    void end()
    {
        if (!m_proc)
            return;
        m_watchdog.stop();
        if (!m_replied) {
            const QString why = QString::fromUtf8(m_proc->readAllStandardError()).trimmed().section(QLatin1Char('\n'), -1);
            if (!why.isEmpty())
                qCInfo(lcEsim) << "lpac" << m_job.args.value(0) << m_job.args.value(1) << "gave no result:" << why.left(200);
        }
        m_proc->disconnect(this);
        m_proc->deleteLater();
        m_proc = nullptr;
        m_previewing = false;
        const Then then = m_job.then;
        const Reply reply = m_reply;
        then(reply);
        next();
    }
    void onTimeout()
    {
        if (!m_proc)
            return;
        // The shell stops this app while it is out of sight, and the timer then fires the moment it
        // continues: lpac went on meanwhile, so read what it said and give it its time again.
        if (m_armed.elapsed() > qint64(m_watchdog.interval()) + 3000) {
            m_watchdog.start();
            m_armed.start();
            return;
        }
        if (m_previewing) {
            answerPreview(false);
            return;
        }
        qCInfo(lcEsim) << "lpac" << m_job.args.value(0) << m_job.args.value(1) << "timed out";
        m_proc->kill();                                // -> finished -> end()
    }

    QString m_tool;
    int m_settleMs;
    bool m_ownDriver = false;
    int m_slot = 0;
    QQueue<Job> m_queue;
    Job m_job{};
    Reply m_reply;
    QByteArray m_buffer;
    QProcess *m_proc = nullptr;
    QTimer m_watchdog;
    QElapsedTimer m_armed;
    EsimProfile m_offered;
    bool m_unreported = true;             // also what an earlier run could not send
    bool m_replied = false;
    bool m_downloading = false;
    bool m_previewing = false;
    bool m_loading = false;
    bool m_cancelled = false;
};

} // namespace

namespace settingsapp {
std::unique_ptr<EsimBackend> makeMockEsimBackend() { return std::make_unique<MockEsim>(); }
std::unique_ptr<EsimBackend> makeLpacEsimBackend(const QString &tool, int settleMs) { return std::make_unique<LpacEsim>(tool, settleMs); }
} // namespace settingsapp

// ---------------------------------------------------------------- service

QVariant EsimModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid))
        return {};
    const EsimProfile &p = m_list.at(index.row());
    switch (role) {
    case IccidRole: return p.iccid;
    case TitleRole: return p.title();
    case PlanRole: return p.plan == p.title() ? QString() : p.plan;
    case ActiveRole: return p.enabled;
    default: return {};
    }
}

QHash<int, QByteArray> EsimModel::roleNames() const
{
    return {{IccidRole, "iccid"}, {TitleRole, "title"}, {PlanRole, "plan"}, {ActiveRole, "active"}};
}

void EsimModel::setList(const QList<EsimProfile> &list)
{
    const auto find = [](const QList<EsimProfile> &in, const QString &iccid, int from) {
        for (int i = from; i < in.size(); ++i)
            if (in.at(i).iccid == iccid)
                return i;
        return -1;
    };
    for (int i = int(m_list.size()) - 1; i >= 0; --i) {
        if (find(list, m_list.at(i).iccid, 0) < 0) {
            beginRemoveRows({}, i, i);
            m_list.removeAt(i);
            endRemoveRows();
        }
    }
    for (int i = 0; i < list.size(); ++i) {
        const int at = find(m_list, list.at(i).iccid, i);
        if (at < 0) {
            beginInsertRows({}, i, i);
            m_list.insert(i, list.at(i));
            endInsertRows();
            continue;
        }
        if (at > i) {
            beginMoveRows({}, at, at, {}, i);
            m_list.move(at, i);
            endMoveRows();
        }
        if (!(m_list.at(i) == list.at(i))) {
            m_list[i] = list.at(i);
            Q_EMIT dataChanged(index(i), index(i));
        }
    }
}

EsimService *EsimService::create(QQmlEngine *engine, QJSEngine *)
{
    auto *mobile = engine ? engine->singletonInstance<MobileService *>("TesseraApp.Settings", "MobileService") : nullptr;
    return new EsimService(mockMode() ? makeMockEsimBackend() : makeLpacEsimBackend(), mobile, nullptr);
}

EsimService::EsimService(std::unique_ptr<EsimBackend> backend, MobileService *mobile, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
    , m_mobile(mobile)
{
    connect(m_b.get(), &EsimBackend::chipFound, this, [this](EsimBackend::Chip chip, const QString &eid) {
        m_refreshing = false;
        m_chip = chip;
        m_eid = eid;
        if (chip != EsimBackend::Ready)
            m_lines.setList({});
        Q_EMIT changed();
    });
    connect(m_b.get(), &EsimBackend::profilesRead, this, [this](const QList<EsimProfile> &list) {
        QList<EsimProfile> sorted = list;
        std::stable_sort(sorted.begin(), sorted.end(), [](const EsimProfile &a, const EsimProfile &b) { return a.enabled && !b.enabled; });
        // The new one, for finished("download").
        if (m_busy == QLatin1String("download"))
            for (const EsimProfile &p : std::as_const(sorted))
                if (!profile(p.iccid))
                    m_opIccid = p.iccid;
        m_lines.setList(sorted);
        Q_EMIT changed();
    });
    connect(m_b.get(), &EsimBackend::progress, this, [this](double v) {
        m_progress = v;
        Q_EMIT progressChanged();
    });
    connect(m_b.get(), &EsimBackend::preview, this, [this](const EsimProfile &p) {
        m_previewing = true;
        Q_EMIT previewReady(p.title(), p.plan == p.title() ? QString() : p.plan);
    });
    connect(m_b.get(), &EsimBackend::finished, this, &EsimService::end);
    m_eidCopied.setSingleShot(true);
    m_eidCopied.setInterval(1500);
    m_slotSettling.setSingleShot(true);
    m_slotSettling.setInterval(15000);
    connect(&m_slotSettling, &QTimer::timeout, this, &EsimService::changed);
    connect(&m_eidCopied, &QTimer::timeout, this, &EsimService::eidCopiedChanged);
    if (m_mobile)
        connect(m_mobile, &MobileService::changed, this, &EsimService::changed);
}

QString EsimService::status() const
{
    if (!m_looked)
        return QStringLiteral("idle");
    switch (m_chip) {
    case EsimBackend::Ready: return QStringLiteral("ready");
    case EsimBackend::NoChip: return QStringLiteral("none");
    case EsimBackend::NoTool: return QStringLiteral("missing");
    case EsimBackend::Searching: break;
    }
    return QStringLiteral("searching");
}

const EsimProfile *EsimService::profile(const QString &iccid) const
{
    for (const EsimProfile &p : profiles())
        if (p.iccid == iccid)
            return &p;
    return nullptr;
}

QString EsimService::summary() const
{
    if (m_chip == EsimBackend::NoChip || m_chip == EsimBackend::NoTool)
        return QStringLiteral("Not Available");
    if (!available())
        return {};
    const QString active = activeTitle();
    if (!active.isEmpty())
        return active;
    return count() > 0 ? QStringLiteral("Off") : QStringLiteral("Add");
}

void EsimService::copyEid()
{
    if (m_eid.isEmpty())
        return;
    QGuiApplication::clipboard()->setText(m_eid);
    m_eidCopied.start();
    Q_EMIT eidCopiedChanged();
}

QString EsimService::activeIccid() const
{
    for (const EsimProfile &p : profiles())
        if (p.enabled)
            return p.iccid;
    return {};
}

QString EsimService::activeTitle() const
{
    if (physicalActive())
        return {};
    for (const EsimProfile &p : profiles())
        if (p.enabled)
            return p.title();
    return {};
}

QList<SimSlot> EsimService::simSlots() const { return m_mobile ? m_mobile->modemInfo().simSlots : QList<SimSlot>(); }

bool EsimService::physicalPresent() const
{
    const QList<SimSlot> s = simSlots();
    const int esim = pickEsimSlot(s, activeIccid());
    return esim > 0 && pickPhysicalSlot(s, esim) > 0;
}

bool EsimService::physicalActive() const
{
    const QList<SimSlot> s = simSlots();
    const int esim = pickEsimSlot(s, activeIccid());
    const int physical = esim > 0 ? pickPhysicalSlot(s, esim) : 0;
    return physical > 0 && primarySlot() == physical;
}

bool EsimService::canCancel() const
{
    return m_busy == QLatin1String("download") && m_progress < esimStepProgress(QStringLiteral("es10b_load_bound_profile_package"));
}

void EsimService::refresh()
{
    if (!m_busy.isEmpty() || m_refreshing)
        return;
    m_looked = m_refreshing = true;
    if (m_chip != EsimBackend::Ready) {                // a known chip stays on screen while it is read again
        m_chip = EsimBackend::Searching;
        Q_EMIT changed();
    }
    m_b->refresh(pickEsimSlot(simSlots(), activeIccid()));
}

bool EsimService::begin(const QString &op, const QString &iccid)
{
    if (!m_busy.isEmpty() || !available())
        return false;
    m_opIccid = iccid;
    m_opWasActive = !iccid.isEmpty() && iccid == activeIccid();
    m_previewing = false;
    m_progress = 0;
    m_busy = op;
    m_switchError.clear();
    Q_EMIT busyChanged();
    Q_EMIT progressChanged();
    return true;
}

void EsimService::end(const QString &op, bool ok, const QString &error, bool needsCode)
{
    const QString iccid = m_opIccid;
    m_previewing = false;
    m_busy.clear();
    m_progress = ok && op == QLatin1String("download") ? 1 : 0;
    if (ok)
        followSlot(op);
    else if (op == QLatin1String("enable"))
        m_switchError = error;
    Q_EMIT busyChanged();
    Q_EMIT progressChanged();
    Q_EMIT changed();
    if (needsCode)
        Q_EMIT codeNeeded();
    else
        Q_EMIT finished(op, ok, error, iccid);
}

// Phones that run one SIM slot at a time: use the slot of what was just turned on or off.
void EsimService::followSlot(const QString &op)
{
    if (!m_mobile)
        return;
    const QList<SimSlot> s = simSlots();
    const int esim = pickEsimSlot(s, op == QLatin1String("enable") ? m_opIccid : activeIccid());
    if (esim == 0)
        return;
    const int primary = primarySlot();
    if (op == QLatin1String("enable") && primary != esim) {
        switchSlot(esim);
    } else if (m_opWasActive && (op == QLatin1String("disable") || op == QLatin1String("remove")) && primary == esim) {
        if (const int physical = pickPhysicalSlot(s, esim))
            switchSlot(physical);
    }
}

// The modem restarts on its new slot; the chip can then answer under another slot number, so look again.
void EsimService::switchSlot(int slot)
{
    m_wantedSlot = slot;
    m_slotSettling.start();
    m_mobile->useSlot(slot);
    Q_EMIT changed();
    QTimer::singleShot(6000, this, &EsimService::refresh);
}

// The switch takes the modem some seconds; until then the pages show where it is going.
int EsimService::primarySlot() const
{
    return m_slotSettling.isActive() ? m_wantedSlot : (m_mobile ? m_mobile->modemInfo().primarySlot : 0);
}

bool EsimService::download(const QString &server, const QString &matchingId, const QString &confirmation)
{
    const QString s = server.trimmed(), id = matchingId.trimmed();
    if (!validEsimServer(s) || !validMatchingId(id) || !begin(QStringLiteral("download"), QString()))
        return false;
    m_b->download(s, id, confirmation.trimmed(), m_mobile ? m_mobile->imei() : QString());
    return true;
}

bool EsimService::enable(const QString &iccid)
{
    // Already on but the modem runs the other slot: only the slot has to change.
    if (m_busy.isEmpty() && !iccid.isEmpty() && iccid == activeIccid()) {
        if (const int esim = pickEsimSlot(simSlots(), iccid); esim > 0 && m_mobile && primarySlot() != esim)
            switchSlot(esim);
        return true;
    }
    if (!profile(iccid) || !begin(QStringLiteral("enable"), iccid))
        return false;
    m_b->enable(iccid);
    return true;
}

bool EsimService::disable(const QString &iccid)
{
    if (!profile(iccid) || !begin(QStringLiteral("disable"), iccid))
        return false;
    m_b->disable(iccid);
    return true;
}

bool EsimService::remove(const QString &iccid)
{
    if (!profile(iccid) || !begin(QStringLiteral("remove"), iccid))
        return false;
    m_b->remove(iccid, m_opWasActive);
    return true;
}

bool EsimService::rename(const QString &iccid, const QString &name)
{
    // The chip stores at most 64 bytes of UTF-8 (SGP.22, SetNickname).
    QString n = name.simplified();
    while (n.toUtf8().size() > 64)
        n.chop(n.back().isLowSurrogate() ? 2 : 1);     // never half an emoji
    if (!profile(iccid) || !begin(QStringLiteral("rename"), iccid))
        return false;
    m_b->rename(iccid, n);
    return true;
}

void EsimService::answerPreview(bool accept)
{
    if (!m_previewing)
        return;
    m_previewing = false;
    m_b->answerPreview(accept);
}

void EsimService::cancel()
{
    if (canCancel()) {
        m_previewing = false;
        m_b->cancel();
    }
}

void EsimService::usePhysicalSim()
{
    if (!m_mobile || !m_busy.isEmpty())
        return;
    const QList<SimSlot> s = simSlots();
    if (const int physical = pickPhysicalSlot(s, pickEsimSlot(s, activeIccid())))
        switchSlot(physical);
}

bool EsimService::openScanner()
{
    if (mockMode())
        return true;
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.tessera.Shell"), QStringLiteral("/org/tessera/Launcher"),
                                                    QStringLiteral("org.tessera.Launcher"), QStringLiteral("Launch"));
    m << QStringLiteral("org.tessera.Camera");
    const QDBusMessage r = QDBusConnection::sessionBus().call(m, QDBus::Block, 3000);
    return r.type() == QDBusMessage::ReplyMessage && r.arguments().value(0).toBool();
}

// ---------------------------------------------------------------- the pages

EsimForm::EsimForm(QObject *parent)
    : QObject(parent)
{
}

EsimForm::~EsimForm()
{
    if (working())
        m_service->cancel();
}

void EsimForm::setService(EsimService *service)
{
    if (m_service == service)
        return;
    if (m_service)
        m_service->disconnect(this);
    m_service = service;
    if (service) {
        connect(service, &EsimService::changed, this, &EsimForm::changed);
        connect(service, &EsimService::busyChanged, this, &EsimForm::changed);
        connect(service, &EsimService::previewReady, this, [this](const QString &title, const QString &plan) {
            m_carrier = title;
            m_plan = plan;
            Q_EMIT changed();
            Q_EMIT question();
        });
        connect(service, &EsimService::codeNeeded, this, &EsimForm::confirmationNeeded);
        connect(service, &EsimService::finished, this, [this](const QString &op, bool ok, const QString &error, const QString &iccid) {
            if (op != QLatin1String("download"))
                return;
            setError(ok ? QString() : error);
            if (ok) {
                m_iccid = iccid;
                Q_EMIT added();
            }
        });
    }
    Q_EMIT serviceChanged();
    Q_EMIT changed();
}

bool EsimForm::fill(const QString &text)
{
    const ActivationCode c = parseActivationCode(text);
    if (!c.valid)
        return false;
    m_server = c.server;
    m_code = c.matchingId;
    m_wantsConfirmation = c.confirmationRequired;
    m_error.clear();
    Q_EMIT changed();
    return true;
}

void EsimForm::setLink(const QString &text)
{
    if (m_link == text)
        return;
    m_link = text;
    if (!fill(text))
        setError(esimErrorText(QStringLiteral("activation_code"), QString()));
}

void EsimForm::setServer(const QString &text)
{
    if (m_server == text || fill(text))
        return;
    m_server = text;
    Q_EMIT changed();
}

void EsimForm::setCode(const QString &text)
{
    if (m_code == text || fill(text))
        return;
    m_code = text;
    Q_EMIT changed();
}

void EsimForm::setConfirmation(const QString &text)
{
    if (m_confirmation == text)
        return;
    m_confirmation = text;
    Q_EMIT changed();
}

void EsimForm::setError(const QString &text)
{
    m_error = text;
    Q_EMIT changed();
}

bool EsimForm::canAdd() const
{
    return m_service && m_service->available() && m_service->busy().isEmpty() && validEsimServer(m_server.trimmed())
        && validMatchingId(m_code.trimmed());
}

bool EsimForm::working() const { return m_service && m_service->busy() == QLatin1String("download"); }

void EsimForm::add()
{
    if (!canAdd())
        return;
    setError({});
    if (m_wantsConfirmation && m_confirmation.trimmed().isEmpty()) {
        Q_EMIT confirmationNeeded();
        return;
    }
    m_service->download(m_server, m_code, m_confirmation);
}

void EsimForm::addWithConfirmation(const QString &code)
{
    setConfirmation(code);
    add();
}

void EsimForm::answer(bool accept)
{
    if (m_service)
        m_service->answerPreview(accept);
}

void EsimForm::scan()
{
    if (m_service && !m_service->openScanner())
        setError(QStringLiteral("The camera could not be opened."));
}

void EsimForm::finish(bool useNow)
{
    if (useNow && m_service)
        m_service->enable(m_iccid);
    Q_EMIT closed();
}

EsimLine::EsimLine(QObject *parent)
    : QObject(parent)
{
}

void EsimLine::setService(EsimService *service)
{
    if (m_service == service)
        return;
    if (m_service)
        m_service->disconnect(this);
    m_service = service;
    if (service) {
        connect(service, &EsimService::changed, this, &EsimLine::reload);
        connect(service, &EsimService::busyChanged, this, &EsimLine::changed);
        connect(service, &EsimService::finished, this, [this](const QString &op, bool ok, const QString &error, const QString &iccid) {
            if (iccid != m_iccid)
                return;
            m_error = ok ? QString() : error;
            Q_EMIT changed();
            if (ok && op == QLatin1String("remove"))
                Q_EMIT removed();
        });
    }
    reload();
}

void EsimLine::setIccid(const QString &iccid)
{
    if (m_iccid == iccid)
        return;
    m_iccid = iccid;
    reload();
}

void EsimLine::reload()
{
    if (const EsimProfile *p = m_service ? m_service->profile(m_iccid) : nullptr)
        m_profile = *p;
    Q_EMIT changed();
}

bool EsimLine::inUse() const
{
    if (!m_service)
        return false;
    if (m_service->busy() == QLatin1String("enable"))
        return m_service->busyIccid() == m_iccid;
    if (m_service->busy() == QLatin1String("disable") && m_service->busyIccid() == m_iccid)
        return false;
    return m_profile.enabled && !m_service->physicalActive();
}

QString EsimLine::status() const
{
    const QString op = m_service ? m_service->busy() : QString();
    if (op == QLatin1String("enable"))
        return QStringLiteral("Turning on…");
    if (op == QLatin1String("disable"))
        return QStringLiteral("Turning off…");
    if (op == QLatin1String("remove"))
        return QStringLiteral("Deleting…");
    return inUse() ? QStringLiteral("It can take a minute until the network shows up. If it does not, restart the phone.")
                   : QStringLiteral("Turning this on stops the SIM that is in use now.");
}

void EsimLine::setInUse(bool on)
{
    if (!m_service)
        return;
    m_error.clear();
    if (!(on ? m_service->enable(m_iccid) : m_service->disable(m_iccid)))
        Q_EMIT changed();
}

void EsimLine::rename(const QString &name)
{
    if (m_service && name.trimmed() != m_profile.nickname)
        m_service->rename(m_iccid, name);
}

void EsimLine::remove()
{
    if (!m_service)
        return;
    m_error.clear();
    m_service->remove(m_iccid);
}
