#include "vcard.h"

#include <QDate>
#include <QRegularExpression>
#include <QUuid>

namespace vcard {

// ---------------------------------------------------------------- text escaping

QString escapeText(const QString &s)
{
    QString out;
    out.reserve(s.size() + 8);
    for (const QChar c : s) {
        switch (c.unicode()) {
        case '\\': out += QLatin1String("\\\\"); break;
        case ',': out += QLatin1String("\\,"); break;
        case ';': out += QLatin1String("\\;"); break;
        case '\n': out += QLatin1String("\\n"); break;
        case '\r': break;
        default: out += c;
        }
    }
    return out;
}

QString unescapeText(const QString &s)
{
    QString out;
    out.reserve(s.size());
    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (c == QLatin1Char('\\') && i + 1 < s.size()) {
            const QChar n = s.at(++i);
            if (n == QLatin1Char('n') || n == QLatin1Char('N'))
                out += QLatin1Char('\n');
            else
                out += n;      // \\ \, \; and anything else: the character itself
        } else {
            out += c;
        }
    }
    return out;
}

// Splits at `sep` characters that are not escaped; the pieces stay escaped.
static QStringList splitUnescaped(const QString &s, QChar sep)
{
    QStringList parts;
    QString cur;
    for (int i = 0; i < s.size(); ++i) {
        const QChar c = s.at(i);
        if (c == QLatin1Char('\\') && i + 1 < s.size()) {
            cur += c;
            cur += s.at(++i);
        } else if (c == sep) {
            parts << cur;
            cur.clear();
        } else {
            cur += c;
        }
    }
    parts << cur;
    return parts;
}

// ---------------------------------------------------------------- folding

QByteArray foldLine(const QString &line)
{
    const QByteArray raw = line.toUtf8();
    QByteArray out;
    int lineLen = 0;       // octets on the current physical line (continuation lines carry a leading space)
    int i = 0;
    while (i < raw.size()) {
        const uchar b = uchar(raw.at(i));
        int n = 1;
        if (b >= 0xF0) n = 4;
        else if (b >= 0xE0) n = 3;
        else if (b >= 0xC0) n = 2;
        n = qMin(n, int(raw.size()) - i);
        if (lineLen + n > 75) {
            out += "\r\n ";
            lineLen = 1;
        }
        out += raw.mid(i, n);
        lineLen += n;
        i += n;
    }
    return out;
}

// ---------------------------------------------------------------- normalisation

QString normalizeBirthday(const QString &sIn)
{
    const QString s = sIn.trimmed();
    static const QRegularExpression full(QStringLiteral("^(\\d{4})-?(\\d{2})-?(\\d{2})(?:T.*)?$"));
    static const QRegularExpression noYear(QStringLiteral("^--(\\d{2})-?(\\d{2})$"));
    auto valid = [](int y, int m, int d) {
        if (y == 0)
            return m >= 1 && m <= 12 && d >= 1 && d <= 31;      // year-less
        return QDate::isValid(y, m, d);
    };
    QRegularExpressionMatch m = full.match(s);
    if (m.hasMatch()) {
        const int y = m.captured(1).toInt(), mo = m.captured(2).toInt(), d = m.captured(3).toInt();
        if (!valid(y, mo, d))
            return {};
        return y == 0 ? QStringLiteral("--%1-%2").arg(m.captured(2), m.captured(3))
                      : QStringLiteral("%1-%2-%3").arg(m.captured(1), m.captured(2), m.captured(3));
    }
    m = noYear.match(s);
    if (m.hasMatch() && valid(0, m.captured(1).toInt(), m.captured(2).toInt()))
        return QStringLiteral("--%1-%2").arg(m.captured(1), m.captured(2));
    return {};
}

static QString birthdayForFile(const QString &b)
{
    QString s = b;
    s.remove(QLatin1Char('-'));
    return b.startsWith(QLatin1String("--")) ? QStringLiteral("--") + s : s;
}

QString normalizeType(const QStringList &params)
{
    QStringList t;
    for (const QString &p : params)
        t << p.toLower();
    if (t.contains(QLatin1String("cell")) || t.contains(QLatin1String("mobile")))
        return QStringLiteral("mobile");
    if (t.contains(QLatin1String("home")))
        return QStringLiteral("home");
    if (t.contains(QLatin1String("work")))
        return QStringLiteral("work");
    if (t.contains(QLatin1String("fax")))
        return QStringLiteral("fax");
    return QStringLiteral("other");
}

static QString typeToFile(const QString &t)
{
    if (t == QLatin1String("mobile"))
        return QStringLiteral("cell");
    return t.isEmpty() ? QStringLiteral("other") : t;
}

// ---------------------------------------------------------------- Contact helpers

QString Contact::displayName() const
{
    QStringList parts;
    for (const QString &p : {prefix, given, middle, family, suffix})
        if (!p.trimmed().isEmpty())
            parts << p.trimmed();
    if (!parts.isEmpty())
        return parts.join(QLatin1Char(' '));
    if (!fn.trimmed().isEmpty())
        return fn.trimmed();
    if (!nickname.isEmpty())
        return nickname;
    if (!org.isEmpty())
        return org;
    if (!phones.isEmpty())
        return phones.first().value;
    if (!emails.isEmpty())
        return emails.first().value;
    return {};
}

QString Contact::sortKey() const
{
    if (!family.isEmpty() || !given.isEmpty())
        return (family + QLatin1Char(' ') + given).trimmed();
    const QString n = displayName();
    // "Ada Lovelace" known only from FN: sort by the last word like a family name.
    const int sp = n.lastIndexOf(QLatin1Char(' '));
    if (!fn.isEmpty() && sp > 0 && org.isEmpty())
        return n.mid(sp + 1) + QLatin1Char(' ') + n.left(sp);
    return n;
}

bool Contact::isEmpty() const
{
    return displayName().isEmpty() && phones.isEmpty() && emails.isEmpty() && addresses.isEmpty()
        && birthday.isEmpty() && note.isEmpty();
}

// ---------------------------------------------------------------- parsing

namespace {

struct Line {
    QString name;                         // upper case, group prefix removed
    QMultiMap<QString, QString> params;   // upper-case key -> values
    QString value;                        // still escaped
    QString raw;                          // unfolded original line
    QStringList bare;                     // v2.1 bare params (TEL;CELL;VOICE:)
};

// Splits at `sep` outside double quotes.
QStringList splitQuoted(const QString &s, QChar sep)
{
    QStringList out;
    QString cur;
    bool quoted = false;
    for (const QChar c : s) {
        if (c == QLatin1Char('"'))
            quoted = !quoted;
        if (c == sep && !quoted) {
            out << cur;
            cur.clear();
        } else {
            cur += c;
        }
    }
    out << cur;
    return out;
}

// vCard 2.1 quoted-printable value -> the escaped-text form the rest of the parser expects
// (a decoded ; , backslash or newline is a literal, so it gets a backslash).
QString decodeQuotedPrintable(const QString &v, bool latin1)
{
    const QByteArray in = v.toUtf8();
    QByteArray out;
    for (int i = 0; i < in.size(); ++i) {
        const char ch = in.at(i);
        if (ch == '=' && i + 2 < in.size() + 0 + 1) {
            bool ok = false;
            const int b = in.mid(i + 1, 2).toInt(&ok, 16);
            if (ok && in.mid(i + 1, 2).size() == 2) {
                i += 2;
                if (b == ';' || b == ',' || b == '\\') { out += '\\'; out += char(b); }
                else if (b == '\n') out += "\\n";
                else if (b == '\r') {}
                else out += char(b);
                continue;
            }
        }
        out += ch;
    }
    return latin1 ? QString::fromLatin1(out) : QString::fromUtf8(out);
}

bool parseLine(const QString &raw, Line &l)
{
    // name[;params]:value, the first ':' outside quotes ends the head.
    int colon = -1;
    bool quoted = false;
    for (int i = 0; i < raw.size(); ++i) {
        const QChar c = raw.at(i);
        if (c == QLatin1Char('"'))
            quoted = !quoted;
        else if (c == QLatin1Char(':') && !quoted) {
            colon = i;
            break;
        }
    }
    if (colon <= 0)
        return false;
    const QStringList head = splitQuoted(raw.left(colon), QLatin1Char(';'));
    QString name = head.first().trimmed();
    const int dot = name.indexOf(QLatin1Char('.'));
    if (dot >= 0)
        name = name.mid(dot + 1);
    l.name = name.toUpper();
    for (int i = 1; i < head.size(); ++i) {
        const QString p = head.at(i);
        const int eq = p.indexOf(QLatin1Char('='));
        if (eq < 0) {
            if (!p.trimmed().isEmpty())
                l.bare << p.trimmed();
            continue;
        }
        const QString key = p.left(eq).trimmed().toUpper();
        for (QString v : splitQuoted(p.mid(eq + 1), QLatin1Char(','))) {
            v = v.trimmed();
            if (v.size() >= 2 && v.startsWith(QLatin1Char('"')) && v.endsWith(QLatin1Char('"'))) {
                v = v.mid(1, v.size() - 2);
                if (key == QLatin1String("TYPE")) {         // TYPE="voice,cell" (vCard 3.0 writers)
                    for (const QString &t : v.split(QLatin1Char(','), Qt::SkipEmptyParts))
                        l.params.insert(key, t.trimmed());
                    continue;
                }
            }
            if (!v.isEmpty())
                l.params.insert(key, v);
        }
    }
    l.value = raw.mid(colon + 1);
    l.raw = raw;
    if (l.bare.contains(QLatin1String("QUOTED-PRINTABLE"), Qt::CaseInsensitive)
        || l.params.values(QStringLiteral("ENCODING")).contains(QLatin1String("QUOTED-PRINTABLE"), Qt::CaseInsensitive)) {
        const QString cs = l.params.value(QStringLiteral("CHARSET")).toUpper();
        l.value = decodeQuotedPrintable(l.value, cs.startsWith(QLatin1String("ISO-8859")) || cs == QLatin1String("LATIN1"));
    }
    return !l.name.isEmpty();
}

QStringList typeParams(const Line &l)
{
    QStringList t = l.params.values(QStringLiteral("TYPE"));
    t += l.bare;
    return t;
}

QString phoneValue(QString v)
{
    v = unescapeText(v).trimmed();
    if (v.startsWith(QLatin1String("tel:"), Qt::CaseInsensitive))
        v = v.mid(4);
    return v;
}

QStringList components(const QString &value, int count)
{
    QStringList parts = splitUnescaped(value, QLatin1Char(';'));
    for (QString &p : parts)
        p = unescapeText(p);
    while (parts.size() < count)
        parts << QString();
    return parts;
}

}  // namespace

QList<Contact> parse(const QByteArray &data)
{
    QString text = QString::fromUtf8(data);
    if (text.startsWith(QChar(0xFEFF)))
        text.remove(0, 1);
    text.replace(QLatin1String("\r\n"), QLatin1String("\n"));
    text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
    // Unfold: a line break followed by one space or tab continues the previous line.
    static const QRegularExpression fold(QStringLiteral("\n[ \t]"));
    text.replace(fold, QString());
    // Quoted-printable soft line breaks (a trailing '=') continue on the next line.
    if (text.contains(QLatin1String("QUOTED-PRINTABLE"), Qt::CaseInsensitive)) {
        const QStringList lines = text.split(QLatin1Char('\n'));
        QStringList merged;
        for (int i = 0; i < lines.size(); ++i) {
            QString ln = lines.at(i);
            if (ln.contains(QLatin1String("QUOTED-PRINTABLE"), Qt::CaseInsensitive)) {
                while (ln.endsWith(QLatin1Char('=')) && i + 1 < lines.size())
                    ln = ln.chopped(1) + lines.at(++i);
            }
            merged << ln;
        }
        text = merged.join(QLatin1Char('\n'));
    }

    QList<Contact> out;
    bool inCard = false;
    Contact c;
    for (const QString &raw : text.split(QLatin1Char('\n'))) {
        if (raw.trimmed().isEmpty())
            continue;
        Line l;
        if (!parseLine(raw, l))
            continue;
        const bool isVcard = l.value.trimmed().compare(QLatin1String("VCARD"), Qt::CaseInsensitive) == 0;
        if (l.name == QLatin1String("BEGIN") && isVcard) {
            inCard = true;
            c = Contact();
            continue;
        }
        if (!inCard)
            continue;
        if (l.name == QLatin1String("END")) {
            if (isVcard) {
                if (c.fn.isEmpty())
                    c.fn = c.displayName();
                out << c;
                inCard = false;
            }
            continue;
        }
        const QString &n = l.name;
        if (n == QLatin1String("VERSION") || n == QLatin1String("PRODID")) {
            continue;
        } else if (n == QLatin1String("UID")) {
            c.uid = unescapeText(l.value).trimmed();
            if (c.uid.startsWith(QLatin1String("urn:uuid:"), Qt::CaseInsensitive))
                c.uid = c.uid.mid(9);
        } else if (n == QLatin1String("FN")) {
            if (c.fn.isEmpty())
                c.fn = unescapeText(l.value).trimmed();
        } else if (n == QLatin1String("N")) {
            const QStringList p = components(l.value, 5);
            c.family = p[0].trimmed();
            c.given = p[1].trimmed();
            c.middle = p[2].trimmed();
            c.prefix = p[3].trimmed();
            c.suffix = p[4].trimmed();
        } else if (n == QLatin1String("NICKNAME")) {
            c.nickname = unescapeText(l.value).trimmed();
        } else if (n == QLatin1String("ORG")) {
            // ORG:Company;Department - shown joined.
            QStringList p = components(l.value, 1);
            p.removeAll(QString());
            c.org = p.join(QLatin1String(", "));
        } else if (n == QLatin1String("TITLE")) {
            c.title = unescapeText(l.value).trimmed();
        } else if (n == QLatin1String("TEL")) {
            const QString v = phoneValue(l.value);
            if (!v.isEmpty())
                c.phones.append({normalizeType(typeParams(l)), v});
        } else if (n == QLatin1String("EMAIL")) {
            const QString v = unescapeText(l.value).trimmed();
            if (!v.isEmpty())
                c.emails.append({normalizeType(typeParams(l)), v});
        } else if (n == QLatin1String("ADR")) {
            const QStringList p = components(l.value, 7);   // pobox;ext;street;locality;region;code;country
            Address a;
            a.type = normalizeType(typeParams(l));
            QStringList street({p[0].trimmed(), p[1].trimmed(), p[2].trimmed()});
            street.removeAll(QString());
            a.street = street.join(QLatin1String(", "));
            a.city = p[3].trimmed();
            a.region = p[4].trimmed();
            a.postcode = p[5].trimmed();
            a.country = p[6].trimmed();
            if (!a.isEmpty())
                c.addresses.append(a);
        } else if (n == QLatin1String("BDAY")) {
            c.birthday = normalizeBirthday(unescapeText(l.value));
        } else if (n == QLatin1String("NOTE")) {
            c.note = unescapeText(l.value);
        } else if (n == QLatin1String("REV")) {
            c.rev = unescapeText(l.value).trimmed();
        } else {
            c.extra << l.raw;
        }
    }
    return out;
}

// ---------------------------------------------------------------- writing

QByteArray serialize(const Contact &c)
{
    QStringList lines;
    lines << QStringLiteral("BEGIN:VCARD") << QStringLiteral("VERSION:4.0")
          << QStringLiteral("PRODID:-//Tessera//Contacts 1.0//EN");
    const QString uid = c.uid.isEmpty() ? QUuid::createUuid().toString(QUuid::WithoutBraces) : c.uid;
    lines << QStringLiteral("UID:") + escapeText(uid);
    QString fn = c.displayName();
    if (fn.isEmpty())
        fn = QStringLiteral("Unnamed");
    lines << QStringLiteral("FN:") + escapeText(fn);
    lines << QStringLiteral("N:%1;%2;%3;%4;%5").arg(escapeText(c.family), escapeText(c.given), escapeText(c.middle),
                                                    escapeText(c.prefix), escapeText(c.suffix));
    if (!c.nickname.isEmpty())
        lines << QStringLiteral("NICKNAME:") + escapeText(c.nickname);
    if (!c.org.isEmpty())
        lines << QStringLiteral("ORG:") + escapeText(c.org);
    if (!c.title.isEmpty())
        lines << QStringLiteral("TITLE:") + escapeText(c.title);
    for (const Typed &t : c.phones)
        if (!t.value.trimmed().isEmpty())
            lines << QStringLiteral("TEL;TYPE=%1:%2").arg(typeToFile(t.type), escapeText(t.value.trimmed()));
    for (const Typed &t : c.emails)
        if (!t.value.trimmed().isEmpty())
            lines << QStringLiteral("EMAIL;TYPE=%1:%2").arg(typeToFile(t.type), escapeText(t.value.trimmed()));
    for (const Address &a : c.addresses)
        if (!a.isEmpty())
            lines << QStringLiteral("ADR;TYPE=%1:;;%2;%3;%4;%5;%6")
                         .arg(typeToFile(a.type), escapeText(a.street), escapeText(a.city), escapeText(a.region),
                              escapeText(a.postcode), escapeText(a.country));
    if (!c.birthday.isEmpty())
        lines << QStringLiteral("BDAY:") + birthdayForFile(c.birthday);
    if (!c.note.isEmpty())
        lines << QStringLiteral("NOTE:") + escapeText(c.note);
    if (!c.rev.isEmpty())
        lines << QStringLiteral("REV:") + c.rev;
    lines << c.extra;
    lines << QStringLiteral("END:VCARD");

    QByteArray out;
    for (const QString &l : lines) {
        out += foldLine(l);
        out += "\r\n";
    }
    return out;
}

QByteArray serialize(const QList<Contact> &cs)
{
    QByteArray out;
    for (const Contact &c : cs)
        out += serialize(c);
    return out;
}

// ---------------------------------------------------------------- QML maps

static QVariantList typedList(const QList<Typed> &l)
{
    QVariantList out;
    for (const Typed &t : l)
        out << QVariantMap{{QStringLiteral("type"), t.type}, {QStringLiteral("value"), t.value}};
    return out;
}

QVariantMap toMap(const Contact &c)
{
    QVariantList adr;
    for (const Address &a : c.addresses)
        adr << QVariantMap{{QStringLiteral("type"), a.type}, {QStringLiteral("street"), a.street},
                           {QStringLiteral("city"), a.city}, {QStringLiteral("region"), a.region},
                           {QStringLiteral("postcode"), a.postcode}, {QStringLiteral("country"), a.country}};
    return {{QStringLiteral("uid"), c.uid},
            {QStringLiteral("name"), c.displayName()},
            {QStringLiteral("prefix"), c.prefix},
            {QStringLiteral("given"), c.given},
            {QStringLiteral("middle"), c.middle},
            {QStringLiteral("family"), c.family},
            {QStringLiteral("suffix"), c.suffix},
            {QStringLiteral("nickname"), c.nickname},
            {QStringLiteral("org"), c.org},
            {QStringLiteral("title"), c.title},
            {QStringLiteral("phones"), typedList(c.phones)},
            {QStringLiteral("emails"), typedList(c.emails)},
            {QStringLiteral("addresses"), adr},
            {QStringLiteral("birthday"), c.birthday},
            {QStringLiteral("note"), c.note},
            {QStringLiteral("rev"), c.rev},
            {QStringLiteral("fn"), c.fn},
            {QStringLiteral("extra"), c.extra}};
}

Contact fromMap(const QVariantMap &m)
{
    auto s = [&](const char *k) { return m.value(QLatin1String(k)).toString().trimmed(); };
    Contact c;
    c.uid = s("uid");
    c.fn = s("fn");
    c.prefix = s("prefix");
    c.given = s("given");
    c.middle = s("middle");
    c.family = s("family");
    c.suffix = s("suffix");
    c.nickname = s("nickname");
    c.org = s("org");
    c.title = s("title");
    c.birthday = normalizeBirthday(s("birthday"));
    c.note = m.value(QStringLiteral("note")).toString();
    c.rev = s("rev");
    c.extra = m.value(QStringLiteral("extra")).toStringList();
    for (const QVariant &v : m.value(QStringLiteral("phones")).toList()) {
        const QVariantMap t = v.toMap();
        const QString val = t.value(QStringLiteral("value")).toString().trimmed();
        if (!val.isEmpty())
            c.phones.append({t.value(QStringLiteral("type")).toString(), val});
    }
    for (const QVariant &v : m.value(QStringLiteral("emails")).toList()) {
        const QVariantMap t = v.toMap();
        const QString val = t.value(QStringLiteral("value")).toString().trimmed();
        if (!val.isEmpty())
            c.emails.append({t.value(QStringLiteral("type")).toString(), val});
    }
    for (const QVariant &v : m.value(QStringLiteral("addresses")).toList()) {
        const QVariantMap t = v.toMap();
        Address a;
        a.type = t.value(QStringLiteral("type")).toString();
        a.street = t.value(QStringLiteral("street")).toString().trimmed();
        a.city = t.value(QStringLiteral("city")).toString().trimmed();
        a.region = t.value(QStringLiteral("region")).toString().trimmed();
        a.postcode = t.value(QStringLiteral("postcode")).toString().trimmed();
        a.country = t.value(QStringLiteral("country")).toString().trimmed();
        if (!a.isEmpty())
            c.addresses.append(a);
    }
    // FN is recomputed from the parts on save; when parts exist the old FN is stale.
    if (!c.given.isEmpty() || !c.family.isEmpty() || !c.middle.isEmpty() || !c.prefix.isEmpty() || !c.suffix.isEmpty())
        c.fn.clear();
    return c;
}

}  // namespace vcard
