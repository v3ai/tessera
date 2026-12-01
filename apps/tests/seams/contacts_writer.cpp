// SPDX-License-Identifier: GPL-3.0-or-later
// Helper for seam.contacts: the Contacts app's own ContactStore, as a process of its own (Phone
// defines a class with the same name, so the two never share an executable).
//
//   tessera_seam_contacts_writer <dir> save <given> <family> <phone> [<email>]   prints the uid
//   tessera_seam_contacts_writer <dir> remove <uid>
#include <QCoreApplication>
#include <QTextStream>
#include <QVariantMap>

#include "contactstore.h"

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    const QStringList a = app.arguments();
    QTextStream out(stdout);
    if (a.size() < 4)
        return 2;
    ContactStore store;
    store.setDirectory(a.at(1));
    if (a.at(2) == QLatin1String("save") && a.size() >= 6) {
        QVariantMap c = store.blank();
        c.insert(QStringLiteral("given"), a.at(3));
        c.insert(QStringLiteral("family"), a.at(4));
        c.insert(QStringLiteral("phones"), QVariantList{QVariantMap{{QStringLiteral("type"), QStringLiteral("mobile")},
                                                                    {QStringLiteral("value"), a.at(5)}}});
        if (a.size() >= 7)
            c.insert(QStringLiteral("emails"), QVariantList{QVariantMap{{QStringLiteral("type"), QStringLiteral("home")},
                                                                        {QStringLiteral("value"), a.at(6)}}});
        const QString uid = store.save(c);
        out << uid << Qt::endl;
        return uid.isEmpty() ? 1 : 0;
    }
    if (a.at(2) == QLatin1String("remove"))
        return store.remove(a.at(3)) ? 0 : 1;
    return 2;
}
