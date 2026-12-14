// SPDX-License-Identifier: GPL-3.0-or-later
// App icon appearances (docs/core-requests/icons.md): -dark / -tinted variant lookup (sibling files
// and theme names) with fallback to the base icon, tinting, generated dark/tinted tiles, the live
// calendar date tile, and mock mode drawing the first-party apps' own artwork.
#include <QDir>
#include <QFile>
#include <QImage>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "iconresolver.h"
#include "imageprovider.h"
#include "session.h"

namespace {

QByteArray square(const char *colour)
{
    return QByteArray("<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'><rect width='64' height='64' fill='")
        + colour + "'/></svg>";
}

// Near-black full-bleed tile with a white square glyph in the middle (the tinted / dark contract).
QByteArray glyphOnBlack()
{
    return "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'><rect width='64' height='64' fill='#1C1C1E'/>"
           "<rect x='16' y='16' width='32' height='32' fill='#FFFFFF'/></svg>";
}

bool write(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).path());
    QFile f(path);
    return f.open(QIODevice::WriteOnly | QIODevice::Truncate) && f.write(data) == data.size();
}

QColor at(const QImage &img, int x, int y)
{
    return QColor::fromRgba(img.pixel(x, y));
}

int countPixels(const QImage &img, const QRect &r, const std::function<bool(const QColor &)> &pred)
{
    int n = 0;
    for (int y = r.top(); y <= r.bottom(); ++y)
        for (int x = r.left(); x <= r.right(); ++x)
            n += pred(at(img, x, y)) ? 1 : 0;
    return n;
}

// Brightest pixel of the image (the glyph of a tinted icon).
QColor brightest(const QImage &img)
{
    QColor best(Qt::black);
    for (int y = 0; y < img.height(); ++y)
        for (int x = 0; x < img.width(); ++x)
            if (qAlpha(img.pixel(x, y)) == 255 && at(img, x, y).lightness() > best.lightness())
                best = at(img, x, y);
    return best;
}

bool hueNear(const QColor &c, int hue, int tolerance = 20)
{
    if (c.hsvHue() < 0)
        return false;
    const int d = qAbs(c.hsvHue() - hue);
    return qMin(d, 360 - d) <= tolerance;
}

} // namespace

class TestAppIcons : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    using Style = TesseraImageProvider::AppIconStyle;

    static Style style(const char *appearance, const QColor &tint = QColor())
    {
        Style s;
        s.appearance = QString::fromLatin1(appearance);
        s.tint = tint;
        return s;
    }

private Q_SLOTS:
    void initTestCase() { QVERIFY(m_tmp.isValid()); }

    // Runs first: AppModel is still in mock mode.
    void mockModeUsesAppArtwork()
    {
        AppModel *m = AppModel::instance();
        QVERIFY(m->mock());
        QVERIFY2(!qEnvironmentVariable("TESSERA_SOURCE_DIR").isEmpty(), "ctest sets TESSERA_SOURCE_DIR");
        const QVariantMap phone = m->app(QStringLiteral("org.tessera.mock.phone"));
        QVERIFY(phone.value(QStringLiteral("icon")).toString().endsWith(QLatin1String("/apps/phone/assets/icon.svg")));
        QCOMPARE(phone.value(QStringLiteral("glyph")).toString(), QStringLiteral("call-start-symbolic")); // role kept
        const QString src = phone.value(QStringLiteral("iconSource")).toString();
        QVERIFY(src.contains(QLatin1String("icon=")));
        QVERIFY(!src.contains(QLatin1String("glyph=")));
        // Apps without a first-party counterpart keep their generated tile.
        const QVariantMap maps = m->app(QStringLiteral("org.tessera.mock.maps"));
        QVERIFY(maps.value(QStringLiteral("icon")).toString().isEmpty());
        QVERIFY(maps.value(QStringLiteral("iconSource")).toString().contains(QLatin1String("glyph=")));
        // The calendar draws today's date.
        const QVariantMap cal = m->app(QStringLiteral("org.tessera.mock.calendar"));
        QCOMPARE(cal.value(QStringLiteral("dynamicIcon")).toString(), QStringLiteral("date"));
        QVERIFY(cal.value(QStringLiteral("iconSource")).toString().contains(QLatin1String("dynamic=date")));

        // The artwork renders: the phone tile is green (full-bleed, clipped to the tile).
        const QString path = phone.value(QStringLiteral("icon")).toString();
        const QImage img = TesseraImageProvider::renderAppIcon(path, QColor(), QString(), QStringLiteral("Phone"), 64);
        const QColor edge = at(img, 6, 32);
        QVERIFY2(edge.green() > edge.red() + 40 && edge.green() > edge.blue() + 40, qPrintable(edge.name()));
        QCOMPARE(qAlpha(img.pixel(0, 0)), 0);
        // Its dark artwork exists and is used: near-black tile.
        const QImage dark = TesseraImageProvider::renderAppIcon(path, QColor(), QString(), QStringLiteral("Phone"), 64,
                                                                style("dark"));
        QVERIFY2(at(dark, 6, 32).lightness() < 60, qPrintable(at(dark, 6, 32).name()));
        // Tinted: the glyph takes the tint's hue (red here).
        const QImage tinted = TesseraImageProvider::renderAppIcon(path, QColor(), QString(), QStringLiteral("Phone"), 64,
                                                                  style("tinted", QColor::fromHsv(0, 150, 255)));
        QVERIFY2(at(tinted, 6, 32).lightness() < 60, qPrintable(at(tinted, 6, 32).name()));
        QVERIFY2(hueNear(brightest(tinted), 0), qPrintable(brightest(tinted).name()));
    }

    void siblingVariants()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("sib"));
        QVERIFY(write(dir + QStringLiteral("/Tile.svg"), square("#E02020")));
        QVERIFY(write(dir + QStringLiteral("/Tile-dark.svg"), square("#20A040")));
        QVERIFY(write(dir + QStringLiteral("/Tile-tinted.svg"), glyphOnBlack()));
        const QString tile = dir + QStringLiteral("/Tile.svg");
        QCOMPARE(TesseraImageProvider::variantPath(tile, tile, QStringLiteral("dark")), dir + QStringLiteral("/Tile-dark.svg"));

        const QImage base = TesseraImageProvider::renderAppIcon(tile, {}, {}, QStringLiteral("T"), 64);
        QVERIFY(at(base, 32, 32).red() > 200 && at(base, 32, 32).green() < 60);
        const QImage dark = TesseraImageProvider::renderAppIcon(tile, {}, {}, QStringLiteral("T"), 64, style("dark"));
        QVERIFY2(at(dark, 32, 32).green() > 140 && at(dark, 32, 32).red() < 60, qPrintable(at(dark, 32, 32).name()));
        // Tinted: white parts take the tint (blue), the near-black tile stays near-black.
        const QColor blue = QColor::fromHsv(220, 150, 255);
        const QImage tinted = TesseraImageProvider::renderAppIcon(tile, {}, {}, QStringLiteral("T"), 64, style("tinted", blue));
        const QColor glyph = at(tinted, 32, 32);
        QVERIFY2(hueNear(glyph, 220) && glyph.blue() > 200, qPrintable(glyph.name()));
        QVERIFY2(at(tinted, 8, 32).lightness() < 40, qPrintable(at(tinted, 8, 32).name()));
        QCOMPARE(qAlpha(tinted.pixel(0, 0)), 0); // still clipped to the tile

        // No variants: the base icon in every appearance.
        QVERIFY(write(dir + QStringLiteral("/Plain.svg"), square("#E02020")));
        const QString plain = dir + QStringLiteral("/Plain.svg");
        for (const char *look : {"dark", "tinted"}) {
            const QImage img = TesseraImageProvider::renderAppIcon(plain, {}, {}, QStringLiteral("P"), 64, style(look, blue));
            QVERIFY2(at(img, 32, 32).red() > 200 && at(img, 32, 32).blue() < 60, look);
        }

        // Only a dark variant: tinted uses it in greyscale, tinted.
        QVERIFY(write(dir + QStringLiteral("/Solo.svg"), square("#E02020")));
        QVERIFY(write(dir + QStringLiteral("/Solo-dark.svg"),
                      "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'><rect width='64' height='64' "
                      "fill='#1C1C1E'/><rect x='16' y='16' width='32' height='32' fill='#FFD000'/></svg>"));
        const QImage solo = TesseraImageProvider::renderAppIcon(dir + QStringLiteral("/Solo.svg"), {}, {}, QStringLiteral("S"),
                                                                64, style("tinted", blue));
        QVERIFY2(hueNear(at(solo, 32, 32), 220), qPrintable(at(solo, 32, 32).name()));
    }

    // Installed icons: hicolor/scalable/apps/<id>-dark.svg next to <id>.svg.
    void themeVariants()
    {
        const QString icons = m_tmp.filePath(QStringLiteral("icons"));
        const QString apps = icons + QStringLiteral("/hicolor/scalable/apps/");
        QVERIFY(write(apps + QStringLiteral("org.example.Themed.svg"), square("#E02020")));
        QVERIFY(write(apps + QStringLiteral("org.example.Themed-dark.svg"), square("#20A040")));
        IconResolver::instance()->setSearchRoots({icons}, {});
        const QImage dark = TesseraImageProvider::renderAppIcon(QStringLiteral("org.example.Themed"), {}, {},
                                                                QStringLiteral("T"), 64, style("dark"));
        QVERIFY2(at(dark, 32, 32).green() > 140, qPrintable(at(dark, 32, 32).name()));
        const QImage base = TesseraImageProvider::renderAppIcon(QStringLiteral("org.example.Themed"), {}, {},
                                                                QStringLiteral("T"), 64, style("default"));
        QVERIFY(at(base, 32, 32).red() > 200);
    }

    // Generated tiles (mock glyphs, letters) have their own dark and tinted forms.
    void generatedTiles()
    {
        const QImage light = TesseraImageProvider::renderAppIcon({}, QColor(QStringLiteral("#F0544F")), {},
                                                                 QStringLiteral("Zed"), 64);
        QVERIFY(at(light, 6, 32).red() > 200);
        const QImage dark = TesseraImageProvider::renderAppIcon({}, QColor(QStringLiteral("#F0544F")), {},
                                                                QStringLiteral("Zed"), 64, style("dark"));
        QVERIFY2(at(dark, 6, 32).lightness() < 40, qPrintable(at(dark, 6, 32).name()));
        const QImage letter = TesseraImageProvider::renderAppIcon(QStringLiteral("no-such-icon-xyz"), QColor(), {},
                                                                  QStringLiteral("Zed"), 64,
                                                                  style("tinted", QColor::fromHsv(120, 150, 255)));
        QVERIFY(at(letter, 6, 32).lightness() < 40);
        QVERIFY2(hueNear(brightest(letter), 120), qPrintable(brightest(letter).name()));
    }

    void calendarDateTile()
    {
        const QDate june1(2026, 6, 1);
        const QImage day1 = TesseraImageProvider::renderDateIcon(june1, 120, QString(), QColor());
        QCOMPARE(day1.size(), QSize(120, 120));
        QCOMPARE(qAlpha(day1.pixel(0, 0)), 0);
        QVERIFY(at(day1, 60, 4).lightness() > 230); // white tile
        auto red = [](const QColor &c) { return c.red() > 190 && c.green() < 130 && c.blue() < 130; };
        auto ink = [](const QColor &c) { return c.alpha() == 255 && c.lightness() < 90; };
        const QRect weekdayBand(10, 10, 100, 27), dayBand(10, 34, 100, 72);
        QVERIFY(countPixels(day1, weekdayBand, red) > 20); // weekday in red
        QVERIFY(countPixels(day1, dayBand, ink) > 60);     // day number in ink
        QCOMPARE(countPixels(day1, dayBand, red), 0);
        // Another day draws another number.
        const QImage day28 = TesseraImageProvider::renderDateIcon(QDate(2026, 6, 28), 120, QString(), QColor());
        QVERIFY(day1.copy(dayBand) != day28.copy(dayBand));
        // Dark: near-black tile, white number.
        const QImage dark = TesseraImageProvider::renderDateIcon(june1, 120, QStringLiteral("dark"), QColor());
        QVERIFY(at(dark, 60, 4).lightness() < 40);
        QVERIFY(countPixels(dark, dayBand, [](const QColor &c) { return c.lightness() > 220; }) > 60);

        // Through the provider URL (what AppIcon requests).
        TesseraImageProvider provider;
        QSize size;
        const QString url = TesseraImageProvider::appIconUrl(QStringLiteral("org.tessera.Calendar"), QStringLiteral("x"),
                                                             QString(), QString(), QStringLiteral("Calendar"),
                                                             QStringLiteral("date"));
        QVERIFY(url.contains(QLatin1String("dynamic=date")));
        const QString id = url.mid(int(qstrlen("image://tessera/"))) + QStringLiteral("&date=2026-06-01");
        const QImage viaProvider = provider.requestImage(id, &size, QSize(120, 120));
        QCOMPARE(size, QSize(120, 120));
        QCOMPARE(viaProvider, day1);
        const QImage viaProviderDark = provider.requestImage(id + QStringLiteral("&appearance=dark"), &size, QSize(120, 120));
        QCOMPARE(viaProviderDark, dark);
    }

    void providerTintParameter()
    {
        const QString dir = m_tmp.filePath(QStringLiteral("url"));
        QVERIFY(write(dir + QStringLiteral("/Tile.svg"), square("#E02020")));
        QVERIFY(write(dir + QStringLiteral("/Tile-tinted.svg"), glyphOnBlack()));
        TesseraImageProvider provider;
        QSize size;
        const QString url = TesseraImageProvider::appIconUrl(QStringLiteral("t"), dir + QStringLiteral("/Tile.svg"),
                                                             QString(), QString(), QStringLiteral("T"));
        const QString id = url.mid(int(qstrlen("image://tessera/")));
        const QImage green = provider.requestImage(id + QStringLiteral("&appearance=tinted&tint=33ff66"), &size, QSize(64, 64));
        QVERIFY2(hueNear(at(green, 32, 32), QColor(QStringLiteral("#33ff66")).hsvHue()), qPrintable(at(green, 32, 32).name()));
        const QImage plain = provider.requestImage(id, &size, QSize(64, 64));
        QVERIFY(at(plain, 32, 32).red() > 200);
    }

    // Icon packs (docs/ICON-PACKS.md): the pack's picture first, everything else as without a pack.
    void iconPackPicturesComeFirst()
    {
        const QString root = m_tmp.filePath(QStringLiteral("packs"));
        qputenv("TESSERA_ICON_PACKS", root.toUtf8());
        QVERIFY(write(root + "/red-1/org.example.App.svg", square("#FF0000")));
        QVERIFY(write(root + "/red-1/org.example.App-dark.svg", square("#800000")));
        QVERIFY(write(root + "/red-1/org.tessera.Phone.svg", square("#FF0000")));
        QVERIFY(write(m_tmp.filePath("packbase/icon.svg"), square("#00FF00")));
        QVERIFY(write(m_tmp.filePath("outside/org.example.App.svg"), square("#0000FF")));
        const QString own = m_tmp.filePath(QStringLiteral("packbase/icon.svg"));
        auto render = [&](const char *pack, const char *app, const char *look = "") {
            Style s = style(look, QColor(0x40, 0x80, 0xff));
            s.pack = QString::fromLatin1(pack);
            s.appId = QString::fromLatin1(app);
            return TesseraImageProvider::renderAppIcon(own, QColor(), QString(), QStringLiteral("App"), 64, s);
        };
        const QImage red = render("red-1", "org.example.App");
        QCOMPARE(at(red, 32, 32), QColor(255, 0, 0));
        QCOMPARE(qAlpha(red.pixel(0, 0)), 0); // on the tile like every other icon
        QCOMPARE(at(render("red-1", "org.example.App", "dark"), 32, 32), QColor(128, 0, 0));
        const QColor tinted = at(render("red-1", "org.example.App", "tinted"), 32, 32);
        QVERIFY2(hueNear(tinted, 220), qPrintable(tinted.name()));
        // The mock apps stand for the real ones.
        QCOMPARE(at(render("red-1", "org.tessera.mock.phone"), 32, 32), QColor(255, 0, 0));
        // No picture, no such pack, names that point elsewhere: the app's own icon.
        QCOMPARE(at(render("red-1", "org.example.Other"), 32, 32), QColor(0, 255, 0));
        QCOMPARE(at(render("gone", "org.example.App"), 32, 32), QColor(0, 255, 0));
        QCOMPARE(at(render("../outside", "org.example.App"), 32, 32), QColor(0, 255, 0));
        QCOMPARE(at(render("red-1", "../../outside/org.example.App"), 32, 32), QColor(0, 255, 0));
        // The calendar keeps today's date until a pack brings a picture for it.
        Style date = style("");
        date.dynamic = QStringLiteral("date");
        date.date = QDate(2026, 6, 1);
        const QImage plain = TesseraImageProvider::renderAppIcon(own, QColor(), QString(), QString(), 64, date);
        date.pack = QStringLiteral("red-1");
        date.appId = QStringLiteral("org.tessera.Calendar");
        QCOMPARE(TesseraImageProvider::renderAppIcon(own, QColor(), QString(), QString(), 64, date), plain);
        QVERIFY(write(root + "/red-1/org.tessera.Calendar.svg", square("#FF0000")));
        QCOMPARE(at(TesseraImageProvider::renderAppIcon(own, QColor(), QString(), QString(), 64, date), 32, 32), QColor(255, 0, 0));
        // Through the URL the shell asks for.
        TesseraImageProvider provider;
        QSize size;
        QCOMPARE(at(provider.requestImage(QStringLiteral("appicon/org.example.App?icon=") + own + QStringLiteral("&pack=red-1"),
                                          &size, QSize(64, 64)), 32, 32), QColor(255, 0, 0));
        qunsetenv("TESSERA_ICON_PACKS");
    }
};

QTEST_MAIN(TestAppIcons)
#include "tst_appicons.moc"
