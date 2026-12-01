#include "vcard.h"

#include <QStringList>

namespace phone {

namespace {

QString unescape(const QString &v)
{
    QString out;
    out.reserve(v.size());
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size()) {
            const QChar n = v.at(++i);
            if (n == QLatin1Char('n') || n == QLatin1Char('N'))
                out += QLatin1Char('\n');
            else
                out += n;   // \\ \, \; and anything else: the character itself
        } else {
            out += c;
        }
    }
    return out;
}

// Split a structured value (N, ADR, ORG) on unescaped ';', then unescape each part.
QStringList splitStructured(const QString &v)
{
    QStringList parts;
    QString cur;
    for (int i = 0; i < v.size(); ++i) {
        const QChar c = v.at(i);
        if (c == QLatin1Char('\\') && i + 1 < v.size()) {
            cur += c;
            cur += v.at(++i);
        } else if (c == QLatin1Char(';')) {
            parts << unescape(cur).trimmed();
            cur.clear();
        } else {
            cur += c;
        }
    }
    parts << unescape(cur).trimmed();
    return parts;
}

// The type of a property from its parameters (TYPE=a,b, TYPE="a,b" or bare 2.1 params).
QString typeOf(const QStringList &head)
{
    for (int i = 1; i < head.size(); ++i) {
        QString param = head[i];
        if (param.startsWith(QLatin1String("TYPE="), Qt::CaseInsensitive))
            param = param.mid(5);
        else if (param.contains(QLatin1Char('=')))
            continue;   // VALUE=uri, PREF=1, CHARSET=...
        param.remove(QLatin1Char('"'));
        for (const QString &t : param.split(QLatin1Char(','))) {
            const QString tl = t.trimmed().toLower();
            if (tl.isEmpty() || tl == QLatin1String("voice") || tl == QLatin1String("pref") || tl == QLatin1String("internet"))
                continue;
            return tl;
        }
    }
    return {};
}

QString normalBirthday(QString v)
{
    v = v.trimmed();
    const int t = v.indexOf(QLatin1Char('T'));
    if (t > 0)
        v = v.left(t);
    if (v.startsWith(QLatin1String("--"))) {
        const QString d = QString(v.mid(2)).remove(QLatin1Char('-'));
        return d.size() == 4 ? QStringLiteral("--") + d.left(2) + QLatin1Char('-') + d.mid(2) : QString();
    }
    const QString d = QString(v).remove(QLatin1Char('-'));
    if (d.size() == 8)
        return d.left(4) + QLatin1Char('-') + d.mid(4, 2) + QLatin1Char('-') + d.mid(6);
    return {};
}

// Strip accents and case: "Émile" -> "emile".
QString fold(const QString &s)
{
    const QString d = s.normalized(QString::NormalizationForm_KD);
    QString out;
    out.reserve(d.size());
    for (const QChar c : d)
        if (c.category() != QChar::Mark_NonSpacing)
            out += c.toLower();
    return out;
}

} // namespace

QString normalLabel(const QString &type)
{
    const QString t = type.toLower();
    if (t == QLatin1String("cell") || t == QLatin1String("mobile"))
        return QStringLiteral("mobile");
    if (t == QLatin1String("home") || t == QLatin1String("work") || t == QLatin1String("fax"))
        return t;
    return QStringLiteral("other");
}

QString sortKey(const VCard &c)
{
    QStringList parts;
    for (const QString &p : { c.family, c.given, c.org })
        if (!p.trimmed().isEmpty())
            parts << fold(p.trimmed());
    if (parts.isEmpty())
        parts << fold(c.name.trimmed());
    return parts.join(QLatin1Char(' '));
}

QString sectionOf(const VCard &c)
{
    const QString k = sortKey(c);
    if (k.isEmpty() || !k.at(0).isLetter())
        return QStringLiteral("#");
    const QChar first = k.at(0).toUpper();
    return first >= QLatin1Char('A') && first <= QLatin1Char('Z') ? QString(first) : QStringLiteral("#");
}

QList<VCard> parseVCards(const QString &text)
{
    // Unfold: a line starting with space/tab continues the previous one.
    QStringList lines;
    for (QString l : text.split(QLatin1Char('\n'))) {
        if (l.endsWith(QLatin1Char('\r')))
            l.chop(1);
        if (lines.isEmpty() && l.startsWith(QChar(0xFEFF)))
            l.remove(0, 1);
        if (!lines.isEmpty() && (l.startsWith(QLatin1Char(' ')) || l.startsWith(QLatin1Char('\t'))))
            lines.last() += l.mid(1);
        else
            lines << l;
    }

    QList<VCard> out;
    VCard cur;
    bool inside = false;
    for (const QString &line : std::as_const(lines)) {
        const QString up = line.trimmed().toUpper();
        if (up == QLatin1String("BEGIN:VCARD")) {
            cur = VCard();
            inside = true;
            continue;
        }
        if (up == QLatin1String("END:VCARD")) {
            if (inside) {
                const QString person = (cur.given + QLatin1Char(' ') + cur.family).trimmed();
                cur.name = !person.isEmpty() ? person
                         : !cur.fn.isEmpty() ? cur.fn
                         : !cur.org.isEmpty() ? cur.org
                                              : cur.numbers.value(0).number;
                if (cur.isValid())
                    out << cur;
            }
            inside = false;
            continue;
        }
        if (!inside)
            continue;
        // name;params:value - the first ':' outside quotes.
        int colon = -1;
        bool quoted = false;
        for (int i = 0; i < line.size(); ++i) {
            if (line.at(i) == QLatin1Char('"'))
                quoted = !quoted;
            else if (line.at(i) == QLatin1Char(':') && !quoted) {
                colon = i;
                break;
            }
        }
        if (colon <= 0)
            continue;
        const QStringList head = line.left(colon).split(QLatin1Char(';'));
        const QString prop = head.first().section(QLatin1Char('.'), -1).toUpper();   // drop an item group prefix
        const QString value = line.mid(colon + 1);
        if (prop == QLatin1String("FN")) {
            cur.fn = unescape(value).trimmed();
        } else if (prop == QLatin1String("UID")) {
            cur.uid = value.trimmed();
            if (cur.uid.startsWith(QLatin1String("urn:uuid:"), Qt::CaseInsensitive))
                cur.uid = cur.uid.mid(9);
        } else if (prop == QLatin1String("N")) {
            const QStringList p = splitStructured(value);   // family;given;additional;prefix;suffix
            cur.family = p.value(0);
            cur.given = (p.value(1) + QLatin1Char(' ') + p.value(2)).trimmed();
        } else if (prop == QLatin1String("ORG")) {
            cur.org = splitStructured(value).value(0);
        } else if (prop == QLatin1String("TITLE")) {
            cur.title = unescape(value).trimmed();
        } else if (prop == QLatin1String("NICKNAME")) {
            cur.nickname = unescape(value).trimmed();
        } else if (prop == QLatin1String("TEL")) {
            QString number = value.trimmed();
            if (number.startsWith(QLatin1String("tel:"), Qt::CaseInsensitive))
                number = number.mid(4);
            if (!number.isEmpty())
                cur.numbers.append({ normalLabel(typeOf(head)), number });
        } else if (prop == QLatin1String("EMAIL")) {
            const QString v = unescape(value).trimmed();
            if (!v.isEmpty())
                cur.emails.append({ normalLabel(typeOf(head)), v });
        } else if (prop == QLatin1String("ADR")) {
            // ;;street;city;region;postcode;country -> "street\ncity region postcode\ncountry"
            const QStringList p = splitStructured(value);
            QStringList lines2;
            const QString street = (p.value(0) + QLatin1Char(' ') + p.value(1) + QLatin1Char(' ') + p.value(2)).simplified();
            const QString town = (p.value(3) + QLatin1Char(' ') + p.value(4) + QLatin1Char(' ') + p.value(5)).simplified();
            for (const QString &l : { street, town, p.value(6) })
                if (!l.isEmpty())
                    lines2 << l;
            if (!lines2.isEmpty())
                cur.addresses.append({ normalLabel(typeOf(head)), lines2.join(QLatin1Char('\n')) });
        } else if (prop == QLatin1String("BDAY")) {
            cur.birthday = normalBirthday(value);
        } else if (prop == QLatin1String("NOTE")) {
            cur.note = unescape(value);
        }
    }
    return out;
}

} // namespace phone
