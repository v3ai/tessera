// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <cstdint>

// The few calls of the sherpa-onnx C API (k2-fsa, Apache-2.0) the voice engine needs, resolved at
// run time with dlopen (QLibrary), like the Camera app does for GStreamer: the shell builds and
// its tests run without the library; where it or the models are missing the engine reports the
// backend "none" and says why.
//
// The C structs are mirrored (only up to the last field we set, followed by zero padding), so the
// layout must match the library's: the engine checks the library version (kSherpaVersionPrefix)
// and refuses any other, because sherpa-onnx adds fields in the middle of its configs between
// releases. The packaging builds exactly that version (packaging/pmos/sherpa-onnx).

namespace sherpart {

// sherpa-onnx "2.0.x": the C structs below are those of v2.0.3.
inline constexpr const char *kSherpaVersionPrefix = "2.0.";

struct OnlineTransducerModelConfig {
    const char *encoder;
    const char *decoder;
    const char *joiner;
};
struct OnlineParaformerModelConfig {
    const char *encoder;
    const char *decoder;
};
struct OnlineZipformer2CtcModelConfig {
    const char *model;
};
struct OnlineNemoCtcModelConfig {
    const char *model;
};
struct OnlineToneCtcModelConfig {
    const char *model;
};
struct OnlineModelConfig {
    OnlineTransducerModelConfig transducer;
    OnlineParaformerModelConfig paraformer;
    OnlineZipformer2CtcModelConfig zipformer2Ctc;
    const char *tokens;
    int32_t numThreads;
    const char *provider;
    int32_t debug;
    const char *modelType;
    const char *modelingUnit;
    const char *bpeVocab;
    const char *tokensBuf;
    int32_t tokensBufSize;
    OnlineNemoCtcModelConfig nemoCtc;
    OnlineToneCtcModelConfig tOneCtc;
};
struct FeatureConfig {
    int32_t sampleRate;
    int32_t featureDim;
};
struct OnlineCtcFstDecoderConfig {
    const char *graph;
    int32_t maxActive;
};
struct HomophoneReplacerConfig {
    const char *dictDir;
    const char *lexicon;
    const char *ruleFsts;
};
struct OnlineRecognizerConfig {
    FeatureConfig feat;
    OnlineModelConfig model;
    const char *decodingMethod;
    int32_t maxActivePaths;
    int32_t enableEndpoint;
    float rule1MinTrailingSilence;
    float rule2MinTrailingSilence;
    float rule3MinUtteranceLength;
    const char *hotwordsFile;
    float hotwordsScore;
    OnlineCtcFstDecoderConfig ctcFstDecoder;
    const char *ruleFsts;
    const char *ruleFars;
    float blankPenalty;
    const char *hotwordsBuf;
    int32_t hotwordsBufSize;
    HomophoneReplacerConfig hr;
    char pad[256]; // fields a newer 2.0.x may append
};
struct OnlineRecognizerResult {
    const char *text;
    const char *tokens;
    const char *const *tokensArr;
    float *timestamps;
    int32_t count;
    const char *json;
};
struct KeywordSpotterConfig {
    FeatureConfig feat;
    OnlineModelConfig model;
    int32_t maxActivePaths;
    int32_t numTrailingBlanks;
    float keywordsScore;
    float keywordsThreshold;
    const char *keywordsFile;
    const char *keywordsBuf;
    int32_t keywordsBufSize;
    char pad[256];
};
struct KeywordResult {
    const char *keyword;
    const char *tokens;
    const char *const *tokensArr;
    int32_t count;
    float *timestamps;
    float startTime;
    const char *json;
};
struct OfflineTtsVitsModelConfig {
    const char *model;
    const char *lexicon;
    const char *tokens;
    const char *dataDir;
    float noiseScale;
    float noiseScaleW;
    float lengthScale;
    const char *dictDir;
};
struct OfflineTtsMatchaModelConfig {
    const char *acousticModel;
    const char *vocoder;
    const char *lexicon;
    const char *tokens;
    const char *dataDir;
    float noiseScale;
    float lengthScale;
    const char *dictDir;
};
struct OfflineTtsKokoroModelConfig {
    const char *model;
    const char *voices;
    const char *tokens;
    const char *dataDir;
    float lengthScale;
    const char *dictDir;
    const char *lexicon;
    const char *lang;
};
struct OfflineTtsKittenModelConfig {
    const char *model;
    const char *voices;
    const char *tokens;
    const char *dataDir;
    float lengthScale;
    const char *lexicon;
};
struct OfflineTtsZipvoiceModelConfig {
    const char *tokens;
    const char *encoder;
    const char *decoder;
    const char *vocoder;
    const char *dataDir;
    const char *lexicon;
    float featScale;
    float tShift;
    float targetRms;
    float guidanceScale;
};
struct OfflineTtsPocketModelConfig {
    const char *lmFlow;
    const char *lmMain;
    const char *encoder;
    const char *decoder;
    const char *textConditioner;
    const char *vocabJson;
    const char *tokenScoresJson;
    int32_t voiceEmbeddingCacheCapacity;
};
struct OfflineTtsSupertonicModelConfig {
    const char *durationPredictor;
    const char *textEncoder;
    const char *vectorEstimator;
    const char *vocoder;
    const char *ttsJson;
    const char *unicodeIndexer;
    const char *voiceStyle;
};
struct OfflineTtsModelConfig {
    OfflineTtsVitsModelConfig vits;
    int32_t numThreads;
    int32_t debug;
    const char *provider;
    OfflineTtsMatchaModelConfig matcha;
    OfflineTtsKokoroModelConfig kokoro;
    OfflineTtsKittenModelConfig kitten;
    OfflineTtsZipvoiceModelConfig zipvoice;
    OfflineTtsPocketModelConfig pocket;
    OfflineTtsSupertonicModelConfig supertonic;
};
struct OfflineTtsConfig {
    OfflineTtsModelConfig model;
    const char *ruleFsts;
    int32_t maxNumSentences;
    const char *ruleFars;
    float silenceScale;
    char pad[128];
};
struct GeneratedAudio {
    const float *samples;
    int32_t n;
    int32_t sampleRate;
};
struct GenerationConfig {
    float silenceScale;
    float speed;
    int32_t sid;
    const float *referenceAudio;
    int32_t referenceAudioLen;
    int32_t referenceSampleRate;
    const char *referenceText;
    int32_t numSteps;
    const char *extra;
    const int32_t *phonemeCodepoints;
    const int32_t *phonemeCodepointsLens;
    int32_t phonemeCodepointsNumSentences;
    char pad[128];
};

using ProgressCallback = int32_t (*)(const float *samples, int32_t n, float progress, void *arg);

struct Recognizer;
struct Spotter;
struct Stream;
struct Tts;

struct Api {
    const char *(*version)() = nullptr;

    const Recognizer *(*createRecognizer)(const OnlineRecognizerConfig *) = nullptr;
    void (*destroyRecognizer)(const Recognizer *) = nullptr;
    const Stream *(*createStream)(const Recognizer *) = nullptr;
    void (*destroyStream)(const Stream *) = nullptr;
    void (*acceptWaveform)(const Stream *, int32_t, const float *, int32_t) = nullptr;
    int32_t (*isReady)(const Recognizer *, const Stream *) = nullptr;
    void (*decode)(const Recognizer *, const Stream *) = nullptr;
    const OnlineRecognizerResult *(*getResult)(const Recognizer *, const Stream *) = nullptr;
    void (*destroyResult)(const OnlineRecognizerResult *) = nullptr;
    void (*resetStream)(const Recognizer *, const Stream *) = nullptr;
    void (*inputFinished)(const Stream *) = nullptr;

    const Spotter *(*createSpotter)(const KeywordSpotterConfig *) = nullptr;
    void (*destroySpotter)(const Spotter *) = nullptr;
    const Stream *(*createKwsStream)(const Spotter *) = nullptr;
    int32_t (*kwsReady)(const Spotter *, const Stream *) = nullptr;
    void (*kwsDecode)(const Spotter *, const Stream *) = nullptr;
    void (*kwsReset)(const Spotter *, const Stream *) = nullptr;
    const KeywordResult *(*kwsResult)(const Spotter *, const Stream *) = nullptr;
    void (*kwsDestroyResult)(const KeywordResult *) = nullptr;

    const Tts *(*createTts)(const OfflineTtsConfig *) = nullptr;
    void (*destroyTts)(const Tts *) = nullptr;
    int32_t (*ttsSampleRate)(const Tts *) = nullptr;
    const GeneratedAudio *(*ttsGenerate)(const Tts *, const char *, const GenerationConfig *,
                                         ProgressCallback, void *) = nullptr;
    void (*ttsDestroyAudio)(const GeneratedAudio *) = nullptr;
};

// Loads the library once (thread safe); null with *error filled when it is missing or not the
// version the mirrored structs match.
const Api *api(QString *error = nullptr);

// Where the models live: $TESSERA_VOICE_MODELS or /usr/share/tessera/voice.
QString modelsRoot();
// True when a sherpa-onnx library file exists in a library directory (no loading: the shell's
// start must not map onnxruntime). $TESSERA_SHERPA_LIB (a file) overrides the search.
bool libraryPresent();
QString libraryPath();

// The model files of one component directory: "asr", "kws", "tts" (directory
// <root>/<prefix>-*/ , the first by name). Empty strings for what is not found.
struct ModelFiles {
    QString dir;
    QString encoder, decoder, joiner; // transducers
    QString model;                    // tts
    QString tokens;
    QString keywords;                 // kws
    bool ok = false;
};
ModelFiles findAsr(const QString &root);
ModelFiles findKws(const QString &root);
ModelFiles findTts(const QString &root);

} // namespace sherpart
