// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>
#include <QStringList>
#include <vector>

// Text to IPA phonemes for the piper (VITS) voices, as piper does it: espeak-ng phonemizes the
// text clause by clause, the clause punctuation is kept as a token (it drives the prosody) and the
// result is split into sentences of Unicode code points (NFD) that sherpa-onnx feeds the model.
// sherpa-onnx 2.x no longer embeds a phonemizer. libespeak-ng (GPL-3.0, packaged by Alpine) is
// loaded at run time; the text-splitting part is plain code and unit tested.
namespace enginephon {

struct Clause {
    QString text;       // the words of the clause
    QChar punctuation;  // , . ? ! : ; or a null char at the end of the input
    bool endsSentence;  // . ? ! or the end of the input
};

// Splits text into clauses at , ; : . ? ! (a "." between digits, as in 3.5, is not a break).
std::vector<Clause> splitClauses(const QString &text);

// Joins phonemized clauses into sentences as piper does: the clause's phonemes followed by its
// punctuation; NFD normalised. `phonemize` maps a clause's words to IPA.
template<typename F>
QStringList buildSentences(const std::vector<Clause> &clauses, F phonemize)
{
    QStringList sentences;
    QString current;
    for (const Clause &c : clauses) {
        QString ph = phonemize(c.text);
        current += ph;
        if (!c.punctuation.isNull())
            current += c.punctuation;
        if (c.endsSentence && !current.trimmed().isEmpty()) {
            sentences << current.normalized(QString::NormalizationForm_D);
            current.clear();
        } else if (!c.endsSentence) {
            current += QLatin1Char(' ');
        }
    }
    if (!current.trimmed().isEmpty())
        sentences << current.normalized(QString::NormalizationForm_D);
    return sentences;
}

// libespeak-ng, loaded on first use. Not thread safe: use from one thread (the speech job).
class Espeak
{
public:
    // dataDir: directory holding espeak-ng-data (empty: the library's default). voice: "en-us".
    bool init(const QString &dataDir, const QString &voice, QString *error);
    bool ready() const { return m_ready; }
    // Sentences of IPA phonemes (code points) for the text.
    QStringList phonemize(const QString &text);
    static bool libraryPresent();

private:
    QString clauseToIpa(const QString &words);
    bool m_ready = false;
};

} // namespace enginephon
