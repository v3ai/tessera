#pragma once
#include <QList>
#include <QString>

namespace phone {

struct VCardNumber {
    QString label;   // "mobile", "home", "work", "fax", "other" (lower case, from TYPE=)
    QString number;  // as stored on the card (never reformatted)
};

struct VCardValue {
    QString label;   // "home", "work", "other"
    QString value;   // e-mail address, or an address as multi-line text
};

struct VCard {
    QString uid;
    QString fn;        // FN as written
    QString given;     // N: given (+ additional names)
    QString family;    // N: family
    QString org;       // ORG (first component)
    QString title;     // TITLE
    QString nickname;  // NICKNAME
    QList<VCardNumber> numbers;
    QList<VCardValue> emails;
    QList<VCardValue> addresses;
    QString birthday;  // "YYYY-MM-DD" or "--MM-DD", "" when unknown
    QString note;
    // Display name: "Given Family", else FN, else the company, else the first number.
    QString name;
    bool isValid() const { return !name.isEmpty() || !numbers.isEmpty(); }
};

// Small vCard 3.0/4.0 reader for the shared contact store (see apps/contacts/README.md):
// line unfolding, FN, N, UID, ORG, TITLE, NICKNAME, TEL, EMAIL, ADR, BDAY, NOTE, item groups,
// TYPE=a,b / TYPE="a,b" / bare 2.1 params, "tel:" URIs, escapes. Everything else is ignored.
// Returns every card in the text.
QList<VCard> parseVCards(const QString &text);

// Contacts' label rule: cell/mobile -> "mobile", home, work, fax, everything else -> "other".
QString normalLabel(const QString &type);

// Sort key and section of a card: family, then given, then company; case and accents ignored.
// Names that do not start with a letter go to section "#" (sorted last).
QString sortKey(const VCard &c);
QString sectionOf(const VCard &c);

} // namespace phone
