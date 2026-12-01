// SPDX-License-Identifier: GPL-3.0-or-later
#include "wordpredictor.h"

#include <QFile>
#include <QTextStream>
#include <algorithm>

namespace {

void addWords(QVector<QString> &words, QHash<QString, int> &rank, QIODevice &dev, bool hunspell)
{
    QTextStream in(&dev);
    bool first = true;
    while (!in.atEnd()) {
        QString line = in.readLine().trimmed();
        if (first && hunspell) {
            first = false;
            bool isCount = false;
            line.toInt(&isCount);
            if (isCount)
                continue;
        }
        first = false;
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        const int slash = line.indexOf(QLatin1Char('/'));
        if (slash >= 0)
            line.truncate(slash);
        bool letters = !line.isEmpty();
        for (const QChar c : std::as_const(line)) {
            if (!c.isLetter() && c != QLatin1Char('\'')) {
                letters = false;
                break;
            }
        }
        if (!letters)
            continue;
        // Proper nouns from hunspell keep their capital; we store lower case and
        // let matchCase() restore the typed pattern.
        const QString w = line.toLower();
        if (rank.contains(w))
            continue;
        rank.insert(w, int(words.size()));
        words.append(w);
    }
}

bool isAllUpper(const QString &s)
{
    bool any = false;
    for (const QChar c : s) {
        if (c.isLetter()) {
            any = true;
            if (!c.isUpper())
                return false;
        }
    }
    return any;
}

} // namespace

void WordPredictor::load(const QString &language, bool systemDictionary)
{
    m_language = language;
    m_words.clear();
    m_rank.clear();
    QFile builtin(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/words/%1.txt").arg(language));
    if (!builtin.open(QIODevice::ReadOnly))
        builtin.setFileName(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/words/en_US.txt"));
    if (builtin.isOpen() || builtin.open(QIODevice::ReadOnly))
        addWords(m_words, m_rank, builtin, false);
    if (systemDictionary) {
        QFile dic(QStringLiteral("/usr/share/hunspell/%1.dic").arg(language));
        if (dic.open(QIODevice::ReadOnly))
            addWords(m_words, m_rank, dic, true);
    }
}

bool WordPredictor::isKnown(const QString &word) const
{
    const QString w = word.toLower();
    return m_rank.contains(w) || m_learned.contains(w);
}

void WordPredictor::learn(const QString &word)
{
    const QString w = word.toLower();
    if (w.isEmpty() || m_learned.contains(w))
        return;
    m_learned.insert(w);
    m_learnedList.append(w);
}

void WordPredictor::forget(const QString &word)
{
    const QString w = word.toLower();
    m_learned.remove(w);
    m_learnedList.removeAll(w);
}

bool WordPredictor::isLearned(const QString &word) const
{
    return m_learned.contains(word.toLower());
}

void WordPredictor::setLearnedWords(const QStringList &words)
{
    m_learned.clear();
    m_learnedList.clear();
    for (const QString &w : words)
        learn(w);
}

QString WordPredictor::matchCase(const QString &model, const QString &word)
{
    if (model.isEmpty() || word.isEmpty())
        return word;
    if (model.size() > 1 && isAllUpper(model))
        return word.toUpper();
    if (model.at(0).isUpper()) {
        QString w = word;
        const QString first = w.left(1).toUpper();
        if (first.size() == 1)
            w[0] = first.at(0);
        return w;
    }
    return word;
}

int WordPredictor::distance(const QString &a, const QString &b, int limit)
{
    const int n = int(a.size()), m = int(b.size());
    if (std::abs(n - m) > limit)
        return limit + 1;
    // Rows of the optimal-string-alignment DP: prev2, prev, cur.
    QVector<int> prev2(m + 1), prev(m + 1), cur(m + 1);
    for (int j = 0; j <= m; ++j)
        prev[j] = j;
    for (int i = 1; i <= n; ++i) {
        cur[0] = i;
        int rowMin = cur[0];
        for (int j = 1; j <= m; ++j) {
            const int cost = a.at(i - 1) == b.at(j - 1) ? 0 : 1;
            int v = std::min({ prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost });
            if (i > 1 && j > 1 && a.at(i - 1) == b.at(j - 2) && a.at(i - 2) == b.at(j - 1))
                v = std::min(v, prev2[j - 2] + 1);
            cur[j] = v;
            rowMin = std::min(rowMin, v);
        }
        if (rowMin > limit)
            return limit + 1;
        std::swap(prev2, prev);
        std::swap(prev, cur);
    }
    return std::min(prev[m], limit + 1);
}

WordPredictor::Suggestions WordPredictor::suggest(const QString &typed, int max) const
{
    Suggestions s;
    s.typed = typed;
    if (typed.isEmpty())
        return s;
    const QString lower = typed.toLower();
    const bool known = isKnown(lower);

    // Confidence rule: unknown word, >= 2 letters, no digits / @ / /, no capital after the first.
    bool correctable = !known && typed.size() >= 2;
    for (int i = 0; correctable && i < typed.size(); ++i) {
        const QChar c = typed.at(i);
        if (c.isDigit() || c == QLatin1Char('@') || c == QLatin1Char('/'))
            correctable = false;
        else if (i > 0 && c.isUpper() && !isAllUpper(typed))
            correctable = false;
    }

    struct Cand { QString word; int score; int rank; };
    QVector<Cand> corrections;
    QVector<Cand> completions;
    const int nWords = int(m_words.size());
    auto consider = [&](const QString &w, int rank) {
        if (w == lower)
            return;
        if (w.startsWith(lower)) {
            completions.append({ w, rank, rank });
            return;
        }
        if (!correctable)
            return;
        // Short words: only same-length fixes (swapped / mistyped letters).
        if (lower.size() <= 3 && w.size() != lower.size())
            return;
        const int d = distance(lower, w, 2);
        if (d <= 2) {
            // Distance dominates; rank breaks ties; a matching first letter is a strong hint.
            int score = d * 100000 + rank;
            if (!w.isEmpty() && w.at(0) != lower.at(0))
                score += 50000;
            corrections.append({ w, score, rank });
        }
    };
    for (int i = 0; i < nWords; ++i)
        consider(m_words.at(i), i);
    for (const QString &w : m_learnedList) {
        if (!m_rank.contains(w))
            consider(w, nWords);
    }
    auto byScore = [](const Cand &a, const Cand &b) { return a.score < b.score; };
    std::stable_sort(corrections.begin(), corrections.end(), byScore);
    std::stable_sort(completions.begin(), completions.end(), byScore);

    QStringList ordered;
    // A prefix of a more common word is a word still being typed: complete it, do not correct it.
    if (!completions.isEmpty() && !corrections.isEmpty()
        && completions.first().score < corrections.first().rank) {
        for (const Cand &c : std::as_const(corrections))
            ordered.append(matchCase(typed, c.word));
        corrections.clear();
    }
    if (!corrections.isEmpty()) {
        s.correction = matchCase(typed, corrections.first().word);
        for (int i = 1; i < corrections.size() && ordered.size() < max; ++i)
            ordered.append(matchCase(typed, corrections.at(i).word));
    }
    QStringList comp;
    for (const Cand &c : std::as_const(completions)) {
        if (comp.size() >= max)
            break;
        comp.append(matchCase(typed, c.word));
    }
    // Completions of what was typed first, then the remaining corrections.
    s.others = comp + ordered;
    s.others.removeAll(s.correction);
    s.others.removeDuplicates();
    while (s.others.size() > max)
        s.others.removeLast();
    return s;
}

QStringList WordPredictor::nextWords(const QString &previous, int max) const
{
    QStringList out;
    const QString p = previous.toLower();
    const auto it = m_bigrams.constFind(p);
    if (it != m_bigrams.constEnd()) {
        QList<QPair<int, QString>> v;
        for (auto j = it->constBegin(); j != it->constEnd(); ++j)
            v.append({ -j.value(), j.key() });
        std::sort(v.begin(), v.end());
        for (const auto &e : std::as_const(v)) {
            if (out.size() >= max)
                break;
            out.append(e.second);
        }
    }
    return out;
}

void WordPredictor::learnBigram(const QString &previous, const QString &word)
{
    if (previous.isEmpty() || word.isEmpty())
        return;
    m_bigrams[previous.toLower()][word.toLower()] += 1;
}
