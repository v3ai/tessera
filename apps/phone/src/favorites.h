#pragma once
#include <QtQml/qqmlregistration.h>

#include "maplistmodel.h"

// The favorites list: roles uid, name, number, label. Persisted as favorites.json below the app
// data dir; memory only with a deterministic seed in mock mode (unless `storagePath` is set).
class Favorites : public MapListModel
{
    Q_OBJECT
    QML_ELEMENT
public:
    explicit Favorites(QObject *parent = nullptr);

    Q_INVOKABLE bool contains(const QString &number) const;
    Q_INVOKABLE bool add(const QString &uid, const QString &name, const QString &number, const QString &label);
    Q_INVOKABLE void removeNumber(const QString &number);
    Q_INVOKABLE void move(int from, int to);
};
