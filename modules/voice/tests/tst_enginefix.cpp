// Engine robustness tests that need neither speech models nor a microphone: no transcripts in the
// log, request ids (stale results are dropped), an unusable speech library shows as unavailable,
// and the microphone is reopened with a backoff after it was lost.
#include <QDateTime>
#include <QLibraryInfo>
#include <QSignalSpy>
#include <QtTest>

#include "audiocapture.h"
#include "engineworker.h"
#include "voiceengine.h"

namespace {
QStringList g_messages;

void collect(QtMsgType, const QMessageLogContext &ctx, const QString &msg)
{
    if (ctx.category && QByteArray(ctx.category).startsWith("tessera.voice"))
        g_messages << msg;
}

// A microphone that fails to open a few times, then works, and can be "lost" on demand.
class FakeCapture : public AudioCapture
{
public:
    FakeCapture(int failures, QList<qint64> *attempts)
        : m_failures(failures)
        , m_attempts(attempts)
    {
    }
    bool open(QString *error) override
    {
        m_attempts->append(QDateTime::currentMSecsSinceEpoch());
        if (m_failures > 0) {
            --m_failures;
            if (error)
                *error = QStringLiteral("no microphone");
            return false;
        }
        m_open = true;
        return true;
    }
    void close() override
    {
        m_open = false;
        ++closes;
    }
    bool isOpen() const override { return m_open; }
    void lose() { Q_EMIT failed(QStringLiteral("lost")); }
    int closes = 0;

private:
    int m_failures;
    QList<qint64> *m_attempts;
    bool m_open = false;
};
} // namespace

class TstEngineFix : public QObject
{
    Q_OBJECT
private slots:
    // Neither what is heard nor what is said reaches the log, even with every level on.
    void logsNoTranscripts()
    {
        g_messages.clear();
        QLoggingCategory::setFilterRules(QStringLiteral("tessera.voice*=true"));
        const QtMessageHandler prev = qInstallMessageHandler(collect2);
        {
            VoiceEngine e; // mock (TESSERA_MOCK)
            QSignalSpy fin(&e, &VoiceEngine::finalResult);
            e.mockUtterance(QStringLiteral("open the secretword camera"));
            e.startListening(QStringLiteral("button"));
            QTRY_COMPARE_WITH_TIMEOUT(fin.count(), 1, 3000);
            e.speak(QStringLiteral("a secretword reply"));
            QTest::qWait(300);

            // The real worker's failure paths too (no models here): fixed messages only.
            EngineWorker w;
            w.setNullAudio(true);
            w.init(QStringLiteral("/nonexistent"));
            w.startListening(false, 1);
            w.speak(QStringLiteral("a secretword reply"), 2);
            QTest::qWait(300);
        }
        qInstallMessageHandler(prev);
        QLoggingCategory::setFilterRules(QString());
        for (const QString &m : std::as_const(g_messages))
            QVERIFY2(!m.contains(QLatin1String("secretword")), qPrintable(m));
    }

    // A result of a request that was cancelled (or replaced) is dropped.
    void staleResultsAreDropped()
    {
        EngineWorker w;
        VoiceEngine e;
        e.attachWorkerForTest(&w);
        QSignalSpy fin(&e, &VoiceEngine::finalResult);
        QSignalSpy part(&e, &VoiceEngine::partialResult);
        QSignalSpy done(&e, &VoiceEngine::speakingFinished);
        QSignalSpy err(&e, &VoiceEngine::errorOccurred);

        e.startListening(QStringLiteral("tap")); // request 1
        e.cancel();
        e.startListening(QStringLiteral("tap")); // request 2
        QCOMPARE(e.state(), QStringLiteral("listening"));
        Q_EMIT w.partial(QStringLiteral("old words"), 1);
        Q_EMIT w.finalReady(QStringLiteral("old"), 1);
        Q_EMIT w.failed(QStringLiteral("old failure"), 1);
        QCOMPARE(fin.count(), 0);
        QCOMPARE(part.count(), 0);
        QCOMPARE(err.count(), 0);
        QCOMPARE(e.state(), QStringLiteral("listening"));
        Q_EMIT w.partial(QStringLiteral("new"), 2);
        QCOMPARE(part.count(), 1);
        Q_EMIT w.finalReady(QStringLiteral("new words"), 2);
        QCOMPARE(fin.count(), 1);
        QCOMPARE(fin.first().first().toString(), QStringLiteral("new words"));
        QCOMPARE(e.state(), QStringLiteral("idle"));

        e.speak(QStringLiteral("hello")); // request 3
        QCOMPARE(e.state(), QStringLiteral("speaking"));
        Q_EMIT w.speakingFinished(2); // someone else's
        QCOMPARE(done.count(), 0);
        e.stopSpeaking();
        done.clear();
        QCOMPARE(e.state(), QStringLiteral("idle"));
        e.speak(QStringLiteral("again")); // request 4
        Q_EMIT w.speakingFinished(3);     // the stopped one reports late
        QCOMPARE(done.count(), 0);
        QCOMPARE(e.state(), QStringLiteral("speaking"));
        Q_EMIT w.speakingFinished(4);
        QCOMPARE(done.count(), 1);
    }

    // A speech library that is present but unusable makes the engine unavailable, with a reason.
    void unusableLibraryIsUnavailable()
    {
        // Any shared library that is not sherpa-onnx.
        const QString notSherpa = QLibraryInfo::path(QLibraryInfo::LibrariesPath) + QStringLiteral("/libQt6Core.so.6");
        if (!QFileInfo::exists(notSherpa))
            QSKIP("libQt6Core.so.6 not found");
        qputenv("TESSERA_SHERPA_LIB", notSherpa.toUtf8());
        EngineWorker w;
        VoiceEngine e;
        e.attachWorkerForTest(&w);
        QVERIFY(e.available());
        QSignalSpy avail(&e, &VoiceEngine::availableChanged);
        QSignalSpy err(&e, &VoiceEngine::errorOccurred);
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("voice engine unusable")));
        w.init(QStringLiteral("/nonexistent"));
        QCOMPARE(avail.count(), 1);
        QVERIFY(!e.available());
        QCOMPARE(e.backend(), QStringLiteral("none"));
        QVERIFY2(!e.errorString().isEmpty(), "no reason given");
        QCOMPARE(err.count(), 1);
        e.startListening(QStringLiteral("button")); // refused
        QCOMPARE(e.state(), QStringLiteral("idle"));
        qunsetenv("TESSERA_SHERPA_LIB");
    }

    // A lost or missing microphone is reopened with a growing delay; closing it from its own
    // failure signal is safe.
    void microphoneIsReopenedWithBackoff()
    {
        QList<qint64> attempts;
        FakeCapture *fake = nullptr;
        EngineWorker w;
        w.setNullAudio(true);
        w.setSkipModels(true);
        w.setRetryDelays({40, 80, 160});
        w.setCaptureFactory([&] {
            auto f = std::make_unique<FakeCapture>(2, &attempts); // fails twice, then opens
            fake = f.get();
            return std::unique_ptr<AudioCapture>(std::move(f));
        });
        QSignalSpy notice(&w, &EngineWorker::notice);
        w.init(QStringLiteral("/nonexistent"));
        w.setWakeActive(true);
        QCOMPARE(attempts.size(), 1); // failed at once
        QCOMPARE(notice.count(), 1);
        QTRY_VERIFY_WITH_TIMEOUT(fake && fake->isOpen(), 2000);
        QCOMPARE(attempts.size(), 3);
        QVERIFY2(attempts[1] - attempts[0] >= 35, "first retry came too early");
        QVERIFY2(attempts[2] - attempts[1] >= 75, "the delay did not grow");

        // PipeWire goes away while the wake detector listens.
        attempts.clear();
        const int noticesBefore = int(notice.count());
        fake->lose();
        QCOMPARE(fake->closes, 1);
        QCOMPARE(int(notice.count()), noticesBefore + 1); // the loss was reported
        QTRY_VERIFY_WITH_TIMEOUT(fake->isOpen(), 2000);
        QVERIFY(attempts.size() >= 1);

        // No longer wanted: released at once.
        w.setWakeActive(false);
        QVERIFY(!fake->isOpen());
    }

private:
    static void collect2(QtMsgType t, const QMessageLogContext &c, const QString &m) { collect(t, c, m); }
};

QTEST_MAIN(TstEngineFix)
#include "tst_enginefix.moc"
