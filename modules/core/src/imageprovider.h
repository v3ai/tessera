// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QColor>
#include <QQuickImageProvider>

// "image://tessera/..." — installed on every engine that imports Tessera.Core.
//
//   icon/<freedesktop-name>?color=rrggbb      monochrome (symbolic) icon recoloured
//   appicon/<appId>?icon=..&color=..&glyph=..&name=..
//                                             app icon on a continuous-corner tile
//                                             (use AppModel's iconSource role / AppIcon)
class TesseraImageProvider : public QQuickImageProvider
{
public:
    TesseraImageProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // Exposed for tests and the shot tool.
    static QImage renderSymbolic(const QString &name, const QColor &color, const QSize &size);
    static QImage renderAppIcon(const QString &icon, const QColor &tint, const QString &glyph,
                                const QString &name, int size);
    static QPainterPath tilePath(qreal size);
    static QString appIconUrl(const QString &appId, const QString &icon, const QString &color,
                              const QString &glyph, const QString &name);
};
