#include "contactbook.h"
#include "messagestore.h"

#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QStandardPaths>
#include <QVariantMap>
#include <algorithm>

static QString unescape(QString v)
{
    v.replace(QStringLiteral("\\n"), QStringLiteral("\n")).replace(QStringLiteral("\\N"), QStringLiteral("\n"));
    v.replace(QStringLiteral("\\,"), QStringLiteral(",")).replace(QStringLiteral("\\;"), QStringLiteral(";"));
    v.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
    return v.trimmed();
}

QString ContactBook::defaultDir()
{
    QString base = qEnvironmentVariable("XDG_DATA_HOME");
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return base + QStringLiteral("/tessera/contacts");
}

QList<ContactEntry> ContactBook::parse(const QByteArray &vcf)
{
    // Unfold continuation lines (a line starting with space or tab continues the previous one).
    QString text = QString::fromUtf8(vcf);
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QStringLiteral("\n "), QString()).replace(QStringLiteral("\n\t"), QString());

    QList<ContactEntry> out;
    ContactEntry cur;
    QString nameFromN;
    bool inCard = false;
    for (const QString &line : text.split(QLatin1Char('\n'))) {
        const QString up = line.toUpper();
        if (up == QLatin1String("BEGIN:VCARD")) {
            cur = ContactEntry();
            nameFromN.clear();
            inCard = true;
            continue;
        }
        if (up == QLatin1String("END:VCARD")) {
            if (inCard) {
                if (cur.name.isEmpty())
                    cur.name = nameFromN;
                if (!cur.numbers.isEmpty() || !cur.name.isEmpty())
                    out.append(cur);
            }
            inCard = false;
            continue;
        }
        if (!inCard)
            continue;
        const int colon = line.indexOf(QLatin1Char(':'));
        if (colon <= 0)
            continue;
        const QStringList head = line.left(colon).split(QLatin1Char(';'));
        const QString prop = head.first().toUpper();
        const QString value = line.mid(colon + 1);
        // Drop an "item1." group prefix.
        const QString p = prop.contains(QLatin1Char('.')) ? prop.section(QLatin1Char('.'), -1) : prop;
        if (p == QLatin1String("FN")) {
            cur.name = unescape(value);
        } else if (p == QLatin1String("N")) {
            const QStringList f = value.split(QLatin1Char(';'));   // family;given;additional;prefix;suffix
            QStringList parts;
            if (f.size() > 1 && !f[1].trimmed().isEmpty())
                parts << f[1].trimmed();
            if (!f.isEmpty() && !f[0].trimmed().isEmpty())
                parts << f[0].trimmed();
            nameFromN = unescape(parts.join(QLatin1Char(' ')));
        } else if (p == QLatin1String("X-TESSERA-MOCK")) {
            cur.owner = value.trimmed() == QLatin1String("me");
        } else if (p == QLatin1String("UID")) {
            cur.uid = value.trimmed().remove(QStringLiteral("urn:uuid:"));
        } else if (p == QLatin1String("TEL")) {
            QString num = value.trimmed();
            if (num.startsWith(QLatin1String("tel:"), Qt::CaseInsensitive))
                num = num.mid(4);
            if (num.isEmpty())
                continue;
            QString label = QStringLiteral("phone");
            for (int i = 1; i < head.size(); ++i) {
                QString param = head[i];
                if (param.startsWith(QLatin1String("TYPE="), Qt::CaseInsensitive))
                    param = param.mid(5);
                param = param.toLower().remove(QLatin1Char('"'));
                const QStringList types = param.split(QLatin1Char(','));
                for (const QString &t : types) {
                    if (t == QLatin1String("cell") || t == QLatin1String("mobile"))
                        label = QStringLiteral("mobile");
                    else if (t == QLatin1String("home") || t == QLatin1String("work") || t == QLatin1String("main")
                             || t == QLatin1String("fax") || t == QLatin1String("other"))
                        label = t;
                }
            }
            cur.numbers << num;
            cur.numberLabels << label;
        }
    }
    return out;
}

void ContactBook::loadDir(const QString &dir)
{
    m_entries.clear();
    const QStringList files = QDir(dir).entryList({ QStringLiteral("*.vcf") }, QDir::Files, QDir::Name);
    for (const QString &name : files) {
        QFile f(QDir(dir).filePath(name));
        if (!f.open(QIODevice::ReadOnly))
            continue;
        QList<ContactEntry> cards = parse(f.readAll());
        for (ContactEntry &c : cards) {
            if (c.uid.isEmpty())
                c.uid = QFileInfo(name).completeBaseName();
            m_entries.append(c);
        }
    }
    std::sort(m_entries.begin(), m_entries.end(),
              [](const ContactEntry &a, const ContactEntry &b) { return a.name.localeAwareCompare(b.name) < 0; });
}

QString ContactBook::mockBookPath() { return QStringLiteral(":/qt/qml/TesseraApp/Messages/assets/mock-contacts.vcf"); }

void ContactBook::loadBuiltin()
{
    m_entries.clear();
    QFile f(mockBookPath());
    if (f.open(QIODevice::ReadOnly))
        m_entries = parse(f.readAll());
    m_entries.erase(std::remove_if(m_entries.begin(), m_entries.end(), [](const ContactEntry &e) { return e.owner; }),
                    m_entries.end());
    std::sort(m_entries.begin(), m_entries.end(),
              [](const ContactEntry &a, const ContactEntry &b) { return a.name.localeAwareCompare(b.name) < 0; });
}

QVariantMap ContactBook::contactFor(const QString &number) const
{
    const QString want = MessageStore::normalize(number);
    if (want.isEmpty())
        return {};
    auto hit = [](const ContactEntry &e, int i) {
        return QVariantMap { { QStringLiteral("uid"), e.uid }, { QStringLiteral("name"), e.name },
                             { QStringLiteral("number"), e.numbers[i] }, { QStringLiteral("label"), e.numberLabels.value(i) } };
    };
    const ContactEntry *tail = nullptr;
    int tailIndex = -1;
    for (const ContactEntry &e : m_entries) {
        for (int i = 0; i < e.numbers.size(); ++i) {
            const QString n = MessageStore::normalize(e.numbers[i]);
            if (n == want)
                return hit(e, i);
            if (!tail && MessageStore::sameNumber(n, want)) {
                tail = &e;
                tailIndex = i;
            }
        }
    }
    return tail ? hit(*tail, tailIndex) : QVariantMap();
}

QString ContactBook::nameFor(const QString &number) const
{
    return contactFor(number).value(QStringLiteral("name")).toString();
}

QVariantList ContactBook::search(const QString &query, int limit) const
{
    const QString q = query.trimmed();
    // A leading '+' is ignored: "+49 170" finds a contact stored as "0170 ..." or "+49170 ...".
    QString qd = MessageStore::normalize(q);
    if (qd.startsWith(QLatin1Char('+')))
        qd.remove(0, 1);
    QVariantList out;
    for (const ContactEntry &e : m_entries) {
        const bool nameHit = q.isEmpty() || e.name.contains(q, Qt::CaseInsensitive);
        for (int i = 0; i < e.numbers.size(); ++i) {
            QString en = MessageStore::normalize(e.numbers[i]);
            if (en.startsWith(QLatin1Char('+')))
                en.remove(0, 1);
            const bool numHit = !qd.isEmpty() && !qd.at(0).isLetter() && en.contains(qd);
            if (!nameHit && !numHit)
                continue;
            out.append(QVariantMap { { QStringLiteral("name"), e.name },
                                     { QStringLiteral("number"), e.numbers[i] },
                                     { QStringLiteral("label"), e.numberLabels.value(i) },
                                     { QStringLiteral("uid"), e.uid } });
            if (out.size() >= limit)
                return out;
        }
    }
    return out;
}
