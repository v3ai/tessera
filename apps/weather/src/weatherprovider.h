// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QPointer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

class QNetworkAccessManager;
class QNetworkReply;

// Where forecasts and place searches come from. Results arrive asynchronously through the signals.
class WeatherProvider : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual QString name() const = 0;
    // "Now" in UTC milliseconds; the mock provider pins it so screenshots and tests are deterministic.
    virtual qint64 nowMs() const { return QDateTime::currentMSecsSinceEpoch(); }
    virtual void fetchForecast(const QString &id, double lat, double lon) = 0;
    virtual void search(const QString &query) = 0;

signals:
    void forecastReady(const QString &id, const QVariantMap &forecast);
    void forecastFailed(const QString &id, const QString &message);
    void searchReady(const QString &query, const QVariantList &results);
    void searchFailed(const QString &query, const QString &message);
};

// Deterministic offline data in the shape of the real API (it goes through the same parser).
class MockProvider : public WeatherProvider
{
    Q_OBJECT
public:
    struct City {
        const char *name;
        const char *region;
        const char *country;
        double lat, lon;
        int offsetHours;         // local time = UTC + offset
        double base, swing;      // mean temperature and daily swing in degrees C
        int humidity;
        double wind;             // km/h
        double uvPeak;
        int sunrise, sunset;     // minutes after local midnight
        int codes[10];           // WMO code of each of the ten days
    };

    explicit MockProvider(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("mock"); }
    qint64 nowMs() const override;
    void fetchForecast(const QString &id, double lat, double lon) override;
    void search(const QString &query) override;
    void setDelay(int ms) { m_delay = ms; }

    static const QList<City> &cities();
    static QVariantMap locationOf(const City &c);   // { id name region country lat lon }
    static QByteArray forecastJson(const City &c);  // Open-Meteo shaped
    static constexpr qint64 kNowUtc = 1796047200000LL;  // 2026-11-30T14:00:00Z

private:
    int m_delay = 30;
};

// Open-Meteo: free, no key. https://open-meteo.com (CC BY 4.0, the app shows the attribution).
class OpenMeteoProvider : public WeatherProvider
{
    Q_OBJECT
public:
    explicit OpenMeteoProvider(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("open-meteo"); }
    void fetchForecast(const QString &id, double lat, double lon) override;
    void search(const QString &query) override;

    static QUrl forecastUrl(double lat, double lon);
    static QUrl geocodingUrl(const QString &query, int count = 12);
    static QString errorText(QNetworkReply *reply);

private:
    QNetworkAccessManager *m_net;
    QHash<QString, QPointer<QNetworkReply>> m_forecastReplies;
    QPointer<QNetworkReply> m_searchReply;
};
