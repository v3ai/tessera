// SPDX-License-Identifier: GPL-3.0-or-later
#include "audioutil.h"

#include <QMutexLocker>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <sys/mman.h>
#include <unistd.h>

namespace {
constexpr double kPi = 3.14159265358979323846;
}

AudioRing::AudioRing(int capacity)
    : m_buf(size_t(std::max(1, capacity)), 0.f)
{
    // What was just said must not end up in a core dump or crash report: exclude the pages.
    const uintptr_t page = uintptr_t(sysconf(_SC_PAGESIZE));
    const uintptr_t begin = (uintptr_t(m_buf.data()) + page - 1) & ~(page - 1);
    const uintptr_t end = (uintptr_t(m_buf.data()) + m_buf.size() * sizeof(float)) & ~(page - 1);
    if (end > begin)
        madvise(reinterpret_cast<void *>(begin), end - begin, MADV_DONTDUMP);
}

void AudioRing::push(const float *samples, int n)
{
    QMutexLocker lock(&m_mutex);
    const qint64 cap = qint64(m_buf.size());
    if (n >= cap) { // only the newest `cap` samples fit
        samples += n - cap;
        m_end += n - cap;
        n = int(cap);
    }
    for (int i = 0; i < n; ++i)
        m_buf[size_t((m_end + i) % cap)] = samples[i];
    m_end += n;
}

qint64 AudioRing::end() const
{
    QMutexLocker lock(&m_mutex);
    return m_end;
}

qint64 AudioRing::oldest() const
{
    QMutexLocker lock(&m_mutex);
    return std::max<qint64>(0, m_end - qint64(m_buf.size()));
}

int AudioRing::readFrom(qint64 from, float *out, int max, qint64 *actualFrom) const
{
    QMutexLocker lock(&m_mutex);
    const qint64 cap = qint64(m_buf.size());
    const qint64 oldest = std::max<qint64>(0, m_end - cap);
    from = std::max(from, oldest);
    if (actualFrom)
        *actualFrom = from;
    const qint64 avail = std::max<qint64>(0, m_end - from);
    const int n = int(std::min<qint64>(avail, max));
    for (int i = 0; i < n; ++i)
        out[i] = m_buf[size_t((from + i) % cap)];
    return n;
}

void AudioRing::clear()
{
    QMutexLocker lock(&m_mutex);
    m_end = 0;
    std::fill(m_buf.begin(), m_buf.end(), 0.f);
}

Resampler::Resampler(int inRate, int outRate)
    : m_in(std::max(1, inRate))
    , m_out(std::max(1, outRate))
    , m_step(double(m_in) / double(m_out))
{
    reset();
}

void Resampler::reset()
{
    m_hist.assign(size_t(m_halfWidth) * 2, 0.f); // zeros before the stream starts
    m_pos = double(m_halfWidth) * 2;
}

void Resampler::process(const float *in, int n, std::vector<float> &out)
{
    if (m_in == m_out) {
        out.insert(out.end(), in, in + n);
        return;
    }
    m_hist.insert(m_hist.end(), in, in + n);
    // Low-pass at the lower of the two Nyquist rates.
    const double cutoff = std::min(1.0, 1.0 / m_step); // relative to the input Nyquist
    const double support = m_halfWidth / cutoff;       // kernel half width in input samples
    const int sup = int(std::ceil(support));
    const int size = int(m_hist.size());
    while (m_pos + sup + 1 < size) {
        const int centre = int(std::floor(m_pos));
        const int lo = std::max(centre - sup + 1, 0);
        const int hi = std::min(centre + sup, size - 1);
        double acc = 0, norm = 0;
        for (int i = lo; i <= hi; ++i) {
            const double x = (double(i) - m_pos) * cutoff;
            const double sinc = std::abs(x) < 1e-9 ? 1.0 : std::sin(kPi * x) / (kPi * x);
            const double w = 0.5 + 0.5 * std::cos(kPi * x / m_halfWidth); // Hann
            const double k = sinc * w;
            acc += k * double(m_hist[size_t(i)]);
            norm += k;
        }
        out.push_back(norm != 0 ? float(acc / norm) : 0.f); // unity gain at DC
        m_pos += m_step;
    }
    // Drop history we will never need again.
    const int keepFrom = int(std::floor(m_pos)) - sup - 1;
    if (keepFrom > 0) {
        m_hist.erase(m_hist.begin(), m_hist.begin() + keepFrom);
        m_pos -= keepFrom;
    }
}

void convertToMonoFloat(const char *data, int bytes, QAudioFormat::SampleFormat fmt, int channels,
                        std::vector<float> &out)
{
    channels = std::max(1, channels);
    int width = 0;
    switch (fmt) {
    case QAudioFormat::UInt8: width = 1; break;
    case QAudioFormat::Int16: width = 2; break;
    case QAudioFormat::Int32:
    case QAudioFormat::Float: width = 4; break;
    default: return;
    }
    const int frames = bytes / (width * channels);
    out.reserve(out.size() + size_t(frames));
    for (int f = 0; f < frames; ++f) {
        float sum = 0;
        for (int c = 0; c < channels; ++c) {
            const char *p = data + (size_t(f) * size_t(channels) + size_t(c)) * size_t(width);
            float v = 0;
            switch (fmt) {
            case QAudioFormat::UInt8: v = (float(quint8(*p)) - 128.f) / 128.f; break;
            case QAudioFormat::Int16: {
                qint16 s;
                std::memcpy(&s, p, 2);
                v = float(s) / 32768.f;
                break;
            }
            case QAudioFormat::Int32: {
                qint32 s;
                std::memcpy(&s, p, 4);
                v = float(double(s) / 2147483648.0);
                break;
            }
            case QAudioFormat::Float: std::memcpy(&v, p, 4); break;
            default: break;
            }
            sum += v;
        }
        out.push_back(sum / float(channels));
    }
}

void convertFromMonoFloat(const float *in, int n, QAudioFormat::SampleFormat fmt, int channels, QByteArray &out)
{
    channels = std::max(1, channels);
    for (int i = 0; i < n; ++i) {
        const float v = std::clamp(in[i], -1.f, 1.f);
        for (int c = 0; c < channels; ++c) {
            switch (fmt) {
            case QAudioFormat::UInt8: {
                const quint8 s = quint8(std::lround(v * 127.f + 128.f));
                out.append(char(s));
                break;
            }
            case QAudioFormat::Int16: {
                const qint16 s = qint16(std::lround(v * 32767.f));
                out.append(reinterpret_cast<const char *>(&s), 2);
                break;
            }
            case QAudioFormat::Int32: {
                const qint32 s = qint32(std::llround(double(v) * 2147483647.0));
                out.append(reinterpret_cast<const char *>(&s), 4);
                break;
            }
            case QAudioFormat::Float: out.append(reinterpret_cast<const char *>(&v), 4); break;
            default: break;
            }
        }
    }
}

float rms(const float *s, int n)
{
    if (n <= 0)
        return 0.f;
    double acc = 0;
    for (int i = 0; i < n; ++i)
        acc += double(s[i]) * double(s[i]);
    return float(std::sqrt(acc / n));
}

qreal LevelMeter::map(float blockRms)
{
    const double db = 20.0 * std::log10(std::max(1e-7, double(blockRms)));
    return std::clamp((db + 55.0) / (55.0 - 12.0), 0.0, 1.0);
}

qreal LevelMeter::update(float blockRms, double seconds)
{
    const qreal target = map(blockRms);
    // Time constants: 40 ms attack, 250 ms release.
    const double tau = target > m_level ? 0.04 : 0.25;
    const double a = 1.0 - std::exp(-seconds / tau);
    m_level += (target - m_level) * a;
    if (m_level < 0.005)
        m_level = 0;
    return m_level;
}
