// Unit tests of the voice engine's audio, resampling and endpointing code with synthetic audio
// (no microphone, no speech models needed).
#include <QtMath>
#include <QtTest>
#include <cmath>
#include <vector>

#include "audioutil.h"
#include "enginephonemizer.h"
#include "engineendpoint.h"

namespace {

std::vector<float> sine(double freq, int rate, double seconds, float amp = 0.5f)
{
    std::vector<float> v(size_t(rate * seconds));
    for (size_t i = 0; i < v.size(); ++i)
        v[i] = amp * float(std::sin(2.0 * M_PI * freq * double(i) / rate));
    return v;
}

// Amplitude of `freq` in a block (single-bin DFT).
double amplitudeAt(const std::vector<float> &v, double freq, int rate, size_t from, size_t count)
{
    double re = 0, im = 0;
    for (size_t i = from; i < from + count && i < v.size(); ++i) {
        const double ph = 2.0 * M_PI * freq * double(i) / rate;
        re += double(v[i]) * std::cos(ph);
        im += double(v[i]) * std::sin(ph);
    }
    return 2.0 * std::hypot(re, im) / double(count);
}

} // namespace

class TstEngineAudio : public QObject
{
    Q_OBJECT
private slots:
    void ring_keepsNewestAndIndexesAbsolutely()
    {
        AudioRing ring(100);
        std::vector<float> a(60), b(70);
        for (size_t i = 0; i < a.size(); ++i)
            a[i] = float(i);
        for (size_t i = 0; i < b.size(); ++i)
            b[i] = float(60 + i);
        ring.push(a.data(), int(a.size()));
        QCOMPARE(ring.end(), qint64(60));
        QCOMPARE(ring.oldest(), qint64(0));
        ring.push(b.data(), int(b.size())); // 130 pushed, 100 held: 30..129
        QCOMPARE(ring.end(), qint64(130));
        QCOMPARE(ring.oldest(), qint64(30));

        std::vector<float> out(200);
        qint64 from = -1;
        int n = ring.readFrom(0, out.data(), 200, &from); // clamped to the oldest
        QCOMPARE(from, qint64(30));
        QCOMPARE(n, 100);
        QCOMPARE(out[0], 30.f);
        QCOMPARE(out[99], 129.f);

        n = ring.readFrom(120, out.data(), 5);
        QCOMPARE(n, 5);
        QCOMPARE(out[0], 120.f);
        QCOMPARE(out[4], 124.f);
        QCOMPARE(ring.readFrom(130, out.data(), 5), 0);
    }

    void ring_pushLargerThanCapacity()
    {
        AudioRing ring(10);
        std::vector<float> a(25);
        for (size_t i = 0; i < a.size(); ++i)
            a[i] = float(i);
        ring.push(a.data(), 25);
        QCOMPARE(ring.end(), qint64(25));
        std::vector<float> out(10);
        QCOMPARE(ring.readFrom(0, out.data(), 10), 10);
        QCOMPARE(out[0], 15.f);
        QCOMPARE(out[9], 24.f);
    }

    void ring_clearWipesWhatWasHeard()
    {
        AudioRing ring(100);
        std::vector<float> a(80, 0.5f);
        ring.push(a.data(), 80);
        ring.clear();
        QCOMPARE(ring.end(), qint64(0));
        std::vector<float> out(100, 1.f);
        QCOMPARE(ring.readFrom(0, out.data(), 100), 0);
        ring.push(a.data(), 10);
        QCOMPARE(ring.readFrom(0, out.data(), 100), 10);
        QCOMPARE(ring.oldest(), qint64(0));
    }

    void resampler_passThroughWhenRatesMatch()
    {
        Resampler r(16000, 16000);
        const std::vector<float> in = sine(440, 16000, 0.1);
        std::vector<float> out;
        r.process(in.data(), int(in.size()), out);
        QCOMPARE(out.size(), in.size());
        QCOMPARE(out[100], in[100]);
    }

    void resampler_48kTo16kKeepsTheToneAndDropsAliases()
    {
        const int inRate = 48000;
        Resampler r(inRate, 16000);
        // 1 kHz passes; 12 kHz (above the 8 kHz Nyquist of the output) must vanish.
        std::vector<float> in = sine(1000, inRate, 1.0, 0.4f);
        const std::vector<float> hi = sine(12000, inRate, 1.0, 0.4f);
        for (size_t i = 0; i < in.size(); ++i)
            in[i] += hi[i];
        std::vector<float> out;
        // In odd-sized blocks: the block boundaries must be seamless.
        for (size_t i = 0; i < in.size(); i += 777)
            r.process(in.data() + i, int(std::min<size_t>(777, in.size() - i)), out);
        QVERIFY(qAbs(int(out.size()) - 16000) < 40);
        const double tone = amplitudeAt(out, 1000, 16000, 2000, 8000);
        QVERIFY2(qAbs(tone - 0.4) < 0.02, qPrintable(QString::number(tone)));
        // The 12 kHz tone folds to 4 kHz if not filtered.
        const double alias = amplitudeAt(out, 4000, 16000, 2000, 8000);
        QVERIFY2(alias < 0.02, qPrintable(QString::number(alias)));
    }

    void resampler_44100To16kLength()
    {
        Resampler r(44100, 16000);
        const std::vector<float> in = sine(500, 44100, 2.0);
        std::vector<float> out;
        r.process(in.data(), int(in.size()), out);
        QVERIFY2(qAbs(int(out.size()) - 32000) < 40, qPrintable(QString::number(out.size())));
    }

    void resampler_upsampleForPlayback()
    {
        // TTS output (22.05 kHz) to a 48 kHz device.
        Resampler r(22050, 48000);
        const std::vector<float> in = sine(1000, 22050, 1.0, 0.5f);
        std::vector<float> out;
        r.process(in.data(), int(in.size()), out);
        QVERIFY(qAbs(int(out.size()) - 48000) < 60);
        QVERIFY(qAbs(amplitudeAt(out, 1000, 48000, 4000, 20000) - 0.5) < 0.02);
    }

    void convert_formatsAndChannels()
    {
        // Int16 stereo: L = 16384, R = -16384 -> mono 0; L = R = 16384 -> 0.5.
        const qint16 pcm[] = {16384, -16384, 16384, 16384};
        std::vector<float> out;
        convertToMonoFloat(reinterpret_cast<const char *>(pcm), sizeof pcm, QAudioFormat::Int16, 2, out);
        QCOMPARE(out.size(), size_t(2));
        QVERIFY(qAbs(out[0]) < 1e-6f);
        QVERIFY(qAbs(out[1] - 0.5f) < 1e-4f);

        const float fl[] = {0.25f, -0.5f};
        out.clear();
        convertToMonoFloat(reinterpret_cast<const char *>(fl), sizeof fl, QAudioFormat::Float, 1, out);
        QCOMPARE(out.size(), size_t(2));
        QCOMPARE(out[1], -0.5f);

        const quint8 u8[] = {128, 255};
        out.clear();
        convertToMonoFloat(reinterpret_cast<const char *>(u8), sizeof u8, QAudioFormat::UInt8, 1, out);
        QVERIFY(qAbs(out[0]) < 1e-6f);
        QVERIFY(out[1] > 0.99f);

        // And back: mono float to Int16 stereo duplicates the channel and clips.
        QByteArray bytes;
        const float in[] = {0.5f, 2.0f};
        convertFromMonoFloat(in, 2, QAudioFormat::Int16, 2, bytes);
        QCOMPARE(bytes.size(), 8);
        const qint16 *p = reinterpret_cast<const qint16 *>(bytes.constData());
        QVERIFY(qAbs(p[0] - 16384) <= 1);
        QCOMPARE(p[0], p[1]);
        QCOMPARE(p[2], qint16(32767));
    }

    void level_mapsDecibelsAndSmooths()
    {
        QCOMPARE(LevelMeter::map(0.f), 0.0);
        QVERIFY(LevelMeter::map(0.0005f) < 0.05);            // -66 dB: silence
        QVERIFY(LevelMeter::map(0.0178f) > 0.45);            // -35 dB
        QVERIFY(LevelMeter::map(0.0178f) < 0.55);
        QCOMPARE(LevelMeter::map(0.5f), 1.0);                // loud
        LevelMeter m;
        qreal l = 0;
        for (int i = 0; i < 10; ++i)
            l = m.update(0.2f, 0.04); // 0.4 s of loud
        QVERIFY(l > 0.9);
        const qreal after = m.update(0.f, 0.04); // one quiet block: only a little release
        QVERIFY(after > 0.7 * l);
        for (int i = 0; i < 100; ++i)
            l = m.update(0.f, 0.04);
        QCOMPARE(l, 0.0);
    }

    // ---- end of utterance ------------------------------------------------------------------

    void endpoint_noSpeechGivesEmptyAfter5s()
    {
        Endpointer e;
        Endpointer::Result r = Endpointer::Continue;
        double t = 0;
        while (r == Endpointer::Continue && t < 10) {
            r = e.feed(0.04, false, false, false);
            t += 0.04;
        }
        QCOMPARE(r, Endpointer::NoSpeech);
        QVERIFY(qAbs(t - 5.0) < 0.1);
    }

    void endpoint_endsAfterTrailingSilence()
    {
        Endpointer e;
        double t = 0;
        // 1.2 s of speech with changing text.
        for (; t < 1.2; t += 0.04)
            QCOMPARE(e.feed(0.04, true, int(t * 25) % 5 == 0, true), Endpointer::Continue);
        QVERIFY(e.speechStarted());
        // Then silence: ends after ~0.8 s (not before 0.7, not after 0.9).
        double silence = 0;
        Endpointer::Result r = Endpointer::Continue;
        while (r == Endpointer::Continue && silence < 3) {
            r = e.feed(0.04, false, false, true);
            silence += 0.04;
        }
        QCOMPARE(r, Endpointer::EndOfUtterance);
        QVERIFY2(silence >= 0.76 && silence <= 0.9, qPrintable(QString::number(silence)));
    }

    void endpoint_textChangeKeepsTheUtteranceOpen()
    {
        // The recogniser lags: energy stops but a word still arrives 0.5 s later.
        Endpointer e;
        for (int i = 0; i < 25; ++i)
            e.feed(0.04, true, true, true);
        for (int i = 0; i < 12; ++i) // 0.48 s quiet
            QCOMPARE(e.feed(0.04, false, false, true), Endpointer::Continue);
        QCOMPARE(e.feed(0.04, false, true, true), Endpointer::Continue); // late word resets
        for (int i = 0; i < 18; ++i)
            QCOMPARE(e.feed(0.04, false, false, true), Endpointer::Continue);
    }

    void endpoint_maxLengthAfter8s()
    {
        Endpointer e;
        Endpointer::Result r = Endpointer::Continue;
        double t = 0;
        int i = 0;
        while (r == Endpointer::Continue && t < 12) {
            r = e.feed(0.04, true, (i++ % 10) == 0, true); // endless chatter
            t += 0.04;
        }
        QCOMPARE(r, Endpointer::MaxLength);
        QVERIFY(qAbs(t - 8.0) < 0.1);
    }

    void endpoint_steadyNoiseEndsWhenTextStalls()
    {
        Endpointer e;
        e.feed(0.04, true, true, true); // one word, then a fan: energy stays up, text never changes
        Endpointer::Result r = Endpointer::Continue;
        double t = 0;
        while (r == Endpointer::Continue && t < 6) {
            r = e.feed(0.04, true, false, true);
            t += 0.04;
        }
        QCOMPARE(r, Endpointer::EndOfUtterance);
        QVERIFY(qAbs(t - 2.0) < 0.1);
    }

    void endpoint_energyOnlyStartsSpeechAfterMinDuration()
    {
        Endpointer e;
        QCOMPARE(e.feed(0.04, true, false, false), Endpointer::Continue);
        QVERIFY(!e.speechStarted()); // a click
        e.feed(0.04, false, false, false);
        QVERIFY(!e.speechStarted());
        for (int i = 0; i < 4; ++i)
            e.feed(0.04, true, false, false);
        QVERIFY(e.speechStarted());
    }

    void gate_tracksTheNoiseFloorAndSeparatesSpeech()
    {
        EnergyGate g;
        // A noisy room (rms 0.01) is not speech once the floor has settled.
        bool voiced = false;
        for (int i = 0; i < 100; ++i)
            voiced = g.feed(0.01f);
        QVERIFY(!voiced);
        // Speech (0.1) is.
        QVERIFY(g.feed(0.1f));
        // A quiet room: the floor drops and soft speech (0.02) triggers.
        EnergyGate q;
        for (int i = 0; i < 100; ++i)
            q.feed(0.001f);
        QVERIFY(q.feed(0.02f));
        // Speech does not drag the floor up so far that it stops counting as speech.
        for (int i = 0; i < 50; ++i)
            QVERIFY(q.feed(0.05f));
    }

    // ---- text for the voice ------------------------------------------------------------------

    void phonemizer_splitsClausesAtPunctuation()
    {
        const auto c = enginephon::splitClauses(QStringLiteral("Hello world, it is 3.5 degrees. Is it cold?!"));
        QCOMPARE(c.size(), size_t(3));
        QCOMPARE(c[0].text, QStringLiteral("Hello world"));
        QCOMPARE(c[0].punctuation, QLatin1Char(','));
        QVERIFY(!c[0].endsSentence);
        QCOMPARE(c[1].text, QStringLiteral("it is 3.5 degrees"));
        QCOMPARE(c[1].punctuation, QLatin1Char('.'));
        QVERIFY(c[1].endsSentence);
        QCOMPARE(c[2].text, QStringLiteral("Is it cold"));
        QCOMPARE(c[2].punctuation, QLatin1Char('?'));
    }

    void phonemizer_keepsPunctuationAndSplitsSentences()
    {
        const auto clauses = enginephon::splitClauses(QStringLiteral("Hi there, friend. Bye"));
        const QStringList s = enginephon::buildSentences(clauses, [](const QString &w) { return w.toUpper(); });
        QCOMPARE(s.size(), 2);
        QCOMPARE(s[0], QStringLiteral("HI THERE, FRIEND."));
        QCOMPARE(s[1], QStringLiteral("BYE"));
    }

    void phonemizer_normalisesToNfd()
    {
        const auto clauses = enginephon::splitClauses(QStringLiteral("x"));
        const QStringList s = enginephon::buildSentences(clauses, [](const QString &) { return QStringLiteral("é"); });
        QCOMPARE(s.size(), 1);
        QCOMPARE(s[0].size(), 2); // e + combining acute
    }

    void phonemizer_emptyAndPunctuationOnlyText()
    {
        QVERIFY(enginephon::splitClauses(QString()).empty());
        const QStringList s = enginephon::buildSentences(enginephon::splitClauses(QStringLiteral("   ")),
                                                         [](const QString &w) { return w; });
        QVERIFY(s.isEmpty());
    }
};

QTEST_GUILESS_MAIN(TstEngineAudio)
#include "tst_engineaudio.moc"
