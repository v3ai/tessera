// SPDX-License-Identifier: GPL-3.0-or-later
// Library, PhotoModel, edits and the image provider against real files in a temp dir (and the mock).
#include "library.h"
#include "mockdata.h"
#include "photoedit.h"
#include "photoimageprovider.h"
#include "photomodel.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

namespace {
void makePng(const QString &path, int w, int h, const QColor &c = Qt::red)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QImage img(w, h, QImage::Format_RGB32);
    img.fill(c);
    // A distinct top-left block so rotations are detectable.
    for (int y = 0; y < h / 4; ++y)
        for (int x = 0; x < w / 4; ++x)
            img.setPixelColor(x, y, Qt::white);
    QVERIFY(img.save(path));
}
} // namespace

class TstLibrary : public QObject
{
    Q_OBJECT
    QTemporaryDir m_dir;

    struct Env {
        QString root, state, trash, camera;
    };
    Env env(const QString &name) const
    {
        const QString base = m_dir.path() + QLatin1Char('/') + name;
        return {base + QStringLiteral("/Pictures"), base + QStringLiteral("/state.json"), base + QStringLiteral("/trash"),
                base + QStringLiteral("/Pictures/Camera")};
    }
    Library *make(const Env &e)
    {
        Library *lib = Library::make(this);
        lib->configure(false, {QFileInfo(e.root).absoluteFilePath()}, e.state, e.trash, e.camera);
        return lib;
    }
    void populate(const Env &e)
    {
        makePng(e.root + QStringLiteral("/IMG_20240105_101500.png"), 80, 60);
        makePng(e.root + QStringLiteral("/Trips/20230714-183000.png"), 60, 80, Qt::blue);
        makePng(e.root + QStringLiteral("/Camera/IMG_20250301_090000.png"), 64, 64, Qt::green);
        makePng(e.root + QStringLiteral("/.thumbnails/hidden.png"), 20, 20);
        QFile f(e.root + QStringLiteral("/notes.txt"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("not a photo");
    }

private slots:
    void editSpecRoundTrip()
    {
        PhotoEdit e;
        QCOMPARE(e.toSpec(), QStringLiteral("n"));
        QVERIFY(e.isIdentity());
        e.rotation = 3;
        e.enhance = true;
        e.crop = QRectF(0.1, 0.2, 0.5, 0.6);
        const PhotoEdit back = PhotoEdit::fromSpec(e.toSpec());
        QCOMPARE(back.rotation, 3);
        QVERIFY(back.enhance);
        QVERIFY(qAbs(back.crop.x() - 0.1) < 1e-3 && qAbs(back.crop.height() - 0.6) < 1e-3);
        QVERIFY(PhotoEdit::fromSpec(QStringLiteral("garbage_c1,2")).isIdentity());
        QCOMPARE(PhotoEdit::fromSpec(QStringLiteral("r7")).rotation, 3);
        QCOMPARE(e.resultSize(QSize(400, 200)), QSize(100, 240)); // rotated 200x400 then cropped 50% x 60%
    }

    void editSpecNewTokensRoundTrip()
    {
        // Every new token on its own and together, in canonical form.
        for (const QString &spec : {QStringLiteral("aex+30_aco-10"), QStringLiteral("s-3.5"), QStringLiteral("fh"),
                                    QStringLiteral("fmono,80"), QStringLiteral("aau+40_asp+20_avg+60"),
                                    QStringLiteral("r1_c0.1000,0.1000,0.8000,0.8000_e_s12_fh_aex+30_aco-10_fsepia,100")}) {
            const PhotoEdit e = PhotoEdit::fromSpec(spec);
            QVERIFY2(!e.isIdentity(), qPrintable(spec));
            QCOMPARE(e.toSpec(), spec);
            QCOMPARE(PhotoEdit::fromSpec(e.toSpec()).toSpec(), spec);
        }
        const PhotoEdit e = PhotoEdit::fromSpec(QStringLiteral("aex+30_aco-10_s-3.5_fh_fmono,80"));
        QCOMPARE(e.adjust.value(QStringLiteral("ex")), 30);
        QCOMPARE(e.adjust.value(QStringLiteral("co")), -10);
        QCOMPARE(e.straighten, -3.5);
        QVERIFY(e.flipH);
        QCOMPARE(e.filter, QStringLiteral("mono"));
        QCOMPARE(e.filterAmount, 80);
        // Canonical order, zeros dropped, clamping, unknown keys / filters ignored.
        QCOMPARE(PhotoEdit::fromSpec(QStringLiteral("fmono,80_aco-10_aex+30_fh_s-3.5")).toSpec(),
                 QStringLiteral("s-3.5_fh_aex+30_aco-10_fmono,80"));
        QCOMPARE(PhotoEdit::fromSpec(QStringLiteral("aex+0_axx+5_fnope,50_fmono,0")).toSpec(), QStringLiteral("n"));
        QCOMPARE(PhotoEdit::fromSpec(QStringLiteral("aex+300_asp-20_s90")).toSpec(), QStringLiteral("s45_aex+100"));
        // The old tokens still read the same.
        QCOMPARE(PhotoEdit::fromSpec(QStringLiteral("r1_e")).rotation, 1);
        QVERIFY(PhotoEdit::fromSpec(QStringLiteral("r1_e")).enhance);
    }

    void colourOps()
    {
        QImage img(64, 48, QImage::Format_RGB32);
        for (int y = 0; y < img.height(); ++y)
            for (int x = 0; x < img.width(); ++x)
                img.setPixel(x, y, qRgb(40 + x * 2, 60 + y, 160 - x));
        const auto meanLuma = [](const QImage &i) {
            double sum = 0;
            for (int y = 0; y < i.height(); ++y)
                for (int x = 0; x < i.width(); ++x)
                    sum += qGray(i.pixel(x, y));
            return sum / (i.width() * i.height());
        };
        const auto maxChroma = [](const QImage &i) {
            int m = 0;
            for (int y = 0; y < i.height(); ++y)
                for (int x = 0; x < i.width(); ++x) {
                    const QRgb p = i.pixel(x, y);
                    m = std::max(m, std::max({qRed(p), qGreen(p), qBlue(p)}) - std::min({qRed(p), qGreen(p), qBlue(p)}));
                }
            return m;
        };
        const double base = meanLuma(img);
        QVERIFY(meanLuma(PhotoOps::adjust(img, {{QStringLiteral("ex"), 100}})) > base + 30);
        QVERIFY(meanLuma(PhotoOps::adjust(img, {{QStringLiteral("ex"), -100}})) < base - 30);
        QCOMPARE(maxChroma(PhotoOps::adjust(img, {{QStringLiteral("sa"), -100}})), 0);
        QVERIFY(maxChroma(PhotoOps::adjust(img, {{QStringLiteral("sa"), 50}})) > maxChroma(img));
        QCOMPARE(maxChroma(PhotoOps::filter(img, QStringLiteral("mono"), 100)), 0);
        // Warmth pushes red up and blue down.
        const QRgb w = PhotoOps::adjust(img, {{QStringLiteral("wa"), 100}}).pixel(10, 10), o = img.pixel(10, 10);
        QVERIFY(qRed(w) > qRed(o) && qBlue(w) < qBlue(o));
        // Vignette darkens corners, not the centre.
        const QImage v = PhotoOps::adjust(img, {{QStringLiteral("vg"), 100}});
        QVERIFY(qGray(v.pixel(0, 0)) < qGray(img.pixel(0, 0)) - 10);
        QCOMPARE(v.pixel(32, 24), img.pixel(32, 24));
        // Nothing to do: the same image.
        QCOMPARE(PhotoOps::adjust(img, {}), img);
        // Flip and straighten keep the size; flip mirrors.
        PhotoEdit f;
        f.flipH = true;
        const QImage flipped = PhotoOps::apply(img, f);
        QCOMPARE(flipped.pixel(0, 5), img.pixel(63, 5));
        f.flipH = false;
        f.straighten = 10;
        const QImage st = PhotoOps::apply(img, f);
        QCOMPARE(st.size(), img.size());
        // the corners are covered by the image (no black fill)
        QVERIFY(qGray(st.pixel(0, 0)) > 20 && qGray(st.pixel(63, 47)) > 20);
    }

    void photoOps()
    {
        QImage img(40, 20, QImage::Format_RGB32);
        img.fill(Qt::gray);
        img.setPixelColor(0, 0, Qt::white);
        const QImage r = PhotoOps::rotate(img, 1);
        QCOMPARE(r.size(), QSize(20, 40));
        QCOMPARE(r.pixelColor(19, 0), QColor(Qt::white)); // top-left goes to top-right on a clockwise turn
        QCOMPARE(PhotoOps::rotate(img, 4).size(), img.size());
        QCOMPARE(PhotoOps::cropNormalized(img, QRectF(0.25, 0.5, 0.5, 0.5)).size(), QSize(20, 10));

        // Auto enhance stretches a flat, low contrast picture.
        QImage flat(64, 64, QImage::Format_RGB32);
        for (int y = 0; y < 64; ++y)
            for (int x = 0; x < 64; ++x)
                flat.setPixelColor(x, y, QColor(100 + x / 8, 100 + x / 8, 100 + x / 8));
        const QImage en = PhotoOps::autoEnhance(flat);
        QVERIFY(qGray(en.pixel(63, 0)) - qGray(en.pixel(0, 0)) > (qGray(flat.pixel(63, 0)) - qGray(flat.pixel(0, 0))) * 2);
        QVERIFY(qGray(en.pixel(0, 0)) < 100);
    }

    void scanFindsPhotosSortedAndSkipsHidden()
    {
        const Env e = env(QStringLiteral("scan"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        QCOMPARE(lib->count(), 3);
        QCOMPARE(lib->photos()[0].date.date(), QDate(2023, 7, 14));
        QCOMPARE(lib->photos()[1].date.date(), QDate(2024, 1, 5));
        QCOMPARE(lib->photos()[2].date.date(), QDate(2025, 3, 1));
        QVERIFY(lib->photos()[2].camera);
        QCOMPARE(lib->cameraCount(), 1);
        QCOMPARE(lib->photos()[0].size, QSize(60, 80));
        QCOMPARE(lib->years().size(), 3);
        QCOMPARE(lib->months().size(), 3);
        QCOMPARE(lib->months()[1].toMap().value(QStringLiteral("key")).toString(), QStringLiteral("2024-01"));
        QCOMPARE(lib->years()[0].toMap().value(QStringLiteral("count")).toInt(), 1);
    }

    void favoritesAndAlbumsPersist()
    {
        const Env e = env(QStringLiteral("persist"));
        populate(e);
        QString first, second, albumId;
        {
            Library *lib = make(e);
            lib->scanSync();
            first = lib->photos()[0].path;
            second = lib->photos()[1].path;
            lib->setFavorite(first, true);
            albumId = lib->createAlbum(QStringLiteral("  Holiday "), {second});
            lib->addToAlbum(albumId, {first, second}); // second is not added twice
            QCOMPARE(lib->albumPaths(albumId).size(), 2);
            QCOMPARE(lib->albumName(albumId), QStringLiteral("Holiday"));
            lib->setEdit(second, 1, 0, 0, 0.5, 0.5, true);
            delete lib;
        }
        Library *lib = make(e);
        lib->scanSync();
        QVERIFY(lib->isFavorite(first));
        QVERIFY(!lib->isFavorite(second));
        QCOMPARE(lib->albumPaths(albumId).size(), 2);
        QCOMPARE(lib->albums().size(), 1);
        QCOMPARE(lib->albums()[0].toMap().value(QStringLiteral("count")).toInt(), 2);
        QCOMPARE(lib->edit(second).value(QStringLiteral("rotation")).toInt(), 1);
        QVERIFY(lib->edit(second).value(QStringLiteral("enhance")).toBool());
        lib->renameAlbum(albumId, QStringLiteral("Summer"));
        lib->removeFromAlbum(albumId, {first});
        QCOMPARE(lib->albumPaths(albumId).size(), 1);
        lib->deleteAlbum(albumId);
        QVERIFY(lib->albums().isEmpty());
        lib->revertEdit(second);
        QVERIFY(!lib->edit(second).value(QStringLiteral("edited")).toBool());
    }

    void trashRestorePurge()
    {
        const Env e = env(QStringLiteral("trash"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        const QString victim = lib->photos()[1].path;
        const QString name = QFileInfo(victim).fileName();
        lib->setFavorite(victim, true);
        QCOMPARE(lib->trash({victim}), 1);
        QVERIFY(!QFileInfo::exists(victim));
        QCOMPARE(lib->count(), 2);
        QCOMPARE(lib->deletedCount(), 1);
        QVERIFY(QFileInfo::exists(lib->deleted()[0].path));
        QVERIFY(lib->deleted()[0].path.startsWith(e.trash));
        QCOMPARE(lib->deleted()[0].name, name);
        QVERIFY(lib->isFavorite(victim)); // the favourite mark waits in Recently Deleted

        QCOMPARE(lib->restore({lib->deleted()[0].path}), 1);
        QVERIFY(QFileInfo::exists(victim));
        QCOMPARE(lib->count(), 3);
        QCOMPARE(lib->deletedCount(), 0);
        QCOMPARE(lib->find(victim)->name, name);

        QCOMPARE(lib->trash({victim}), 1);
        const QString inTrash = lib->deleted()[0].path;
        QCOMPARE(lib->purge({inTrash}), 1);
        QVERIFY(!QFileInfo::exists(inTrash));
        QVERIFY(!lib->isFavorite(victim));
        QCOMPARE(lib->deletedCount(), 0);

        // Unknown paths are ignored
        QCOMPARE(lib->trash({QStringLiteral("/nowhere.png")}), 0);
        QCOMPARE(lib->restore({QStringLiteral("/nowhere.png")}), 0);
    }

    void trashExpiresAfterThirtyDays()
    {
        const Env e = env(QStringLiteral("expire"));
        populate(e);
        QDir().mkpath(e.trash);
        makePng(e.trash + QStringLiteral("/old.png"), 10, 10);
        makePng(e.trash + QStringLiteral("/fresh.png"), 10, 10);
        QJsonArray del;
        const auto entry = [&](const QString &file, const QDateTime &when) {
            QJsonObject d;
            d[QStringLiteral("trash")] = e.trash + QLatin1Char('/') + file;
            d[QStringLiteral("orig")] = e.root + QLatin1Char('/') + file;
            d[QStringLiteral("when")] = when.toString(Qt::ISODate);
            del.append(d);
        };
        entry(QStringLiteral("old.png"), QDateTime::currentDateTime().addDays(-31));
        entry(QStringLiteral("fresh.png"), QDateTime::currentDateTime().addDays(-3));
        QJsonObject o;
        o[QStringLiteral("deleted")] = del;
        QFile f(e.state);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QJsonDocument(o).toJson());
        f.close();

        Library *lib = make(e);
        lib->scanSync();
        QCOMPARE(lib->deletedCount(), 2);
        QCOMPARE(lib->purgeExpired(), 1);
        QCOMPARE(lib->deletedCount(), 1);
        QVERIFY(!QFileInfo::exists(e.trash + QStringLiteral("/old.png")));
        QVERIFY(QFileInfo::exists(e.trash + QStringLiteral("/fresh.png")));
        QCOMPARE(lib->daysLeft(e.trash + QStringLiteral("/fresh.png")), 27);
        lib->emptyTrash();
        QCOMPARE(lib->deletedCount(), 0);
        QVERIFY(!QFileInfo::exists(e.trash + QStringLiteral("/fresh.png")));
    }

    void modelFiltersAndSyncsIncrementally()
    {
        const Env e = env(QStringLiteral("model"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        PhotoModel all, favs, camera, album, deleted;
        for (PhotoModel *m : {&all, &favs, &camera, &album, &deleted})
            m->setLibrary(lib);
        favs.setSource(QStringLiteral("favorites"));
        camera.setSource(QStringLiteral("camera"));
        deleted.setSource(QStringLiteral("deleted"));
        const QString albumId = lib->createAlbum(QStringLiteral("A"), {lib->photos()[2].path});
        album.setSource(QStringLiteral("album"));
        album.setAlbumId(albumId);

        QCOMPARE(all.rowCount(), 3);
        QCOMPARE(favs.rowCount(), 0);
        QCOMPARE(camera.rowCount(), 1);
        QCOMPARE(album.rowCount(), 1);
        QCOMPARE(all.get(0, QStringLiteral("photoWidth")).toInt(), 60);

        QSignalSpy ins(&favs, &QAbstractItemModel::rowsInserted);
        QSignalSpy rem(&favs, &QAbstractItemModel::rowsRemoved);
        QSignalSpy reset(&all, &QAbstractItemModel::modelReset);
        lib->setFavorite(lib->photos()[0].path, true);
        lib->setFavorite(lib->photos()[2].path, true);
        QCOMPARE(favs.rowCount(), 2);
        QCOMPARE(ins.count(), 2);
        QVERIFY(all.get(0, QStringLiteral("favorite")).toBool());
        lib->setFavorite(lib->photos()[0].path, false);
        QCOMPARE(favs.rowCount(), 1);
        QCOMPARE(rem.count(), 1);

        const QString gone = lib->photos()[1].path;
        QSignalSpy allRem(&all, &QAbstractItemModel::rowsRemoved);
        lib->trash({gone});
        QCOMPARE(all.rowCount(), 2);
        QCOMPARE(allRem.count(), 1);
        QCOMPARE(allRem.first().at(1).toInt(), 1);
        QCOMPARE(deleted.rowCount(), 1);
        QCOMPARE(reset.count(), 0); // no full reset: grids keep their scroll position
        lib->restore({lib->deleted()[0].path});
        QCOMPARE(all.rowCount(), 3);
        QCOMPARE(all.indexOf(gone), 1);
        QCOMPARE(deleted.rowCount(), 0);

        // Edits change the displayed size and the thumbnail URL
        const QString before = all.get(0, QStringLiteral("thumb")).toString();
        lib->setEdit(all.pathAt(0), 1, 0, 0, 1, 1, false);
        QCOMPARE(all.get(0, QStringLiteral("photoWidth")).toInt(), 80);
        QVERIFY(all.get(0, QStringLiteral("thumb")).toString() != before);
        QVERIFY(all.get(0, QStringLiteral("edited")).toBool());
    }

    void providerScalesAndEdits()
    {
        const Env e = env(QStringLiteral("provider"));
        const QString file = e.root + QStringLiteral("/wide.png");
        makePng(file, 400, 200);
        PhotoImageProvider::clearCache();
        const auto id = [&](const QString &kind, const QString &spec) { return PhotoImageProvider::makeId(kind, spec, file); };

        QImage t = PhotoImageProvider::load(id(QStringLiteral("t"), QStringLiteral("n")), QSize(50, 50));
        QCOMPARE(t.height(), 50); // cover thumbnail: the shorter side matches
        QCOMPARE(t.width(), 100);
        QCOMPARE(PhotoImageProvider::cacheEntries(), 1);
        QCOMPARE(PhotoImageProvider::load(id(QStringLiteral("t"), QStringLiteral("n")), QSize(50, 50)).size(), t.size());
        QCOMPARE(PhotoImageProvider::cacheEntries(), 1);

        QImage f = PhotoImageProvider::load(id(QStringLiteral("f"), QStringLiteral("n")), QSize(100, 100));
        QCOMPARE(f.size(), QSize(100, 50)); // fitted
        QCOMPARE(PhotoImageProvider::load(id(QStringLiteral("f"), QStringLiteral("n")), QSize(0, 0)).size(), QSize(400, 200));
        QCOMPARE(PhotoImageProvider::load(id(QStringLiteral("f"), QStringLiteral("n")), QSize(2000, 2000)).size(), QSize(400, 200)); // never upscaled

        PhotoEdit rot;
        rot.rotation = 1;
        QCOMPARE(PhotoImageProvider::load(id(QStringLiteral("f"), rot.toSpec()), QSize(0, 0)).size(), QSize(200, 400));
        PhotoEdit crop;
        crop.crop = QRectF(0.25, 0, 0.5, 1);
        const QImage c = PhotoImageProvider::load(id(QStringLiteral("f"), crop.toSpec()), QSize(0, 0));
        QCOMPARE(c.size(), QSize(200, 200));
        // The white marker block was in the left quarter, which the crop cut away.
        QCOMPARE(c.pixelColor(2, 2), QColor(Qt::red));

        QVERIFY(PhotoImageProvider::load(QStringLiteral("t/n/") + QString::fromLatin1(QByteArray("/does/not/exist.png").toBase64(QByteArray::Base64UrlEncoding)), QSize(50, 50)).isNull());
        QVERIFY(PhotoImageProvider::load(QStringLiteral("bad id"), QSize(50, 50)).isNull());
    }

    void mockLibraryIsDeterministic()
    {
        Library *lib = Library::make(this);
        lib->configure(true, {}, QString(), QString(), QString());
        lib->scanSync();
        QCOMPARE(lib->count(), MockData::kLiveCount);
        QCOMPARE(lib->deletedCount(), MockData::kDeletedCount);
        QCOMPARE(lib->years().size(), 4);
        QVERIFY(lib->favoritesCount() > 10);
        QCOMPARE(lib->albums().size(), 4);
        QCOMPARE(lib->now(), MockData::now());
        QCOMPARE(lib->photos().first().date.date().year(), 2022);
        QCOMPARE(lib->photos().last().date.date().year(), 2025);
        Library *lib2 = Library::make(this);
        lib2->configure(true, {}, QString(), QString(), QString());
        lib2->scanSync();
        QCOMPARE(lib2->photos().first().path, lib->photos().first().path);
        QCOMPARE(lib2->photos().at(100).date, lib->photos().at(100).date);

        // The painted pictures are independent of size and decoded through the provider.
        const QString p = lib->photos().at(7).path;
        const QImage img = PhotoImageProvider::load(PhotoImageProvider::makeId(QStringLiteral("f"), QStringLiteral("n"), p), QSize(300, 300));
        QVERIFY(!img.isNull());
        QVERIFY(img.width() <= 300 && img.height() <= 300);
        QCOMPARE(lib->dayLabel(MockData::now()), QStringLiteral("Today"));
        QCOMPARE(lib->dayLabel(MockData::now().addDays(-1)), QStringLiteral("Yesterday"));
        QCOMPARE(lib->dayLabel(QDateTime(QDate(2024, 3, 9), QTime(8, 5))), QStringLiteral("9 March 2024"));

        // mock trash never touches the disk
        const QString victim = lib->photos().at(0).path;
        QCOMPARE(lib->trash({victim}), 1);
        QCOMPARE(lib->deletedCount(), MockData::kDeletedCount + 1);
        lib->reset();
        QCOMPARE(lib->deletedCount(), MockData::kDeletedCount);
        QCOMPARE(lib->count(), MockData::kLiveCount);
    }

    void trashKeepsNewFileAtSamePath()
    {
        const Env e = env(QStringLiteral("samepath"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        const QString a = lib->photos()[0].path, b = lib->photos()[1].path;
        QCOMPARE(lib->trash({a}), 1);
        // a new file appears where the trashed one used to live
        makePng(a, 40, 40, Qt::yellow);
        lib->scanSync();
        QVERIFY(lib->find(a));
        QCOMPARE(lib->trash({b}), 1);
        QVERIFY(lib->find(a)); // not swept up by the earlier trash entry
    }

    void staleReferencesArePruned()
    {
        const Env e = env(QStringLiteral("prune"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        const QString p = lib->photos()[0].path;
        lib->setFavorite(p, true);
        const QString album = lib->createAlbum(QStringLiteral("A"), {p});
        QFile::remove(p);
        lib->scanSync();
        QVERIFY(!lib->isFavorite(p));
        QVERIFY(lib->albumPaths(album).isEmpty());
    }

    void failedTrashReportsAndKeepsPhoto()
    {
        const Env e = env(QStringLiteral("failtrash"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        const QString p = lib->photos()[0].path;
        // a read-only trash directory makes the move fail
        QVERIFY(QDir().mkpath(e.trash));
        const auto old = QFile::permissions(e.trash);
        QFile::setPermissions(e.trash, QFileDevice::ReadOwner | QFileDevice::ExeOwner);
        if (QFile::permissions(e.trash) & QFileDevice::WriteOwner)
            QSKIP("cannot make a directory read-only here");
        { QFile probe(e.trash + QStringLiteral("/x")); if (probe.open(QIODevice::WriteOnly)) { probe.close(); probe.remove(); QFile::setPermissions(e.trash, old); QSKIP("running with write access to read-only dirs"); } }
        QSignalSpy spy(lib, &Library::operationFailed);
        QCOMPARE(lib->trash({p}), 0);
        QCOMPARE(spy.count(), 1);
        QVERIFY(lib->find(p));
        QVERIFY(QFileInfo::exists(p));
        QFile::setPermissions(e.trash, old);
    }

    void rescanPicksUpNewFiles()
    {
        const Env e = env(QStringLiteral("rescan"));
        populate(e);
        Library *lib = make(e);
        lib->scanSync();
        QCOMPARE(lib->count(), 3);
        makePng(e.camera + QStringLiteral("/IMG_20250302_100000.png"), 32, 32);
        lib->scanSync();
        QCOMPARE(lib->count(), 4);
        QCOMPARE(lib->cameraCount(), 2);
        QCOMPARE(lib->photos().last().name, QStringLiteral("IMG_20250302_100000.png"));
    }
};

QTEST_MAIN(TstLibrary)
#include "tst_library.moc"
