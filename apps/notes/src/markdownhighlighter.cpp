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

void MarkdownHighlighter::setCursorPosition(int p)
{
    if (p == m_cursor)
        return;
    QTextDocument *d = document();
    const int old = m_cursor;
    m_cursor = p;
    emit cursorPositionChanged();
    if (!d)
        return;
    // Markers of the span under the cursor show; re-style just the blocks involved.
    for (int pos : { old, p }) {
        if (pos < 0 || pos >= d->characterCount())
            continue; // stale position (text was replaced)
        const QTextBlock b = d->findBlock(pos);
        if (b.isValid())
            rehighlightBlock(b);
    }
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
    // A marker hides (transparent, 1px) unless the cursor touches its span.
    QTextCharFormat hide;
    hide.setForeground(QColor(Qt::transparent));
    hide.setProperty(QTextFormat::FontPixelSize, 1.0);
    const int blockPos = currentBlock().position();
    const int cur = m_cursor - blockPos; // cursor within this block (may be out of range)
    const bool curInBlock = cur >= 0 && cur <= n;
    auto touches = [&](int from, int to) { return curInBlock && cur >= from && cur <= to; };
    if (kind == QLatin1String("heading") || (isTitle && plen > 0)) {
        merge(0, plen, curInBlock ? dim : hide);
    } else if (kind == QLatin1String("bullet")) {
        QTextCharFormat bullet;
        bullet.setForeground(QColor(Qt::transparent)); // the QML overlay draws a real bullet glyph
        merge(0, plen, bullet);
    } else if (kind == QLatin1String("check") || kind == QLatin1String("checked")) {
        QTextCharFormat hidden;
        hidden.setForeground(QColor(Qt::transparent)); // the QML checkbox sits here
        hidden.setFontFamilies({ QStringLiteral("monospace") }); // " " and "x" must be equally wide
        hidden.setFontFixedPitch(true);
        hidden.setProperty(QTextFormat::FontPixelSize, m_base * 0.3); // the text starts 30 pt after the circle
        merge(0, plen, hidden);
        // Checklist items need a taller pitch than body lines (the 22 pt circles would touch):
        // the first, invisible marker character is set in a bigger font, which raises the
        // first line's ascent and descent without touching the document (no undo entry).
        QTextCharFormat lift;
        lift.setProperty(QTextFormat::FontPixelSize, m_base * CheckLineScale);
        merge(0, 1, lift);
        // Checked items keep their text unchanged (no strike-through, no dimming).
    }

    static const QRegularExpression bold(QStringLiteral("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*"));
    static const QRegularExpression italic(QStringLiteral("(?<![A-Za-z0-9_])_(?=\\S)([^_]+?)(?<=\\S)_(?![A-Za-z0-9_])"));
    QTextCharFormat b;
    b.setFontWeight(QFont::Bold);
    for (auto it = bold.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        merge(int(m.capturedStart()), int(m.capturedLength()), b);
        const QTextCharFormat &mk = touches(int(m.capturedStart()), int(m.capturedEnd())) ? dim : hide;
        merge(int(m.capturedStart()), 2, mk);
        merge(int(m.capturedEnd()) - 2, 2, mk);
    }
    QTextCharFormat i;
    i.setFontItalic(true);
    for (auto it = italic.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        merge(int(m.capturedStart()), int(m.capturedLength()), i);
        const QTextCharFormat &mk = touches(int(m.capturedStart()), int(m.capturedEnd())) ? dim : hide;
        merge(int(m.capturedStart()), 1, mk);
        merge(int(m.capturedEnd()) - 1, 1, mk);
    }

    int runStart = 0;
    for (int k = 1; k <= n; ++k) {
        if (k == n || f[k] != f[runStart]) {
            setFormat(runStart, k - runStart, f[runStart]);
            runStart = k;
        }
    }
}
