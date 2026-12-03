// SPDX-License-Identifier: GPL-3.0-or-later
// Wallpaper catalog + selection. Original procedural art only: every entry is a
// shader style plus a light and a dark palette. Lock and home are chosen
// separately (a future Settings app drives setHome/setLock/setBoth and binds
// a picker to `model`).
#pragma once

#include <QAbstractListModel>
#include <QColor>
#include <QList>
#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class WallpaperStore;

struct WallpaperEntry {
    QString id;
    QString name;
    QString style; // "mesh" | "waves" | "orbs" (fragment shader) | "solid" (plain colour, palette[0])
    qreal seed;    // shifts the pattern so two entries of one style differ
    QList<QColor> light;
    QList<QColor> dark;
};

// Picker model: roles id, name, style, seed, light, dark, isHome, isLock, solid.
class WallpaperCatalog : public QAbstractListModel
{
    Q_OBJECT
public:
    enum Role { IdRole = Qt::UserRole + 1, NameRole, StyleRole, SeedRole, LightRole, DarkRole, IsHomeRole, IsLockRole, SolidRole };
    explicit WallpaperCatalog(QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    const QList<WallpaperEntry> &entries() const { return m_entries; }
    void selectionChanged(); // refresh isHome / isLock

    void setStore(WallpaperStore *s) { m_store = s; }

private:
    QList<WallpaperEntry> m_entries;
    WallpaperStore *m_store = nullptr;
};

class WallpaperStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString homeId READ homeId WRITE setHome NOTIFY homeIdChanged)
    Q_PROPERTY(QString lockId READ lockId WRITE setLock NOTIFY lockIdChanged)
    Q_PROPERTY(QString defaultId READ defaultId CONSTANT)
    Q_PROPERTY(QAbstractItemModel *model READ model CONSTANT)
    Q_PROPERTY(int count READ count CONSTANT)

public:
    static WallpaperStore *instance();
    static WallpaperStore *create(QQmlEngine *, QJSEngine *);

    QString homeId() const { return m_home; }
    QString lockId() const { return m_lock; }
    QString defaultId() const;
    QAbstractItemModel *model() { return &m_catalog; }
    int count() const { return m_catalog.rowCount(); }

    // Unknown ids are ignored (selection unchanged); returns whether applied.
    Q_INVOKABLE bool setHome(const QString &id);
    Q_INVOKABLE bool setLock(const QString &id);
    Q_INVOKABLE bool setBoth(const QString &id);
    // "home" | "lock" -> selected id.
    Q_INVOKABLE QString idFor(const QString &variant) const;
    // {id,name,style,seed,light:[colors],dark:[colors]}; falls back to the default entry.
    Q_INVOKABLE QVariantMap entry(const QString &id) const;
    Q_INVOKABLE bool has(const QString &id) const;
    // Plain-colour wallpapers: the catalog's "solid" entries plus any custom "color:#rrggbb" id.
    Q_INVOKABLE bool isSolid(const QString &id) const;
    // The id of a custom plain colour ("color:#rrggbb"); "" for an invalid colour.
    Q_INVOKABLE QString customId(const QColor &c) const;
    // Mean relative luminance (0 black .. 1 white, on the displayed values) of the wallpaper in
    // the light or dark appearance, before any veil. Status bar content is dark above ~0.62.
    Q_INVOKABLE qreal luminance(const QString &id, bool dark) const;
    Q_INVOKABLE QStringList ids() const;
    // Back to defaults (tests).
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void homeIdChanged();
    void lockIdChanged();

private:
    explicit WallpaperStore(QObject *parent = nullptr);
    int indexOf(const QString &id) const;
    static bool parseCustom(const QString &id, QColor *out = nullptr);
    WallpaperEntry entryFor(const QString &id) const;
    void load();
    void applyFromStore();
    void save() const;

    WallpaperCatalog m_catalog;
    QString m_home;
    QString m_lock;
    bool m_persist = false;
};
