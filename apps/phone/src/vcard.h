#pragma once
#include <QList>
#include <QString>

namespace phone {

struct VCardNumber {
    QString label;   // "mobile", "home", "work", ... (lower case, from TYPE=)
    QString number;
};

struct VCard {
    QString uid;
    QString name;    // FN, or assembled from N
    QList<VCardNumber> numbers;
    bool isValid() const { return !name.isEmpty() || !numbers.isEmpty(); }
};

// Minimal vCard 3.0/4.0 reader: line unfolding, FN, N, UID, TEL (TYPE=a,b / TYPE="a,b",
// "tel:" URIs). Everything else is ignored. Returns every card in the text.
QList<VCard> parseVCards(const QString &text);

} // namespace phone
