// SPDX-License-Identifier: GPL-3.0-or-later
// Library scan, grouping, search, cache and playlists; the mock collection.
#include "musiclibrary.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

namespace {
QByteArray synch(quint32 v)
{
    QByteArray b(4, 0);
    b[0] = char((v >> 21) & 0x7f); b[1] = char((v >> 14) & 0x7f); b[2] = char((v >> 7) & 0x7f); b[3] = char(v & 0x7f);
    return b;
}
QByteArray frame(const char *id, const QString &text)
{
    const QByteArray body = QByteArray(1, 3) + text.toUtf8();
    return QByteArray(id) + synch(body.size()) + QByteArray(2, 0) + body;
}
// An mp3 with a v2.4 tag; `art` becomes an APIC frame.
QByteArray song(const QString &title, const QString &artist, const QString &album, int track, int year, const QByteArray &art = {})
{
    QByteArray frames = frame("TIT2", title) + frame("TPE1", artist) + frame("TALB", album)
        + frame("TRCK", QString::number(track)) + frame("TDRC", QString::number(year));
    if (!art.isEmpty()) {
        const QByteArray body = QByteArray(1, 0) + "image/png" + QByteArray(1, 0) + char(3) + QByteArray(1, 0) + art;
        frames += QByteArray("APIC") + synch(body.size()) + QByteArray(2, 0) + body;
    }
    QByteArray f = QByteArray("ID3\x04\x00\x00", 6) + synch(frames.size()) + frames;
    for (int i = 0; i < 100; ++i)
        f += QByteArray("\xFF\xFB\x90\x00", 4) + QByteArray(413, 0);
    return f;
}
}

class TstLibrary : public QObject
{
    Q_OBJECT
    QTemporaryDir music, data;

    void put(const QString &rel, const QByteArray &bytes)
    {
        const QString p = music.filePath(rel);
        QDir().mkpath(QFileInfo(p).absolutePath());
        QFile f(p);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(bytes);
    }
    void fill()
    {
        put("Aurora/Dawn/01 First.mp3", song("First", "Aurora", "Dawn", 1, 2020, "PNGBYTES"));
        put("Aurora/Dawn/02 Second.mp3", song("Second", "Aurora", "Dawn", 2, 2020));
        put("Aurora/Dusk/01 Third.mp3", song("Third", "Aurora", "Dusk", 1, 2022));
        put("The Beta Band/Loop/01 Alpha.mp3", song("Alpha", "The Beta Band", "Loop", 1, 2018));
        put("readme.txt", "not music");
    }
    MusicLibrary *make()
    {
        auto *lib = new MusicLibrary;
        lib->setMock(false);
        lib->setRootPath(music.path());
        lib->setDataDir(data.path());
        return lib;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(music.isValid() && data.isValid());
        fill();
    }

    void scanGroupsAlbumsAndArtists()
    {
        std::unique_ptr<MusicLibrary> lib(make());
        lib->scanNow();
        QCOMPARE(lib->trackCount(), 4);
        QCOMPARE(lib->albums().size(), 3);
        QCOMPARE(lib->artists().size(), 2);
        // "The Beta Band" sorts under B, after Aurora.
        QCOMPARE(lib->artists().at(0).toMap().value("name").toString(), QStringLiteral("Aurora"));
        QCOMPARE(lib->artists().at(1).toMap().value("initial").toString(), QStringLiteral("B"));

        const QVariantMap dawn = [&] {
            for (const QVariant &a : lib->albums())
                if (a.toMap().value("title").toString() == QLatin1String("Dawn"))
                    return a.toMap();
            return QVariantMap();
        }();
        QCOMPARE(dawn.value("trackCount").toInt(), 2);
        QCOMPARE(dawn.value("year").toInt(), 2020);
        const QVariantList tracks = dawn.value("tracks").toList();
        QCOMPARE(tracks.at(0).toMap().value("title").toString(), QStringLiteral("First"));
        QCOMPARE(tracks.at(1).toMap().value("track").toInt(), 2);
        QVERIFY(dawn.value("duration").toLongLong() > 0);
        // cover extracted from the first file's tag and shared by the album
        const QString art = dawn.value("art").toString();
        QVERIFY(art.startsWith(QStringLiteral("file://")));
        QVERIFY(QFileInfo::exists(QUrl(art).toLocalFile()));
        QCOMPARE(tracks.at(1).toMap().value("art").toString(), art);

        QCOMPARE(lib->albumsOfArtist(QStringLiteral("Aurora")).size(), 2);
        // newest first
        QCOMPARE(lib->albumsOfArtist(QStringLiteral("Aurora")).at(0).toMap().value("title").toString(), QStringLiteral("Dusk"));
        QCOMPARE(lib->tracksOfArtist(QStringLiteral("Aurora")).size(), 3);
        // songs are in title order with an index letter
        QCOMPARE(lib->tracks().at(0).toMap().value("title").toString(), QStringLiteral("Alpha"));
        QCOMPARE(lib->tracks().at(0).toMap().value("initial").toString(), QStringLiteral("A"));
        QVERIFY(!lib->trackById(lib->tracks().at(2).toMap().value("id").toString()).isEmpty());
    }

    void cacheIsWrittenAndReused()
    {
        {
            std::unique_ptr<MusicLibrary> lib(make());
            lib->scanNow();
        }
        QVERIFY(QFileInfo::exists(data.filePath("index.json")));
        // Break a file's tags on disk without changing size/mtime semantics: the cache entry wins
        // while size and mtime match, and a rewritten file is rescanned.
        std::unique_ptr<MusicLibrary> lib(make());
        lib->load();   // loads the cache synchronously, then rescans in the background
        QCOMPARE(lib->trackCount(), 4);
        QTRY_VERIFY(!lib->scanning());
        QCOMPARE(lib->trackCount(), 4);
        // add a file
        put("Aurora/Dusk/02 Fourth.mp3", song("Fourth", "Aurora", "Dusk", 2, 2022));
        lib->scanNow();
        QCOMPARE(lib->trackCount(), 5);
        // remove one: it disappears
        QVERIFY(QFile::remove(music.filePath("Aurora/Dusk/02 Fourth.mp3")));
        lib->scanNow();
        QCOMPARE(lib->trackCount(), 4);
    }

    void search()
    {
        std::unique_ptr<MusicLibrary> lib(make());
        lib->scanNow();
        QVariantMap r = lib->search(QStringLiteral("dus"));
        QCOMPARE(r.value("albums").toList().size(), 1);
        QCOMPARE(r.value("songs").toList().size(), 1);          // Third, from the album Dusk
        QCOMPARE(lib->search(QStringLiteral("beta")).value("artists").toList().size(), 1);
        QCOMPARE(lib->search(QStringLiteral("AURORA")).value("songs").toList().size(), 3);   // by artist
        QVERIFY(lib->search(QStringLiteral("zzz")).value("songs").toList().isEmpty());
        QVERIFY(lib->search(QString()).value("songs").toList().isEmpty());
    }

    void playlistsPersist()
    {
        QString id;
        QString first;
        {
            std::unique_ptr<MusicLibrary> lib(make());
            lib->scanNow();
            first = lib->tracks().at(0).toMap().value("id").toString();
            const QString second = lib->tracks().at(1).toMap().value("id").toString();
            QSignalSpy spy(lib.get(), &MusicLibrary::playlistsChanged);
            id = lib->createPlaylist(QStringLiteral("  Road  "), {first});
            QCOMPARE(lib->playlists().size(), 1);
            QCOMPARE(lib->playlistById(id).value("name").toString(), QStringLiteral("Road"));
            lib->addToPlaylist(id, second);
            lib->addToPlaylist(id, QStringLiteral("no-such-track"));      // ignored
            QCOMPARE(lib->playlistTracks(id).size(), 2);
            QCOMPARE(lib->playlistById(id).value("count").toInt(), 2);
            QVERIFY(lib->playlistById(id).value("duration").toLongLong() > 0);
            lib->moveInPlaylist(id, 0, 1);
            QCOMPARE(lib->playlistTracks(id).at(0).toMap().value("id").toString(), second);
            lib->renamePlaylist(id, QStringLiteral("Highway"));
            QVERIFY(spy.count() >= 4);
        }
        {
            std::unique_ptr<MusicLibrary> lib(make());
            lib->load();                                 // cache + playlists from disk
            QCOMPARE(lib->playlists().size(), 1);
            QCOMPARE(lib->playlistById(id).value("name").toString(), QStringLiteral("Highway"));
            QCOMPARE(lib->playlistTracks(id).size(), 2);
            lib->removeFromPlaylist(id, 0);
            QCOMPARE(lib->playlistTracks(id).size(), 1);
            QCOMPARE(lib->playlistTracks(id).at(0).toMap().value("id").toString(), first);
            lib->deletePlaylist(id);
            QVERIFY(lib->playlists().isEmpty());
            QTRY_VERIFY(!lib->scanning());
        }
        {
            std::unique_ptr<MusicLibrary> lib(make());
            lib->load();
            QVERIFY(lib->playlists().isEmpty());
            QTRY_VERIFY(!lib->scanning());
        }
    }

    void emptyRootDoesNothing()
    {
        QTemporaryDir empty, d2;
        MusicLibrary lib;
        lib.setMock(false);
        lib.setRootPath(empty.path());
        lib.setDataDir(d2.path());
        lib.scanNow();
        QCOMPARE(lib.trackCount(), 0);
        QVERIFY(lib.albums().isEmpty());
        lib.setRootPath(QStringLiteral("/definitely/not/here"));
        lib.rescan();                                    // no directory: stays quiet
        QVERIFY(!lib.scanning());
    }

    void mockCollectionIsDeterministic()
    {
        MusicLibrary a, b;
        a.setMock(true);
        b.setMock(true);
        a.load();
        b.load();
        QVERIFY(a.trackCount() > 30);
        QCOMPARE(a.trackCount(), b.trackCount());
        QCOMPARE(a.albums().size(), 8);
        QCOMPARE(a.artists().size(), 5);
        QCOMPARE(a.tracks().at(5).toMap().value("id"), b.tracks().at(5).toMap().value("id"));
        QCOMPARE(a.playlists().size(), 2);
        QCOMPARE(a.playlists().at(0).toMap().value("id"), b.playlists().at(0).toMap().value("id"));
        QVERIFY(a.playlists().at(0).toMap().value("count").toInt() >= 5);
        QVERIFY(!a.scanning());
    }

    void formatting()
    {
        QCOMPARE(MusicLibrary::formatDuration(0), QStringLiteral("0:00"));
        QCOMPARE(MusicLibrary::formatDuration(61000), QStringLiteral("1:01"));
        QCOMPARE(MusicLibrary::formatDuration(3723000), QStringLiteral("1:02:03"));
        QCOMPARE(MusicLibrary::formatDuration(-5), QStringLiteral("0:00"));
        QCOMPARE(MusicLibrary::formatTotal(40 * 60000), QStringLiteral("40 min"));
        QCOMPARE(MusicLibrary::formatTotal(65 * 60000), QStringLiteral("1 hr 5 min"));
        QCOMPARE(MusicLibrary::formatTotal(120 * 60000), QStringLiteral("2 hr"));
    }
};

QTEST_MAIN(TstLibrary)
#include "tst_library.moc"
