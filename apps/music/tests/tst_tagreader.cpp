// SPDX-License-Identifier: GPL-3.0-or-later
// The tag reader against hand-built ID3 / FLAC / Ogg / MP4 files.
#include "tagreader.h"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

namespace {

QByteArray be32(quint32 v)
{
    QByteArray b(4, 0);
    b[0] = char(v >> 24); b[1] = char(v >> 16); b[2] = char(v >> 8); b[3] = char(v);
    return b;
}
QByteArray le32(quint32 v)
{
    QByteArray b(4, 0);
    b[3] = char(v >> 24); b[2] = char(v >> 16); b[1] = char(v >> 8); b[0] = char(v);
    return b;
}
QByteArray synch(quint32 v)
{
    QByteArray b(4, 0);
    b[0] = char((v >> 21) & 0x7f); b[1] = char((v >> 14) & 0x7f); b[2] = char((v >> 7) & 0x7f); b[3] = char(v & 0x7f);
    return b;
}
QByteArray fake(int n, char c = 'x') { return QByteArray(n, c); }

QByteArray id3Frame(const QByteArray &id, const QByteArray &body, bool v24)
{
    return id + (v24 ? synch(body.size()) : be32(body.size())) + QByteArray(2, 0) + body;
}
QByteArray textFrame(const char *id, const QString &text, bool v24, char enc = 3)
{
    QByteArray body(1, enc);
    if (enc == 1) {
        body += QByteArray("\xFF\xFE", 2);
        body += QByteArray(reinterpret_cast<const char *>(text.utf16()), text.size() * 2);
    } else {
        body += text.toUtf8();
    }
    return id3Frame(id, body, v24);
}
// ID3v2 tag followed by 160000 bytes of "MPEG1 layer III, 128 kbit/s, 44.1 kHz" frames (10 s).
QByteArray id3File(bool v24, const QByteArray &frames)
{
    QByteArray tag = "ID3";
    tag += char(v24 ? 4 : 3);
    tag += QByteArray(2, 0);
    tag += synch(frames.size());
    tag += frames;
    QByteArray audio;
    for (int i = 0; i < 160000 / 417; ++i) {
        audio += QByteArray("\xFF\xFB\x90\x00", 4);
        audio += QByteArray(413, 0);
    }
    return tag + audio;
}

QByteArray atom(const char *type, const QByteArray &payload)
{
    return be32(8 + payload.size()) + QByteArray(type, 4) + payload;
}
QByteArray dataAtom(const QByteArray &payload, quint32 type = 1)
{
    return atom("data", be32(type) + be32(0) + payload);
}

QByteArray vorbisComments(const QStringList &comments)
{
    QByteArray b = le32(5) + "tests";
    b += le32(comments.size());
    for (const QString &c : comments) {
        const QByteArray u = c.toUtf8();
        b += le32(u.size()) + u;
    }
    return b;
}

} // namespace

class TstTagReader : public QObject
{
    Q_OBJECT
    QTemporaryDir dir;

    QString write(const QString &rel, const QByteArray &data)
    {
        const QString p = dir.filePath(rel);
        QDir().mkpath(QFileInfo(p).absolutePath());
        QFile f(p);
        [&] { QVERIFY(f.open(QIODevice::WriteOnly)); }();
        f.write(data);
        return p;
    }

private Q_SLOTS:
    void initTestCase() { QVERIFY(dir.isValid()); }

    void id3v23()
    {
        QByteArray frames = textFrame("TIT2", QStringLiteral("Héllo World"), false)
            + textFrame("TPE1", QStringLiteral("The Band"), false)
            + textFrame("TALB", QStringLiteral("Debut"), false)
            + textFrame("TPE2", QStringLiteral("Various"), false)
            + textFrame("TRCK", QStringLiteral("5/12"), false)
            + textFrame("TPOS", QStringLiteral("2/2"), false)
            + textFrame("TYER", QStringLiteral("1999"), false)
            + id3Frame("APIC", QByteArray(1, 0) + "image/jpeg" + QByteArray(1, 0) + char(3) + "front" + QByteArray(1, 0) + "JPEGDATA", false);
        const TagInfo t = TagReader::read(write("a.mp3", id3File(false, frames)));
        QVERIFY(t.ok);
        QCOMPARE(t.title, QStringLiteral("Héllo World"));
        QCOMPARE(t.artist, QStringLiteral("The Band"));
        QCOMPARE(t.album, QStringLiteral("Debut"));
        QCOMPARE(t.albumArtist, QStringLiteral("Various"));
        QCOMPARE(t.track, 5);
        QCOMPARE(t.disc, 2);
        QCOMPARE(t.year, 1999);
        QCOMPARE(t.cover, QByteArray("JPEGDATA"));
        QCOMPARE(t.coverMime, QStringLiteral("image/jpeg"));
        // 384 frames of 417 bytes at 128 kbit/s: about ten seconds.
        QVERIFY2(qAbs(t.durationMs - 10000) < 400, qPrintable(QString::number(t.durationMs)));
    }

    void id3v24Utf16()
    {
        const QByteArray frames = textFrame("TIT2", QStringLiteral("Zażółć"), true, 1)
            + textFrame("TPE1", QStringLiteral("Artyst"), true, 1)
            + textFrame("TDRC", QStringLiteral("2021-05-04"), true)
            + textFrame("TLEN", QStringLiteral("123456"), true);
        const TagInfo t = TagReader::read(write("b.mp3", id3File(true, frames)));
        QCOMPARE(t.title, QStringLiteral("Zażółć"));
        QCOMPARE(t.artist, QStringLiteral("Artyst"));
        QCOMPARE(t.year, 2021);
        QCOMPARE(t.durationMs, qint64(123456));     // TLEN wins over the estimate
    }

    void id3v1()
    {
        QByteArray tag = "TAG";
        QByteArray title = "Old Song", artist = "Old Band", album = "Old Album";
        tag += title + QByteArray(30 - title.size(), 0) + artist + QByteArray(30 - artist.size(), 0)
            + album + QByteArray(30 - album.size(), 0) + "1987" + QByteArray(28, 0) + char(0) + char(7) + char(0);
        const TagInfo t = TagReader::read(write("c.mp3", QByteArray(500, 0) + tag));
        QVERIFY(t.ok);
        QCOMPARE(t.title, QStringLiteral("Old Song"));
        QCOMPARE(t.artist, QStringLiteral("Old Band"));
        QCOMPARE(t.album, QStringLiteral("Old Album"));
        QCOMPARE(t.year, 1987);
        QCOMPARE(t.track, 7);
    }

    void flac()
    {
        QByteArray info(34, 0);
        // 44100 Hz (20 bits), 441000 samples (36 bits) packed after min/max block and frame sizes
        const quint64 packed = (quint64(44100) << 44) | (quint64(1) << 41) | (quint64(15) << 36) | quint64(441000);
        for (int i = 0; i < 8; ++i)
            info[10 + i] = char((packed >> (56 - 8 * i)) & 0xff);
        const QByteArray vc = vorbisComments({QStringLiteral("TITLE=Flac Song"), QStringLiteral("ARTIST=Lossless"),
                                              QStringLiteral("ALBUM=Bits"), QStringLiteral("TRACKNUMBER=03"), QStringLiteral("DATE=2015-06-01"),
                                              QStringLiteral("albumartist=Group")});
        QByteArray pic = be32(3) + be32(9) + "image/png" + be32(0) + be32(1) + be32(1) + be32(24) + be32(0) + be32(4) + "PNG!";
        auto block = [](int type, bool last, const QByteArray &b) {
            const quint32 len = b.size();
            QByteArray h(4, 0);
            h[0] = char((last ? 0x80 : 0) | type);
            h[1] = char(len >> 16); h[2] = char(len >> 8); h[3] = char(len);
            return h + b;
        };
        const TagInfo t = TagReader::read(write("d.flac", "fLaC" + block(0, false, info) + block(4, false, vc) + block(6, true, pic)));
        QVERIFY(t.ok);
        QCOMPARE(t.title, QStringLiteral("Flac Song"));
        QCOMPARE(t.artist, QStringLiteral("Lossless"));
        QCOMPARE(t.album, QStringLiteral("Bits"));
        QCOMPARE(t.albumArtist, QStringLiteral("Group"));
        QCOMPARE(t.track, 3);
        QCOMPARE(t.year, 2015);
        QCOMPARE(t.durationMs, qint64(10000));
        QCOMPARE(t.cover, QByteArray("PNG!"));
        QCOMPARE(t.coverMime, QStringLiteral("image/png"));
    }

    void ogg()
    {
        const QByteArray data = "OggS" + fake(24, 0) + "\x01vorbis" + fake(20, 1) + "OggS" + fake(20, 0) + "\x03vorbis"
            + vorbisComments({QStringLiteral("TITLE=Ogg Song"), QStringLiteral("ARTIST=Free"), QStringLiteral("ALBUM=Open")}) + "\x01";
        const TagInfo t = TagReader::read(write("e.ogg", data));
        QCOMPARE(t.title, QStringLiteral("Ogg Song"));
        QCOMPARE(t.artist, QStringLiteral("Free"));
        QCOMPARE(t.album, QStringLiteral("Open"));
    }

    void mp4()
    {
        const QByteArray nam = QByteArray("\xA9") + "nam", art = QByteArray("\xA9") + "ART", alb = QByteArray("\xA9") + "alb";
        QByteArray trkn(8, 0);
        trkn[3] = 4;
        const QByteArray ilst = atom("ilst",
            atom(nam.constData(), dataAtom("Aac Song")) + atom(art.constData(), dataAtom("Moov Band"))
            + atom(alb.constData(), dataAtom("Atoms")) + atom("trkn", dataAtom(trkn, 0))
            + atom("covr", dataAtom("JPEGBYTES", 13)));
        QByteArray mvhd(100, 0);
        mvhd.replace(12, 4, be32(1000));
        mvhd.replace(16, 4, be32(215000));
        const QByteArray moov = atom("moov", atom("mvhd", mvhd) + atom("udta", atom("meta", QByteArray(4, 0) + ilst)));
        const TagInfo t = TagReader::read(write("f.m4a", atom("ftyp", QByteArray("M4A \0\0\0\0M4A isom", 16)) + moov + atom("mdat", fake(64))));
        QVERIFY(t.ok);
        QCOMPARE(t.title, QStringLiteral("Aac Song"));
        QCOMPARE(t.artist, QStringLiteral("Moov Band"));
        QCOMPARE(t.album, QStringLiteral("Atoms"));
        QCOMPARE(t.track, 4);
        QCOMPARE(t.durationMs, qint64(215000));
        QCOMPARE(t.cover, QByteArray("JPEGBYTES"));
        QCOMPARE(t.coverMime, QStringLiteral("image/jpeg"));
    }

    void pathFallback()
    {
        const TagInfo t = TagReader::read(write("Some Artist/Some Album/07 - Plain_File.wav", fake(100)));
        QVERIFY(!t.ok);
        QCOMPARE(t.title, QStringLiteral("Plain File"));
        QCOMPARE(t.track, 7);
        QCOMPARE(t.album, QStringLiteral("Some Album"));
        QCOMPARE(t.artist, QStringLiteral("Some Artist"));
    }

    void corruptFilesDoNotCrash()
    {
        // Truncated ID3 frames, giant sizes, junk: must return without reading out of bounds.
        QByteArray evil = QByteArray("ID3\x04\x00\x00", 6) + synch(40) + "TIT2" + synch(0x0FFFFFFF) + QByteArray(2, 0) + fake(20);
        TagReader::read(write("g.mp3", evil));
        TagReader::read(write("h.flac", "fLaC\x04\xFF\xFF\xFF" + fake(10)));
        TagReader::read(write("i.m4a", be32(24) + "ftyp" + fake(12) + be32(0xFFFFFF) + "moov" + fake(8)));
        TagReader::read(write("j.ogg", "OggS\x03vorbis" + le32(0xFFFFFFFF)));
        TagReader::read(dir.filePath("does-not-exist.mp3"));
    }

    void audioExtensions()
    {
        QVERIFY(TagReader::isAudioFile(QStringLiteral("/x/y.MP3")));
        QVERIFY(TagReader::isAudioFile(QStringLiteral("z.opus")));
        QVERIFY(!TagReader::isAudioFile(QStringLiteral("cover.jpg")));
        QVERIFY(!TagReader::isAudioFile(QStringLiteral("notes.txt")));
    }
};

QTEST_GUILESS_MAIN(TstTagReader)
#include "tst_tagreader.moc"
