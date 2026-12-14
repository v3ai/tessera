// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QColor>
#include <QDate>
#include <QQuickImageProvider>

// "image://tessera/..." — installed on every engine that imports Tessera.Core.
//
//   icon/<freedesktop-name>?color=rrggbb      monochrome (symbolic) icon recoloured
//   appicon/<appId>?icon=..&color=..&glyph=..&name=..
//                  [&appearance=dark|tinted&tint=RRGGBB][&dynamic=date&date=YYYY-MM-DD][&pack=<id>]
//                                             app icon on a continuous-corner tile
//                                             (use AppModel's iconSource role / AppIcon)
//
// Appearances (docs/core-requests/icons.md, foundations 7.4): the icon `icon` resolves to a file
// P; "dark" uses <dir(P)>/<stem(P)>-dark.<ext> (or the theme icon "<icon>-dark"), "tinted" uses
// <stem(P)>-tinted.<ext> (or "<icon>-tinted") multiplied with the tint colour, alpha kept; a
// missing tinted file falls back to the dark file in greyscale, tinted the same way. Without any
// variant the base icon is drawn as is. Generated tiles (mock glyphs, letters) have their own dark
// form (near-black tile, glyph in the app colour) and tinted form (glyph in the tint colour).
// dynamic=date draws a calendar tile with the weekday and day of `date` (default: today).
// pack=<id> (iconpacks.h): the pack's picture of the app comes before all of this. It may bring its own
// <appId>-dark / <appId>-tinted; without a tinted one the picture is greyed and tinted. An app the
// pack has no picture for is drawn as if there were no pack.
class TesseraImageProvider : public QQuickImageProvider
{
public:
    TesseraImageProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // Exposed for tests and the shot tool.
    // `name` is a freedesktop icon name, an absolute file path or a Qt resource path (":/..." or
    // "qrc:/..."). An unknown name renders a faint rounded-square placeholder (logged once).
    static QImage renderSymbolic(const QString &name, const QColor &color, const QSize &size);
    static void drawMissingIcon(QImage &img, const QColor &color, const QString &name);
    struct AppIconStyle {
        QString appearance;   // "" / "default", "dark", "tinted"
        QColor tint;          // tinted: the user's colour (default hue 210)
        QString dynamic;      // "date": live calendar tile
        QDate date;           // dynamic date (default today)
        QString pack;         // icon pack id, "" = none
        QString appId;        // the app to look up in the pack
    };
    static QImage renderAppIcon(const QString &icon, const QColor &tint, const QString &glyph,
                                const QString &name, int size);
    static QImage renderAppIcon(const QString &icon, const QColor &tint, const QString &glyph,
                                const QString &name, int size, const AppIconStyle &style);
    // The calendar tile of dynamic=date.
    static QImage renderDateIcon(const QDate &date, int size, const QString &appearance, const QColor &tint);
    // File of an appearance variant ("dark", "tinted") of `icon` (resolved to `basePath`), "" if none.
    static QString variantPath(const QString &icon, const QString &basePath, const QString &variant);
    static QPainterPath tilePath(qreal size);
    static QString appIconUrl(const QString &appId, const QString &icon, const QString &color,
                              const QString &glyph, const QString &name, const QString &dynamic = QString());
    // The tint colour of LiveSettings' iconTint hue (0..359).
    static QColor tintForHue(int hue);
};
