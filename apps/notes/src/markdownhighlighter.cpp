#include "markdownhighlighter.h"

#include <QRegularExpression>
#include <QTextBlock>
#include <QTextDocument>
#include <QVector>

void MarkdownHighlighter::setQuickDocument(QQuickTextDocument *doc)
{
    if (doc == m_doc)
        return;
    m_doc = doc;
    setDocument(doc ? doc->textDocument() : nullptr);
    emit documentChanged();
}

void MarkdownHighlighter::setDimColor(const QColor &c)
{
    if (c == m_dim)
        return;
    m_dim = c;
    emit styleChanged();
    rehighlight();
}

void MarkdownHighlighter::setAccentColor(const QColor &c)
{
    if (c == m_accent)
        return;
    m_accent = c;
    emit styleChanged();
    rehighlight();
}

void MarkdownHighlighter::setBaseSize(qreal s)
{
    if (qFuzzyCompare(s, m_base))
        return;
    m_base = s;
    emit styleChanged();
    rehighlight();
}

void MarkdownHighlighter::setTitleSize(qreal s)
{
    if (qFuzzyCompare(s, m_title))
        return;
    m_title = s;
    emit styleChanged();
    rehighlight();
}

void MarkdownHighlighter::highlightBlock(const QString &text)
{
    const int n = int(text.size());
    if (n == 0)
        return;
    QVector<QTextCharFormat> f(n);
    auto merge = [&](int from, int len, const QTextCharFormat &fmt) {
        for (int i = from; i < from + len && i < n; ++i)
            f[i].merge(fmt);
    };
    auto sized = [](qreal px, int weight) {
        QTextCharFormat fmt;
        fmt.setProperty(QTextFormat::FontPixelSize, px);
        fmt.setFontWeight(weight);
        return fmt;
    };

    const QString kind = m_ops.lineKind(text);
    const int plen = m_ops.prefixLength(text);
    const bool isTitle = currentBlock().blockNumber() == 0;

    if (isTitle) {
        merge(0, n, sized(m_title, QFont::Bold));
    } else if (kind == QLatin1String("heading")) {
        const int hashes = text.indexOf(QLatin1Char(' '));
        merge(0, n, sized(hashes <= 1 ? m_base + 7 : m_base + 3, QFont::Bold));
    }

    QTextCharFormat dim;
    dim.setForeground(m_dim);
    if (kind == QLatin1String("heading") || (isTitle && plen > 0)) {
        merge(0, plen, dim);
    } else if (kind == QLatin1String("bullet")) {
        QTextCharFormat bullet;
        bullet.setForeground(m_accent);
        bullet.setFontWeight(QFont::Bold);
        merge(0, plen, bullet);
    } else if (kind == QLatin1String("check") || kind == QLatin1String("checked")) {
        QTextCharFormat hidden;
        hidden.setForeground(QColor(Qt::transparent)); // the QML checkbox sits here
        hidden.setFontFamilies({ QStringLiteral("monospace") }); // " " and "x" must be equally wide
        hidden.setFontFixedPitch(true);
        hidden.setProperty(QTextFormat::FontPixelSize, m_base * 0.62); // keeps the gap to the text small
        merge(0, plen, hidden);
        if (kind == QLatin1String("checked")) {
            QTextCharFormat done;
            done.setForeground(m_dim);
            done.setFontStrikeOut(true);
            merge(plen, n - plen, done);
        }
    }

    static const QRegularExpression bold(QStringLiteral("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*"));
    static const QRegularExpression italic(QStringLiteral("(?<![A-Za-z0-9_])_(?=\\S)([^_]+?)(?<=\\S)_(?![A-Za-z0-9_])"));
    QTextCharFormat b;
    b.setFontWeight(QFont::Bold);
    for (auto it = bold.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        merge(int(m.capturedStart()), int(m.capturedLength()), b);
        merge(int(m.capturedStart()), 2, dim);
        merge(int(m.capturedEnd()) - 2, 2, dim);
    }
    QTextCharFormat i;
    i.setFontItalic(true);
    for (auto it = italic.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        merge(int(m.capturedStart()), int(m.capturedLength()), i);
        merge(int(m.capturedStart()), 1, dim);
        merge(int(m.capturedEnd()) - 1, 1, dim);
    }

    int runStart = 0;
    for (int k = 1; k <= n; ++k) {
        if (k == n || f[k] != f[runStart]) {
            setFormat(runStart, k - runStart, f[runStart]);
            runStart = k;
        }
    }
}
