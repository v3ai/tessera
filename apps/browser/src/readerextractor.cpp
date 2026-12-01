// SPDX-License-Identifier: GPL-3.0-or-later
#include "readerextractor.h"

#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QVariantList>

#include <memory>
#include <vector>

namespace {

// ------------------------------------------------------------------ a tiny tolerant DOM

struct Node {
    QString tag;                         // lower case; empty for a text node
    QString text;                        // text nodes only (entities decoded)
    QHash<QString, QString> attrs;
    std::vector<Node *> children;
    Node *parent = nullptr;

    bool isText() const { return tag.isEmpty(); }
    QString attr(const QString &n) const { return attrs.value(n); }
};

struct Document {
    std::vector<std::unique_ptr<Node>> pool;
    Node *root = nullptr;

    Node *make(const QString &tag, Node *parent)
    {
        pool.push_back(std::make_unique<Node>());
        Node *n = pool.back().get();
        n->tag = tag;
        n->parent = parent;
        if (parent)
            parent->children.push_back(n);
        return n;
    }
};

const QSet<QString> &voidTags()
{
    static const QSet<QString> s = { "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
                                     "meta", "param", "source", "track", "wbr" };
    return s;
}

const QSet<QString> &rawTextTags()
{
    static const QSet<QString> s = { "script", "style", "textarea", "title", "noscript", "template" };
    return s;
}

// Block elements that end an open <p> (HTML's implied end tag rule, simplified).
const QSet<QString> &closesParagraph()
{
    static const QSet<QString> s = { "address", "article", "aside", "blockquote", "div", "dl", "fieldset", "figure",
                                     "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "main",
                                     "nav", "ol", "p", "pre", "section", "table", "ul", "li", "figcaption" };
    return s;
}

QString decodeEntities(const QString &in)
{
    if (!in.contains(QLatin1Char('&')))
        return in;
    static const QHash<QString, QString> named = {
        { "amp", "&" }, { "lt", "<" }, { "gt", ">" }, { "quot", "\"" }, { "apos", "'" }, { "nbsp", QString(QChar(0xA0)) },
        { "mdash", QString(QChar(0x2014)) }, { "ndash", QString(QChar(0x2013)) }, { "hellip", QString(QChar(0x2026)) },
        { "rsquo", QString(QChar(0x2019)) }, { "lsquo", QString(QChar(0x2018)) }, { "rdquo", QString(QChar(0x201D)) },
        { "ldquo", QString(QChar(0x201C)) }, { "copy", QString(QChar(0xA9)) }, { "middot", QString(QChar(0xB7)) },
        { "laquo", QString(QChar(0xAB)) }, { "raquo", QString(QChar(0xBB)) }, { "eacute", QString(QChar(0xE9)) },
    };
    QString out;
    out.reserve(in.size());
    for (int i = 0; i < in.size(); ++i) {
        const QChar c = in.at(i);
        if (c != QLatin1Char('&')) {
            out += c;
            continue;
        }
        const int semi = in.indexOf(QLatin1Char(';'), i + 1);
        if (semi < 0 || semi - i > 10) {
            out += c;
            continue;
        }
        const QString name = in.mid(i + 1, semi - i - 1);
        if (name.startsWith(QLatin1Char('#'))) {
            bool ok = false;
            const uint code = name.size() > 1 && (name.at(1) == QLatin1Char('x') || name.at(1) == QLatin1Char('X'))
                ? name.mid(2).toUInt(&ok, 16) : name.mid(1).toUInt(&ok, 10);
            if (ok && code > 0 && code < 0x110000) {
                const char32_t cp = code;
                out += QString::fromUcs4(&cp, 1);
                i = semi;
                continue;
            }
        } else if (named.contains(name)) {
            out += named.value(name);
            i = semi;
            continue;
        }
        out += c;
    }
    return out;
}

class Parser
{
public:
    explicit Parser(const QString &src) : s(src) {}

    void parse(Document &doc)
    {
        doc.root = doc.make(QStringLiteral("#document"), nullptr);
        stack = { doc.root };
        int i = 0;
        const int n = s.size();
        while (i < n) {
            const int lt = s.indexOf(QLatin1Char('<'), i);
            if (lt < 0) {
                text(doc, s.mid(i));
                break;
            }
            if (lt > i)
                text(doc, s.mid(i, lt - i));
            i = lt;
            if (s.mid(i, 4) == QLatin1String("<!--")) {
                const int end = s.indexOf(QLatin1String("-->"), i + 4);
                i = end < 0 ? n : end + 3;
            } else if (i + 1 < n && (s.at(i + 1) == QLatin1Char('!') || s.at(i + 1) == QLatin1Char('?'))) {
                const int end = s.indexOf(QLatin1Char('>'), i);
                i = end < 0 ? n : end + 1;
            } else if (i + 1 < n && s.at(i + 1) == QLatin1Char('/')) {
                const int end = s.indexOf(QLatin1Char('>'), i);
                const QString name = s.mid(i + 2, (end < 0 ? n : end) - i - 2).trimmed().toLower();
                closeTag(name);
                i = end < 0 ? n : end + 1;
            } else if (i + 1 < n && s.at(i + 1).isLetter()) {
                i = startTag(doc, i);
            } else {
                text(doc, QStringLiteral("<"));
                ++i;
            }
        }
    }

private:
    Node *current() const { return stack.back(); }

    void text(Document &doc, const QString &raw)
    {
        if (raw.isEmpty())
            return;
        Node *t = doc.make(QString(), current());
        t->text = decodeEntities(raw);
    }

    bool inStack(const QString &tag, const QSet<QString> &stopAt = {}) const
    {
        for (int k = int(stack.size()) - 1; k > 0; --k) {
            if (stack[k]->tag == tag)
                return true;
            if (stopAt.contains(stack[k]->tag))
                return false;
        }
        return false;
    }

    void closeTag(const QString &name)
    {
        if (!inStack(name))
            return;                              // stray end tag
        while (stack.size() > 1) {
            const QString t = stack.back()->tag;
            stack.pop_back();
            if (t == name)
                break;
        }
    }

    int startTag(Document &doc, int i)
    {
        const int n = s.size();
        int j = i + 1;
        while (j < n && (s.at(j).isLetterOrNumber() || s.at(j) == QLatin1Char('-') || s.at(j) == QLatin1Char(':')))
            ++j;
        const QString name = s.mid(i + 1, j - i - 1).toLower();
        QHash<QString, QString> attrs;
        bool selfClosing = false;
        // attributes
        while (j < n) {
            while (j < n && s.at(j).isSpace())
                ++j;
            if (j >= n)
                break;
            const QChar c = s.at(j);
            if (c == QLatin1Char('>')) {
                ++j;
                break;
            }
            if (c == QLatin1Char('/')) {
                selfClosing = true;
                ++j;
                continue;
            }
            int k = j;
            while (k < n && !s.at(k).isSpace() && s.at(k) != QLatin1Char('=') && s.at(k) != QLatin1Char('>')
                   && s.at(k) != QLatin1Char('/'))
                ++k;
            const QString an = s.mid(j, k - j).toLower();
            j = k;
            while (j < n && s.at(j).isSpace())
                ++j;
            QString value;
            if (j < n && s.at(j) == QLatin1Char('=')) {
                ++j;
                while (j < n && s.at(j).isSpace())
                    ++j;
                if (j < n && (s.at(j) == QLatin1Char('"') || s.at(j) == QLatin1Char('\''))) {
                    const QChar q = s.at(j);
                    const int end = s.indexOf(q, j + 1);
                    value = s.mid(j + 1, (end < 0 ? n : end) - j - 1);
                    j = end < 0 ? n : end + 1;
                } else {
                    int e = j;
                    while (e < n && !s.at(e).isSpace() && s.at(e) != QLatin1Char('>'))
                        ++e;
                    value = s.mid(j, e - j);
                    j = e;
                }
            }
            if (!an.isEmpty() && !attrs.contains(an))
                attrs.insert(an, decodeEntities(value));
            if (k == j && an.isEmpty())
                ++j;                             // never stall on odd characters
        }

        // Implied end tags.
        if (closesParagraph().contains(name) && inStack(QStringLiteral("p"), { "div", "article", "section", "blockquote", "li", "td", "th" }))
            closeTag(QStringLiteral("p"));
        if (name == QLatin1String("li") && inStack(QStringLiteral("li"), { "ul", "ol" }))
            closeTag(QStringLiteral("li"));
        if ((name == QLatin1String("td") || name == QLatin1String("th")) && (inStack("td", { "tr" }) || inStack("th", { "tr" })))
            closeTag(current()->tag);
        if (name == QLatin1String("tr") && inStack(QStringLiteral("tr"), { "table" }))
            closeTag(QStringLiteral("tr"));

        Node *el = doc.make(name, current());
        el->attrs = attrs;
        if (voidTags().contains(name) || selfClosing)
            return j;
        if (rawTextTags().contains(name)) {
            const QString close = QStringLiteral("</") + name;
            const int end = s.indexOf(close, j, Qt::CaseInsensitive);
            Node *t = doc.make(QString(), el);
            const QString raw = s.mid(j, (end < 0 ? n : end) - j);
            t->text = name == QLatin1String("title") ? decodeEntities(raw) : raw;
            if (end < 0)
                return n;
            const int gt = s.indexOf(QLatin1Char('>'), end);
            return gt < 0 ? n : gt + 1;
        }
        stack.push_back(el);
        return j;
    }

    const QString &s;
    std::vector<Node *> stack;
};

// ------------------------------------------------------------------ helpers

QString collapsed(const QString &t)
{
    return t.simplified();
}

void textOf(const Node *n, QString &out)
{
    if (n->isText()) {
        out += n->text;
        return;
    }
    if (rawTextTags().contains(n->tag))
        return;
    if (n->tag == QLatin1String("br"))
        out += QLatin1Char(' ');
    for (const Node *c : n->children)
        textOf(c, out);
}

QString textOf(const Node *n)
{
    QString s;
    textOf(n, s);
    return collapsed(s);
}

void collect(Node *n, std::vector<Node *> &out)
{
    out.push_back(n);
    for (Node *c : n->children)
        collect(c, out);
}

Node *firstTag(Node *n, const QString &tag)
{
    if (n->tag == tag)
        return n;
    for (Node *c : n->children)
        if (Node *r = firstTag(c, tag))
            return r;
    return nullptr;
}

bool unlikely(const Node *n)
{
    static const QRegularExpression re(QStringLiteral("nav|footer|comment|sidebar|share|promo|related|advert|banner|menu|cookie"),
                                       QRegularExpression::CaseInsensitiveOption);
    const QString key = n->attr(QStringLiteral("class")) + QLatin1Char(' ') + n->attr(QStringLiteral("id"));
    return key.size() > 1 && re.match(key).hasMatch();
}

bool insideMain(const Node *n)
{
    for (const Node *p = n; p; p = p->parent)
        if (p->tag == QLatin1String("article") || p->tag == QLatin1String("main") || p->attr(QStringLiteral("role")) == QLatin1String("main"))
            return true;
    return false;
}

bool insideBoilerplate(const Node *n)
{
    for (const Node *p = n; p; p = p->parent)
        if (p->tag == QLatin1String("nav") || p->tag == QLatin1String("footer") || p->tag == QLatin1String("aside")
            || p->tag == QLatin1String("form"))
            return true;
    return false;
}

QString resolved(const QUrl &base, const QString &ref)
{
    const QString r = ref.trimmed();
    if (r.isEmpty())
        return r;
    const QUrl u = base.resolved(QUrl(r));
    const QString scheme = u.scheme().toLower();
    // Never carry script URLs into the reader.
    if (scheme == QLatin1String("javascript") || scheme == QLatin1String("vbscript"))
        return QString();
    return u.toString();
}

QString esc(const QString &t)
{
    return t.toHtmlEscaped();
}

const QSet<QString> &dropped()
{
    static const QSet<QString> s = { "script", "style", "iframe", "object", "embed", "form", "input", "button", "select",
                                     "textarea", "nav", "svg", "noscript", "template", "canvas", "video", "audio", "aside",
                                     "footer", "header", "head", "title", "meta", "link" };
    return s;
}

const QSet<QString> &allowed()
{
    static const QSet<QString> s = { "p", "h2", "h3", "h4", "blockquote", "ul", "ol", "li", "pre", "code", "figure", "img",
                                     "figcaption", "a", "em", "strong", "b", "i", "br", "hr", "table", "thead", "tbody",
                                     "tr", "th", "td" };
    return s;
}

// Allow-listed HTML of `n`'s subtree.
void cleanHtml(const Node *n, const QUrl &base, QString &out, const QString &skipHeading)
{
    if (n->isText()) {
        out += esc(n->text);
        return;
    }
    if (dropped().contains(n->tag) || unlikely(n))
        return;
    if (n->tag == QLatin1String("h1") || (!skipHeading.isEmpty() && n->tag.startsWith(QLatin1Char('h')) && textOf(n) == skipHeading))
        return;                                  // the title is shown separately
    const bool keep = allowed().contains(n->tag);
    if (keep) {
        out += QLatin1Char('<') + n->tag;
        if (n->tag == QLatin1String("a")) {
            const QString h = resolved(base, n->attr(QStringLiteral("href")));
            if (!h.isEmpty())
                out += QStringLiteral(" href=\"") + esc(h) + QLatin1Char('"');
        } else if (n->tag == QLatin1String("img")) {
            const QString src = resolved(base, n->attr(QStringLiteral("src")));
            if (src.isEmpty())
                return;
            out += QStringLiteral(" src=\"") + esc(src) + QStringLiteral("\" alt=\"") + esc(n->attr(QStringLiteral("alt"))) + QLatin1Char('"');
        }
        out += QLatin1Char('>');
        if (voidTags().contains(n->tag))
            return;
    }
    for (const Node *c : n->children)
        cleanHtml(c, base, out, skipHeading);
    if (keep)
        out += QStringLiteral("</") + n->tag + QLatin1Char('>');
}

// StyledText for one block: bold, italic, links and line breaks only.
void inlineText(const Node *n, const QUrl &base, QString &out)
{
    if (n->isText()) {
        out += esc(n->text.simplified().isEmpty() && !n->text.isEmpty() ? QStringLiteral(" ") : n->text);
        return;
    }
    if (dropped().contains(n->tag))
        return;
    QString open, close;
    if (n->tag == QLatin1String("b") || n->tag == QLatin1String("strong")) {
        open = QStringLiteral("<b>");
        close = QStringLiteral("</b>");
    } else if (n->tag == QLatin1String("i") || n->tag == QLatin1String("em")) {
        open = QStringLiteral("<i>");
        close = QStringLiteral("</i>");
    } else if (n->tag == QLatin1String("a")) {
        const QString h = resolved(base, n->attr(QStringLiteral("href")));
        if (!h.isEmpty()) {
            open = QStringLiteral("<a href=\"") + esc(h) + QStringLiteral("\">");
            close = QStringLiteral("</a>");
        }
    } else if (n->tag == QLatin1String("br")) {
        out += QStringLiteral("<br>");
        return;
    }
    out += open;
    for (const Node *c : n->children)
        inlineText(c, base, out);
    out += close;
}

QString inlineOf(const Node *n, const QUrl &base)
{
    QString s;
    for (const Node *c : n->children)
        inlineText(c, base, s);
    // Collapse runs of whitespace (StyledText would keep them).
    static const QRegularExpression ws(QStringLiteral("\\s+"));
    return s.replace(ws, QStringLiteral(" ")).trimmed();
}

QVariantMap block(const QString &type, const QString &text)
{
    QVariantMap m;
    m[QStringLiteral("type")] = type;
    m[QStringLiteral("text")] = text;
    return m;
}

void blocks(const Node *n, const QUrl &base, QVariantList &out, const QString &skipHeading)
{
    for (const Node *c : n->children) {
        if (c->isText()) {
            const QString t = c->text.simplified();
            if (t.size() > 1)                    // loose text directly in the container
                out.append(block(QStringLiteral("p"), esc(t)));
            continue;
        }
        const QString &tag = c->tag;
        if (dropped().contains(tag) || unlikely(c) || tag == QLatin1String("h1"))
            continue;
        if (tag == QLatin1String("p")) {
            const QString t = inlineOf(c, base);
            if (!t.isEmpty())
                out.append(block(QStringLiteral("p"), t));
            for (const Node *g : c->children) {  // images inside paragraphs
                if (g->tag != QLatin1String("img"))
                    continue;
                const QString src = resolved(base, g->attr(QStringLiteral("src")));
                if (src.isEmpty())
                    continue;
                QVariantMap m = block(QStringLiteral("img"), QString());
                m[QStringLiteral("src")] = src;
                m[QStringLiteral("alt")] = g->attr(QStringLiteral("alt"));
                out.append(m);
            }
        } else if (tag == QLatin1String("h2") || tag == QLatin1String("h3") || tag == QLatin1String("h4")
                   || tag == QLatin1String("h5") || tag == QLatin1String("h6")) {
            const QString plain = textOf(c);
            if (plain.isEmpty() || plain == skipHeading)
                continue;
            out.append(block(tag == QLatin1String("h2") ? tag : (tag == QLatin1String("h3") ? tag : QStringLiteral("h4")), esc(plain)));
        } else if (tag == QLatin1String("blockquote")) {
            QVariantMap q = block(QStringLiteral("quote"), inlineOf(c, base));
            out.append(q);
        } else if (tag == QLatin1String("ul") || tag == QLatin1String("ol")) {
            int number = 0;
            for (const Node *li : c->children) {
                if (li->tag != QLatin1String("li"))
                    continue;
                QVariantMap m = block(QStringLiteral("li"), inlineOf(li, base));
                m[QStringLiteral("ordered")] = tag == QLatin1String("ol");
                m[QStringLiteral("number")] = ++number;
                out.append(m);
            }
        } else if (tag == QLatin1String("pre")) {
            out.append(block(QStringLiteral("pre"), esc(textOf(c))));
        } else if (tag == QLatin1String("img")) {
            const QString src = resolved(base, c->attr(QStringLiteral("src")));
            if (src.isEmpty())
                continue;
            QVariantMap m = block(QStringLiteral("img"), QString());
            m[QStringLiteral("src")] = src;
            m[QStringLiteral("alt")] = c->attr(QStringLiteral("alt"));
            out.append(m);
        } else if (tag == QLatin1String("figcaption")) {
            out.append(block(QStringLiteral("caption"), esc(textOf(c))));
        } else if (tag == QLatin1String("hr")) {
            out.append(block(QStringLiteral("hr"), QString()));
        } else if (tag == QLatin1String("table")) {
            std::vector<Node *> all;
            collect(const_cast<Node *>(c), all);
            for (const Node *tr : all) {
                if (tr->tag != QLatin1String("tr"))
                    continue;
                QStringList cells;
                for (const Node *td : tr->children)
                    if (td->tag == QLatin1String("td") || td->tag == QLatin1String("th"))
                        cells << esc(textOf(td));
                if (!cells.isEmpty())
                    out.append(block(QStringLiteral("p"), cells.join(QStringLiteral("  ·  "))));
            }
        } else {
            blocks(c, base, out, skipHeading);   // div, section, figure, span ...: descend
        }
    }
}

QString meta(const std::vector<Node *> &all, const QStringList &keys)
{
    for (const QString &k : keys) {
        for (const Node *n : all) {
            if (n->tag != QLatin1String("meta"))
                continue;
            if (n->attr(QStringLiteral("property")) == k || n->attr(QStringLiteral("name")) == k) {
                const QString v = n->attr(QStringLiteral("content")).simplified();
                if (!v.isEmpty())
                    return v;
            }
        }
    }
    return QString();
}

} // namespace

ReaderExtractor::ReaderExtractor(QObject *parent)
    : QObject(parent)
{
}

QVariantMap ReaderExtractor::extract(const QString &html, const QString &pageUrl)
{
    QVariantMap r;
    r[QStringLiteral("readable")] = false;
    Document doc;
    Parser(html).parse(doc);
    std::vector<Node *> all;
    collect(doc.root, all);
    const QUrl base(pageUrl);

    // ---- candidate
    Node *best = nullptr;
    double bestScore = 0;
    int bestParas = 0;
    int bestChars = 0;
    for (Node *n : all) {
        if (n->isText() || rawTextTags().contains(n->tag) || insideBoilerplate(n))
            continue;
        int paras = 0;
        int chars = 0;
        for (const Node *c : n->children) {
            if (c->tag != QLatin1String("p"))
                continue;
            const int len = int(textOf(c).size());
            if (len > MinParagraphChars) {
                ++paras;
                chars += len;
            }
        }
        if (paras == 0)
            continue;
        double score = chars;
        if (insideMain(n))
            score *= 1.5;
        if (unlikely(n))
            score *= 0.3;
        if (score > bestScore) {
            bestScore = score;
            best = n;
            bestParas = paras;
            bestChars = chars;
        }
    }
    r[QStringLiteral("paragraphs")] = bestParas;
    r[QStringLiteral("textLength")] = bestChars;
    if (!best || bestParas < MinParagraphs || bestChars < MinTextChars)
        return r;

    // ---- metadata
    QString title = meta(all, { QStringLiteral("og:title"), QStringLiteral("twitter:title") });
    Node *h1 = nullptr;
    for (Node *p = best; p && !h1; p = p->parent)
        h1 = firstTag(p, QStringLiteral("h1"));
    if (title.isEmpty() && h1)
        title = textOf(h1);
    if (title.isEmpty())
        if (Node *t = firstTag(doc.root, QStringLiteral("title")))
            title = textOf(t);
    QString byline = meta(all, { QStringLiteral("author"), QStringLiteral("article:author") });
    if (byline.isEmpty()) {
        static const QRegularExpression byRe(QStringLiteral("byline|author"), QRegularExpression::CaseInsensitiveOption);
        for (const Node *n : all) {
            if (n->isText())
                continue;
            const QString key = n->attr(QStringLiteral("class")) + QLatin1Char(' ') + n->attr(QStringLiteral("rel"));
            if (key.size() > 1 && byRe.match(key).hasMatch()) {
                const QString t = textOf(n);
                if (!t.isEmpty() && t.size() < 100) {
                    byline = t;
                    break;
                }
            }
        }
    }
    QString site = meta(all, { QStringLiteral("og:site_name"), QStringLiteral("application-name") });
    if (site.isEmpty()) {
        site = base.host();
        if (site.startsWith(QLatin1String("www.")))
            site = site.mid(4);
    }
    QString published = meta(all, { QStringLiteral("article:published_time"), QStringLiteral("date") });
    if (published.isEmpty())
        for (const Node *n : all)
            if (n->tag == QLatin1String("time") && !n->attr(QStringLiteral("datetime")).isEmpty()) {
                published = n->attr(QStringLiteral("datetime"));
                break;
            }
    QString lead = meta(all, { QStringLiteral("og:image") });
    if (lead.isEmpty())
        if (Node *img = firstTag(best, QStringLiteral("img")))
            lead = img->attr(QStringLiteral("src"));

    // ---- content
    QString cleaned;
    cleanHtml(best, base, cleaned, title);
    QVariantList list;
    blocks(best, base, list, title);
    // Remove a byline paragraph repeated in the body.
    if (!byline.isEmpty() && !list.isEmpty()) {
        const QVariantMap first = list.first().toMap();
        if (first.value(QStringLiteral("type")).toString() == QLatin1String("p")
            && first.value(QStringLiteral("text")).toString() == byline.toHtmlEscaped())
            list.removeFirst();
    }
    QString excerpt;
    int words = 0;
    for (const QVariant &v : std::as_const(list)) {
        const QVariantMap m = v.toMap();
        QString plain = m.value(QStringLiteral("text")).toString();
        static const QRegularExpression tags(QStringLiteral("<[^>]*>"));
        plain.remove(tags);
        words += int(plain.split(QLatin1Char(' '), Qt::SkipEmptyParts).size());
        if (excerpt.isEmpty() && m.value(QStringLiteral("type")).toString() == QLatin1String("p") && plain.size() > MinParagraphChars)
            excerpt = plain.size() > 160 ? plain.left(157).trimmed() + QStringLiteral("...") : plain;
    }

    r[QStringLiteral("readable")] = true;
    r[QStringLiteral("title")] = title;
    r[QStringLiteral("byline")] = byline;
    r[QStringLiteral("siteName")] = site;
    r[QStringLiteral("published")] = published;
    r[QStringLiteral("leadImage")] = lead.isEmpty() ? QString() : resolved(base, lead);
    r[QStringLiteral("html")] = cleaned;
    r[QStringLiteral("blocks")] = list;
    r[QStringLiteral("excerpt")] = excerpt;
    r[QStringLiteral("minutes")] = qMax(1, int(words / 220.0 + 0.5));
    return r;
}
