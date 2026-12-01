// SPDX-License-Identifier: GPL-3.0-or-later
#include "wallpaperstore.h"

#include "registry.h"
#include "session.h"
#include "settingsstore.h"

#include <QDir>
#include <QJSEngine>
#include <QSettings>

namespace {
const char *kDefault = "dusk";

QList<QColor> pal(std::initializer_list<const char *> names)
{
    QList<QColor> l;
    for (const char *n : names)
        l << QColor(QLatin1String(n));
    return l;
}

QVariantList toVariant(const QList<QColor> &c)
{
    QVariantList l;
    for (const QColor &x : c)
        l << x;
    return l;
}

QList<WallpaperEntry> builtin()
{
    // Palette order is shader specific but always 4 colors; see shaders/*.frag.
    return {
        { "dusk", "Dusk", "mesh", 0.0,
          pal({ "#2B3A8F", "#8A4FB8", "#F2765B", "#FFB36B" }),
          pal({ "#0E1440", "#35185E", "#7A2F4C", "#B25A3C" }) },
        { "meadow", "Meadow", "mesh", 3.7,
          pal({ "#1F7A6B", "#7CCB8A", "#E8E39A", "#4FA9C9" }),
          pal({ "#06302E", "#12603F", "#4E6B2C", "#145466" }) },
        { "tides", "Tides", "waves", 0.0,
          pal({ "#0A3D7A", "#1E7FD0", "#5BC0E8", "#CFF1F7" }),
          pal({ "#050B24", "#0A2457", "#12508C", "#2A7DA8" }) },
        { "dunes", "Dunes", "waves", 5.3,
          pal({ "#7A2E3A", "#D8654A", "#F2A55F", "#FBE0A8" }),
          pal({ "#1D0E1C", "#52233A", "#8C4036", "#B8723F" }) },
        { "glow", "Glow", "orbs", 0.0,
          pal({ "#1A1650", "#FF5D8F", "#FFC15E", "#4DD6E8" }),
          pal({ "#080620", "#9A2F66", "#B8742C", "#1E7E92" }) },
        { "orchid", "Orchid", "orbs", 2.1,
          pal({ "#3B1E78", "#C95BE0", "#6F8CFF", "#FFD1F0" }),
          pal({ "#12072E", "#6E2A86", "#2F3C98", "#7A4F7A" }) },
    };
}
} // namespace

// ---------------------------------------------------------------------------

WallpaperCatalog::WallpaperCatalog(QObject *parent)
    : QAbstractListModel(parent)
    , m_entries(builtin())
{
}

int WallpaperCatalog::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QVariant WallpaperCatalog::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size())
        return {};
    const WallpaperEntry &e = m_entries.at(index.row());
    switch (role) {
    case IdRole: return e.id;
    case Qt::DisplayRole:
    case NameRole: return e.name;
    case StyleRole: return e.style;
    case SeedRole: return e.seed;
    case LightRole: return toVariant(e.light);
    case DarkRole: return toVariant(e.dark);
    case IsHomeRole: return m_store && m_store->homeId() == e.id;
    case IsLockRole: return m_store && m_store->lockId() == e.id;
    }
    return {};
}

QHash<int, QByteArray> WallpaperCatalog::roleNames() const
{
    return { { IdRole, "id" }, { NameRole, "name" }, { StyleRole, "style" }, { SeedRole, "seed" },
             { LightRole, "light" }, { DarkRole, "dark" }, { IsHomeRole, "isHome" }, { IsLockRole, "isLock" } };
}

void WallpaperCatalog::selectionChanged()
{
    if (!m_entries.isEmpty())
        Q_EMIT dataChanged(index(0), index(int(m_entries.size()) - 1), { IsHomeRole, IsLockRole });
}

// ---------------------------------------------------------------------------

WallpaperStore *WallpaperStore::instance()
{
    static WallpaperStore *s = new WallpaperStore;
    return s;
}

WallpaperStore *WallpaperStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

WallpaperStore::WallpaperStore(QObject *parent)
    : QObject(parent)
    , m_home(QLatin1String(kDefault))
    , m_lock(QLatin1String(kDefault))
{
    m_catalog.setStore(this);
    Registry::instance()->registerObject(QStringLiteral("WallpaperStore"), this);
    m_persist = !Session::instance()->ephemeral();
    if (m_persist)
        load();
    // The Settings app writes the choice as wallpaper.home / wallpaper.lock in the shared store (plus
    // wallpaper.ini for older builds): follow it live, also in ephemeral runs (tests).
    connect(SettingsStore::instance(), &SettingsStore::changed, this, [this](const QString &key) {
        if (key.isEmpty() || key == QLatin1String("wallpaper"))
            applyFromStore();
    });
    connect(SettingsStore::instance(), &SettingsStore::pathChanged, this, [this] { applyFromStore(); });
}

// Take the ids from the shared store when it has them (unknown ids are ignored).
void WallpaperStore::applyFromStore()
{
    SettingsStore *st = SettingsStore::instance();
    const QString h = st->value(QStringLiteral("wallpaper.home")).toString();
    const QString l = st->value(QStringLiteral("wallpaper.lock")).toString();
    const bool persist = m_persist;
    m_persist = false; // do not write back what we just read
    if (!h.isEmpty())
        setHome(h);
    if (!l.isEmpty())
        setLock(l);
    m_persist = persist;
}

QString WallpaperStore::defaultId() const { return QLatin1String(kDefault); }

int WallpaperStore::indexOf(const QString &id) const
{
    const auto &e = m_catalog.entries();
    for (int i = 0; i < e.size(); ++i)
        if (e.at(i).id == id)
            return i;
    return -1;
}

bool WallpaperStore::has(const QString &id) const { return indexOf(id) >= 0; }

QStringList WallpaperStore::ids() const
{
    QStringList l;
    for (const auto &e : m_catalog.entries())
        l << e.id;
    return l;
}

bool WallpaperStore::setHome(const QString &id)
{
    if (!has(id))
        return false;
    if (m_home != id) {
        m_home = id;
        Q_EMIT homeIdChanged();
        m_catalog.selectionChanged();
        save();
    }
    return true;
}

bool WallpaperStore::setLock(const QString &id)
{
    if (!has(id))
        return false;
    if (m_lock != id) {
        m_lock = id;
        Q_EMIT lockIdChanged();
        m_catalog.selectionChanged();
        save();
    }
    return true;
}

bool WallpaperStore::setBoth(const QString &id)
{
    if (!has(id))
        return false;
    setHome(id);
    setLock(id);
    return true;
}

QString WallpaperStore::idFor(const QString &variant) const
{
    return variant == QLatin1String("lock") ? m_lock : m_home;
}

QVariantMap WallpaperStore::entry(const QString &id) const
{
    int i = indexOf(id);
    if (i < 0)
        i = qMax(0, indexOf(defaultId()));
    const WallpaperEntry &e = m_catalog.entries().at(i);
    return { { "id", e.id }, { "name", e.name }, { "style", e.style }, { "seed", e.seed },
             { "light", toVariant(e.light) }, { "dark", toVariant(e.dark) } };
}

void WallpaperStore::reset()
{
    const bool persist = m_persist;
    m_persist = false;
    setBoth(defaultId());
    m_persist = persist;
}

void WallpaperStore::load()
{
    QSettings s(QDir(Session::instance()->configDir()).filePath(QStringLiteral("wallpaper.ini")), QSettings::IniFormat);
    const QString h = s.value(QStringLiteral("home")).toString();
    const QString l = s.value(QStringLiteral("lock")).toString();
    if (has(h))
        m_home = h;
    if (has(l))
        m_lock = l;
    // The shared store wins: it is what the Settings app keeps in step with the INI.
    SettingsStore *st = SettingsStore::instance();
    const QString sh = st->value(QStringLiteral("wallpaper.home")).toString();
    const QString sl = st->value(QStringLiteral("wallpaper.lock")).toString();
    if (has(sh))
        m_home = sh;
    if (has(sl))
        m_lock = sl;
}

void WallpaperStore::save() const
{
    if (!m_persist)
        return;
    QDir().mkpath(Session::instance()->configDir());
    QSettings s(QDir(Session::instance()->configDir()).filePath(QStringLiteral("wallpaper.ini")), QSettings::IniFormat);
    s.setValue(QStringLiteral("home"), m_home);
    s.setValue(QStringLiteral("lock"), m_lock);
    SettingsStore::instance()->setValue(QStringLiteral("wallpaper.home"), m_home);
    SettingsStore::instance()->setValue(QStringLiteral("wallpaper.lock"), m_lock);
}
