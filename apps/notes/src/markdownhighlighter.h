// MarkdownHighlighter - styles the editor's plain text as you type, without changing it:
// first line = title, "# " headings, **bold**, _italic_, "- " bullets and "- [ ] " checklist
// items (marker made invisible: the QML overlay draws the round checkbox in its place;
// checked text is left unchanged). The text stays plain markdown.
#pragma once

#include <QColor>
#include <QObject>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>
#include <QtQml/qqmlregistration.h>

#include "noteops.h"

class MarkdownHighlighter : public QSyntaxHighlighter
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ quickDocument WRITE setQuickDocument NOTIFY documentChanged)
    Q_PROPERTY(QColor dimColor READ dimColor WRITE setDimColor NOTIFY styleChanged)
    Q_PROPERTY(QColor accentColor READ accentColor WRITE setAccentColor NOTIFY styleChanged)
    Q_PROPERTY(int cursorPosition READ cursorPosition WRITE setCursorPosition NOTIFY cursorPositionChanged)
    Q_PROPERTY(qreal baseSize READ baseSize WRITE setBaseSize NOTIFY styleChanged)
    Q_PROPERTY(qreal titleSize READ titleSize WRITE setTitleSize NOTIFY styleChanged)

public:
    // Size of the invisible first checklist marker character relative to the body size: it
    // makes a checklist line about 30 pt tall at body 17 (pitch >= 28 pt for 22 pt circles).
    static constexpr qreal CheckLineScale = 25.0 / 17.0;

    explicit MarkdownHighlighter(QObject *parent = nullptr) : QSyntaxHighlighter(parent) {}

    QQuickTextDocument *quickDocument() const { return m_doc; }
    void setQuickDocument(QQuickTextDocument *doc);
    QColor dimColor() const { return m_dim; }
    void setDimColor(const QColor &c);
    QColor accentColor() const { return m_accent; }
    void setAccentColor(const QColor &c);
    int cursorPosition() const { return m_cursor; }
    void setCursorPosition(int p);
    qreal baseSize() const { return m_base; }
    void setBaseSize(qreal s);
    qreal titleSize() const { return m_title; }
    void setTitleSize(qreal s);

signals:
    void documentChanged();
    void styleChanged();
    void cursorPositionChanged();

protected:
    void highlightBlock(const QString &text) override;

private:
    QQuickTextDocument *m_doc = nullptr;
    QColor m_dim { 128, 128, 128 };
    QColor m_accent { 47, 123, 246 };
    qreal m_base = 17;
    qreal m_title = 26;
    int m_cursor = -1;
    NoteOps m_ops;
};
