// SPDX-License-Identifier: GPL-3.0-or-later
#include "framesettle.h"

#include <algorithm>
#include <cmath>

namespace framesettle {

namespace {

constexpr int kGridX = 32;
constexpr int kGridY = 18;

double clamp01(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

// BT.601 limited range, the same matrix the photo conversion uses.
void fromYuv(double y, double u, double v, double *r, double *g, double *b)
{
    const double c = (y - 16.0) * 1.164;
    *r = clamp01((c + 1.596 * (v - 128.0)) / 255.0);
    *g = clamp01((c - 0.392 * (u - 128.0) - 0.813 * (v - 128.0)) / 255.0);
    *b = clamp01((c + 2.017 * (u - 128.0)) / 255.0);
}

} // namespace

FrameStats sample(const QVideoFrame &input)
{
    FrameStats out;
    QVideoFrame frame = input;
    if (!frame.isValid() || !frame.map(QVideoFrame::ReadOnly))
        return out;
    const int w = frame.width(), h = frame.height();
    const QVideoFrameFormat::PixelFormat pf = frame.pixelFormat();
    double sr = 0, sg = 0, sb = 0;
    int n = 0;
    const int gx = std::min(kGridX, w), gy = std::min(kGridY, h);
    bool known = true;
    for (int j = 0; j < gy && known; ++j) {
        const int y = (j * 2 + 1) * h / (gy * 2);
        for (int i = 0; i < gx; ++i) {
            const int x = (i * 2 + 1) * w / (gx * 2);
            double r = 0, g = 0, b = 0;
            switch (pf) {
            case QVideoFrameFormat::Format_BGRX8888:
            case QVideoFrameFormat::Format_BGRA8888: {
                const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0) + x * 4;
                b = p[0]; g = p[1]; r = p[2];
                break;
            }
            case QVideoFrameFormat::Format_RGBX8888:
            case QVideoFrameFormat::Format_RGBA8888: {
                const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0) + x * 4;
                r = p[0]; g = p[1]; b = p[2];
                break;
            }
            case QVideoFrameFormat::Format_XRGB8888:
            case QVideoFrameFormat::Format_ARGB8888: {
                const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0) + x * 4;
                r = p[1]; g = p[2]; b = p[3];
                break;
            }
            case QVideoFrameFormat::Format_XBGR8888:
            case QVideoFrameFormat::Format_ABGR8888: {
                const uchar *p = frame.bits(0) + y * frame.bytesPerLine(0) + x * 4;
                b = p[1]; g = p[2]; r = p[3];
                break;
            }
            case QVideoFrameFormat::Format_NV12:
            case QVideoFrameFormat::Format_NV21: {
                const double yy = frame.bits(0)[y * frame.bytesPerLine(0) + x];
                const uchar *c = frame.bits(1) + (y / 2) * frame.bytesPerLine(1) + (x / 2) * 2;
                const bool nv12 = pf == QVideoFrameFormat::Format_NV12;
                fromYuv(yy, nv12 ? c[0] : c[1], nv12 ? c[1] : c[0], &r, &g, &b);
                r *= 255; g *= 255; b *= 255;
                break;
            }
            case QVideoFrameFormat::Format_YUV420P: {
                const double yy = frame.bits(0)[y * frame.bytesPerLine(0) + x];
                const double u = frame.bits(1)[(y / 2) * frame.bytesPerLine(1) + x / 2];
                const double v = frame.bits(2)[(y / 2) * frame.bytesPerLine(2) + x / 2];
                fromYuv(yy, u, v, &r, &g, &b);
                r *= 255; g *= 255; b *= 255;
                break;
            }
            case QVideoFrameFormat::Format_YUYV:
            case QVideoFrameFormat::Format_UYVY: {
                const bool yuyv = pf == QVideoFrameFormat::Format_YUYV;
                const uchar *q = frame.bits(0) + y * frame.bytesPerLine(0) + (x / 2) * 4;
                const double yy = yuyv ? q[(x & 1) * 2] : q[1 + (x & 1) * 2];
                fromYuv(yy, yuyv ? q[1] : q[0], yuyv ? q[3] : q[2], &r, &g, &b);
                r *= 255; g *= 255; b *= 255;
                break;
            }
            default:
                known = false;
                break;
            }
            if (!known)
                break;
            sr += r; sg += g; sb += b;
            ++n;
        }
    }
    frame.unmap();
    if (!known || n == 0)
        return out;
    out.valid = true;
    out.r = sr / n / 255.0;
    out.g = sg / n / 255.0;
    out.b = sb / n / 255.0;
    out.luma = 0.299 * out.r + 0.587 * out.g + 0.114 * out.b;
    return out;
}

void Detector::reset()
{
    m_prev = FrameStats();
    m_frames = 0;
    m_quiet = 0;
    m_settled = false;
}

bool Detector::feed(const FrameStats &s)
{
    if (!s.valid || m_settled)
        return m_settled;
    ++m_frames;
    if (m_prev.valid) {
        const double lumaDelta = std::abs(s.luma - m_prev.luma) / std::max(s.luma, m_prev.luma);
        const auto ratio = [](double a, double b) { return a / std::max(b, 0.002); };
        const double rg0 = ratio(m_prev.r, m_prev.g), rg1 = ratio(s.r, s.g);
        const double bg0 = ratio(m_prev.b, m_prev.g), bg1 = ratio(s.b, s.g);
        const double chromaDelta = std::max(std::abs(rg1 - rg0) / std::max(rg0, 0.05),
                                            std::abs(bg1 - bg0) / std::max(bg0, 0.05));
        const bool quiet = lumaDelta < m_p.lumaTolerance && chromaDelta < m_p.chromaTolerance
                           && s.luma >= m_p.darkLuma;
        m_quiet = quiet ? m_quiet + 1 : 0;
    }
    m_prev = s;
    if (m_frames >= m_p.minFrames && m_quiet >= m_p.steady)
        m_settled = true;
    return m_settled;
}

} // namespace framesettle
