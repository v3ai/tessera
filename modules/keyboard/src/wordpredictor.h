// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QIODevice>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVector>

// Word list, completions and auto-correction for the Tessera keyboard.
//
// Sources, by rank: the built-in frequency list (assets/words/<lang>.txt, always),
// then the system hunspell dictionary (/usr/share/hunspell/<lang>.dic, only when
// `systemDictionary` is allowed: never in mock mode, so tests are hermetic), plus
// words the user taught the keyboard (learned list, persisted by the owner).
class WordPredictor
{
public:
    struct Suggestions {
        QString typed;          // the word being typed, as typed
        QString correction;     // confident correction ("" = none)
        QStringList others;     // further candidates (completions / corrections), best first
    };

    void load(const QString &language, bool systemDictionary);
    // Takes the loaded word list of `other` (built on another thread), keeping this
    // predictor's learned words and bigrams.
    void adoptWords(WordPredictor &&other);
    // Appends the words of a list (one per line) or a hunspell .dic after the loaded ones.
    void addDictionary(QIODevice &dev, bool hunspell);
    bool loaded() const { return !m_words.isEmpty(); }
    QString language() const { return m_language; }

    bool isKnown(const QString &word) const;
    void learn(const QString &word);
    void forget(const QString &word);
    bool isLearned(const QString &word) const;
    QStringList learnedWords() const { return m_learnedList; }
    void setLearnedWords(const QStringList &words);

    Suggestions suggest(const QString &typed, int max = 3) const;
    // Words that may follow `previous` (P2 next-word prediction): learned bigrams first,
    // then a few generic continuations.
    QStringList nextWords(const QString &previous, int max = 3) const;
    void learnBigram(const QString &previous, const QString &word);

    // Applies the case pattern of `model` to `word` (teh -> the, Teh -> The, TEH -> THE).
    static QString matchCase(const QString &model, const QString &word);
    // Damerau-Levenshtein (optimal string alignment) distance; returns limit + 1 when
    // the distance exceeds `limit`.
    static int distance(const QString &a, const QString &b, int limit);
    // The set of letters in `word` as bits (letters folded onto 32 bits).
    static quint32 letterMask(const QString &word);

private:
    QString m_language;
    QVector<QString> m_words;           // lower case, by rank
    QHash<QString, int> m_rank;         // word -> index in m_words
    QVector<quint32> m_letters;         // letterMask() of m_words[i]
    QSet<QString> m_learned;
    QStringList m_learnedList;
    QHash<QString, QHash<QString, int>> m_bigrams;
};
