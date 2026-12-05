// SPDX-License-Identifier: GPL-3.0-or-later
#include "enginesherpa.h"

#include <QDir>
#include <QFileInfo>
#include <QLibrary>
#include <QLibraryInfo>
#include <QMutex>
#include <QStringList>
#include <cstring>

namespace sherpart {

namespace {

// The packaged runtime library carries the major version (abuild moves a bare .so to -dev).
constexpr const char *kLibNames[] = {"libsherpa-onnx-c-api.so.2", "libsherpa-onnx-c-api.so"};

QStringList libraryDirs()
{
    QStringList dirs;
    dirs << QStringLiteral("/usr/lib") << QStringLiteral("/usr/local/lib") << QStringLiteral("/lib")
         << QStringLiteral("/usr/lib/sherpa-onnx") << QStringLiteral("/usr/lib64")
         << QLibraryInfo::path(QLibraryInfo::LibrariesPath);
    const QString ld = qEnvironmentVariable("LD_LIBRARY_PATH");
    if (!ld.isEmpty())
        dirs = ld.split(QLatin1Char(':'), Qt::SkipEmptyParts) + dirs;
    return dirs;
}

template<typename F>
bool resolve(QLibrary &lib, const char *symbol, F &out)
{
    out = reinterpret_cast<F>(lib.resolve(symbol));
    return out != nullptr;
}

struct Loaded {
    Api api;
    QString error;
    bool ok = false;
};

Loaded *loadOnce()
{
    static QMutex mutex;
    static Loaded *loaded = nullptr;
    QMutexLocker lock(&mutex);
    if (loaded && loaded->ok)
        return loaded;
    // A failure is not final (the library may be installed later, tests switch libraries): look
    // again. A good load stays for the process.
    loaded = new Loaded;
    const QString path = libraryPath();
    if (path.isEmpty()) {
        loaded->error = QStringLiteral("libsherpa-onnx-c-api was not found");
        return loaded;
    }
    static QLibrary lib; // keep loaded
    if (lib.isLoaded())
        lib.unload();
    lib.setFileName(path);
    lib.setLoadHints(QLibrary::ResolveAllSymbolsHint);
    if (!lib.load()) {
        loaded->error = lib.errorString();
        return loaded;
    }
    Api &a = loaded->api;
    bool ok = resolve(lib, "SherpaOnnxGetVersionStr", a.version);
    if (!ok) {
        loaded->error = QStringLiteral("not a sherpa-onnx library: ") + path;
        return loaded;
    }
    const QString ver = QString::fromUtf8(a.version());
    if (!ver.startsWith(QLatin1String(kSherpaVersionPrefix))) {
        loaded->error = QStringLiteral("sherpa-onnx %1 is not supported (need %2x)")
                            .arg(ver, QString::fromLatin1(kSherpaVersionPrefix));
        return loaded;
    }
    ok = resolve(lib, "SherpaOnnxCreateOnlineRecognizer", a.createRecognizer)
        && resolve(lib, "SherpaOnnxDestroyOnlineRecognizer", a.destroyRecognizer)
        && resolve(lib, "SherpaOnnxCreateOnlineStream", a.createStream)
        && resolve(lib, "SherpaOnnxDestroyOnlineStream", a.destroyStream)
        && resolve(lib, "SherpaOnnxOnlineStreamAcceptWaveform", a.acceptWaveform)
        && resolve(lib, "SherpaOnnxIsOnlineStreamReady", a.isReady)
        && resolve(lib, "SherpaOnnxDecodeOnlineStream", a.decode)
        && resolve(lib, "SherpaOnnxGetOnlineStreamResult", a.getResult)
        && resolve(lib, "SherpaOnnxDestroyOnlineRecognizerResult", a.destroyResult)
        && resolve(lib, "SherpaOnnxOnlineStreamReset", a.resetStream)
        && resolve(lib, "SherpaOnnxOnlineStreamInputFinished", a.inputFinished)
        && resolve(lib, "SherpaOnnxCreateKeywordSpotter", a.createSpotter)
        && resolve(lib, "SherpaOnnxDestroyKeywordSpotter", a.destroySpotter)
        && resolve(lib, "SherpaOnnxCreateKeywordStream", a.createKwsStream)
        && resolve(lib, "SherpaOnnxIsKeywordStreamReady", a.kwsReady)
        && resolve(lib, "SherpaOnnxDecodeKeywordStream", a.kwsDecode)
        && resolve(lib, "SherpaOnnxResetKeywordStream", a.kwsReset)
        && resolve(lib, "SherpaOnnxGetKeywordResult", a.kwsResult)
        && resolve(lib, "SherpaOnnxDestroyKeywordResult", a.kwsDestroyResult)
        && resolve(lib, "SherpaOnnxCreateOfflineTts", a.createTts)
        && resolve(lib, "SherpaOnnxDestroyOfflineTts", a.destroyTts)
        && resolve(lib, "SherpaOnnxOfflineTtsSampleRate", a.ttsSampleRate)
        && resolve(lib, "SherpaOnnxOfflineTtsGenerateWithConfig", a.ttsGenerate)
        && resolve(lib, "SherpaOnnxDestroyOfflineTtsGeneratedAudio", a.ttsDestroyAudio);
    if (!ok) {
        loaded->error = QStringLiteral("sherpa-onnx %1 lacks symbols the voice engine needs").arg(ver);
        return loaded;
    }
    loaded->ok = true;
    return loaded;
}

QString firstFile(const QDir &dir, const QStringList &patterns, bool skipInt8 = false)
{
    for (const QString &p : patterns) {
        const QStringList hits = dir.entryList({p}, QDir::Files, QDir::Name);
        for (const QString &h : hits) {
            if (!skipInt8 || !h.contains(QLatin1String("int8")))
                return dir.absoluteFilePath(h);
        }
    }
    return {};
}

QString componentDir(const QString &root, const QString &prefix)
{
    const QDir d(root);
    const QStringList hits = d.entryList({prefix + QLatin1String("-*")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    return hits.isEmpty() ? QString() : d.absoluteFilePath(hits.first());
}

} // namespace

const Api *api(QString *error)
{
    const Loaded *l = loadOnce();
    if (!l->ok) {
        if (error)
            *error = l->error;
        return nullptr;
    }
    return &l->api;
}

QString modelsRoot()
{
    const QString env = qEnvironmentVariable("TESSERA_VOICE_MODELS");
    return env.isEmpty() ? QStringLiteral("/usr/share/tessera/voice") : env;
}

QString libraryPath()
{
    const QString env = qEnvironmentVariable("TESSERA_SHERPA_LIB");
    if (!env.isEmpty())
        return QFileInfo::exists(env) ? env : QString();
    for (const QString &d : libraryDirs()) {
        for (const char *name : kLibNames) {
            const QString f = QDir(d).absoluteFilePath(QString::fromLatin1(name));
            if (QFileInfo::exists(f))
                return f;
        }
    }
    return {};
}

bool libraryPresent()
{
    return !libraryPath().isEmpty();
}

ModelFiles findAsr(const QString &root)
{
    ModelFiles m;
    m.dir = componentDir(root, QStringLiteral("asr"));
    if (m.dir.isEmpty())
        return m;
    const QDir d(m.dir);
    m.encoder = firstFile(d, {QStringLiteral("encoder*.int8.onnx"), QStringLiteral("encoder*.onnx")});
    m.joiner = firstFile(d, {QStringLiteral("joiner*.int8.onnx"), QStringLiteral("joiner*.onnx")});
    // The decoder is tiny and loses accuracy quantised: prefer the float one.
    m.decoder = firstFile(d, {QStringLiteral("decoder*.onnx")}, true);
    if (m.decoder.isEmpty())
        m.decoder = firstFile(d, {QStringLiteral("decoder*.onnx")});
    m.tokens = d.absoluteFilePath(QStringLiteral("tokens.txt"));
    m.ok = !m.encoder.isEmpty() && !m.joiner.isEmpty() && !m.decoder.isEmpty() && QFileInfo::exists(m.tokens);
    return m;
}

ModelFiles findKws(const QString &root)
{
    ModelFiles m = findAsr(QString()); // empty
    m.dir = componentDir(root, QStringLiteral("kws"));
    if (m.dir.isEmpty())
        return m;
    const QDir d(m.dir);
    m.encoder = firstFile(d, {QStringLiteral("encoder*.int8.onnx"), QStringLiteral("encoder*.onnx")});
    m.joiner = firstFile(d, {QStringLiteral("joiner*.int8.onnx"), QStringLiteral("joiner*.onnx")});
    m.decoder = firstFile(d, {QStringLiteral("decoder*.onnx")}, true);
    if (m.decoder.isEmpty())
        m.decoder = firstFile(d, {QStringLiteral("decoder*.onnx")});
    m.tokens = d.absoluteFilePath(QStringLiteral("tokens.txt"));
    m.keywords = d.absoluteFilePath(QStringLiteral("keywords.txt"));
    m.ok = !m.encoder.isEmpty() && !m.joiner.isEmpty() && !m.decoder.isEmpty()
        && QFileInfo::exists(m.tokens) && QFileInfo::exists(m.keywords);
    return m;
}

ModelFiles findTts(const QString &root)
{
    ModelFiles m;
    m.dir = componentDir(root, QStringLiteral("tts"));
    if (m.dir.isEmpty())
        return m;
    const QDir d(m.dir);
    m.model = firstFile(d, {QStringLiteral("*.onnx")});
    m.tokens = d.absoluteFilePath(QStringLiteral("tokens.txt"));
    m.ok = !m.model.isEmpty() && QFileInfo::exists(m.tokens);
    return m;
}

} // namespace sherpart
