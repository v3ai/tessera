// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: Music's MPRIS2 service -> the shell's Media service (what the lock screen and Control
// Center media modules bind to), over a private D-Bus session.
//
// Music is the real MusicPlayer + MprisService (silent engine, as in its own tests); the shell
// side is the real Media singleton in its MPRIS mode. Everything the two QML modules show
// (title, artist, art URL, player name, length, position, canGoNext/Previous) and every control
// they use (playPause, next, previous, seek) goes over the bus.
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QProcess>
#include <QTemporaryDir>
#include <QtTest>

#include "media.h"
#include "mpris.h"
#include "musicplayer.h"

namespace {
QVariantMap track(int n, const QString &art, qint64 durationMs = 215000)
{
    QVariantMap t;
    t["id"] = QStringLiteral("lib/%1 track.flac").arg(n);   // not a valid D-Bus path as it is
    t["title"] = QStringLiteral("Song %1").arg(n);
    t["artist"] = QStringLiteral("The Artist");
    t["album"] = QStringLiteral("An Album");
    t["albumArtist"] = QStringLiteral("The Artist");
    t["track"] = n;
    t["duration"] = durationMs;
    t["art"] = art;
    t["url"] = QStringLiteral("file:///music/%1.flac").arg(n);
    return t;
}
} // namespace

class TstSeamMpris : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QTemporaryDir m_tmp;
    MusicPlayer *m_player = nullptr;
    QString m_art;

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        const QByteArray addr = m_daemon.readLine().trimmed();
        QVERIFY(addr.startsWith("unix:"));
        qputenv("DBUS_SESSION_BUS_ADDRESS", addr);   // what Music (sessionBus()) uses
        qputenv("TESSERA_SESSION_BUS", addr);        // what the shell's Media service uses
        QVERIFY(m_tmp.isValid());
        m_art = m_tmp.path() + QStringLiteral("/cover art.png");   // a space: the URL is percent-escaped
        QImage img(8, 8, QImage::Format_RGB32);
        img.fill(Qt::darkMagenta);
        QVERIFY(img.save(m_art));
    }
    void cleanupTestCase()
    {
        delete m_player;
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void shellSeesNoPlayerBeforeMusicStarts()
    {
        Media *m = Media::instance();
        m->startReal();
        QCOMPARE(m->backend(), QStringLiteral("mpris"));
        QTest::qWait(150);
        QVERIFY(!m->property("hasPlayer").toBool());
    }

    void musicAppearsWithTitleArtAndIdentity()
    {
        // Not mock: the player exports MPRIS (and is then switched to its silent engine).
        QVERIFY(!qEnvironmentVariableIsSet("TESSERA_MOCK"));
        m_player = new MusicPlayer;
        m_player->setMock(true);
        QVERIFY(QDBusConnection::sessionBus().interface()->isServiceRegistered(QStringLiteral("org.mpris.MediaPlayer2.tessera.music")));

        const QString artUrl = QUrl::fromLocalFile(m_art).toString();
        m_player->playTracks({track(1, artUrl), track(2, artUrl), track(3, QString())}, 0);
        QVERIFY(m_player->playing());

        Media *m = Media::instance();
        QTRY_VERIFY_WITH_TIMEOUT(m->property("hasPlayer").toBool(), 5000);
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("Song 1"));
        QCOMPARE(m->property("artist").toString(), QStringLiteral("The Artist"));
        QCOMPARE(m->property("album").toString(), QStringLiteral("An Album"));
        QCOMPARE(m->property("artUrl").toString(), artUrl);
        QCOMPARE(QUrl(m->property("artUrl").toString()).toLocalFile(), m_art);   // the modules decode it to a path
        QCOMPARE(m->property("length").toDouble(), 215.0);
        QTRY_VERIFY(m->property("playing").toBool());
        QVERIFY(m->property("canGoNext").toBool());
        QVERIFY(m->property("canGoPrevious").toBool());
        QTRY_COMPARE(m->property("playerName").toString(), QStringLiteral("Music"));   // Identity, not the bus name
    }

    void playPauseFromTheShellReachesMusic()
    {
        Media *m = Media::instance();
        QVERIFY(m_player->playing());
        m->playPause();                                   // lock screen / Control Center button
        QTRY_VERIFY_WITH_TIMEOUT(!m_player->playing(), 5000);
        QTRY_VERIFY(!m->property("playing").toBool());    // and the state flows back
        m->playPause();
        QTRY_VERIFY_WITH_TIMEOUT(m_player->playing(), 5000);
        QTRY_VERIFY(m->property("playing").toBool());
    }

    void nextAndPreviousUpdateTheShellView()
    {
        Media *m = Media::instance();
        m->next();
        QTRY_COMPARE_WITH_TIMEOUT(m->property("title").toString(), QStringLiteral("Song 2"), 5000);
        QCOMPARE(m_player->current().value("title").toString(), QStringLiteral("Song 2"));
        m->next();
        QTRY_COMPARE_WITH_TIMEOUT(m->property("title").toString(), QStringLiteral("Song 3"), 5000);
        QCOMPARE(m->property("artUrl").toString(), QString());   // a track without art clears the art
        QTRY_VERIFY(!m->property("canGoNext").toBool());          // last track
        m->previous();
        QTRY_COMPARE_WITH_TIMEOUT(m->property("title").toString(), QStringLiteral("Song 2"), 5000);
        QTRY_VERIFY(m->property("canGoNext").toBool());
    }

    void seekFromTheShellMovesMusic()
    {
        Media *m = Media::instance();
        QTRY_VERIFY(m->property("length").toDouble() > 100);
        m->seek(120);
        QTRY_VERIFY_WITH_TIMEOUT(qAbs(m_player->position() - 120000) < 1500, 5000);
        QTRY_VERIFY_WITH_TIMEOUT(qAbs(m->property("position").toDouble() - 120.0) < 2.0, 5000);
    }

    void shellDropsThePlayerWhenMusicQuits()
    {
        Media *m = Media::instance();
        delete m_player;   // Music exits
        m_player = nullptr;
        QDBusConnection::sessionBus().unregisterService(QStringLiteral("org.mpris.MediaPlayer2.tessera.music"));
        QTRY_VERIFY_WITH_TIMEOUT(!m->property("hasPlayer").toBool(), 5000);
        QCOMPARE(m->property("title").toString(), QString());
        m->playPause();   // no player: harmless
    }
};

QTEST_MAIN(TstSeamMpris)
#include "tst_seam_mpris.moc"
