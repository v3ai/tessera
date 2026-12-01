// CCGlyphs - tinted Control Center glyphs from the module's own SVG assets.
//
// The core icon provider only reads icon themes and filesystem paths, so the
// glyphs bundled in this module's resources are served by a small provider of
// our own: image://ccglyph/<asset name>?color=rrggbbaa. Accessing the
// singleton registers the provider on the calling engine.
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QQuickImageProvider>

class CCGlyphProvider : public QQuickImageProvider
{
public:
    CCGlyphProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // Renders `name` (an SVG in :/qt/qml/Tessera/ControlCenter/assets/) tinted with
    // `color` into an image of `size`; a null image when the asset does not exist.
    static QImage render(const QString &name, const QColor &color, const QSize &size);
};

class CCGlyphs : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    static CCGlyphs *create(QQmlEngine *engine, QJSEngine *);

    // Image URL for a module glyph tinted with `color`.
    Q_INVOKABLE QString url(const QString &name, const QColor &color) const;
    // True when the module bundles an SVG with this name.
    Q_INVOKABLE bool has(const QString &name) const;

private:
    explicit CCGlyphs(QObject *parent = nullptr);
};
