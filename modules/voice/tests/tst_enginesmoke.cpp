// Real-engine smoke test: runs only when TESSERA_VOICE_MODELS points at the downloaded speech
// models (and the sherpa-onnx / espeak-ng libraries are found, see README.md "Engine"); skips
// otherwise, so the suite needs no network and no models. The voice itself makes the test audio:
// "Hey Vera, open the camera." is synthesised, the wake detector must fire on it and the
// recogniser must transcribe what follows.
#include <QElapsedTimer>
#include <QSignalSpy>
#include <QThread>
#include <QTimer>
#include <QtTest>
#include <vector>

#include "audioutil.h"
#include "engineworker.h"

namespace {

QStringList g_voiceLog; // every tessera.voice message of the run (all levels on)

void collectVoiceLog(QtMsgType, const QMessageLogContext &ctx, const QString &msg)
{
    if (ctx.category && QByteArray(ctx.category).startsWith("tessera.voice"))
        g_voiceLog << msg;
}

QVector<float> to16k(const QVector<float> &in, int rate)
{
    Resampler r(rate, 16000);
    std::vector<float> out;
    r.process(in.constData(), int(in.size()), out);
    return QVector<float>(out.begin(), out.end());
}

// How many of the expected words appear in the text (the synthetic voice is not perfectly
// intelligible; a real speaker is tested by hand).
int overlap(const QString &text, const QStringList &words)
{
    const QStringList heard = text.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    int n = 0;
    for (const QString &w : words)
        n += heard.contains(w) ? 1 : 0;
    return n;
}

QVector<float> silence(double seconds)
{
    return QVector<float>(int(seconds * 16000), 0.f);
}

} // namespace

class TstEngineSmoke : public QObject
{
    Q_OBJECT
public:
    ~TstEngineSmoke() override
    {
        if (m_thread) {
            QMetaObject::invokeMethod(m_worker, &EngineWorker::shutdown, Qt::BlockingQueuedConnection);
            m_thread->quit();
            m_thread->wait(5000);
            delete m_worker;
        }
    }

private slots:
    void initTestCase()
    {
        const QString root = qEnvironmentVariable("TESSERA_VOICE_MODELS");
        if (root.isEmpty())
            QSKIP("TESSERA_VOICE_MODELS is not set: no speech models to test with");
        const EngineWorker::Probe p = EngineWorker::probe(root);
        if (!p.problem.isEmpty())
            QSKIP(qPrintable("speech engine not usable: " + p.problem));
        QVERIFY2(p.kws, "wake phrase model missing");
        QVERIFY2(p.tts, "voice model missing");
        QVERIFY2(p.phonemizer, "libespeak-ng missing (set TESSERA_ESPEAK_LIB)");

        QLoggingCategory::setFilterRules(QStringLiteral("tessera.voice*=true"));
        qInstallMessageHandler(collectVoiceLog);
        qputenv("TESSERA_VOICE_TTS_NOISE", "0"); // a deterministic voice makes a deterministic test
        qputenv("TESSERA_VOICE_TTS_NOISEW", "0");
        m_worker = new EngineWorker;
        m_worker->setNullAudio(true);
        m_thread = new QThread;
        m_worker->moveToThread(m_thread);
        m_thread->start();
        QMetaObject::invokeMethod(m_worker, [w = m_worker, root] { w->init(root); }, Qt::BlockingQueuedConnection);
    }

    // The voice makes the test audio.
    void voice_speaksAndReportsLatency()
    {
        QSignalSpy audio(m_worker, &EngineWorker::speechSynthesized);
        QSignalSpy done(m_worker, &EngineWorker::speakingFinished);
        QSignalSpy failed(m_worker, &EngineWorker::failed);
        QElapsedTimer t;
        t.start();
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->speak(QStringLiteral("Hey Vera, open the camera.")); },
                                  Qt::QueuedConnection);
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, 60000);
        QVERIFY2(failed.isEmpty(), qPrintable(failed.value(0).value(0).toString()));
        QCOMPARE(audio.count(), 1);
        const QVector<float> s = audio.first().at(0).value<QVector<float>>();
        const int rate = audio.first().at(1).toInt();
        qInfo("bench: first speak (model load + espeak init + synthesis) %lld ms for %.2f s of audio", t.elapsed(),
              double(s.size()) / rate);
        QVERIFY(rate >= 16000);
        QVERIFY2(s.size() > rate, "less than a second of speech");
        QVERIFY(s.size() < rate * 8);
        m_phrase = to16k(s, rate);
        dump(QStringLiteral("phrase"), m_phrase);

        // A second, warm call: the latency the assistant sees.
        audio.clear();
        done.clear();
        t.restart();
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->speak(QStringLiteral("Open the camera.")); },
                                  Qt::QueuedConnection);
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, 30000);
        const QVector<float> s2 = audio.first().at(0).value<QVector<float>>();
        qInfo("bench: warm speak %lld ms for %.2f s of audio", t.elapsed(), double(s2.size()) / rate);
        m_other = to16k(s2, rate);
        dump(QStringLiteral("other"), m_other);
    }

    void voice_stopSpeakingEndsIt()
    {
        QSignalSpy done(m_worker, &EngineWorker::speakingFinished);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] {
            w->speak(QStringLiteral("This is a rather long sentence. And here is another one. And a third."));
            w->stopSpeaking();
        }, Qt::QueuedConnection);
        QTRY_VERIFY_WITH_TIMEOUT(done.count() >= 1, 5000);
        QTest::qWait(300);
        QCOMPARE(done.count(), 1); // the cancelled job reports nothing more
    }

    // "hey vera" fires the wake detector; the rest of the sentence is transcribed. The test audio
    // is synthetic (a different rendering every time), so up to four renderings are tried and the
    // hit rate is reported; a rendering the detector hears must be transcribed.
    void wakeThenListen()
    {
        if (m_phrase.isEmpty())
            QSKIP("no synthesised phrase");
        // Load the recogniser first (the test feeds audio 10x faster than a microphone would, so
        // a model load in the middle would overrun the ring of recent audio).
        QSignalSpy loaded(m_worker, &EngineWorker::finalReady);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->startListening(false); w->cancel(); },
                                  Qt::QueuedConnection);
        QTest::qWait(3000);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->injectAudio(QVector<float>()); }, Qt::BlockingQueuedConnection);
        int hits = 0, tries = 0, transcribed = 0, ok = 0;
        QString lastText;
        const int maxTries = qEnvironmentVariableIntValue("TESSERA_TEST_TRIES") > 0 ? qEnvironmentVariableIntValue("TESSERA_TEST_TRIES") : 8;
        for (; tries < maxTries && (ok == 0 || maxTries > 8); ++tries) {
            const QVector<float> phrase = tries == 0 ? m_phrase : synthesize(QStringLiteral("Hey Vera, open the camera."));
            dump(QStringLiteral("try-%1").arg(tries), phrase);
            QSignalSpy wake(m_worker, &EngineWorker::wakeDetected);
            QSignalSpy fin(m_worker, &EngineWorker::finalReady);
            QSignalSpy failed(m_worker, &EngineWorker::failed);
            QMetaObject::Connection c = connect(m_worker, &EngineWorker::wakeDetected, this, [this] {
                QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->startListening(true); }, Qt::QueuedConnection);
            });
            QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(true); }, Qt::QueuedConnection);
            const QVector<float> stream = silence(1.0) + phrase + silence(1.0);
            // Paced like a microphone, 10x faster: 200 ms of audio every 20 ms.
            const int piece = 3200;
            for (int i = 0; i < stream.size(); i += piece) {
                const QVector<float> chunk = stream.mid(i, piece);
                QMetaObject::invokeMethod(m_worker, [w = m_worker, chunk] { w->injectAudio(chunk); }, Qt::QueuedConnection);
                QTest::qWait(20);
            }
            for (int w = 0; w < 400 && wake.isEmpty(); ++w) // the host may be busy: give the worker time
                QTest::qWait(20);
            if (wake.count() == 1) {
                ++hits;
                transcribed = 0;
                // The microphone keeps delivering (silence) while the listen loads and runs.
                for (int i = 0; i < 150 && fin.isEmpty(); ++i) {
                    QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->injectAudio(silence(0.2)); },
                                              Qt::QueuedConnection);
                    QTest::qWait(20);
                }
                QTRY_COMPARE_WITH_TIMEOUT(fin.count(), 1, 20000);
                QVERIFY2(failed.isEmpty(), qPrintable(failed.value(0).value(0).toString()));
                lastText = fin.first().first().toString();
                transcribed = overlap(lastText, {QStringLiteral("open"), QStringLiteral("opened"), QStringLiteral("the"),
                                                 QStringLiteral("camera")});
                ok += transcribed >= 1 ? 1 : 0;
            }
            disconnect(c);
            QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(false); }, Qt::QueuedConnection);
            QTest::qWait(50);
        }
        qInfo("bench: wake phrase heard in %d of %d synthetic renderings, last transcription \"%s\"", hits, tries,
              qPrintable(lastText));
        QVERIFY2(hits >= 1, "the wake detector never heard the synthesised \"Hey Vera\"");
        QVERIFY2(ok >= 1, qPrintable("transcription: " + lastText));
    }

    // Speech that is not the wake phrase must not fire it.
    void wakeIgnoresOtherSpeechAndSilence()
    {
        if (m_other.isEmpty())
            QSKIP("no synthesised phrase");
        QSignalSpy wake(m_worker, &EngineWorker::wakeDetected);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(true); }, Qt::QueuedConnection);
        const QVector<float> confusable = synthesize(QStringLiteral("Hey there. Where are you? Very good, here we are. Hello, it is a beer."));
        QVERIFY(!confusable.isEmpty());
        const QVector<float> stream = silence(2.0) + m_other + silence(1.0) + confusable + silence(2.0);
        QMetaObject::invokeMethod(m_worker, [w = m_worker, stream] { w->injectAudio(stream); }, Qt::QueuedConnection);
        QTest::qWait(3000);
        QCOMPARE(wake.count(), 0);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(false); }, Qt::QueuedConnection);
    }

    // CPU of the always-on wake detector: a minute of speech-like audio (the synthetic voice, with
    // pauses) through the spotter, measured with the worker thread's CPU clock.
    void bench_wakeDetectorCpu()
    {
        if (m_other.isEmpty())
            QSKIP("no synthesised phrase");
        QVector<float> minute;
        while (minute.size() < 16000 * 61)
            minute += m_other + silence(1.5);
        QSignalSpy wake(m_worker, &EngineWorker::wakeDetected);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(true); }, Qt::QueuedConnection);
        QMetaObject::invokeMethod(m_worker, [w = m_worker, minute] { w->injectAudio(minute); }, Qt::QueuedConnection);
        QTRY_VERIFY_WITH_TIMEOUT(m_worker->wakeCpuLoad() > 0, 60000);
        const double load = m_worker->wakeCpuLoad();
        qInfo("bench: wake detector %.2f %% of one core (%.4f CPU s per audio s) on this host", 100.0 * load, load);
        QVERIFY2(load < 0.25, "the wake detector is far too expensive");
        QCOMPARE(wake.count(), 0);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->setWakeActive(false); }, Qt::QueuedConnection);
    }

    // Nothing said: the listen ends with an empty final result after about 5 s of audio.
    void listenWithNoSpeechGivesEmptyFinal()
    {
        QSignalSpy fin(m_worker, &EngineWorker::finalReady);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->startListening(false); }, Qt::QueuedConnection);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->injectAudio(silence(6.0)); }, Qt::QueuedConnection);
        QTRY_COMPARE_WITH_TIMEOUT(fin.count(), 1, 20000);
        QCOMPARE(fin.first().first().toString(), QString());
    }

    // A sentence followed by silence ends by itself (~0.8 s), a listen can be stopped early.
    void listenEndsAfterSilenceAndStopListeningFlushes()
    {
        if (m_other.isEmpty())
            QSKIP("no synthesised phrase");
        QSignalSpy fin(m_worker, &EngineWorker::finalReady);
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->startListening(false); }, Qt::QueuedConnection);
        QMetaObject::invokeMethod(m_worker, [w = m_worker, s = silence(0.3) + m_other + silence(2.0)] { w->injectAudio(s); },
                                  Qt::QueuedConnection);
        QTRY_COMPARE_WITH_TIMEOUT(fin.count(), 1, 20000);
        // Ended by itself: some text was heard (how right it is depends on the synthetic voice).
        QVERIFY2(!fin.first().first().toString().isEmpty(), "nothing was transcribed");

        fin.clear();
        QMetaObject::invokeMethod(m_worker, [w = m_worker] { w->startListening(false); }, Qt::QueuedConnection);
        QMetaObject::invokeMethod(m_worker, [w = m_worker, s = silence(0.3) + m_other.mid(0, m_other.size() - 4000)] {
            w->injectAudio(s);
            w->stopListening();
        }, Qt::QueuedConnection);
        QTRY_COMPARE_WITH_TIMEOUT(fin.count(), 1, 20000);
        QVERIFY(fin.count() == 1); // stopListening() ends the listen with a final result right away
    }

    // The speech library must be gone when the engine goes: destroying the worker while the voice
    // is generating must neither crash nor leave a thread behind.
    void shutdownWhileSpeakingIsSafe()
    {
        const QString root = qEnvironmentVariable("TESSERA_VOICE_MODELS");
        auto *thread = new QThread;
        auto *w = new EngineWorker;
        w->setNullAudio(true);
        w->moveToThread(thread);
        thread->start();
        QMetaObject::invokeMethod(w, [w, root] { w->init(root); }, Qt::BlockingQueuedConnection);
        QSignalSpy chunk(w, &EngineWorker::speakingFinished);
        QMetaObject::invokeMethod(w, [w] {
            w->speak(QStringLiteral("This is a long text. It has several sentences. The engine goes away while it speaks. "
                                    "And there is one more sentence for good measure."), 1);
        }, Qt::QueuedConnection);
        QTest::qWait(900); // inside the voice (model load, then generation)
        QMetaObject::invokeMethod(w, &EngineWorker::shutdown, Qt::BlockingQueuedConnection);
        QObject::connect(thread, &QThread::finished, w, &QObject::deleteLater);
        thread->quit();
        QVERIFY(thread->wait(20000));
        delete thread; // the worker (and with it the voice) was deleted by the finished thread's event
        QCOMPARE(chunk.count(), 0);
    }

    // Nothing that was heard or said is in the log, even with every level switched on.
    void logHasNoTranscripts()
    {
        QVERIFY2(!g_voiceLog.isEmpty(), "the test did not see the engine's log at all");
        for (const QString &m : std::as_const(g_voiceLog)) {
            for (const char *word : {"camera", "opened", "chimera", "vera", "half past", "flashlight"})
                QVERIFY2(!m.contains(QLatin1String(word), Qt::CaseInsensitive), qPrintable(m));
        }
    }

private:
    QVector<float> synthesize(const QString &text)
    {
        QSignalSpy audio(m_worker, &EngineWorker::speechSynthesized);
        QMetaObject::invokeMethod(m_worker, [w = m_worker, text] { w->speak(text); }, Qt::QueuedConnection);
        if (!audio.wait(30000))
            return {};
        return to16k(audio.first().at(0).value<QVector<float>>(), audio.first().at(1).toInt());
    }

    // TESSERA_TEST_DUMP=<dir>: keep the synthesised audio as raw 16 kHz float files for inspection.
    static void dump(const QString &name, const QVector<float> &s)
    {
        const QString dir = qEnvironmentVariable("TESSERA_TEST_DUMP");
        if (dir.isEmpty())
            return;
        QFile f(dir + QLatin1Char('/') + name + QLatin1String(".f32"));
        if (f.open(QIODevice::WriteOnly))
            f.write(reinterpret_cast<const char *>(s.constData()), qint64(s.size()) * 4);
    }

    EngineWorker *m_worker = nullptr;
    QThread *m_thread = nullptr;
    QVector<float> m_phrase, m_other;
};

QTEST_MAIN(TstEngineSmoke)
#include "tst_enginesmoke.moc"
