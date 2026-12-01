// SPDX-License-Identifier: GPL-3.0-or-later
#include "tagreader.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStringDecoder>
#include <QStringList>

namespace {

quint32 be32(const uchar *p) { return (quint32(p[0]) << 24) | (quint32(p[1]) << 16) | (quint32(p[2]) << 8) | p[3]; }
quint32 le32(const uchar *p) { return (quint32(p[3]) << 24) | (quint32(p[2]) << 16) | (quint32(p[1]) << 8) | p[0]; }
quint32 synchsafe(const uchar *p) { return (quint32(p[0] & 0x7f) << 21) | (quint32(p[1] & 0x7f) << 14) | (quint32(p[2] & 0x7f) << 7) | (p[3] & 0x7f); }
const uchar *u(const QByteArray &b, qsizetype off = 0) { return reinterpret_cast<const uchar *>(b.constData()) + off; }

int leadingInt(const QString &s)
{
    int i = 0;
    while (i < s.size() && s[i].isSpace())
        ++i;
    int n = 0, digits = 0;
    while (i < s.size() && s[i].isDigit() && digits < 9) {
        n = n * 10 + s[i].digitValue();
        ++i;
        ++digits;
    }
    return n;
}

QString cleaned(QString s)
{
    s.replace(QChar(0), QString());
    return s.trimmed();
}

// ---------------------------------------------------------------- ID3

QString id3Text(const QByteArray &data, int encoding)
{
    switch (encoding) {
    case 1: // UTF-16 with BOM
    case 2: { // UTF-16BE
        if (encoding == 1 && data.size() >= 2) {
            const uchar b0 = uchar(data[0]), b1 = uchar(data[1]);
            if (b0 == 0xFF && b1 == 0xFE)
                return cleaned(QStringDecoder(QStringDecoder::Utf16LE).decode(data.mid(2)));
            if (b0 == 0xFE && b1 == 0xFF)
                return cleaned(QStringDecoder(QStringDecoder::Utf16BE).decode(data.mid(2)));
        }
        return cleaned(QStringDecoder(encoding == 2 ? QStringDecoder::Utf16BE : QStringDecoder::Utf16LE).decode(data));
    }
    case 3:
        return cleaned(QString::fromUtf8(data));
    default:
        return cleaned(QString::fromLatin1(data));
    }
}

// Text of a T??? frame (first value if several).
QString id3FrameText(const QByteArray &body)
{
    if (body.isEmpty())
        return {};
    QByteArray text = body.mid(1);
    const int enc = uchar(body[0]);
    // Multiple values are separated by NUL (double NUL for UTF-16); keep the first.
    if (enc == 1 || enc == 2) {
        for (qsizetype i = 2; i + 1 < text.size(); i += 2)
            if (text[i] == 0 && text[i + 1] == 0) {
                text.truncate(i);
                break;
            }
    } else {
        const qsizetype z = text.indexOf('\0');
        if (z >= 0)
            text.truncate(z);
    }
    return id3Text(text, enc);
}

void id3Picture(const QByteArray &body, bool v22, TagInfo &t)
{
    if (body.size() < 6 || !t.cover.isEmpty())
        return;
    const int enc = uchar(body[0]);
    qsizetype p = 1;
    QString mime;
    if (v22) {
        const QByteArray fmt = body.mid(1, 3).toUpper();
        mime = fmt == "PNG" ? QStringLiteral("image/png") : QStringLiteral("image/jpeg");
        p = 4;
    } else {
        const qsizetype z = body.indexOf('\0', 1);
        if (z < 0)
            return;
        mime = QString::fromLatin1(body.mid(1, z - 1));
        p = z + 1;
    }
    ++p; // picture type
    // description, terminated per encoding
    if (enc == 1 || enc == 2) {
        while (p + 1 < body.size() && !(body[p] == 0 && body[p + 1] == 0))
            p += 2;
        p += 2;
    } else {
        const qsizetype z = body.indexOf('\0', p);
        if (z < 0)
            return;
        p = z + 1;
    }
    if (p >= body.size())
        return;
    t.cover = body.mid(p);
    if (mime.isEmpty() || mime == QLatin1String("image/jpg"))
        mime = QStringLiteral("image/jpeg");
    t.coverMime = mime.toLower();
}

// MPEG audio duration: Xing/Info frame count, else constant-bitrate estimate.
qint64 mpegDuration(QFile &f, qint64 audioStart)
{
    static const int br1[3][16] = {
        {0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0},
        {0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0},
        {0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0}};
    static const int br2[3][16] = {
        {0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0},
        {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0},
        {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0}};
    static const int rates[3][3] = {{44100, 48000, 32000}, {22050, 24000, 16000}, {11025, 12000, 8000}};
    if (!f.seek(audioStart))
        return 0;
    const QByteArray buf = f.read(8192);
    for (qsizetype i = 0; i + 4 < buf.size(); ++i) {
        const uchar *h = u(buf, i);
        if (h[0] != 0xFF || (h[1] & 0xE0) != 0xE0)
            continue;
        const int ver = (h[1] >> 3) & 3;     // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
        const int layer = (h[1] >> 1) & 3;   // 1 = layer III
        const int bri = h[2] >> 4, sri = (h[2] >> 2) & 3;
        if (ver == 1 || layer == 0 || bri == 0 || bri == 15 || sri == 3)
            continue;
        const int vi = ver == 3 ? 0 : ver == 2 ? 1 : 2;
        const int li = 3 - layer;            // 0 = layer I
        const int bitrate = (ver == 3 ? br1[li][bri] : br2[li][bri]) * 1000;
        const int rate = rates[vi][sri];
        const int samplesPerFrame = layer == 3 ? 384 : (layer == 2 ? 1152 : (ver == 3 ? 1152 : 576));
        const int chanMode = h[3] >> 6;
        const int sideInfo = ver == 3 ? (chanMode == 3 ? 17 : 32) : (chanMode == 3 ? 9 : 17);
        const qsizetype x = i + 4 + sideInfo;
        if (x + 12 <= buf.size() && (buf.mid(x, 4) == "Xing" || buf.mid(x, 4) == "Info")) {
            const quint32 flags = be32(u(buf, x + 4));
            if (flags & 1) {
                const quint32 frames = be32(u(buf, x + 8));
                return qint64(frames) * samplesPerFrame * 1000 / rate;
            }
        }
        if (bitrate <= 0)
            return 0;
        return (f.size() - audioStart) * 8 * 1000 / bitrate;
    }
    return 0;
}

bool readId3(QFile &f, TagInfo &t)
{
    f.seek(0);
    const QByteArray head = f.read(10);
    qint64 audioStart = 0;
    if (head.size() == 10 && head.startsWith("ID3")) {
        const int ver = uchar(head[3]);
        const quint32 size = synchsafe(u(head, 6));
        const bool v22 = ver == 2;
        const QByteArray tag = f.read(qMin<qint64>(size, 32 * 1024 * 1024));
        audioStart = 10 + qint64(size);
        const bool extHeader = (uchar(head[5]) & 0x40) && ver >= 3;
        qsizetype p = 0;
        if (extHeader && tag.size() >= 4)
            p = ver == 4 ? qsizetype(synchsafe(u(tag))) : qsizetype(be32(u(tag)) + 4);
        const int idLen = v22 ? 3 : 4, hdrLen = v22 ? 6 : 10;
        while (p + hdrLen <= tag.size() && tag[p] != 0) {
            const QByteArray id = tag.mid(p, idLen);
            quint32 fsize;
            if (v22)
                fsize = (quint32(uchar(tag[p + 3])) << 16) | (quint32(uchar(tag[p + 4])) << 8) | uchar(tag[p + 5]);
            else
                fsize = ver == 4 ? synchsafe(u(tag, p + 4)) : be32(u(tag, p + 4));
            p += hdrLen;
            if (qsizetype(fsize) > tag.size() - p)
                break;
            const QByteArray body = tag.mid(p, fsize);
            p += fsize;
            if (id == "TIT2" || id == "TT2") t.title = id3FrameText(body);
            else if (id == "TPE1" || id == "TP1") t.artist = id3FrameText(body);
            else if (id == "TALB" || id == "TAL") t.album = id3FrameText(body);
            else if (id == "TPE2" || id == "TP2") t.albumArtist = id3FrameText(body);
            else if (id == "TRCK" || id == "TRK") t.track = leadingInt(id3FrameText(body));
            else if (id == "TPOS" || id == "TPA") t.disc = leadingInt(id3FrameText(body));
            else if (id == "TDRC" || id == "TYER" || id == "TYE") { if (!t.year) t.year = leadingInt(id3FrameText(body)); }
            else if (id == "TLEN" || id == "TLE") t.durationMs = leadingInt(id3FrameText(body));
            else if (id == "APIC" || id == "PIC") id3Picture(body, v22, t);
        }
        t.ok = true;
    } else if (f.size() >= 128) {
        // ID3v1 at the end
        f.seek(f.size() - 128);
        const QByteArray v1 = f.read(128);
        if (v1.startsWith("TAG")) {
            t.title = cleaned(QString::fromLatin1(v1.mid(3, 30)));
            t.artist = cleaned(QString::fromLatin1(v1.mid(33, 30)));
            t.album = cleaned(QString::fromLatin1(v1.mid(63, 30)));
            t.year = leadingInt(QString::fromLatin1(v1.mid(93, 4)));
            if (v1[125] == 0 && v1[126] != 0)
                t.track = uchar(v1[126]);
            t.ok = true;
        }
    }
    if (!t.durationMs)
        t.durationMs = mpegDuration(f, audioStart);
    return t.ok;
}

// ---------------------------------------------------------------- Vorbis comments (FLAC, Ogg)

void applyComment(TagInfo &t, const QString &key, const QString &val)
{
    const QString k = key.toUpper();
    if (k == QLatin1String("TITLE")) t.title = cleaned(val);
    else if (k == QLatin1String("ARTIST")) { if (t.artist.isEmpty()) t.artist = cleaned(val); }
    else if (k == QLatin1String("ALBUM")) t.album = cleaned(val);
    else if (k == QLatin1String("ALBUMARTIST")) t.albumArtist = cleaned(val);
    else if (k == QLatin1String("TRACKNUMBER")) t.track = leadingInt(val);
    else if (k == QLatin1String("DISCNUMBER")) t.disc = leadingInt(val);
    else if (k == QLatin1String("DATE") || k == QLatin1String("YEAR")) { if (!t.year) t.year = leadingInt(val); }
}

void parseVorbisComments(const QByteArray &b, TagInfo &t)
{
    if (b.size() < 8)
        return;
    const quint32 vlen = le32(u(b));
    qsizetype p = 4 + qsizetype(vlen);
    if (p + 4 > b.size())
        return;
    const quint32 n = le32(u(b, p));
    p += 4;
    for (quint32 i = 0; i < n && p + 4 <= b.size(); ++i) {
        const quint32 len = le32(u(b, p));
        p += 4;
        if (qsizetype(len) > b.size() - p)
            break;
        const QString s = QString::fromUtf8(b.mid(p, len));
        p += len;
        const qsizetype eq = s.indexOf(QLatin1Char('='));
        if (eq > 0)
            applyComment(t, s.left(eq), s.mid(eq + 1));
    }
}

void flacPicture(const QByteArray &b, TagInfo &t)
{
    if (b.size() < 32 || !t.cover.isEmpty())
        return;
    qsizetype p = 4; // picture type
    auto rd = [&](quint32 &v) {
        if (p + 4 > b.size())
            return false;
        v = be32(u(b, p));
        p += 4;
        return true;
    };
    quint32 mlen;
    if (!rd(mlen) || qsizetype(mlen) > b.size() - p)
        return;
    t.coverMime = QString::fromLatin1(b.mid(p, mlen)).toLower();
    p += mlen;
    quint32 dlen;
    if (!rd(dlen) || qsizetype(dlen) > b.size() - p)
        return;
    p += dlen + 16; // description, width, height, depth, colours
    quint32 len;
    if (p > b.size() || !rd(len) || qsizetype(len) > b.size() - p)
        return;
    t.cover = b.mid(p, len);
}

bool readFlac(QFile &f, TagInfo &t)
{
    f.seek(0);
    if (f.read(4) != "fLaC")
        return false;
    for (int guard = 0; guard < 64; ++guard) {
        const QByteArray h = f.read(4);
        if (h.size() < 4)
            break;
        const bool last = uchar(h[0]) & 0x80;
        const int type = uchar(h[0]) & 0x7f;
        const quint32 len = (quint32(uchar(h[1])) << 16) | (quint32(uchar(h[2])) << 8) | uchar(h[3]);
        if (len > 32u * 1024 * 1024)
            break;
        const QByteArray body = f.read(len);
        if (type == 0 && body.size() >= 18) {
            const quint64 packed = (quint64(be32(u(body, 10))) << 32) | be32(u(body, 14));
            const quint64 rate = packed >> 44;
            const quint64 samples = packed & 0xFFFFFFFFFULL;
            if (rate)
                t.durationMs = qint64(samples * 1000 / rate);
        } else if (type == 4) {
            parseVorbisComments(body, t);
        } else if (type == 6) {
            flacPicture(body, t);
        }
        if (last)
            break;
    }
    t.ok = true;
    return true;
}

bool readOgg(QFile &f, TagInfo &t)
{
    f.seek(0);
    const QByteArray b = f.read(256 * 1024);
    if (!b.startsWith("OggS"))
        return false;
    qsizetype p = b.indexOf("\x03vorbis");
    qsizetype skip = 7;
    if (p < 0) {
        p = b.indexOf("OpusTags");
        skip = 8;
    }
    t.ok = true;
    if (p < 0)
        return true;
    // Comment packets can span pages; for the small tags seen in practice the first pages suffice.
    parseVorbisComments(b.mid(p + skip), t);
    return true;
}

// ---------------------------------------------------------------- MP4

struct Atom {
    QByteArray type;
    qint64 start;
    qint64 dataStart;
    qint64 end;
};

bool nextAtom(QFile &f, qint64 pos, qint64 limit, Atom &a)
{
    if (pos + 8 > limit || !f.seek(pos))
        return false;
    const QByteArray h = f.read(8);
    if (h.size() < 8)
        return false;
    qint64 size = be32(u(h));
    qint64 hdr = 8;
    if (size == 1) {
        const QByteArray ext = f.read(8);
        if (ext.size() < 8)
            return false;
        size = (qint64(be32(u(ext))) << 32) | be32(u(ext, 4));
        hdr = 16;
    } else if (size == 0) {
        size = limit - pos;
    }
    if (size < hdr || pos + size > limit)
        return false;
    a = {h.mid(4, 4), pos, pos + hdr, pos + size};
    return true;
}

QString mp4String(QFile &f, const Atom &item)
{
    Atom d;
    for (qint64 p = item.dataStart; nextAtom(f, p, item.end, d); p = d.end) {
        if (d.type == "data") {
            f.seek(d.dataStart + 8);
            return cleaned(QString::fromUtf8(f.read(d.end - d.dataStart - 8)));
        }
    }
    return {};
}

void readIlst(QFile &f, const Atom &ilst, TagInfo &t)
{
    const QByteArray nam = QByteArray("\xA9") + "nam", art = QByteArray("\xA9") + "ART",
                     alb = QByteArray("\xA9") + "alb", day = QByteArray("\xA9") + "day";
    Atom it;
    for (qint64 p = ilst.dataStart; nextAtom(f, p, ilst.end, it); p = it.end) {
        const QByteArray &ty = it.type;
        if (ty == nam) t.title = mp4String(f, it);
        else if (ty == art) t.artist = mp4String(f, it);
        else if (ty == alb) t.album = mp4String(f, it);
        else if (ty == "aART") t.albumArtist = mp4String(f, it);
        else if (ty == day) t.year = leadingInt(mp4String(f, it));
        else if (ty == "trkn" || ty == "disk") {
            Atom d;
            for (qint64 q = it.dataStart; nextAtom(f, q, it.end, d); q = d.end)
                if (d.type == "data") {
                    f.seek(d.dataStart + 8);
                    const QByteArray v = f.read(6);
                    if (v.size() >= 4) {
                        const int n = (uchar(v[2]) << 8) | uchar(v[3]);
                        (ty == "trkn" ? t.track : t.disc) = n;
                    }
                }
        } else if (ty == "covr") {
            Atom d;
            for (qint64 q = it.dataStart; nextAtom(f, q, it.end, d); q = d.end)
                if (d.type == "data" && t.cover.isEmpty()) {
                    f.seek(d.dataStart);
                    const QByteArray v = f.read(4);
                    f.seek(d.dataStart + 8);
                    t.cover = f.read(d.end - d.dataStart - 8);
                    t.coverMime = (v.size() == 4 && be32(u(v)) == 14) ? QStringLiteral("image/png") : QStringLiteral("image/jpeg");
                }
        }
    }
}

bool readMp4(QFile &f, TagInfo &t)
{
    Atom ftyp;
    if (!nextAtom(f, 0, f.size(), ftyp) || ftyp.type != "ftyp")
        return false;
    Atom top;
    for (qint64 p = 0; nextAtom(f, p, f.size(), top); p = top.end) {
        if (top.type != "moov")
            continue;
        Atom a;
        for (qint64 q = top.dataStart; nextAtom(f, q, top.end, a); q = a.end) {
            if (a.type == "mvhd") {
                f.seek(a.dataStart);
                const QByteArray v = f.read(32);
                if (v.size() >= 20) {
                    if (uchar(v[0]) == 1 && v.size() >= 32) {
                        const quint64 ts = be32(u(v, 20));
                        const quint64 dur = (quint64(be32(u(v, 24))) << 32) | be32(u(v, 28));
                        if (ts)
                            t.durationMs = qint64(dur * 1000 / ts);
                    } else {
                        const quint32 ts = be32(u(v, 12)), dur = be32(u(v, 16));
                        if (ts)
                            t.durationMs = qint64(dur) * 1000 / ts;
                    }
                }
            } else if (a.type == "udta") {
                Atom meta;
                for (qint64 r = a.dataStart; nextAtom(f, r, a.end, meta); r = meta.end) {
                    if (meta.type != "meta")
                        continue;
                    Atom il;
                    for (qint64 s = meta.dataStart + 4; nextAtom(f, s, meta.end, il); s = il.end)
                        if (il.type == "ilst")
                            readIlst(f, il, t);
                }
            }
        }
    }
    t.ok = true;
    return true;
}

} // namespace

namespace TagReader {

bool isAudioFile(const QString &path)
{
    static const QStringList exts = {QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("ogg"),
                                     QStringLiteral("oga"), QStringLiteral("opus"), QStringLiteral("m4a"),
                                     QStringLiteral("aac"), QStringLiteral("wav"), QStringLiteral("mp4"),
                                     QStringLiteral("wma")};
    return exts.contains(QFileInfo(path).suffix().toLower());
}

TagInfo read(const QString &path)
{
    TagInfo t;
    QFile f(path);
    if (f.open(QIODevice::ReadOnly)) {
        f.seek(0);
        const QByteArray magic = f.read(4);
        // Sniff by content: extensions lie.
        if (magic == "fLaC")
            readFlac(f, t);
        else if (magic == "OggS")
            readOgg(f, t);
        else if (!readMp4(f, t))
            readId3(f, t);
    }
    fillFromPath(t, path);
    return t;
}

void fillFromPath(TagInfo &t, const QString &path)
{
    const QFileInfo fi(path);
    if (t.title.isEmpty()) {
        QString base = fi.completeBaseName();
        // "03 - Title", "03. Title", "03 Title"
        int i = 0;
        while (i < base.size() && base[i].isDigit())
            ++i;
        if (i > 0 && i <= 3 && i < base.size()) {
            int j = i;
            while (j < base.size() && (base[j] == QLatin1Char('-') || base[j] == QLatin1Char('.') || base[j] == QLatin1Char('_') || base[j].isSpace()))
                ++j;
            if (j > i && j < base.size()) {
                if (!t.track)
                    t.track = base.left(i).toInt();
                base = base.mid(j);
            }
        }
        t.title = base.replace(QLatin1Char('_'), QLatin1Char(' ')).trimmed();
    }
    const QDir dir = fi.dir();
    if (t.album.isEmpty())
        t.album = (dir.isRoot() || dir.dirName().isEmpty()) ? QStringLiteral("Unknown Album") : dir.dirName();
    if (t.artist.isEmpty()) {
        if (!t.albumArtist.isEmpty()) {
            t.artist = t.albumArtist;
        } else {
            QDir up = dir;
            up.cdUp();
            const QString n = up.dirName();
            t.artist = (up.isRoot() || n.isEmpty() || n == QLatin1String("Music")) ? QStringLiteral("Unknown Artist") : n;
        }
    }
}

} // namespace TagReader
