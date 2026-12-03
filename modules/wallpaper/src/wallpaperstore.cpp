// SPDX-License-Identifier: GPL-3.0-or-later
#include "wallpaperstore.h"

#include "registry.h"
#include "session.h"
#include "settingsstore.h"

#include <QDir>
#include <QJSEngine>
#include <QRegularExpression>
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

// A plain colour: the same colour in the four slots; `dark` is the colour in the dark appearance.
WallpaperEntry solid(const char *id, const char *name, const char *light, const char *dark)
{
    return { QLatin1String(id), QLatin1String(name), QStringLiteral("solid"), 0.0,
             pal({ light, light, light, light }), pal({ dark, dark, dark, dark }) };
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
        // More original gradients (same shaders, new palettes and seeds).
        { "aurora", "Aurora", "waves", 8.1,
          pal({ "#06323A", "#1FA58A", "#6EE0B0", "#8E7CE8" }),
          pal({ "#020F1A", "#0B4A48", "#1C7A62", "#3A2F7A" }) },
        { "ember", "Ember", "orbs", 4.4,
          pal({ "#2A0F1E", "#E5483A", "#FF9A4D", "#FFD27A" }),
          pal({ "#0F050C", "#7A2024", "#9A5224", "#7A5A2A" }) },
        { "lagoon", "Lagoon", "mesh", 6.2,
          pal({ "#0B4F6C", "#20B2AA", "#9AE6D4", "#F4E9B8" }),
          pal({ "#031C2A", "#0D5E5A", "#25705F", "#6B6A3E" }) },
        { "petal", "Petal", "orbs", 7.7,
          pal({ "#E8A0B8", "#F7CFD8", "#FFE6C7", "#C9B6F0" }),
          pal({ "#4A2237", "#6B3A4C", "#6E5640", "#3F3466" }) },
        { "slate", "Slate", "waves", 2.9,
          pal({ "#20242C", "#3A4250", "#5C6778", "#A9B4C4" }),
          pal({ "#08090C", "#161B24", "#262F3E", "#4A5568" }) },
        // Plain colours. Black is true #000000 (off pixels on an OLED panel) in both appearances.
        solid("black", "Black", "#000000", "#000000"),
        solid("graphite", "Graphite", "#2B2D31", "#1A1B1E"),
        solid("navy", "Navy", "#12264A", "#0A1530"),
        solid("forest", "Forest", "#15402F", "#0C2A1F"),
        solid("plum", "Plum", "#43204A", "#2A1230"),
        solid("sand", "Sand", "#D9C9A6", "#6E6450"),
        solid("blush", "Blush", "#F2C6D2", "#6B4550"),
        solid("mint", "Mint", "#BFE3CF", "#3F5E4D"),
        solid("sky", "Sky", "#BCD8F0", "#3C5870"),
        solid("lavender", "Lavender", "#D5CCF0", "#4F4A6E"),
        solid("white", "White", "#FFFFFF", "#8E8E93"),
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
    case SolidRole: return e.style == QLatin1String("solid");
    }
    return {};
}

QHash<int, QByteArray> WallpaperCatalog::roleNames() const
{
    return { { IdRole, "id" }, { NameRole, "name" }, { StyleRole, "style" }, { SeedRole, "seed" },
             { LightRole, "light" }, { DarkRole, "dark" }, { IsHomeRole, "isHome" }, { IsLockRole, "isLock" }, { SolidRole, "solid" } };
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

// "color:#rrggbb": a plain colour chosen by the user (not in the catalog).
bool WallpaperStore::parseCustom(const QString &id, QColor *out)
{
    static const QRegularExpression re(QStringLiteral("^color:#[0-9a-fA-F]{6}$"));
    if (!re.match(id).hasMatch())
        return false;
    if (out)
        *out = QColor(id.mid(6));
    return true;
}

bool WallpaperStore::has(const QString &id) const { return indexOf(id) >= 0 || parseCustom(id); }

bool WallpaperStore::isSolid(const QString &id) const
{
    return parseCustom(id) || entryFor(id).style == QLatin1String("solid");
}

QString WallpaperStore::customId(const QColor &c) const
{
    return c.isValid() ? QStringLiteral("color:") + c.name(QColor::HexRgb).toLower() : QString();
}

WallpaperEntry WallpaperStore::entryFor(const QString &id) const
{
    QColor c;
    if (parseCustom(id, &c))
        return { id.toLower(), QStringLiteral("Custom"), QStringLiteral("solid"), 0.0, { c, c, c, c }, { c, c, c, c } };
    int i = indexOf(id);
    if (i < 0)
        i = qMax(0, indexOf(defaultId()));
    return m_catalog.entries().at(i);
}

qreal WallpaperStore::luminance(const QString &id, bool dark) const
{
    const WallpaperEntry e = entryFor(id);
    const QList<QColor> &p = dark ? e.dark : e.light;
    qreal sum = 0;
    for (const QColor &c : p)
        sum += 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
    return p.isEmpty() ? 0 : sum / p.size();
}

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
    const WallpaperEntry e = entryFor(id);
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
