#include "favorites.h"

#include "phonenumber.h"

Favorites::Favorites(QObject *parent)
    : MapListModel({ "uid", "name", "number", "label" }, parent)
{
    const QString path = defaultPath("favorites.json");
    if (!path.isEmpty()) {
        setStoragePath(path);
        return;
    }
    setRows({ QVariantMap { { "uid", "mock-mira" }, { "name", "Mira Okonkwo" }, { "number", "+1 555 0142" }, { "label", "mobile" } },
              QVariantMap { { "uid", "mock-jonas" }, { "name", "Jonas Berg" }, { "number", "+1 555 0178" }, { "label", "mobile" } },
              QVariantMap { { "uid", "mock-dana" }, { "name", "Dana Whitlock" }, { "number", "+1 555 0123" }, { "label", "work" } },
              QVariantMap { { "uid", "mock-priya" }, { "name", "Priya Raman" }, { "number", "+1 555 0166" }, { "label", "home" } } });
}

bool Favorites::contains(const QString &number) const
{
    for (const QVariant &v : rows())
        if (phone::sameNumber(v.toMap().value("number").toString(), number))
            return true;
    return false;
}

bool Favorites::add(const QString &uid, const QString &name, const QString &number, const QString &label)
{
    if (number.isEmpty() || contains(number))
        return false;
    append({ { "uid", uid }, { "name", name }, { "number", number }, { "label", label } });
    return true;
}

void Favorites::removeNumber(const QString &number)
{
    for (int i = count() - 1; i >= 0; --i)
        if (phone::sameNumber(get(i).value("number").toString(), number))
            removeAt(i);
}

void Favorites::move(int from, int to)
{
    QVariantList r = rows();
    if (from < 0 || from >= r.size() || to < 0 || to >= r.size() || from == to)
        return;
    r.move(from, to);
    setRows(r);
}
