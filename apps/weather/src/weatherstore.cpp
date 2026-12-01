// SPDX-License-Identifier: GPL-3.0-or-later
#include "weatherstore.h"
#include "weatherparser.h"
#include "weatherprovider.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <QStandardPaths>

WeatherStore::WeatherStore(QObject *parent)
    : QObject(parent)
{
}

WeatherStore::~WeatherStore() = default;

void WeatherStore::componentComplete()
{
    if (m_configured)
        return;
    if (qEnvironmentVariableIntValue("TESSERA_MOCK") != 0) {
        configure(new MockProvider(this), QString(), QString());
        return;
    }
    const QString data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    configure(new OpenMeteoProvider(this), data, cache);
}

void WeatherStore::setProvider(WeatherProvider *p)
{
    if (m_provider)
        m_provider->deleteLater();
    m_provider = p;
    if (!p)
        return;
    p->setParent(this);
    connect(p, &WeatherProvider::forecastReady, this, &WeatherStore::onForecast);
    connect(p, &WeatherProvider::forecastFailed, this, &WeatherStore::onForecastFailed);
    connect(p, &WeatherProvider::searchReady, this, [this](const QString &query, const QVariantList &results) {
        if (query != m_query)
            return;
        m_results = results;
        m_searching = false;
        m_searchError.clear();
        emit searchChanged();
    });
    connect(p, &WeatherProvider::searchFailed, this, [this](const QString &query, const QString &message) {
        if (query != m_query)
            return;
        m_results.clear();
        m_searching = false;
        m_searchError = message;
        emit searchChanged();
    });
    emit providerChanged();
}

void WeatherStore::configure(WeatherProvider *provider, const QString &dataDir, const QString &cacheDir)
{
    m_configured = true;
    setProvider(provider);
    m_dataDir = dataDir;
    m_cacheDir = cacheDir;
    m_locations.clear();
    m_forecasts.clear();
    m_errors.clear();
    m_loading.clear();
    m_imperial = false;

    if (!m_dataDir.isEmpty()) {
        m_imperial = QLocale().measurementSystem() == QLocale::ImperialUSSystem;
        loadLocations();
    } else if (mock()) {
        // Hermetic demo data: four places with very different skies and times of day.
        for (int i = 0; i < 4; ++i)
            m_locations.append(MockProvider::locationOf(MockProvider::cities().at(i)));
    }
    for (const QVariant &l : std::as_const(m_locations))
        loadCache(l.toMap().value(QStringLiteral("id")).toString());
    emit locationsChanged();
    emit forecastsChanged();
    emit imperialChanged();
    refreshAll(false);
}

bool WeatherStore::mock() const
{
    return qobject_cast<MockProvider *>(m_provider) != nullptr;
}

QString WeatherStore::providerName() const
{
    return m_provider ? m_provider->name() : QString();
}

qint64 WeatherStore::nowMs() const
{
    return m_provider ? m_provider->nowMs() : QDateTime::currentMSecsSinceEpoch();
}

void WeatherStore::setImperial(bool on)
{
    if (m_imperial == on)
        return;
    m_imperial = on;
    saveLocations();
    emit imperialChanged();
}

int WeatherStore::indexOf(const QString &id) const
{
    for (int i = 0; i < m_locations.size(); ++i)
        if (m_locations.at(i).toMap().value(QStringLiteral("id")).toString() == id)
            return i;
    return -1;
}

int WeatherStore::addLocation(const QVariantMap &place)
{
    const double lat = place.value(QStringLiteral("lat")).toDouble();
    const double lon = place.value(QStringLiteral("lon")).toDouble();
    const QString id = WeatherParser::locationId(lat, lon);
    const int existing = indexOf(id);
    if (existing >= 0)
        return existing;
    QVariantMap loc {
        { QStringLiteral("id"), id },
        { QStringLiteral("name"), place.value(QStringLiteral("name")).toString() },
        { QStringLiteral("region"), place.value(QStringLiteral("region")).toString() },
        { QStringLiteral("country"), place.value(QStringLiteral("country")).toString() },
        { QStringLiteral("lat"), lat },
        { QStringLiteral("lon"), lon },
    };
    if (loc.value(QStringLiteral("name")).toString().isEmpty())
        return -1;
    m_locations.append(loc);
    saveLocations();
    emit locationsChanged();
    refresh(id, true);
    return int(m_locations.size()) - 1;
}

void WeatherStore::removeLocation(const QString &id)
{
    const int i = indexOf(id);
    if (i < 0)
        return;
    m_locations.removeAt(i);
    m_forecasts.remove(id);
    m_errors.remove(id);
    if (!m_cacheDir.isEmpty())
        QFile::remove(cacheFile(id));
    saveLocations();
    emit locationsChanged();
    emit forecastsChanged();
    emit errorsChanged();
}

void WeatherStore::moveLocation(int from, int to)
{
    if (from < 0 || from >= m_locations.size() || to < 0 || to >= m_locations.size() || from == to)
        return;
    m_locations.move(from, to);
    saveLocations();
    emit locationsChanged();
}

bool WeatherStore::isStale(const QString &id) const
{
    const QVariantMap fc = m_forecasts.value(id).toMap();
    if (fc.isEmpty())
        return true;
    return nowMs() - fc.value(QStringLiteral("fetchedAt")).toLongLong() > kFreshMs;
}

void WeatherStore::refresh(const QString &id, bool force)
{
    const int i = indexOf(id);
    if (i < 0 || !m_provider || m_loading.contains(id))
        return;
    if (!force && !isStale(id))
        return;
    const QVariantMap loc = m_locations.at(i).toMap();
    m_loading.append(id);
    emit loadingChanged();
    m_provider->fetchForecast(id, loc.value(QStringLiteral("lat")).toDouble(), loc.value(QStringLiteral("lon")).toDouble());
}

void WeatherStore::showPreview(const QVariantMap &place)
{
    const double lat = place.value(QStringLiteral("lat")).toDouble();
    const double lon = place.value(QStringLiteral("lon")).toDouble();
    const QString id = WeatherParser::locationId(lat, lon);
    if (place.value(QStringLiteral("name")).toString().isEmpty())
        return;
    QVariantMap p = place;
    p.insert(QStringLiteral("id"), id);
    p.insert(QStringLiteral("lat"), lat);
    p.insert(QStringLiteral("lon"), lon);
    m_preview = p;
    emit previewChanged();
    if (indexOf(id) >= 0) {                  // already saved: the usual refresh rules
        refresh(id);
        return;
    }
    if (!m_provider || m_loading.contains(id) || m_forecasts.contains(id))
        return;
    m_loading.append(id);
    emit loadingChanged();
    m_provider->fetchForecast(id, lat, lon);
}

void WeatherStore::clearPreview()
{
    if (m_preview.isEmpty())
        return;
    const QString id = m_preview.value(QStringLiteral("id")).toString();
    m_preview.clear();
    emit previewChanged();
    if (indexOf(id) < 0) {
        const bool hadForecast = m_forecasts.remove(id) > 0;
        const bool hadError = m_errors.remove(id) > 0;
        if (hadForecast)
            emit forecastsChanged();
        if (hadError)
            emit errorsChanged();
    }
}

void WeatherStore::refreshAll(bool force)
{
    const QVariantList copy = m_locations;
    for (const QVariant &l : copy)
        refresh(l.toMap().value(QStringLiteral("id")).toString(), force);
}

void WeatherStore::onForecast(const QString &id, const QVariantMap &forecast)
{
    m_loading.removeAll(id);
    const bool saved = indexOf(id) >= 0;
    const bool previewed = m_preview.value(QStringLiteral("id")).toString() == id;
    if (!saved && !previewed) {      // removed (or preview closed) while in flight
        emit loadingChanged();
        return;
    }
    QVariantMap fc = forecast;
    fc.insert(QStringLiteral("fetchedAt"), nowMs());
    m_forecasts.insert(id, fc);
    if (m_errors.remove(id))
        emit errorsChanged();
    if (saved)
        saveCache(id, fc);
    emit loadingChanged();
    emit forecastsChanged();
}

void WeatherStore::onForecastFailed(const QString &id, const QString &message)
{
    m_loading.removeAll(id);
    if (indexOf(id) < 0 && m_preview.value(QStringLiteral("id")).toString() != id) {
        emit loadingChanged();
        return;
    }
    m_errors.insert(id, message);
    emit loadingChanged();
    emit errorsChanged();
}

void WeatherStore::search(const QString &query)
{
    const QString q = query.trimmed();
    m_query = q;
    m_results.clear();
    m_searchError.clear();
    m_searching = false;
    if (q.size() >= 2 && m_provider) {
        m_searching = true;
        m_provider->search(q);
    }
    emit searchChanged();
}

void WeatherStore::clearSearch()
{
    search(QString());
}

// ------------------------------------------------------------------ persistence

void WeatherStore::loadLocations()
{
    QFile f(QDir(m_dataDir).filePath(QStringLiteral("locations.json")));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    if (root.contains(QLatin1String("imperial")))
        m_imperial = root.value(QLatin1String("imperial")).toBool();
    for (const QJsonValue &v : root.value(QLatin1String("locations")).toArray()) {
        QVariantMap m = v.toObject().toVariantMap();
        if (!m.contains(QStringLiteral("lat")) || !m.contains(QStringLiteral("lon")) || m.value(QStringLiteral("name")).toString().isEmpty())
            continue;
        m.insert(QStringLiteral("id"), WeatherParser::locationId(m.value(QStringLiteral("lat")).toDouble(), m.value(QStringLiteral("lon")).toDouble()));
        m_locations.append(m);
    }
}

void WeatherStore::saveLocations() const
{
    if (m_dataDir.isEmpty())
        return;
    QDir().mkpath(m_dataDir);
    QSaveFile f(QDir(m_dataDir).filePath(QStringLiteral("locations.json")));
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonArray arr;
    for (const QVariant &l : m_locations)
        arr.append(QJsonObject::fromVariantMap(l.toMap()));
    f.write(QJsonDocument(QJsonObject { { QStringLiteral("version"), 1 },
                                        { QStringLiteral("imperial"), m_imperial },
                                        { QStringLiteral("locations"), arr } }).toJson());
    f.commit();
}

QString WeatherStore::cacheFile(const QString &id) const
{
    QString safe = id;
    safe.replace(QLatin1Char(','), QLatin1Char('_')).replace(QLatin1Char('/'), QLatin1Char('_'));
    return QDir(m_cacheDir).filePath(QStringLiteral("forecast-%1.json").arg(safe));
}

void WeatherStore::loadCache(const QString &id)
{
    if (m_cacheDir.isEmpty())
        return;
    QFile f(cacheFile(id));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    if (o.isEmpty() || !o.contains(QLatin1String("current")))
        return;
    m_forecasts.insert(id, o.toVariantMap());
}

void WeatherStore::saveCache(const QString &id, const QVariantMap &fc) const
{
    if (m_cacheDir.isEmpty())
        return;
    QDir().mkpath(m_cacheDir);
    QSaveFile f(cacheFile(id));
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject::fromVariantMap(fc)).toJson(QJsonDocument::Compact));
    f.commit();
}
