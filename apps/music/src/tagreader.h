// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>

// What the library needs to know about one audio file.
struct TagInfo {
    QString title;
    QString artist;
    QString album;
    QString albumArtist;
    int track = 0;
    int disc = 0;
    int year = 0;
    qint64 durationMs = 0;      // 0 when it cannot be told from the container
    QByteArray cover;           // embedded picture (JPEG/PNG bytes), may be empty
    QString coverMime;
    bool ok = false;            // a known container was recognised
};

// Small dependency-free tag reader: ID3v2.2/2.3/2.4 (+ID3v1, MPEG duration), FLAC (Vorbis
// comments, picture, STREAMINFO), Ogg Vorbis/Opus comments, MP4/M4A (ilst, mvhd).
// Missing fields are filled from the path (Artist/Album/NN Title.ext) by `fillFromPath`.
namespace TagReader {
TagInfo read(const QString &path);
void fillFromPath(TagInfo &info, const QString &path);
bool isAudioFile(const QString &path);
}
