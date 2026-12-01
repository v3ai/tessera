// SPDX-License-Identifier: GPL-3.0-or-later
#include "wordpredictor.h"

#include <QFile>
#include <QTextStream>
#include <algorithm>
#include <bit>
#include <memory>

namespace {

void addWords(QVector<QString> &words, QHash<QString, int> &rank, QVector<quint32> &masks,
              QIODevice &dev, bool hunspell)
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
        masks.append(WordPredictor::letterMask(w));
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
    m_letters.clear();
    QFile builtin(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/words/%1.txt").arg(language));
    if (!builtin.open(QIODevice::ReadOnly))
        builtin.setFileName(QStringLiteral(":/qt/qml/Tessera/Keyboard/assets/words/en_US.txt"));
    if (builtin.isOpen() || builtin.open(QIODevice::ReadOnly))
        addWords(m_words, m_rank, m_letters, builtin, false);
    if (systemDictionary) {
        QFile dic(QStringLiteral("/usr/share/hunspell/%1.dic").arg(language));
        if (dic.open(QIODevice::ReadOnly))
            addWords(m_words, m_rank, m_letters, dic, true);
    }
}

void WordPredictor::adoptWords(WordPredictor &&other)
{
    m_language = std::move(other.m_language);
    m_words = std::move(other.m_words);
    m_rank = std::move(other.m_rank);
    m_letters = std::move(other.m_letters);
}

void WordPredictor::addDictionary(QIODevice &dev, bool hunspell)
{
    addWords(m_words, m_rank, m_letters, dev, hunspell);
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

quint32 WordPredictor::letterMask(const QString &word)
{
    quint32 mask = 0;
    for (const QChar c : word)
        mask |= 1u << (c.unicode() % 32);
    return mask;
}

int WordPredictor::distance(const QString &a, const QString &b, int limit)
{
    const int n = int(a.size()), m = int(b.size());
    if (std::abs(n - m) > limit)
        return limit + 1;
    // Rows of the optimal-string-alignment DP: prev2, prev, cur. Called for most of the
    // dictionary on every key press, so the rows live on the stack for normal words.
    constexpr int kStack = 64;
    int stackRows[3 * kStack];
    std::unique_ptr<int[]> heapRows;
    int *rows = stackRows;
    if (m + 1 > kStack) {
        heapRows.reset(new int[3 * (m + 1)]);
        rows = heapRows.get();
    }
    int *prev2 = rows, *prev = rows + (m + 1), *cur = rows + 2 * (m + 1);
    const QChar *pa = a.constData(), *pb = b.constData();
    for (int j = 0; j <= m; ++j)
        prev[j] = j;
    for (int i = 1; i <= n; ++i) {
        cur[0] = i;
        int rowMin = cur[0];
        const QChar ai = pa[i - 1];
        for (int j = 1; j <= m; ++j) {
            const int cost = ai == pb[j - 1] ? 0 : 1;
            int v = std::min({ prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost });
            if (i > 1 && j > 1 && ai == pb[j - 2] && pa[i - 2] == pb[j - 1])
                v = std::min(v, prev2[j - 2] + 1);
            cur[j] = v;
            rowMin = std::min(rowMin, v);
        }
        if (rowMin > limit)
            return limit + 1;
        int *t = prev2;
        prev2 = prev;
        prev = cur;
        cur = t;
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
    const quint32 typedLetters = letterMask(lower);
    auto consider = [&](const QString &w, int rank, quint32 letters) {
        if (w == lower)
            return;
        if (w.startsWith(lower)) {
            // The scan goes by rank (score), so the first `max` completions are the best.
            if (completions.size() < max)
                completions.append({ w, rank, rank });
            return;
        }
        if (!correctable)
            return;
        // Short words: only same-length fixes (swapped / mistyped letters).
        if (lower.size() <= 3 && w.size() != lower.size())
            return;
        if (std::abs(int(w.size()) - int(lower.size())) > 2)
            return;
        // Two edits change at most two letters of either word: more letters that only
        // one of them has cannot be within distance 2 (skips the DP for most words).
        if (std::popcount(typedLetters & ~letters) > 2 || std::popcount(letters & ~typedLetters) > 2)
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
        consider(m_words.at(i), i, m_letters.at(i));
    for (const QString &w : m_learnedList) {
        if (!m_rank.contains(w))
            consider(w, nWords, letterMask(w));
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
