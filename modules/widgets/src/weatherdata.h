// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QDBusObjectPath;
class QNetworkAccessManager;
class QQmlEngine;
class QJSEngine;

namespace Widgets {
// One-shot GeoClue2 position request. Emits exactly one of located/failed.
class GeoLocator : public QObject
{
    Q_OBJECT
public:
    explicit GeoLocator(QObject *parent = nullptr);
    void start();
Q_SIGNALS:
    void located(double latitude, double longitude, const QString &description);
    void failed(const QString &reason);

private Q_SLOTS:
    void onLocationUpdated(const QDBusObjectPath &old, const QDBusObjectPath &location);

private:
    void finish(bool ok, double lat, double lon, const QString &text);
    void readLocation(const QString &path);
    QString m_client;
    bool m_done = false;
    QTimer m_timeout;
};
} // namespace Widgets

// Weather data for the weather widget.
//
// source: "mock" (fixed sample data, TESSERA_MOCK), "cache" (last good online
// answer, shown until a refresh succeeds), "open-meteo" (fresh), "none".
//
// Online lookups are OFF by default: nothing leaves the device unless
// `online` is true (setting `online=true` in <configDir>/widgets.conf under
// [weather], or TESSERA_WEATHER=open-meteo). Location comes from GeoClue2 when
// `useLocation` is true, else from `latitude`/`longitude`; only coordinates
// rounded to 2 decimals are sent. In mock mode no network or D-Bus call is
// ever made.
class WeatherData : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString source READ source NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool online READ online WRITE setOnline NOTIFY onlineChanged)
    Q_PROPERTY(bool useLocation READ useLocation WRITE setUseLocation NOTIFY settingsChanged)
    Q_PROPERTY(double latitude READ latitude WRITE setLatitude NOTIFY settingsChanged)
    Q_PROPERTY(double longitude READ longitude WRITE setLongitude NOTIFY settingsChanged)
    Q_PROPERTY(bool fahrenheit READ fahrenheit WRITE setFahrenheit NOTIFY changed)
    Q_PROPERTY(bool refreshing READ refreshing NOTIFY refreshingChanged)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString cachePath READ cachePath WRITE setCachePath NOTIFY settingsChanged)
    // condition: clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, thunder
    Q_PROPERTY(QString condition READ condition NOTIFY changed)
    Q_PROPERTY(bool isDay READ isDay NOTIFY changed)
    Q_PROPERTY(double temperature READ temperature NOTIFY changed) // degrees C
    Q_PROPERTY(double high READ high NOTIFY changed)
    Q_PROPERTY(double low READ low NOTIFY changed)
    Q_PROPERTY(QString locationName READ locationName NOTIFY changed)
    Q_PROPERTY(QDateTime updated READ updated NOTIFY changed)
    // [{time: Date, temp, condition, isDay}], next 24 hours starting at the current hour
    Q_PROPERTY(QVariantList hourly READ hourly NOTIFY changed)
    // [{date: Date, high, low, condition}], today first
    Q_PROPERTY(QVariantList daily READ daily NOTIFY changed)

public:
    static WeatherData *instance();
    static WeatherData *create(QQmlEngine *, QJSEngine *);

    QString source() const { return m_source; }
    bool available() const { return m_available; }
    bool online() const { return m_online; }
    void setOnline(bool on);
    bool useLocation() const { return m_useLocation; }
    void setUseLocation(bool on);
    double latitude() const { return m_lat; }
    void setLatitude(double v);
    double longitude() const { return m_lon; }
    void setLongitude(double v);
    bool fahrenheit() const { return m_fahrenheit; }
    void setFahrenheit(bool on);
    bool refreshing() const { return m_refreshing; }
    QString error() const { return m_error; }
    QString cachePath() const { return m_cachePath; }
    void setCachePath(const QString &p);
    QString condition() const { return m_condition; }
    bool isDay() const { return m_isDay; }
    double temperature() const { return m_temp; }
    double high() const { return m_high; }
    double low() const { return m_low; }
    QString locationName() const { return m_locationName; }
    QDateTime updated() const { return m_updated; }
    QVariantList hourly() const { return m_hourly; }
    QVariantList daily() const { return m_daily; }

    // Fetch fresh data if online and the cache is older than 30 minutes (force: always).
    Q_INVOKABLE void refresh(bool force = false);
    // Parses an Open-Meteo /v1/forecast answer (current, hourly, daily) and makes it the data. Used by the
    // network path, the cache and tests.
    Q_INVOKABLE bool applyOpenMeteo(const QByteArray &json, const QString &source = QStringLiteral("open-meteo"));
    // Back to the built-in sample data.
    Q_INVOKABLE void resetMock();
    // Degrees in the user's unit, rounded: 21 -> "21", 21 (F) -> "70".
    Q_INVOKABLE int display(double celsius) const;
    // WMO weather code -> condition name.
    Q_INVOKABLE static QString conditionForCode(int code);

Q_SIGNALS:
    void changed();
    void onlineChanged();
    void settingsChanged();
    void refreshingChanged();

private:
    explicit WeatherData(QObject *parent = nullptr);
    void loadSettings();
    void saveSettings() const;
    bool loadCache();
    void saveCache(const QByteArray &json);
    void fetch(double lat, double lon, const QString &name);
    void setRefreshing(bool on);
    void fail(const QString &why);
    QDateTime now() const;

    QString m_source = QStringLiteral("none");
    bool m_available = false;
    bool m_online = false;
    bool m_useLocation = true;
    double m_lat = qQNaN();
    double m_lon = qQNaN();
    bool m_fahrenheit = false;
    bool m_refreshing = false;
    QString m_error;
    QString m_cachePath;
    QString m_condition = QStringLiteral("clear");
    bool m_isDay = true;
    double m_temp = 0, m_high = 0, m_low = 0;
    QString m_locationName;
    QDateTime m_updated;
    QVariantList m_hourly, m_daily;
    QDateTime m_fetched; // when the data came from the network
    QNetworkAccessManager *m_nam = nullptr;
    QPointer<Widgets::GeoLocator> m_locator;
    QTimer m_timer;
    bool m_mock = true;
};
