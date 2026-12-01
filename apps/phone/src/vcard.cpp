#include "vcard.h"

#include <QStringList>

namespace phone {

static QString unescape(QString v)
{
    v.replace("\\n", " ").replace("\\N", " ").replace("\\,", ",").replace("\\;", ";").replace("\\\\", "\\");
    return v.trimmed();
}

QList<VCard> parseVCards(const QString &text)
{
    // Unfold: a line starting with space/tab continues the previous one.
    QStringList lines;
    for (QString l : text.split('\n')) {
        if (l.endsWith('\r'))
            l.chop(1);
        if (!lines.isEmpty() && (l.startsWith(' ') || l.startsWith('\t')))
            lines.last() += l.mid(1);
        else
            lines << l;
    }

    QList<VCard> out;
    VCard cur;
    QString structured;   // N value, used when FN is missing
    bool inside = false;
    for (const QString &line : std::as_const(lines)) {
        const QString up = line.trimmed().toUpper();
        if (up == "BEGIN:VCARD") {
            cur = VCard();
            structured.clear();
            inside = true;
            continue;
        }
        if (up == "END:VCARD") {
            if (inside) {
                if (cur.name.isEmpty())
                    cur.name = structured;
                if (cur.isValid())
                    out << cur;
            }
            inside = false;
            continue;
        }
        if (!inside)
            continue;
        const int colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        const QStringList head = line.left(colon).split(';');
        const QString prop = head.first().section('.', -1).toUpper();   // drop an item group prefix
        const QString value = line.mid(colon + 1);
        if (prop == "FN") {
            cur.name = unescape(value);
        } else if (prop == "UID") {
            cur.uid = value.trimmed();
            if (cur.uid.startsWith("urn:uuid:", Qt::CaseInsensitive))
                cur.uid = cur.uid.mid(9);
        } else if (prop == "N") {
            const QStringList p = value.split(';');   // family;given;additional;prefix;suffix
            structured = unescape((p.value(1).trimmed() + ' ' + p.value(0).trimmed()).trimmed());
        } else if (prop == "TEL") {
            QString label;
            for (int i = 1; i < head.size(); ++i) {
                QString param = head[i];
                if (param.startsWith("TYPE=", Qt::CaseInsensitive))
                    param = param.mid(5);
                else if (param.contains('='))
                    continue;   // VALUE=uri, PREF=1, ...
                param.remove('"');
                for (const QString &t : param.split(',')) {
                    const QString tl = t.trimmed().toLower();
                    if (tl.isEmpty() || tl == "voice" || tl == "pref")
                        continue;
                    if (label.isEmpty())
                        label = tl == "cell" ? QStringLiteral("mobile") : tl;
                }
            }
            QString number = value.trimmed();
            if (number.startsWith("tel:", Qt::CaseInsensitive))
                number = number.mid(4);
            if (!number.isEmpty())
                cur.numbers.append({ label.isEmpty() ? QStringLiteral("phone") : label, number });
        }
    }
    return out;
}

} // namespace phone
