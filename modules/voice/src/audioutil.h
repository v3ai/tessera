// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAudioFormat>
#include <QByteArray>
#include <QMutex>
#include <QtGlobal>
#include <vector>

// Small, dependency-free audio helpers of the voice engine (unit tested with synthetic audio).

// Fixed-size ring of mono float samples with absolute sample indices: the capture pushes, the
// engine reads "everything since sample N" (the audio after the wake phrase was heard goes to the
// recogniser without a gap). Thread safe.
class AudioRing
{
public:
    explicit AudioRing(int capacity);
    void push(const float *samples, int n);
    // Total number of samples ever pushed (the absolute index of the next one).
    qint64 end() const;
    // Absolute index of the oldest sample still held.
    qint64 oldest() const;
    // Copies up to `max` samples starting at absolute index `from` (clamped to the oldest held);
    // returns how many and sets *actualFrom.
    int readFrom(qint64 from, float *out, int max, qint64 *actualFrom = nullptr) const;
    void clear();

private:
    mutable QMutex m_mutex;
    std::vector<float> m_buf;
    qint64 m_end = 0;
};

// Streaming sample-rate converter (windowed-sinc, mono float). Keeps state between calls so
// block boundaries are seamless. Pass-through when the rates are equal.
class Resampler
{
public:
    Resampler(int inRate, int outRate);
    // Appends the converted samples to `out`.
    void process(const float *in, int n, std::vector<float> &out);
    void reset();
    int inRate() const { return m_in; }
    int outRate() const { return m_out; }

private:
    int m_in, m_out;
    double m_step;             // input samples per output sample
    double m_pos = 0;          // position of the next output sample in m_hist coordinates
    int m_halfWidth = 8;       // kernel zero crossings each side
    std::vector<float> m_hist; // input history (last samples) + not yet consumed
};

// Raw device bytes (any common sample format, interleaved channels) to mono float [-1, 1].
void convertToMonoFloat(const char *data, int bytes, QAudioFormat::SampleFormat fmt, int channels,
                        std::vector<float> &out);
// Mono float to the sample format / channel count of an output device (appends bytes).
void convertFromMonoFloat(const float *in, int n, QAudioFormat::SampleFormat fmt, int channels,
                          QByteArray &out);

// Root mean square of a block.
float rms(const float *s, int n);

// Microphone level for the UI: dBFS mapped to 0..1 (-55 dB -> 0, -12 dB -> 1) with a fast attack
// and slow release, so the glow breathes instead of flickering.
class LevelMeter
{
public:
    // Feed one block's RMS and its duration; returns the smoothed 0..1 level.
    qreal update(float blockRms, double seconds);
    void reset() { m_level = 0; }
    qreal level() const { return m_level; }
    static qreal map(float blockRms);

private:
    qreal m_level = 0;
};
