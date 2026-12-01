#pragma once
#include <QtQml/qqmlregistration.h>

#include "maplistmodel.h"

// The favorites list: roles uid, name, number, label, action ("call" | "message"). Persisted as
// favorites.json below the app data dir ([{uid, name, number, label, action}], in display order);
// memory only with a deterministic seed in mock mode (unless `storagePath` is set).
// A number may be a favorite once per action.
class Favorites : public MapListModel
{
    Q_OBJECT
    QML_ELEMENT
public:
    explicit Favorites(QObject *parent = nullptr);

    // Any favorite with this number (action "" = either).
    Q_INVOKABLE bool contains(const QString &number, const QString &action = QString()) const;
    Q_INVOKABLE bool add(const QString &uid, const QString &name, const QString &number, const QString &label,
                         const QString &action = QStringLiteral("call"));
    Q_INVOKABLE void removeNumber(const QString &number, const QString &action = QString());
    Q_INVOKABLE void move(int from, int to);

protected:
    void loaded() override;
};
