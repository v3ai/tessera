// SPDX-License-Identifier: GPL-3.0-or-later
#include "mockdata.h"

#include <QColor>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRadialGradient>
#include <QTimeZone>
#include <algorithm>
#include <cmath>

namespace MockData {

namespace {
// Small deterministic hash -> [0, 1).
double rnd(int id, int salt)
{
    quint32 h = quint32(id) * 2654435761u ^ (quint32(salt) * 40503u + 0x9e3779b9u);
    h ^= h >> 15;
    h *= 2246822519u;
    h ^= h >> 13;
    h *= 3266489917u;
    h ^= h >> 16;
    return (h & 0xFFFFFF) / double(0x1000000);
}
QColor hsl(double h, double s, double l)
{
    h = std::fmod(h, 360.0);
    if (h < 0)
        h += 360.0;
    return QColor::fromHslF(h / 360.0, std::clamp(s, 0.0, 1.0), std::clamp(l, 0.0, 1.0));
}
} // namespace

int idOf(const QString &path)
{
    return path.mid(5).toInt();
}

QString pathOf(int id)
{
    return QStringLiteral("mock:%1").arg(id);
}

QSize nativeSize(int id)
{
    if (id % 23 == 11)
        return QSize(2000, 700);
    if (id % 5 == 0)
        return QSize(900, 1200);
    if (id % 7 == 3)
        return QSize(1000, 1000);
    return QSize(1200, 900);
}

QDateTime now()
{
    return QDateTime(QDate(2025, 11, 28), QTime(12, 0), QTimeZone::UTC);
}

QDateTime dateOf(int id)
{
    if (id >= kDeletedFirst)
        return QDateTime(QDate(2025, 10, 3 + (id - kDeletedFirst)), QTime(15, 20), QTimeZone::UTC);
    // Four shots per "outing", one outing every ~25 days from early 2022 to the end of November 2025.
    const int group = id / 4;
    const QDateTime base(QDate(2022, 2, 5), QTime(9, 0), QTimeZone::UTC);
    const qint64 secs = qint64(group) * 25 * 86400 + int(rnd(group, 1) * 5 * 86400) + (id % 4) * 5400 + int(rnd(id, 2) * 1800);
    return base.addSecs(secs);
}

bool isCamera(int id)
{
    return id % 7 == 0;
}

bool isFavorite(int id)
{
    return id % 11 == 4 && id < kLiveCount;
}

QDateTime deletedAt(int id)
{
    // 16, 12, 8 and 1 day(s) before "now" (2025-11-28): 14, 18, 22 and 29 days left.
    static const int days[] = {12, 16, 20, 27};
    const int k = std::clamp(id - kDeletedFirst, 0, 3);
    return QDateTime(QDate(2025, 11, days[k]), QTime(18, 5), QTimeZone::UTC);
}

QImage render(int id, const QSize &size)
{
    const QSize sz(std::max(1, size.width()), std::max(1, size.height()));
    QImage img(sz, QImage::Format_RGB32);
    QPainter p(&img);
    p.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
    // Logical canvas 1000 x (1000 * h / w) so the picture composes the same at every size.
    const double W = 1000.0, H = 1000.0 * sz.height() / sz.width();
    p.scale(sz.width() / W, sz.width() / W);

    const double hue = std::fmod(id * 47.0 + rnd(id, 3) * 40.0, 360.0);
    const int scene = int(rnd(id, 4) * 6) % 6;
    const bool warm = rnd(id, 5) > 0.45;
    const double hSky = warm ? 12 + rnd(id, 6) * 40 : 190 + rnd(id, 6) * 50;

    QLinearGradient sky(0, 0, 0, H);
    sky.setColorAt(0.0, hsl(hSky + 200, 0.55, warm ? 0.32 : 0.42));
    sky.setColorAt(0.55, hsl(hSky, 0.80, warm ? 0.62 : 0.64));
    sky.setColorAt(1.0, hsl(hSky - 20, 0.85, warm ? 0.78 : 0.80));
    p.fillRect(QRectF(0, 0, W, H), sky);

    const double horizon = H * (0.55 + rnd(id, 7) * 0.12);
    // Sun or moon
    {
        const double sx = W * (0.2 + rnd(id, 8) * 0.6), sy = horizon - H * (0.12 + rnd(id, 9) * 0.25);
        QRadialGradient glow(sx, sy, W * 0.35);
        glow.setColorAt(0, QColor(255, 244, 214, 230));
        glow.setColorAt(0.25, QColor(255, 220, 160, 110));
        glow.setColorAt(1, QColor(255, 220, 160, 0));
        p.setPen(Qt::NoPen);
        p.setBrush(glow);
        p.drawEllipse(QPointF(sx, sy), W * 0.35, W * 0.35);
        p.setBrush(QColor(255, 250, 235));
        p.drawEllipse(QPointF(sx, sy), W * 0.045, W * 0.045);
    }

    p.setPen(Qt::NoPen);
    switch (scene) {
    case 0: // rolling hills
    case 3:
        for (int i = 0; i < 4; ++i) {
            QPainterPath path;
            const double base = horizon + i * H * 0.07;
            path.moveTo(0, H);
            path.lineTo(0, base);
            const double a = 40 + rnd(id, 20 + i) * 90, ph = rnd(id, 30 + i) * 6.28;
            for (double x = 0; x <= W; x += 20)
                path.lineTo(x, base + std::sin(x / (160 + 60 * i) + ph) * a * 0.5);
            path.lineTo(W, H);
            p.setBrush(hsl(hue + i * 14, 0.45, 0.30 - i * 0.04));
            p.drawPath(path);
        }
        break;
    case 1: // mountains
    case 4:
        for (int i = 0; i < 3; ++i) {
            QPainterPath path;
            path.moveTo(0, H);
            double x = -60;
            const double base = horizon + i * H * 0.06;
            path.lineTo(0, base);
            int k = 0;
            while (x < W + 120) {
                const double peak = base - (0.14 + rnd(id, 40 + i * 9 + k) * 0.22) * H * (1.0 - i * 0.22);
                path.lineTo(x + 90 + rnd(id, 50 + k) * 60, peak);
                x += 200 + rnd(id, 60 + k) * 120;
                path.lineTo(x, base + 10);
                ++k;
            }
            path.lineTo(W, H);
            p.setBrush(hsl(hue + 220 + i * 10, 0.30, 0.34 - i * 0.07));
            p.drawPath(path);
        }
        break;
    case 2: { // sea
        p.setBrush(hsl(205 + rnd(id, 70) * 30, 0.55, 0.30));
        p.drawRect(QRectF(0, horizon, W, H - horizon));
        for (int i = 0; i < 14; ++i) {
            const double y = horizon + 14 + i * (H - horizon) / 14.0;
            p.setBrush(QColor(255, 255, 255, 28 + i * 3));
            p.drawRoundedRect(QRectF(rnd(id, 80 + i) * W * 0.8, y, 90 + rnd(id, 90 + i) * 220, 6 + i * 0.5), 4, 4);
        }
        break;
    }
    default: { // city skyline
        double x = -20;
        int k = 0;
        while (x < W) {
            const double bw = 60 + rnd(id, 100 + k) * 90, bh = H * (0.10 + rnd(id, 110 + k) * 0.34);
            p.setBrush(hsl(hue + 230, 0.25, 0.14 + rnd(id, 120 + k) * 0.08));
            p.drawRect(QRectF(x, horizon + H * 0.12 - bh, bw, bh + H));
            p.setBrush(QColor(255, 226, 150, 190));
            for (double wy = horizon + H * 0.12 - bh + 14; wy < horizon + H * 0.12; wy += 26)
                for (double wx = x + 10; wx < x + bw - 12; wx += 20)
                    if (rnd(int(wx) + k * 7, int(wy)) > 0.55)
                        p.drawRect(QRectF(wx, wy, 8, 10));
            x += bw + 4;
            ++k;
        }
        break;
    }
    }

    // Foreground tint + vignette
    QRadialGradient vig(W / 2, H / 2, std::max(W, H) * 0.75);
    vig.setColorAt(0.55, QColor(0, 0, 0, 0));
    vig.setColorAt(1.0, QColor(0, 0, 0, 90));
    p.setBrush(vig);
    p.drawRect(QRectF(0, 0, W, H));
    p.end();
    return img;
}

} // namespace MockData
