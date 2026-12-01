// SPDX-License-Identifier: GPL-3.0-or-later
// Weather backend: condition codes, Open-Meteo parsing, the mock provider, the store (locations,
// units, cache, search). No network.
#include "weathercodes.h"
#include "weatherparser.h"
#include "weatherprovider.h"
#include "weatherstore.h"

#include <QSignalSpy>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QtTest>

namespace {

// A trimmed real-shaped response: 3 hours, 2 days, with a null in the hourly arrays.
const char *kFixture = R"({
 "latitude": 38.72, "longitude": -9.14, "utc_offset_seconds": 3600, "timezone": "Europe/Lisbon",
 "current": { "time": "2026-11-30T14:15", "interval": 900, "temperature_2m": 17.4,
   "relative_humidity_2m": 61, "apparent_temperature": 16.1, "is_day": 1, "precipitation": 0.0,
   "weather_code": 2, "pressure_msl": 1018.4, "wind_speed_10m": 12.5, "wind_direction_10m": 315,
   "wind_gusts_10m": 25.2 },
 "hourly": { "time": ["2026-11-30T13:00","2026-11-30T14:00","2026-11-30T15:00"],
   "temperature_2m": [17.0, 17.4, null], "weather_code": [1, 2, 61], "is_day": [1, 1, 1],
   "precipitation_probability": [0, 10, 70], "uv_index": [2.5, 2.1, 1.4],
   "visibility": [24000, 22000, 9000] },
 "daily": { "time": ["2026-11-30","2026-12-01"], "weather_code": [2, 63],
   "temperature_2m_max": [18.2, 15.0], "temperature_2m_min": [11.1, 10.4],
   "sunrise": ["2026-11-30T07:25","2026-12-01T07:26"], "sunset": ["2026-11-30T17:20","2026-12-01T17:20"],
   "uv_index_max": [3.5, 1.2], "precipitation_sum": [0.0, 8.4], "precipitation_probability_max": [10, 90] }
})";

// A provider the test controls.
class FakeProvider : public WeatherProvider
{
public:
    QString name() const override { return QStringLiteral("fake"); }
    qint64 nowMs() const override { return now; }
    void fetchForecast(const QString &id, double, double) override { fetched << id; }
    void search(const QString &query) override { searched << query; }
    qint64 now = 1796047200000LL;
    QStringList fetched;
    QStringList searched;
    using WeatherProvider::forecastFailed;
    using WeatherProvider::forecastReady;
    using WeatherProvider::searchFailed;
    using WeatherProvider::searchReady;
};

QVariantMap place(const QString &name, double lat, double lon)
{
    return { { "name", name }, { "region", "R" }, { "country", "C" }, { "lat", lat }, { "lon", lon } };
}

} // namespace

class TstWeatherData : public QObject
{
    Q_OBJECT
private slots:
    void codes_mapToKinds()
    {
        QCOMPARE(WeatherCodes::describe(0, true).kind, QStringLiteral("clear"));
        QCOMPARE(WeatherCodes::describe(0, true).text, QStringLiteral("Sunny"));
        QCOMPARE(WeatherCodes::describe(0, false).text, QStringLiteral("Clear"));
        QCOMPARE(WeatherCodes::describe(2, true).kind, QStringLiteral("partly"));
        QCOMPARE(WeatherCodes::describe(45, true).kind, QStringLiteral("fog"));
        QCOMPARE(WeatherCodes::describe(63, true).kind, QStringLiteral("rain"));
        QCOMPARE(WeatherCodes::describe(65, true).kind, QStringLiteral("heavyrain"));
        QCOMPARE(WeatherCodes::describe(67, true).kind, QStringLiteral("sleet"));
        QCOMPARE(WeatherCodes::describe(73, true).kind, QStringLiteral("snow"));
        QCOMPARE(WeatherCodes::describe(99, true).kind, QStringLiteral("thunder"));
        QCOMPARE(WeatherCodes::describe(1234, true).kind, QStringLiteral("cloudy"));   // unknown code
    }

    void compass_names()
    {
        QCOMPARE(WeatherCodes::compassName(0), QStringLiteral("N"));
        QCOMPARE(WeatherCodes::compassName(359), QStringLiteral("N"));
        QCOMPARE(WeatherCodes::compassName(90), QStringLiteral("E"));
        QCOMPARE(WeatherCodes::compassName(225), QStringLiteral("SW"));
        QCOMPARE(WeatherCodes::compassName(-45), QStringLiteral("NW"));
    }

    void parser_forecastFixture()
    {
        QString err;
        const QVariantMap fc = WeatherParser::parseForecast(kFixture, &err);
        QVERIFY2(!fc.isEmpty(), qPrintable(err));
        const QVariantMap cur = fc.value("current").toMap();
        QCOMPARE(cur.value("temp").toDouble(), 17.4);
        QCOMPARE(cur.value("feels").toDouble(), 16.1);
        QCOMPARE(cur.value("kind").toString(), QStringLiteral("partly"));
        QCOMPARE(cur.value("windCompass").toString(), QStringLiteral("NW"));
        QCOMPARE(cur.value("uv").toDouble(), 2.1);           // hourly value of the current hour
        QCOMPARE(cur.value("visibilityKm").toDouble(), 22.0);
        QCOMPARE(fc.value("utcOffset").toInt(), 3600);
        QCOMPARE(fc.value("nowIndex").toInt(), 1);           // 14:00 is the last hour <= 14:15
        QCOMPARE(fc.value("nowLocal").toLongLong(), WeatherParser::parseLocalTime("2026-11-30T14:15"));

        const QVariantList hourly = fc.value("hourly").toList();
        QCOMPARE(hourly.size(), 3);
        QVERIFY(!hourly.at(2).toMap().value("temp").isValid());   // JSON null stays null
        QCOMPARE(hourly.at(2).toMap().value("kind").toString(), QStringLiteral("rain"));
        QCOMPARE(hourly.at(2).toMap().value("pop").toInt(), 70);

        const QVariantList daily = fc.value("daily").toList();
        QCOMPARE(daily.size(), 2);
        const QVariantMap d1 = daily.at(1).toMap();
        QCOMPARE(d1.value("max").toDouble(), 15.0);
        QCOMPARE(d1.value("precipSum").toDouble(), 8.4);
        QCOMPARE(d1.value("pop").toInt(), 90);
        QCOMPARE(d1.value("sunset").toLongLong() - d1.value("sunrise").toLongLong(), qint64((9 * 60 + 54) * 60 * 1000));
    }

    void parser_rejectsGarbage()
    {
        QString err;
        QVERIFY(WeatherParser::parseForecast("not json", &err).isEmpty());
        QVERIFY(!err.isEmpty());
        err.clear();
        QVERIFY(WeatherParser::parseForecast(R"({"error":true,"reason":"Latitude must be in range"})", &err).isEmpty());
        QCOMPARE(err, QStringLiteral("Latitude must be in range"));
        err.clear();
        QVERIFY(WeatherParser::parseForecast(R"({"current":{"time":"2026-11-30T14:00"}})", &err).isEmpty());
        QVERIFY(!err.isEmpty());
    }

    void parser_geocoding()
    {
        QString err;
        const QVariantList r = WeatherParser::parseGeocoding(
            R"({"results":[{"id":1,"name":"Lisbon","latitude":38.71667,"longitude":-9.13333,"country":"Portugal","admin1":"Lisbon"},
                           {"name":"broken"}]})", &err);
        QVERIFY(err.isEmpty());
        QCOMPARE(r.size(), 1);
        QCOMPARE(r.at(0).toMap().value("id").toString(), QStringLiteral("38.72,-9.13"));
        QCOMPARE(r.at(0).toMap().value("country").toString(), QStringLiteral("Portugal"));
        // No match: the API omits "results".
        QVERIFY(WeatherParser::parseGeocoding(R"({"generationtime_ms":0.5})", &err).isEmpty());
        QVERIFY(err.isEmpty());
        QVERIFY(WeatherParser::parseGeocoding("<html>", &err).isEmpty());
        QVERIFY(!err.isEmpty());
    }

    void localTime_isWallClock()
    {
        QCOMPARE(WeatherParser::parseLocalTime("1970-01-01T01:00"), qint64(3600 * 1000));
        QCOMPARE(WeatherParser::parseLocalTime("1970-01-02"), qint64(86400 * 1000));
        QCOMPARE(WeatherParser::parseLocalTime("nonsense"), qint64(-1));
    }

    void urls_haveTheExpectedQuery()
    {
        const QUrlQuery q(OpenMeteoProvider::forecastUrl(38.7223, -9.1393));
        QCOMPARE(q.queryItemValue("latitude"), QStringLiteral("38.7223"));
        QCOMPARE(q.queryItemValue("timezone"), QStringLiteral("auto"));
        QCOMPARE(q.queryItemValue("forecast_days"), QStringLiteral("10"));
        QVERIFY(q.queryItemValue("hourly").contains("uv_index"));
        const QUrlQuery g(OpenMeteoProvider::geocodingUrl("São Paulo"));
        QCOMPARE(g.queryItemValue("count"), QStringLiteral("12"));
        QVERIFY(OpenMeteoProvider::geocodingUrl("a b").toString().contains("name=a"));
    }

    void mock_everyCityParses()
    {
        for (const auto &c : MockProvider::cities()) {
            QString err;
            const QVariantMap fc = WeatherParser::parseForecast(MockProvider::forecastJson(c), &err);
            QVERIFY2(!fc.isEmpty(), qPrintable(err));
            QCOMPARE(fc.value("hourly").toList().size(), 240);
            QCOMPARE(fc.value("daily").toList().size(), 10);
            // The mock clock is pinned: local time is 14:00 UTC plus the city's offset.
            const qint64 expected = MockProvider::kNowUtc + qint64(c.offsetHours) * 3600 * 1000;
            QCOMPARE(fc.value("nowLocal").toLongLong(), expected);
            const QVariantMap day0 = fc.value("daily").toList().at(0).toMap();
            QVERIFY(day0.value("min").toDouble() < day0.value("max").toDouble());
            QVERIFY(day0.value("sunrise").toLongLong() < day0.value("sunset").toLongLong());
        }
        // Deterministic.
        const auto &c = MockProvider::cities().at(0);
        QCOMPARE(MockProvider::forecastJson(c), MockProvider::forecastJson(c));
    }

    void mock_coversEveryTimeOfDay()
    {
        QString err;
        const auto &list = MockProvider::cities();
        auto cur = [&](int i) { return WeatherParser::parseForecast(MockProvider::forecastJson(list.at(i)), &err).value("current").toMap(); };
        QCOMPARE(cur(0).value("kind").toString(), QStringLiteral("clear"));     // Lisbon: sunny afternoon
        QVERIFY(cur(0).value("isDay").toBool());
        QCOMPARE(cur(1).value("kind").toString(), QStringLiteral("snow"));      // Reykjavik
        QCOMPARE(cur(2).value("kind").toString(), QStringLiteral("thunder"));   // Singapore: stormy night
        QVERIFY(!cur(2).value("isDay").toBool());
    }

    void store_addRemoveMovePersist()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        auto *fake = new FakeProvider;
        WeatherStore store;
        store.configure(fake, dir.path() + "/data", dir.path() + "/cache");
        QCOMPARE(store.locations().size(), 0);

        QCOMPARE(store.addLocation(place("Alpha", 10, 20)), 0);
        QCOMPARE(store.addLocation(place("Beta", 30, 40)), 1);
        QCOMPARE(store.addLocation(place("Alpha again", 10.001, 20.001)), 0);   // same 0.01 degree cell
        QCOMPARE(store.addLocation(place("", 1, 2)), -1);
        QCOMPARE(store.locations().size(), 2);
        QCOMPARE(fake->fetched, QStringList({ "10.00,20.00", "30.00,40.00" }));

        store.moveLocation(1, 0);
        QCOMPARE(store.locations().at(0).toMap().value("name").toString(), QStringLiteral("Beta"));
        store.setImperial(true);

        WeatherStore again;
        again.configure(new FakeProvider, dir.path() + "/data", dir.path() + "/cache");
        QCOMPARE(again.locations().size(), 2);
        QCOMPARE(again.locations().at(0).toMap().value("name").toString(), QStringLiteral("Beta"));
        QVERIFY(again.imperial());

        again.removeLocation("30.00,40.00");
        QCOMPARE(again.locations().size(), 1);
        QCOMPARE(again.indexOf("30.00,40.00"), -1);
        WeatherStore third;
        third.configure(new FakeProvider, dir.path() + "/data", dir.path() + "/cache");
        QCOMPARE(third.locations().size(), 1);
    }

    void store_forecastCacheAndStaleness()
    {
        QTemporaryDir dir;
        auto *fake = new FakeProvider;
        WeatherStore store;
        store.configure(fake, dir.path() + "/data", dir.path() + "/cache");
        store.addLocation(place("Alpha", 10, 20));
        const QString id = "10.00,20.00";
        QCOMPARE(store.loading(), QStringList({ id }));
        QVERIFY(store.isStale(id));

        QString err;
        const QVariantMap fc = WeatherParser::parseForecast(kFixture, &err);
        emit fake->forecastReady(id, fc);
        QVERIFY(store.loading().isEmpty());
        QVERIFY(store.forecasts().contains(id));
        QCOMPARE(store.forecasts().value(id).toMap().value("fetchedAt").toLongLong(), fake->now);
        QVERIFY(!store.isStale(id));

        // Fresh: refresh() is a no-op unless forced.
        fake->fetched.clear();
        store.refresh(id);
        QVERIFY(fake->fetched.isEmpty());
        store.refresh(id, true);
        QCOMPARE(fake->fetched.size(), 1);
        emit fake->forecastFailed(id, "offline");
        QCOMPARE(store.errors().value(id).toString(), QStringLiteral("offline"));
        QVERIFY(store.forecasts().contains(id));      // the saved forecast stays on screen

        // A second store starts from the on-disk cache, before any network answer.
        auto *fake2 = new FakeProvider;
        WeatherStore warm;
        warm.configure(fake2, dir.path() + "/data", dir.path() + "/cache");
        QVERIFY(warm.forecasts().contains(id));
        QCOMPARE(warm.forecasts().value(id).toMap().value("current").toMap().value("temp").toDouble(), 17.4);
        QVERIFY(fake2->fetched.isEmpty());            // still fresh: no request

        fake2->now += WeatherStore::kFreshMs + 1000;
        QVERIFY(warm.isStale(id));
        warm.refreshAll();
        QCOMPARE(fake2->fetched, QStringList({ id }));
        emit fake2->forecastReady(id, fc);
        QVERIFY(!warm.errors().contains(id));
    }

    void store_searchIgnoresStaleAnswers()
    {
        auto *fake = new FakeProvider;
        WeatherStore store;
        store.configure(fake, QString(), QString());
        store.search("a");                   // too short: no request
        QVERIFY(fake->searched.isEmpty());
        QVERIFY(!store.searching());
        store.search("Lis");
        QVERIFY(store.searching());
        store.search("Lisb");
        emit fake->searchReady("Lis", QVariantList { place("Old", 1, 1) });   // outdated
        QVERIFY(store.searching());
        QVERIFY(store.searchResults().isEmpty());
        emit fake->searchReady("Lisb", QVariantList { place("Lisbon", 38.72, -9.14) });
        QVERIFY(!store.searching());
        QCOMPARE(store.searchResults().size(), 1);
        store.search("Lisb");
        emit fake->searchFailed("Lisb", "offline");
        QCOMPARE(store.searchError(), QStringLiteral("offline"));
        QVERIFY(store.searchResults().isEmpty());
        store.clearSearch();
        QVERIFY(store.searchError().isEmpty());
        QVERIFY(!store.searching());
    }

    void store_mockSeedsDeterministicPlaces()
    {
        WeatherStore store;
        store.configure(new MockProvider, QString(), QString());
        QVERIFY(store.mock());
        QCOMPARE(store.locations().size(), 4);
        QCOMPARE(store.nowMs(), MockProvider::kNowUtc);
        QTRY_COMPARE(store.forecasts().size(), 4);
        QVERIFY(store.loading().isEmpty());
        QVERIFY(!store.imperial());

        store.search("sydn");
        QTRY_VERIFY(!store.searching());
        QCOMPARE(store.searchResults().size(), 1);
        const int i = store.addLocation(store.searchResults().at(0).toMap());
        QCOMPARE(i, 4);
        QTRY_COMPARE(store.forecasts().size(), 5);
    }

    void store_removedWhileLoadingIsIgnored()
    {
        auto *fake = new FakeProvider;
        WeatherStore store;
        store.configure(fake, QString(), QString());
        store.addLocation(place("Alpha", 10, 20));
        store.removeLocation("10.00,20.00");
        QString err;
        emit fake->forecastReady("10.00,20.00", WeatherParser::parseForecast(kFixture, &err));
        QVERIFY(store.forecasts().isEmpty());
        QVERIFY(store.loading().isEmpty());
    }

    void store_previewLoadsWithoutSaving()
    {
        QTemporaryDir dir;
        auto *fake = new FakeProvider;
        WeatherStore store;
        store.configure(fake, dir.path() + "/data", dir.path() + "/cache");
        const QString id = "10.00,20.00";
        store.showPreview(place("Alpha", 10, 20));
        QCOMPARE(store.preview().value("id").toString(), id);
        QCOMPARE(store.loading(), QStringList({ id }));
        QVERIFY(store.locations().isEmpty());
        QString err;
        emit fake->forecastReady(id, WeatherParser::parseForecast(kFixture, &err));
        QVERIFY(store.forecasts().contains(id));
        QVERIFY(QDir(dir.path() + "/cache").entryList(QDir::Files).isEmpty());          // not cached
        store.clearPreview();
        QVERIFY(store.preview().isEmpty());
        QVERIFY(!store.forecasts().contains(id));
        // An answer that arrives after the preview closed is dropped.
        store.showPreview(place("Beta", 1, 2));
        store.clearPreview();
        emit fake->forecastReady("1.00,2.00", WeatherParser::parseForecast(kFixture, &err));
        QVERIFY(store.forecasts().isEmpty());
        // Add while previewing: the forecast stays.
        store.showPreview(place("Alpha", 10, 20));
        emit fake->forecastReady(id, WeatherParser::parseForecast(kFixture, &err));
        QCOMPARE(store.addLocation(store.preview()), 0);
        store.clearPreview();
        QVERIFY(store.forecasts().contains(id));
        QCOMPARE(store.locations().size(), 1);
    }
};

QTEST_GUILESS_MAIN(TstWeatherData)
#include "tst_weatherdata.moc"
