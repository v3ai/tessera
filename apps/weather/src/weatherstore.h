// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQmlParserStatus>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class WeatherProvider;

// The app's model: saved locations, their forecasts (cached on disk), place search and the unit
// choice. Providers are swappable (TESSERA_MOCK=1 selects the deterministic mock one).
//
//   locations  [ { id name region country lat lon } ]       persisted in <AppData>/locations.json
//   forecasts  { id: forecast map }                         see weatherparser.h; cached in <Cache>
//   loading    [ id ]  being fetched now        errors { id: message } of the last failed fetch
class WeatherStore : public QObject, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(QVariantList locations READ locations NOTIFY locationsChanged)
    Q_PROPERTY(QVariantMap forecasts READ forecasts NOTIFY forecastsChanged)
    Q_PROPERTY(QStringList loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(QVariantMap errors READ errors NOTIFY errorsChanged)
    Q_PROPERTY(bool imperial READ imperial WRITE setImperial NOTIFY imperialChanged)
    Q_PROPERTY(bool mock READ mock NOTIFY providerChanged)
    Q_PROPERTY(QString providerName READ providerName NOTIFY providerChanged)
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY searchChanged)
    Q_PROPERTY(QString searchError READ searchError NOTIFY searchChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchChanged)
    // The search result shown in the preview sheet ({} when none); its forecast lives in
    // `forecasts` under its id while previewed, but nothing is saved until addLocation().
    Q_PROPERTY(QVariantMap preview READ preview NOTIFY previewChanged)

public:
    explicit WeatherStore(QObject *parent = nullptr);
    ~WeatherStore() override;

    // For tests and embedding: install a provider (the store takes ownership) and the storage
    // directories ("" disables persistence), then load. Without it componentComplete() picks the
    // environment defaults.
    void configure(WeatherProvider *provider, const QString &dataDir, const QString &cacheDir);

    QVariantList locations() const { return m_locations; }
    QVariantMap forecasts() const { return m_forecasts; }
    QStringList loading() const { return m_loading; }
    QVariantMap errors() const { return m_errors; }
    bool imperial() const { return m_imperial; }
    void setImperial(bool on);
    bool mock() const;
    QString providerName() const;
    QVariantList searchResults() const { return m_results; }
    bool searching() const { return m_searching; }
    QString searchError() const { return m_searchError; }
    QString searchQuery() const { return m_query; }
    QVariantMap preview() const { return m_preview; }

    Q_INVOKABLE qint64 nowMs() const;                          // UTC ms; fixed in mock mode
    Q_INVOKABLE int indexOf(const QString &id) const;
    Q_INVOKABLE int addLocation(const QVariantMap &place);     // index (existing one if known); loads it
    Q_INVOKABLE void removeLocation(const QString &id);
    Q_INVOKABLE void moveLocation(int from, int to);
    Q_INVOKABLE void refresh(const QString &id, bool force = false);
    Q_INVOKABLE void refreshAll(bool force = false);
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void clearSearch();
    Q_INVOKABLE bool isStale(const QString &id) const;
    // Loads the forecast of a search result without saving the place.
    Q_INVOKABLE void showPreview(const QVariantMap &place);
    // Forgets the preview (and its forecast, unless the place was added meanwhile).
    Q_INVOKABLE void clearPreview();

    static constexpr qint64 kFreshMs = 10 * 60 * 1000;

    void classBegin() override { }
    void componentComplete() override;

signals:
    void locationsChanged();
    void forecastsChanged();
    void loadingChanged();
    void errorsChanged();
    void imperialChanged();
    void providerChanged();
    void searchChanged();
    void previewChanged();

private:
    void setProvider(WeatherProvider *p);
    void loadLocations();
    void saveLocations() const;
    void loadCache(const QString &id);
    void saveCache(const QString &id, const QVariantMap &fc) const;
    QString cacheFile(const QString &id) const;
    void onForecast(const QString &id, const QVariantMap &fc);
    void onForecastFailed(const QString &id, const QString &message);

    WeatherProvider *m_provider = nullptr;
    QString m_dataDir;
    QString m_cacheDir;
    bool m_configured = false;
    QVariantList m_locations;
    QVariantMap m_forecasts;
    QStringList m_loading;
    QVariantMap m_errors;
    bool m_imperial = false;
    QVariantList m_results;
    bool m_searching = false;
    QString m_searchError;
    QString m_query;
    QVariantMap m_preview;
};
