// SPDX-License-Identifier: GPL-3.0-or-later
// Queue, shuffle, repeat and transport of MusicPlayer (mock engine), and the MPRIS2 mapping.
#include "mpris.h"
#include "musicplayer.h"

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusReply>
#include <QSignalSpy>
#include <QtTest>

namespace {
QVariantMap track(int n, qint64 duration = 10000)
{
    QVariantMap t;
    t["id"] = QStringLiteral("t%1").arg(n);
    t["title"] = QStringLiteral("Song %1").arg(n);
    t["artist"] = QStringLiteral("Artist");
    t["album"] = QStringLiteral("Album");
    t["albumArtist"] = QStringLiteral("Artist");
    t["track"] = n;
    t["duration"] = duration;
    t["art"] = QString();
    t["url"] = QString();
    return t;
}
QVariantList tracks(int n)
{
    QVariantList l;
    for (int i = 1; i <= n; ++i)
        l << track(i);
    return l;
}
QString idOf(const QVariantMap &t) { return t.value("id").toString(); }
}

class TstPlayer : public QObject
{
    Q_OBJECT
    MusicPlayer *p = nullptr;

private Q_SLOTS:
    void init()
    {
        p = new MusicPlayer;
        p->setMock(true);
        QVERIFY(p->mock());
    }
    void cleanup() { delete p; }

    void startsIdle()
    {
        QVERIFY(!p->active());
        QVERIFY(!p->playing());
        QVERIFY(!p->hasNext());
        QCOMPARE(p->queueIndex(), -1);
        p->play();                  // nothing to play: harmless
        p->next();
        p->previous();
        QVERIFY(!p->playing());
    }

    void playTracksStartsAtIndex()
    {
        QSignalSpy cur(p, &MusicPlayer::currentChanged);
        p->playTracks(tracks(5), 2);
        QVERIFY(p->playing());
        QCOMPARE(idOf(p->current()), QStringLiteral("t3"));
        QCOMPARE(p->queueIndex(), 2);
        QCOMPARE(p->duration(), qint64(10000));
        QCOMPARE(p->position(), qint64(0));
        QCOMPARE(p->upNext().size(), 2);
        QVERIFY(p->hasNext());
        QVERIFY(cur.count() >= 1);
        // out-of-range start is clamped
        p->playTracks(tracks(3), 99);
        QCOMPARE(idOf(p->current()), QStringLiteral("t3"));
    }

    void pauseResumeAndSeek()
    {
        p->playTracks(tracks(3));
        p->advance(2500);
        QCOMPARE(p->position(), qint64(2500));
        p->pause();
        QVERIFY(!p->playing());
        p->advance(1000);                       // paused: no progress
        QCOMPARE(p->position(), qint64(2500));
        QSignalSpy seeked(p, &MusicPlayer::seeked);
        p->seek(7000);
        QCOMPARE(p->position(), qint64(7000));
        QCOMPARE(seeked.count(), 1);
        p->seek(99999);                          // clamped to the track
        QCOMPARE(p->position(), qint64(10000));
        p->seek(-5);
        QCOMPARE(p->position(), qint64(0));
        p->toggle();
        QVERIFY(p->playing());
        p->toggle();
        QVERIFY(!p->playing());
    }

    void autoAdvanceAndStopAtEnd()
    {
        p->playTracks(tracks(2));
        p->advance(10000);
        QCOMPARE(idOf(p->current()), QStringLiteral("t2"));
        QVERIFY(p->playing());
        p->advance(10000);                       // end of queue, repeat off: stopped on the last, rewound
        QCOMPARE(idOf(p->current()), QStringLiteral("t2"));
        QVERIFY(!p->playing());
        QCOMPARE(p->position(), qint64(0));
        QVERIFY(!p->hasNext());
        p->play();                               // can play it again
        QVERIFY(p->playing());
    }

    void previousRestartsThenGoesBack()
    {
        p->playTracks(tracks(3), 1);
        p->advance(5000);
        p->previous();                           // more than 3 s in: restart
        QCOMPARE(idOf(p->current()), QStringLiteral("t2"));
        QCOMPARE(p->position(), qint64(0));
        p->advance(1000);
        p->previous();                           // within 3 s: previous track
        QCOMPARE(idOf(p->current()), QStringLiteral("t1"));
        p->previous();                           // first track: just restarts
        QCOMPARE(idOf(p->current()), QStringLiteral("t1"));
        QCOMPARE(p->position(), qint64(0));
    }

    void repeatModes()
    {
        p->playTracks(tracks(2), 1);
        p->setRepeat(MusicPlayer::RepeatOne);
        p->advance(10000);
        QCOMPARE(idOf(p->current()), QStringLiteral("t2"));     // same track again
        QVERIFY(p->playing());
        QCOMPARE(p->position(), qint64(0));
        p->setRepeat(MusicPlayer::RepeatAll);
        QVERIFY(p->hasNext());
        p->next();
        QCOMPARE(idOf(p->current()), QStringLiteral("t1"));     // wrapped
        QVERIFY(p->playing());
        p->cycleRepeat();
        QCOMPARE(p->repeat(), int(MusicPlayer::RepeatOne));
        p->cycleRepeat();
        QCOMPARE(p->repeat(), int(MusicPlayer::RepeatOff));
    }

    void shuffleKeepsCurrentFirstAndPlaysEverythingOnce()
    {
        p->seedRandom(1234);
        p->playTracks(tracks(8), 3);
        p->setShuffle(true);
        QCOMPARE(idOf(p->current()), QStringLiteral("t4"));      // unchanged by turning shuffle on
        QSet<QString> seen{idOf(p->current())};
        QStringList order{idOf(p->current())};
        while (p->hasNext()) {
            p->next();
            order << idOf(p->current());
            seen << idOf(p->current());
        }
        QCOMPARE(seen.size(), 8);                                // each exactly once
        QCOMPARE(order.size(), 8);
        QVERIFY(order != QStringList({"t4", "t5", "t6", "t7", "t8", "t1", "t2", "t3"}));
        // the same seed gives the same order
        MusicPlayer q;
        q.setMock(true);
        q.seedRandom(1234);
        q.playTracks(tracks(8), 3);
        q.setShuffle(true);
        QStringList again{idOf(q.current())};
        while (q.hasNext()) {
            q.next();
            again << idOf(q.current());
        }
        QCOMPARE(again, order);
    }

    void shuffleOffRestoresOrder()
    {
        p->seedRandom(7);
        p->playTracks(tracks(6), 0);
        p->setShuffle(true);
        p->next();
        const QString now = idOf(p->current());
        p->setShuffle(false);
        QCOMPARE(idOf(p->current()), now);
        const int idx = now.mid(1).toInt();                      // t<n> sits at queue index n - 1
        QCOMPARE(p->upNext().size(), 6 - idx);
        if (idx < 6)
            QCOMPARE(idOf(p->upNext().first().toMap()), QStringLiteral("t%1").arg(idx + 1));
    }

    void shuffleTracksTurnsShuffleOn()
    {
        p->seedRandom(99);
        p->shuffleTracks(tracks(10));
        QVERIFY(p->shuffle());
        QVERIFY(p->playing());
        QCOMPARE(p->queue().size(), 10);
    }

    void queueEditing()
    {
        p->playTracks(tracks(3));                // t1 playing, up next t2 t3
        p->enqueueNext(track(10));
        QCOMPARE(idOf(p->upNext().at(0).toMap()), QStringLiteral("t10"));
        p->enqueueLast(track(11));
        QCOMPARE(p->upNext().size(), 4);
        QCOMPARE(idOf(p->upNext().last().toMap()), QStringLiteral("t11"));
        p->moveUpNext(0, 2);                     // t10 moves behind t2 t3
        QCOMPARE(idOf(p->upNext().at(2).toMap()), QStringLiteral("t10"));
        p->removeUpNext(0);                      // drop t2
        QCOMPARE(p->upNext().size(), 3);
        QCOMPARE(idOf(p->upNext().at(0).toMap()), QStringLiteral("t3"));
        QCOMPARE(idOf(p->current()), QStringLiteral("t1"));      // current is unaffected by index shifts
        p->jumpToUpNext(1);                      // t10
        QCOMPARE(idOf(p->current()), QStringLiteral("t10"));
        QVERIFY(p->playing());
        QCOMPARE(p->upNext().size(), 1);         // only t11 left after it; t3 was skipped over but remains behind us
        p->clearUpNext();
        QCOMPARE(p->upNext().size(), 0);
        QCOMPARE(p->queue().size(), 1);
        QCOMPARE(idOf(p->current()), QStringLiteral("t10"));
        // bad indexes are ignored
        p->removeUpNext(5);
        p->moveUpNext(3, 4);
        p->jumpToUpNext(-1);
        QCOMPARE(idOf(p->current()), QStringLiteral("t10"));
    }

    void enqueueOnEmptyStartsPlayback()
    {
        p->enqueueNext(track(1));
        QVERIFY(p->playing());
        QCOMPARE(idOf(p->current()), QStringLiteral("t1"));
    }

    void removingEarlierQueueEntryKeepsCurrent()
    {
        p->playTracks(tracks(5), 3);             // t4 playing; t1..t3 are behind us in queue order
        p->setShuffle(true);                     // now everything else is "up next"
        const int before = p->upNext().size();
        const QVariantMap first = p->upNext().first().toMap();
        p->removeUpNext(0);
        QCOMPARE(p->upNext().size(), before - 1);
        QCOMPARE(idOf(p->current()), QStringLiteral("t4"));
        for (const QVariant &v : p->upNext())
            QVERIFY(idOf(v.toMap()) != idOf(first));
    }

    void volumeIsClamped()
    {
        p->setVolume(1.7);
        QCOMPARE(p->volume(), 1.0);
        p->setVolume(-1);
        QCOMPARE(p->volume(), 0.0);
        p->setVolume(0.25);
        QCOMPARE(p->volume(), 0.25);
    }

    void stopClearsEverything()
    {
        p->playTracks(tracks(3));
        p->stop();
        QVERIFY(!p->active());
        QVERIFY(p->queue().isEmpty());
        QVERIFY(!p->playing());
    }

    // ---------------------------------------------------------------- MPRIS

    void mprisMetadata()
    {
        QVariantMap t = track(7, 215000);
        t["art"] = QStringLiteral("file:///tmp/c.jpg");
        t["url"] = QStringLiteral("file:///music/a.flac");
        const QVariantMap m = MprisService::metadataFor(t, 215000);
        QCOMPARE(m.value("mpris:length").toLongLong(), qlonglong(215000000));
        QCOMPARE(m.value("xesam:title").toString(), QStringLiteral("Song 7"));
        QCOMPARE(m.value("xesam:artist").toStringList(), QStringList{QStringLiteral("Artist")});
        QCOMPARE(m.value("mpris:artUrl").toString(), QStringLiteral("file:///tmp/c.jpg"));
        QCOMPARE(m.value("xesam:url").toString(), QStringLiteral("file:///music/a.flac"));
        QCOMPARE(m.value("xesam:trackNumber").toInt(), 7);
        QCOMPARE(m.value("mpris:trackid").value<QDBusObjectPath>().path(), QStringLiteral("/org/tessera/Music/track/t7"));
        // Hostile ids still make a valid object path.
        QVariantMap odd = track(1);
        odd["id"] = QStringLiteral("a/b c-d");
        QVERIFY(!MprisService::metadataFor(odd, 1).value("mpris:trackid").value<QDBusObjectPath>().path().contains(QLatin1Char(' ')));
        // nothing playing
        const QVariantMap none = MprisService::metadataFor({}, 0);
        QCOMPARE(none.size(), 1);
        QCOMPARE(none.value("mpris:trackid").value<QDBusObjectPath>().path(), QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack"));
    }

    void mprisStatusMapping()
    {
        QCOMPARE(MprisService::statusFor(false, false), QStringLiteral("Stopped"));
        QCOMPARE(MprisService::statusFor(true, false), QStringLiteral("Paused"));
        QCOMPARE(MprisService::statusFor(true, true), QStringLiteral("Playing"));
        QCOMPARE(MprisService::loopFor(MusicPlayer::RepeatOff), QStringLiteral("None"));
        QCOMPARE(MprisService::loopFor(MusicPlayer::RepeatAll), QStringLiteral("Playlist"));
        QCOMPARE(MprisService::loopFor(MusicPlayer::RepeatOne), QStringLiteral("Track"));
        for (int r = 0; r < 3; ++r)
            QCOMPARE(MprisService::repeatFor(MprisService::loopFor(r)), r);
    }

    void mprisAdaptorDrivesPlayer()
    {
        auto *svc = new MprisService(p);                  // owned by the player
        MprisPlayerAdaptor a(svc);
        QCOMPARE(a.playbackStatus(), QStringLiteral("Stopped"));
        QVERIFY(!a.canPlay());
        QVERIFY(a.canControl());
        p->playTracks(tracks(3));
        QCOMPARE(a.playbackStatus(), QStringLiteral("Playing"));
        QVERIFY(a.canGoNext());
        QVERIFY(a.canSeek());
        QCOMPARE(a.metadata().value("xesam:title").toString(), QStringLiteral("Song 1"));
        a.Pause();
        QCOMPARE(a.playbackStatus(), QStringLiteral("Paused"));
        a.PlayPause();
        QCOMPARE(a.playbackStatus(), QStringLiteral("Playing"));
        a.Next();
        QCOMPARE(a.metadata().value("xesam:title").toString(), QStringLiteral("Song 2"));
        a.Seek(4'000'000);                       // +4 s in microseconds
        QCOMPARE(a.position(), qlonglong(4'000'000));
        a.Seek(-1'000'000);
        QCOMPARE(a.position(), qlonglong(3'000'000));
        a.SetPosition(QDBusObjectPath(QStringLiteral("/wrong/track")), 8'000'000);   // other track: ignored
        QCOMPARE(a.position(), qlonglong(3'000'000));
        a.SetPosition(a.metadata().value("mpris:trackid").value<QDBusObjectPath>(), 8'000'000);
        QCOMPARE(a.position(), qlonglong(8'000'000));
        a.setShuffle(true);
        QVERIFY(p->shuffle());
        a.setLoopStatus(QStringLiteral("Track"));
        QCOMPARE(p->repeat(), int(MusicPlayer::RepeatOne));
        a.setVolume(0.5);
        QCOMPARE(p->volume(), 0.5);
        a.Previous();                            // 8 s in: restarts
        QCOMPARE(a.position(), qlonglong(0));
        a.Stop();
        QCOMPARE(a.playbackStatus(), QStringLiteral("Paused"));
    }

    // With a session bus around (a desktop, or `dbus-run-session ctest`), talk to the real service.
    void mprisOverTheBus()
    {
        if (!QDBusConnection::sessionBus().isConnected())
            QSKIP("no session bus");
        auto *svc = new MprisService(p);
        if (!svc->start())
            QSKIP("could not register the MPRIS name on this bus");
        p->playTracks(tracks(3));
        QDBusInterface player(MprisService::kService, MprisService::kPath, QStringLiteral("org.mpris.MediaPlayer2.Player"));
        QVERIFY(player.isValid());
        QCOMPARE(player.property("PlaybackStatus").toString(), QStringLiteral("Playing"));
        const QVariantMap md = qdbus_cast<QVariantMap>(player.property("Metadata"));
        QCOMPARE(md.value("xesam:title").toString(), QStringLiteral("Song 1"));
        QDBusReply<void> r = player.call(QStringLiteral("Pause"));
        QVERIFY(r.isValid());
        QVERIFY(!p->playing());
        player.call(QStringLiteral("Next"));
        QCOMPARE(idOf(p->current()), QStringLiteral("t2"));
        QDBusInterface root(MprisService::kService, MprisService::kPath, QStringLiteral("org.mpris.MediaPlayer2"));
        QCOMPARE(root.property("Identity").toString(), QStringLiteral("Music"));
        QCOMPARE(root.property("DesktopEntry").toString(), QStringLiteral("org.tessera.Music"));
    }
};

QTEST_MAIN(TstPlayer)
#include "tst_player.moc"
