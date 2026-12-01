#include "noteops.h"

#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QTextCursor>
#include <QTextDocument>

namespace {

struct Line {
    int start; // index of first char
    int end;   // index of the newline (or text length)
};

Line lineAt(const QString &t, int pos)
{
    pos = qBound(0, pos, int(t.size()));
    const int s = pos > 0 ? int(t.lastIndexOf(QLatin1Char('\n'), pos - 1)) + 1 : 0;
    int e = int(t.indexOf(QLatin1Char('\n'), pos));
    if (e < 0)
        e = int(t.size());
    return { s, e };
}

struct Prefix {
    int len = 0;
    QString kind;
};

Prefix prefixOf(const QString &line)
{
    static const QRegularExpression check(QStringLiteral("^- \\[([ xX])\\] "));
    static const QRegularExpression bullet(QStringLiteral("^[-*+] "));
    static const QRegularExpression heading(QStringLiteral("^#{1,3} "));
    if (auto m = check.match(line); m.hasMatch())
        return { int(m.capturedLength(0)),
                 m.captured(1) == QLatin1String(" ") ? QStringLiteral("check") : QStringLiteral("checked") };
    if (auto m = bullet.match(line); m.hasMatch())
        return { int(m.capturedLength(0)), QStringLiteral("bullet") };
    if (auto m = heading.match(line); m.hasMatch())
        return { int(m.capturedLength(0)), QStringLiteral("heading") };
    return {};
}

QString prefixFor(const QString &kind)
{
    if (kind == QLatin1String("heading"))
        return QStringLiteral("# ");
    if (kind == QLatin1String("bullet"))
        return QStringLiteral("- ");
    if (kind == QLatin1String("check"))
        return QStringLiteral("- [ ] ");
    return {};
}

bool sameFamily(const QString &have, const QString &want)
{
    if (want == QLatin1String("check"))
        return have == QLatin1String("check") || have == QLatin1String("checked");
    return have == want;
}

} // namespace

QVariantMap NoteOps::edit(int start, int end, const QString &insert, int selStart, int selEnd)
{
    return { { QStringLiteral("start"), start },   { QStringLiteral("end"), end },
             { QStringLiteral("insert"), insert }, { QStringLiteral("selStart"), selStart },
             { QStringLiteral("selEnd"), selEnd } };
}

QString NoteOps::stripMarkers(const QString &lineIn) const
{
    QString line = lineIn;
    line.remove(QRegularExpression(QStringLiteral("^(#{1,3} |[-*+] \\[[ xX]\\] |[-*+] )")));
    line.remove(QStringLiteral("**"));
    // Underscore emphasis only when it wraps a word (keeps snake_case intact).
    line.replace(QRegularExpression(QStringLiteral("(^|\\W)_([^_\\s][^_]*)_(?=\\W|$)")), QStringLiteral("\\1\\2"));
    return line.trimmed();
}

QString NoteOps::title(const QString &text) const
{
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &l : lines) {
        const QString s = stripMarkers(l);
        if (!s.isEmpty())
            return s;
    }
    return QStringLiteral("New Note");
}

QString NoteOps::snippet(const QString &text) const
{
    const QStringList lines = text.split(QLatin1Char('\n'));
    bool seenTitle = false;
    for (const QString &l : lines) {
        const QString s = stripMarkers(l);
        if (s.isEmpty())
            continue;
        if (!seenTitle) {
            seenTitle = true;
            continue;
        }
        return s;
    }
    return {};
}

QString NoteOps::lineKind(const QString &line) const
{
    return prefixOf(line).kind;
}

int NoteOps::prefixLength(const QString &line) const
{
    return prefixOf(line).len;
}

int NoteOps::wordCount(const QString &text) const
{
    return int(text.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts).size());
}

QVariantMap NoteOps::toggleWrap(const QString &text, int selStart, int selEnd, const QString &marker) const
{
    if (selStart > selEnd)
        std::swap(selStart, selEnd);
    selStart = qBound(0, selStart, int(text.size()));
    selEnd = qBound(0, selEnd, int(text.size()));
    const int m = int(marker.size());
    // Never wrap across lines: clamp to the line of the selection start.
    const Line ln = lineAt(text, selStart);
    if (selEnd > ln.end)
        selEnd = ln.end;

    // 1. Markers just outside the selection: unwrap.
    if (selStart != selEnd && selStart - m >= ln.start && selEnd + m <= ln.end
        && text.mid(selStart - m, m) == marker && text.mid(selEnd, m) == marker) {
        const QString inner = text.mid(selStart, selEnd - selStart);
        return edit(selStart - m, selEnd + m, inner, selStart - m, selStart - m + int(inner.size()));
    }
    // 2. Markers inside the selection: unwrap.
    if (selEnd - selStart >= 2 * m && text.mid(selStart, m) == marker && text.mid(selEnd - m, m) == marker) {
        const QString inner = text.mid(selStart + m, selEnd - selStart - 2 * m);
        return edit(selStart, selEnd, inner, selStart, selStart + int(inner.size()));
    }
    if (selStart == selEnd) {
        // 3. Caret inside an already wrapped span: unwrap it.
        const QString line = text.mid(ln.start, ln.end - ln.start);
        const int rel = selStart - ln.start;
        const int open = rel - m >= 0 ? int(line.lastIndexOf(marker, rel - m)) : -1;
        if (open >= 0 && open + m <= rel && line.left(open).count(marker) % 2 == 0) {
            const int close = int(line.indexOf(marker, qMax(rel, open + m)));
            if (close >= 0) {
                const QString inner = line.mid(open + m, close - open - m);
                const int caret = ln.start + open + qMin(int(inner.size()), rel - open - m);
                return edit(ln.start + open, ln.start + close + m, inner, caret, caret);
            }
        }
        // 4. Empty caret: insert a pair and put the caret inside.
        return edit(selStart, selStart, marker + marker, selStart + m, selStart + m);
    }
    // 5. Wrap the selection.
    const QString inner = text.mid(selStart, selEnd - selStart);
    return edit(selStart, selEnd, marker + inner + marker, selStart + m, selStart + m + int(inner.size()));
}

QVariantMap NoteOps::toggleLine(const QString &text, int selStart, int selEnd, const QString &kind) const
{
    if (selStart > selEnd)
        std::swap(selStart, selEnd);
    const QString want = prefixFor(kind);
    if (want.isEmpty())
        return {};
    const int first = lineAt(text, selStart).start;
    // A selection that ends right after a newline does not include the next line.
    const int endPos = (selEnd > selStart && selEnd > 0 && selEnd <= text.size() && text.at(selEnd - 1) == QLatin1Char('\n'))
                           ? selEnd - 1
                           : selEnd;
    const int last = lineAt(text, endPos).end;
    const QStringList lines = text.mid(first, last - first).split(QLatin1Char('\n'));

    bool all = true;
    for (const QString &l : lines) {
        if (l.isEmpty() && lines.size() > 1)
            continue; // blank separators do not count
        if (!sameFamily(prefixOf(l).kind, kind))
            all = false;
    }
    QStringList out;
    for (const QString &l : lines) {
        if (l.isEmpty() && lines.size() > 1) {
            out << l;
            continue;
        }
        const Prefix p = prefixOf(l);
        const QString body = l.mid(p.len);
        if (all)
            out << body;
        else if (sameFamily(p.kind, kind))
            out << l;
        else
            out << want + body;
    }
    const QString joined = out.join(QLatin1Char('\n'));
    if (selStart == selEnd) {
        // Keep the caret at the same distance from the end of its line.
        const int caret = first + int(joined.size()) - (last - selStart);
        return edit(first, last, joined, qMax(first, caret), qMax(first, caret));
    }
    return edit(first, last, joined, first, first + int(joined.size()));
}

QVariantMap NoteOps::enter(const QString &text, int pos) const
{
    pos = qBound(0, pos, int(text.size()));
    const Line ln = lineAt(text, pos);
    const QString line = text.mid(ln.start, ln.end - ln.start);
    const Prefix p = prefixOf(line);
    if (p.kind.isEmpty() || p.kind == QLatin1String("heading"))
        return {};
    if (pos - ln.start < p.len)
        return {}; // caret inside the marker: plain newline
    const QString content = line.mid(p.len);
    if (content.trimmed().isEmpty()) {
        // Enter on an empty item ends the list: strip the marker and leave the line empty.
        return edit(ln.start, ln.end, QString(), ln.start, ln.start);
    }
    const QString next = QLatin1Char('\n') + (p.kind == QLatin1String("bullet") ? line.left(p.len) : QStringLiteral("- [ ] "));
    const int caret = pos + int(next.size());
    return edit(pos, pos, next, caret, caret);
}

QVariantMap NoteOps::activeFormats(const QString &text, int selStart, int selEnd) const
{
    if (selStart > selEnd)
        std::swap(selStart, selEnd);
    const Line ln = lineAt(text, selStart);
    const QString line = text.mid(ln.start, ln.end - ln.start);
    const QString kind = prefixOf(line).kind;
    const int rel = selStart - ln.start;
    auto wrapped = [&](const QString &marker) {
        const int m = int(marker.size());
        const int open = rel - m >= 0 ? int(line.lastIndexOf(marker, rel - m)) : -1;
        if (open < 0 || open + m > rel || line.left(open).count(marker) % 2 != 0)
            return false;
        const int close = int(line.indexOf(marker, qMax(rel, open + m)));
        return close >= 0 && (selEnd - ln.start) <= close;
    };
    return { { QStringLiteral("bold"), wrapped(QStringLiteral("**")) },
             { QStringLiteral("italic"), wrapped(QStringLiteral("_")) },
             { QStringLiteral("heading"), kind == QLatin1String("heading") },
             { QStringLiteral("bullet"), kind == QLatin1String("bullet") },
             { QStringLiteral("check"), kind == QLatin1String("check") || kind == QLatin1String("checked") } };
}

QVariantList NoteOps::checklistItems(const QString &text) const
{
    QVariantList out;
    int start = 0;
    while (start <= text.size()) {
        int e = int(text.indexOf(QLatin1Char('\n'), start));
        if (e < 0)
            e = int(text.size());
        const Prefix p = prefixOf(text.mid(start, qMin(8, e - start)));
        if (p.kind == QLatin1String("check") || p.kind == QLatin1String("checked"))
            out.append(QVariantMap { { QStringLiteral("start"), start },
                                     { QStringLiteral("mark"), start + 3 },
                                     { QStringLiteral("checked"), p.kind == QLatin1String("checked") } });
        start = e + 1;
    }
    return out;
}

QVariantMap NoteOps::toggleCheckAt(const QString &text, int mark) const
{
    if (mark < 3 || mark >= text.size())
        return {};
    const QChar c = text.at(mark);
    if (c != QLatin1Char(' ') && c != QLatin1Char('x') && c != QLatin1Char('X'))
        return {};
    const QString now = c == QLatin1Char(' ') ? QStringLiteral("x") : QStringLiteral(" ");
    return edit(mark, mark + 1, now, mark + 1, mark + 1);
}

QVariantMap NoteOps::clearChecked(const QString &text) const
{
    QStringList kept;
    bool any = false;
    for (const QString &l : text.split(QLatin1Char('\n'))) {
        if (prefixOf(l).kind == QLatin1String("checked")) {
            any = true;
            continue;
        }
        kept << l;
    }
    if (!any)
        return {};
    return edit(0, int(text.size()), kept.join(QLatin1Char('\n')), 0, 0);
}

int NoteOps::checkedCount(const QString &text) const
{
    int n = 0;
    for (const QVariant &v : checklistItems(text))
        n += v.toMap().value(QStringLiteral("checked")).toBool() ? 1 : 0;
    return n;
}

int NoteOps::checklistCount(const QString &text) const
{
    return int(checklistItems(text).size());
}

bool NoteOps::applyToDocument(QQuickTextDocument *quickDoc, const QVariantMap &e) const
{
    QTextDocument *doc = quickDoc ? quickDoc->textDocument() : nullptr;
    if (!doc || !e.contains(QStringLiteral("insert")))
        return false;
    const int size = doc->characterCount() - 1; // without the final paragraph separator
    const int start = qBound(0, e.value(QStringLiteral("start")).toInt(), size);
    const int end = qBound(start, e.value(QStringLiteral("end")).toInt(), size);
    const QString insert = e.value(QStringLiteral("insert")).toString();
    if (start == end && insert.isEmpty())
        return false;
    QTextCursor c(doc);
    c.beginEditBlock();
    c.setPosition(start);
    c.setPosition(end, QTextCursor::KeepAnchor);
    if (insert.isEmpty())
        c.removeSelectedText();
    else
        c.insertText(insert); // replaces the selection
    c.endEditBlock();
    // Typing right after a command must not merge into the command's undo step.
    doc->setModified(false);
    return true;
}

void NoteOps::breakUndoGroup(QQuickTextDocument *quickDoc) const
{
    // QTextDocument merges consecutive single insertions only while the document is "modified";
    // clearing the flag makes the next insertion an undo step of its own.
    if (QTextDocument *doc = quickDoc ? quickDoc->textDocument() : nullptr)
        doc->setModified(false);
}
