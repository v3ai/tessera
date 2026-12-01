#pragma once
// vCard 4.0 parsing and writing (RFC 6350), the on-disk format of the shared contact store.
// Pure Qt Core, no QML: unit tested in tests/tst_vcard.cpp.
#include <QByteArray>
#include <QList>
#include <QString>
#include <QStringList>
#include <QVariantMap>

namespace vcard {

// Normalised labels used in the UI and the maps: mobile, home, work, fax, other.
struct Typed {
    QString type;   // label (see above)
    QString value;
};

struct Address {
    QString type;   // home, work, other
    QString street, city, region, postcode, country;
    bool isEmpty() const { return street.isEmpty() && city.isEmpty() && region.isEmpty() && postcode.isEmpty() && country.isEmpty(); }
};

struct Contact {
    QString uid;
    QString fn;                        // formatted name as read; the writer recomputes it from the parts
    QString prefix, given, middle, family, suffix;
    QString nickname, org, title;
    QList<Typed> phones, emails;
    QList<Address> addresses;
    QString birthday;                  // "YYYY-MM-DD", "--MM-DD" (no year) or ""
    QString note;
    QString rev;                       // "YYYYMMDDTHHMMSSZ" or ""
    QStringList extra;                 // unknown properties, unfolded raw lines, preserved verbatim

    QString displayName() const;       // never empty unless the contact is entirely empty
    QString sortKey() const;           // family + given, falling back to the display name
    bool isEmpty() const;
};

QList<Contact> parse(const QByteArray &data);          // every BEGIN:VCARD ... END:VCARD block
QByteArray serialize(const Contact &c);                // one card, CRLF line endings, folded at 75 octets
QByteArray serialize(const QList<Contact> &cs);        // cards back to back

QString escapeText(const QString &s);                  // \ , ; newline
QString unescapeText(const QString &s);
QByteArray foldLine(const QString &line);              // fold at 75 octets without splitting a UTF-8 sequence
QString normalizeBirthday(const QString &s);           // accepts 19900315, 1990-03-15, --0315, --03-15; "" if invalid
QString normalizeType(const QStringList &params);      // TYPE tokens -> mobile/home/work/fax/other

QVariantMap toMap(const Contact &c);                   // what QML sees (see README "Contact map")
Contact fromMap(const QVariantMap &m);

}  // namespace vcard
