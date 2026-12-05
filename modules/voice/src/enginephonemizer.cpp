// SPDX-License-Identifier: GPL-3.0-or-later
#include "enginephonemizer.h"

#include <QDir>
#include <QFileInfo>
#include <QLibrary>
#include <QRegularExpression>

namespace enginephon {

namespace {

// espeak-ng's public C API (speak_lib.h), the few calls we need.
using InitializeFn = int (*)(int output, int buflength, const char *path, int options);
using SetVoiceFn = int (*)(const char *name);
using TextToPhonemesFn = const char *(*)(const void **textptr, int textmode, int phonememode);

constexpr int kOutputSynchronous = 2;   // AUDIO_OUTPUT_SYNCHRONOUS
constexpr int kDontExit = 0x8000;       // espeakINITIALIZE_DONT_EXIT
constexpr int kCharsUtf8 = 1;           // espeakCHARS_UTF8
constexpr int kPhonemesIpa = 0x02;      // IPA names, no separator

struct Lib {
    QLibrary lib;
    InitializeFn init = nullptr;
    SetVoiceFn setVoice = nullptr;
    TextToPhonemesFn toPhonemes = nullptr;
};

Lib &lib()
{
    static Lib l;
    return l;
}

QString findLibrary()
{
    const QString env = qEnvironmentVariable("TESSERA_ESPEAK_LIB");
    if (!env.isEmpty())
        return QFileInfo::exists(env) ? env : QString();
    const QStringList dirs = {QStringLiteral("/usr/lib"), QStringLiteral("/usr/local/lib"),
                              QStringLiteral("/usr/lib64"), QStringLiteral("/lib")};
    for (const QString &d : dirs) {
        for (const QString &n : {QStringLiteral("libespeak-ng.so.1"), QStringLiteral("libespeak-ng.so")}) {
            const QString f = QDir(d).absoluteFilePath(n);
            if (QFileInfo::exists(f))
                return f;
        }
    }
    return {};
}

} // namespace

std::vector<Clause> splitClauses(const QString &text)
{
    std::vector<Clause> out;
    QString cur;
    const int n = int(text.size());
    auto flush = [&](QChar p, bool endsSentence) {
        const QString t = cur.simplified();
        cur.clear();
        if (t.isEmpty() && p.isNull())
            return;
        out.push_back({t, p, endsSentence});
    };
    for (int i = 0; i < n; ++i) {
        const QChar c = text.at(i);
        const bool digitDot = (c == QLatin1Char('.') || c == QLatin1Char(','))
            && i > 0 && i + 1 < n && text.at(i - 1).isDigit() && text.at(i + 1).isDigit();
        if (!digitDot && (c == QLatin1Char('.') || c == QLatin1Char('?') || c == QLatin1Char('!'))) {
            // Runs like "?!" or "..." are one break.
            while (i + 1 < n && (text.at(i + 1) == QLatin1Char('.') || text.at(i + 1) == QLatin1Char('?')
                                 || text.at(i + 1) == QLatin1Char('!')))
                ++i;
            flush(c, true);
        } else if (!digitDot && (c == QLatin1Char(',') || c == QLatin1Char(';') || c == QLatin1Char(':'))) {
            flush(c, false);
        } else {
            cur += c;
        }
    }
    flush(QChar(), true);
    // A clause with no words and no punctuation worth keeping is dropped by flush(); a trailing
    // run of text with no end mark closes the last sentence.
    return out;
}

bool Espeak::libraryPresent()
{
    return !findLibrary().isEmpty();
}

bool Espeak::init(const QString &dataDir, const QString &voice, QString *error)
{
    if (m_ready)
        return true;
    Lib &l = lib();
    if (!l.init) {
        const QString path = findLibrary();
        if (path.isEmpty()) {
            if (error)
                *error = QStringLiteral("libespeak-ng (the espeak-ng package) was not found");
            return false;
        }
        l.lib.setFileName(path);
        if (!l.lib.load()) {
            if (error)
                *error = l.lib.errorString();
            return false;
        }
        l.init = reinterpret_cast<InitializeFn>(l.lib.resolve("espeak_Initialize"));
        l.setVoice = reinterpret_cast<SetVoiceFn>(l.lib.resolve("espeak_SetVoiceByName"));
        l.toPhonemes = reinterpret_cast<TextToPhonemesFn>(l.lib.resolve("espeak_TextToPhonemes"));
        if (!l.init || !l.setVoice || !l.toPhonemes) {
            l.init = nullptr;
            if (error)
                *error = QStringLiteral("libespeak-ng lacks the phonemizer API");
            return false;
        }
    }
    const QByteArray dir = dataDir.toUtf8();
    // The path is the directory that CONTAINS espeak-ng-data.
    const int rate = l.init(kOutputSynchronous, 0, dir.isEmpty() ? nullptr : dir.constData(), kDontExit);
    if (rate < 0) {
        if (error)
            *error = QStringLiteral("espeak-ng could not load its data (%1)").arg(dataDir);
        return false;
    }
    if (l.setVoice(voice.toUtf8().constData()) != 0) {
        if (error)
            *error = QStringLiteral("espeak-ng has no voice '%1'").arg(voice);
        return false;
    }
    m_ready = true;
    return true;
}

QString Espeak::clauseToIpa(const QString &words)
{
    Lib &l = lib();
    const QByteArray utf8 = words.toUtf8();
    const char *p = utf8.constData();
    const void *ptr = p;
    QString out;
    // espeak returns one clause per call; our clauses hold no punctuation, but long text may
    // still be cut at its own limits.
    for (int guard = 0; ptr && guard < 64; ++guard) {
        const char *ph = l.toPhonemes(&ptr, kCharsUtf8, kPhonemesIpa);
        if (ph && *ph) {
            if (!out.isEmpty())
                out += QLatin1Char(' ');
            out += QString::fromUtf8(ph);
        }
    }
    // Language-switch flags such as "(en-us)" are not model tokens.
    static const QRegularExpression flags(QStringLiteral("\\([^)]*\\)"));
    out.remove(flags);
    return out.trimmed();
}

QStringList Espeak::phonemize(const QString &text)
{
    if (!m_ready)
        return {};
    return buildSentences(splitClauses(text), [this](const QString &w) { return clauseToIpa(w); });
}

} // namespace enginephon
