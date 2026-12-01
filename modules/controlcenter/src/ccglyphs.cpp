#include "ccglyphs.h"

#include <QFile>
#include <QPainter>
#include <QSvgRenderer>
#include <QUrlQuery>

static const char *const kAssetDir = ":/qt/qml/Tessera/ControlCenter/assets/";
static constexpr qint64 kMaxSvgBytes = 256 * 1024;

static QString assetPath(const QString &name)
{
    // Names are plain identifiers ("moon", "bell-slash"); anything else is rejected.
    if (name.isEmpty())
        return {};
    for (const QChar c : name) {
        if (!(c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_')))
            return {};
    }
    return QLatin1String(kAssetDir) + name + QLatin1String(".svg");
}

CCGlyphProvider::CCGlyphProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage CCGlyphProvider::render(const QString &name, const QColor &color, const QSize &sizeIn)
{
    const QString path = assetPath(name);
    if (path.isEmpty())
        return {};
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > kMaxSvgBytes)
        return {};
    QSvgRenderer r(f.readAll());
    if (!r.isValid())
        return {};
    const QSize size = sizeIn.isValid() && !sizeIn.isEmpty() ? sizeIn : QSize(64, 64);
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    QSizeF def = r.defaultSize();
    QRectF target(QPointF(), size);
    if (!def.isEmpty()) {
        def.scale(size, Qt::KeepAspectRatio);
        target = QRectF(QPointF((size.width() - def.width()) / 2, (size.height() - def.height()) / 2), def);
    }
    r.render(&p, target);
    // Monochrome by contract: keep the shape's coverage, replace its colour.
    p.setCompositionMode(QPainter::CompositionMode_SourceIn);
    p.fillRect(img.rect(), color);
    p.end();
    return img;
}

QImage CCGlyphProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const qsizetype q = id.indexOf(QLatin1Char('?'));
    const QString name = q < 0 ? id : id.left(q);
    QColor color(Qt::white);
    if (q >= 0) {
        const QUrlQuery query(id.mid(q + 1));
        const QString hex = query.queryItemValue(QStringLiteral("color"));
        if (hex.size() == 8) { // rrggbbaa
            color = QColor(QLatin1Char('#') + hex.left(6));
            color.setAlpha(int(hex.right(2).toUInt(nullptr, 16)));
        } else if (hex.size() == 6) {
            color = QColor(QLatin1Char('#') + hex);
        }
    }
    QImage img = render(name, color, requestedSize);
    if (img.isNull()) {
        // Unknown glyph: a transparent image keeps the Image "Ready"; tests
        // check `has()` for the asset itself.
        img = QImage(1, 1, QImage::Format_ARGB32_Premultiplied);
        img.fill(Qt::transparent);
    }
    if (size)
        *size = img.size();
    return img;
}

CCGlyphs::CCGlyphs(QObject *parent)
    : QObject(parent)
{
}

CCGlyphs *CCGlyphs::create(QQmlEngine *engine, QJSEngine *)
{
    if (engine && !engine->imageProvider(QStringLiteral("ccglyph")))
        engine->addImageProvider(QStringLiteral("ccglyph"), new CCGlyphProvider);
    return new CCGlyphs;
}

QString CCGlyphs::url(const QString &name, const QColor &color) const
{
    const QString rgb = color.name(QColor::HexRgb).mid(1);
    const QString alpha = QStringLiteral("%1").arg(color.alpha(), 2, 16, QLatin1Char('0'));
    return QStringLiteral("image://ccglyph/") + name + QStringLiteral("?color=") + rgb + alpha;
}

bool CCGlyphs::has(const QString &name) const
{
    const QString path = assetPath(name);
    return !path.isEmpty() && QFile::exists(path);
}
