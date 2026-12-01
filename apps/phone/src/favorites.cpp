#include "favorites.h"

#include "phonenumber.h"

Favorites::Favorites(QObject *parent)
    : MapListModel({ "uid", "name", "number", "label", "action" }, parent)
{
    const QString path = defaultPath("favorites.json");
    if (!path.isEmpty()) {
        setStoragePath(path);
        return;
    }
    // People from the shared mock book.
    auto fav = [](const char *uid, const char *name, const char *number, const char *label, const char *action) {
        return QVariantMap { { "uid", uid }, { "name", name }, { "number", number }, { "label", label }, { "action", action } };
    };
    setRows({ fav("mock-01", "Ada Brandt", "+1 555 0100", "mobile", "call"),
              fav("mock-27", "Priya Raman", "+91 555 0126", "mobile", "call"),
              fav("mock-02", "Amir Haddad", "+1 555 0101", "mobile", "message"),
              fav("mock-19", "Jonas Weber", "+49 555 0118", "mobile", "call"),
              fav("mock-08", "Dana Whitfield", "+1 555 0107", "mobile", "call") });
}

// Files written before favourites had an action are calls.
void Favorites::loaded()
{
    for (int i = 0; i < count(); ++i) {
        QVariantMap r = get(i);
        if (r.value("action").toString().isEmpty()) {
            r.insert("action", QStringLiteral("call"));
            setRow(i, r);
        }
    }
}

bool Favorites::contains(const QString &number, const QString &action) const
{
    for (const QVariant &v : rows()) {
        const QVariantMap m = v.toMap();
        if (phone::sameNumber(m.value("number").toString(), number)
            && (action.isEmpty() || m.value("action").toString() == action))
            return true;
    }
    return false;
}

bool Favorites::add(const QString &uid, const QString &name, const QString &number, const QString &label,
                    const QString &action)
{
    const QString act = action == QLatin1String("message") ? action : QStringLiteral("call");
    if (number.isEmpty() || contains(number, act))
        return false;
    append({ { "uid", uid }, { "name", name }, { "number", number }, { "label", label }, { "action", act } });
    return true;
}

void Favorites::removeNumber(const QString &number, const QString &action)
{
    for (int i = count() - 1; i >= 0; --i) {
        const QVariantMap m = get(i);
        if (phone::sameNumber(m.value("number").toString(), number)
            && (action.isEmpty() || m.value("action").toString() == action))
            removeAt(i);
    }
}

void Favorites::move(int from, int to)
{
    moveRow(from, to);
}
