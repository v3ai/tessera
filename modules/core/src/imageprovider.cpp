// SPDX-License-Identifier: GPL-3.0-or-later
#include "imageprovider.h"

#include "iconresolver.h"
#include "safefile.h"

#include <QFile>
#include <QFont>
#include <QLoggingCategory>
#include <QMutex>
#include <QSet>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRegularExpression>
#include <QSvgRenderer>
#include <QUrl>
#include <QUrlQuery>
#include <QtMath>
#include <cmath>

Q_LOGGING_CATEGORY(lcIcons, "tessera.icons", QtInfoMsg)

TesseraImageProvider::TesseraImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

static QByteArray loadSvg(const QString &path)
{
    QByteArray data = SafeFile::readAny(path);
    if (path.endsWith(QLatin1String(".svgz")))
        return {}; // compressed symbolic icons are rare; QSvgRenderer(path) handles the normal case
    return data;
}

void TesseraImageProvider::drawMissingIcon(QImage &img, const QColor &color, const QString &name)
{
    // An unknown name draws a neutral placeholder (a rounded-square outline in the glyph colour at the
    // tertiary-label alpha) instead of leaving a hole, and is logged once per name.
    {
        static QMutex mutex;
        static QSet<QString> logged;
        QMutexLocker lock(&mutex);
        if (!logged.contains(name)) {
            logged.insert(name);
            qCInfo(lcIcons) << "icon not found:" << name;
        }
    }
    // 1.5 units on the 24-unit glyph grid.
    const qreal stroke = qMax<qreal>(1.0, qMin(img.width(), img.height()) * 1.5 / 24.0);
    QColor c = color;
    c.setAlphaF(c.alphaF() * 0.3);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(QPen(c, stroke));
    p.setBrush(Qt::NoBrush);
    const qreal side = qMin(img.width(), img.height()) * 0.66;
    const QRectF r((img.width() - side) / 2.0, (img.height() - side) / 2.0, side, side);
    p.drawRoundedRect(r, side * 0.22, side * 0.22);
}

QImage TesseraImageProvider::renderSymbolic(const QString &name, const QColor &color, const QSize &sizeIn)
{
    const QSize size = sizeIn.isValid() && !sizeIn.isEmpty() ? sizeIn : QSize(64, 64);
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QString path = IconResolver::instance()->find(name);
    if (path.isEmpty() && !name.endsWith(QLatin1String("-symbolic")))
        path = IconResolver::instance()->find(name + QStringLiteral("-symbolic"));
    if (path.isEmpty()) {
        drawMissingIcon(img, color, name);
        return img;
    }
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    if (path.endsWith(QLatin1String(".png"))) {
        QImage src = SafeFile::loadImageAny(path);
        p.drawImage(QRect(QPoint(), size), src);
        p.setCompositionMode(QPainter::CompositionMode_SourceIn);
        p.fillRect(img.rect(), color);
        return img;
    }
    QByteArray svg = loadSvg(path);
    // Recolour every explicit colour; symbolic icons are monochrome by contract.
    static const QRegularExpression hex(QStringLiteral("#[0-9a-fA-F]{6}\\b|#[0-9a-fA-F]{3}\\b"));
    QString text = QString::fromUtf8(svg);
    text.replace(hex, color.name(QColor::HexRgb));
    QSvgRenderer r(text.toUtf8());
    if (!r.isValid())
        return img;
    QSizeF def = r.defaultSize();
    QRectF target(QPointF(), size);
    if (!def.isEmpty()) {
        def.scale(size, Qt::KeepAspectRatio);
        target = QRectF(QPointF((size.width() - def.width()) / 2, (size.height() - def.height()) / 2), def);
    }
    r.render(&p, target);
    p.end();
    if (color.alpha() < 255) {
        QPainter q(&img);
        q.setCompositionMode(QPainter::CompositionMode_DestinationIn);
        q.fillRect(img.rect(), QColor(0, 0, 0, color.alpha()));
    }
    return img;
}

QPainterPath TesseraImageProvider::tilePath(qreal s)
{
    // Superellipse |x|^n + |y|^n = 1 (n = 5): a continuous-curvature "squircle".
    QPainterPath path;
    const qreal n = 5.0;
    const int steps = 256;
    const qreal r = s / 2.0;
    for (int i = 0; i <= steps; ++i) {
        const qreal t = 2.0 * M_PI * i / steps;
        const qreal c = std::cos(t), sn = std::sin(t);
        const qreal x = r + r * std::copysign(std::pow(std::abs(c), 2.0 / n), c);
        const qreal y = r + r * std::copysign(std::pow(std::abs(sn), 2.0 / n), sn);
        if (i == 0)
            path.moveTo(x, y);
        else
            path.lineTo(x, y);
    }
    path.closeSubpath();
    return path;
}

static QColor fallbackTint(const QString &key)
{
    static const char *const palette[] = {"#4A90E2", "#34C26A", "#F0544F", "#FF9F2E", "#9B5DE5",
                                          "#5BC0BE", "#E0567A", "#3E8BFF", "#F2A93B", "#5D6D7E"};
    const uint h = qHash(key);
    return QColor(QLatin1String(palette[h % 10]));
}

static void fillTile(QPainter &p, const QPainterPath &tile, const QColor &tint, int size)
{
    QLinearGradient g(0, 0, 0, size);
    g.setColorAt(0, tint.lighter(118));
    g.setColorAt(1, tint.darker(108));
    p.fillPath(tile, g);
}

QImage TesseraImageProvider::renderAppIcon(const QString &icon, const QColor &tintIn, const QString &glyph,
                                           const QString &name, int size)
{
    QImage img(size, size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
    const QPainterPath tile = tilePath(size);

    // 1. Mock / generated icons: tinted tile + white glyph.
    if (!glyph.isEmpty() || (icon.isEmpty() && tintIn.isValid())) {
        const QColor tint = tintIn.isValid() ? tintIn : fallbackTint(name);
        fillTile(p, tile, tint, size);
        const int gs = qRound(size * 0.54);
        const QImage g = renderSymbolic(glyph, Qt::white, QSize(gs, gs));
        p.drawImage((size - gs) / 2, (size - gs) / 2, g);
        return img;
    }

    // 2. Real icon file.
    const QString path = IconResolver::instance()->find(icon);
    QImage src;
    if (!path.isEmpty()) {
        src = QImage(size, size, QImage::Format_ARGB32_Premultiplied);
        src.fill(Qt::transparent);
        QPainter sp(&src);
        sp.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
        if (path.endsWith(QLatin1String(".svg")) || path.endsWith(QLatin1String(".svgz"))) {
            QSvgRenderer r(SafeFile::readAny(path));
            r.render(&sp, QRectF(0, 0, size, size));
        } else {
            sp.drawImage(QRect(0, 0, size, size), SafeFile::loadImageAny(path));
        }
    }
    if (!src.isNull()) {
        // Full-bleed artwork (opaque corners region) is clipped to the tile;
        // anything else sits on a light plate like a sticker.
        const int inset = qMax(1, size / 12);
        const bool fullBleed = qAlpha(src.pixel(inset, inset)) > 200 && qAlpha(src.pixel(size - inset, inset)) > 200
            && qAlpha(src.pixel(inset, size - inset)) > 200;
        if (fullBleed) {
            p.setClipPath(tile);
            p.drawImage(0, 0, src);
        } else {
            QLinearGradient g(0, 0, 0, size);
            g.setColorAt(0, QColor(0xfb, 0xfb, 0xfd));
            g.setColorAt(1, QColor(0xe9, 0xeb, 0xef));
            p.fillPath(tile, g);
            const qreal s = size * 0.80;
            p.drawImage(QRectF((size - s) / 2, (size - s) / 2, s, s), src);
        }
        return img;
    }

    // 3. Nothing found: letter tile.
    fillTile(p, tile, tintIn.isValid() ? tintIn : fallbackTint(name.isEmpty() ? icon : name), size);
    QFont f(QStringLiteral("Inter"));
    f.setPixelSize(qRound(size * 0.46));
    f.setWeight(QFont::DemiBold);
    p.setFont(f);
    p.setPen(Qt::white);
    const QString letter = name.isEmpty() ? QStringLiteral("?") : name.left(1).toUpper();
    p.drawText(QRect(0, 0, size, size), Qt::AlignCenter, letter);
    return img;
}

QString TesseraImageProvider::appIconUrl(const QString &appId, const QString &icon, const QString &color,
                                         const QString &glyph, const QString &name)
{
    QUrlQuery q;
    auto add = [&](const char *k, const QString &v) {
        if (!v.isEmpty())
            q.addQueryItem(QLatin1String(k), QString::fromLatin1(QUrl::toPercentEncoding(v)));
    };
    add("icon", icon);
    add("color", QString(color).remove(QLatin1Char('#')));
    add("glyph", glyph);
    add("name", name);
    QString url = QStringLiteral("image://tessera/appicon/") + QString::fromLatin1(QUrl::toPercentEncoding(appId));
    const QString qs = q.toString(QUrl::FullyEncoded);
    if (!qs.isEmpty())
        url += QLatin1Char('?') + qs;
    return url;
}

QImage TesseraImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const int q = id.indexOf(QLatin1Char('?'));
    const QString pathPart = q < 0 ? id : id.left(q);
    const QUrlQuery query(q < 0 ? QString() : id.mid(q + 1));
    auto param = [&](const char *k) {
        return QUrl::fromPercentEncoding(query.queryItemValue(QLatin1String(k), QUrl::FullyEncoded).toLatin1());
    };
    const QString kind = pathPart.section(QLatin1Char('/'), 0, 0);
    const QString rest = QUrl::fromPercentEncoding(pathPart.section(QLatin1Char('/'), 1).toLatin1());

    QImage out;
    if (kind == QLatin1String("icon")) {
        QColor c(QLatin1Char('#') + param("color"));
        if (!c.isValid())
            c = Qt::black;
        const QSize s = requestedSize.isValid() && !requestedSize.isEmpty() ? requestedSize : QSize(64, 64);
        out = renderSymbolic(rest, c, s);
    } else if (kind == QLatin1String("file")) {
        // Plain picture from a client-supplied local path (e.g. MPRIS artUrl):
        // regular files only, size and dimensions capped.
        out = SafeFile::loadImage(param("path"));
        if (requestedSize.isValid() && !requestedSize.isEmpty() && !out.isNull()
            && (out.width() > requestedSize.width() || out.height() > requestedSize.height()))
            out = out.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    } else if (kind == QLatin1String("appicon")) {
        int s = qMax(requestedSize.width(), requestedSize.height());
        if (s <= 0)
            s = 180;
        const QString color = param("color");
        out = renderAppIcon(param("icon"), color.isEmpty() ? QColor() : QColor(QLatin1Char('#') + color),
                            param("glyph"), param("name"), s);
    }
    if (size)
        *size = out.size();
    return out;
}
