// SPDX-License-Identifier: GPL-3.0-or-later
#include "weatherdata.h"

#include "registry.h"
#include "session.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QSettings>
#include <QUrl>
#include <QUrlQuery>
#include <cmath>

namespace Widgets {

static const QString kGeoService = QStringLiteral("org.freedesktop.GeoClue2");

GeoLocator::GeoLocator(QObject *parent)
    : QObject(parent)
{
    m_timeout.setSingleShot(true);
    m_timeout.setInterval(20000);
    connect(&m_timeout, &QTimer::timeout, this, [this] { finish(false, 0, 0, QStringLiteral("location timeout")); });
}

void GeoLocator::finish(bool ok, double lat, double lon, const QString &text)
{
    if (m_done)
        return;
    m_done = true;
    m_timeout.stop();
    if (!m_client.isEmpty()) {
        QDBusInterface client(kGeoService, m_client, QStringLiteral("org.freedesktop.GeoClue2.Client"), QDBusConnection::systemBus());
        if (client.isValid())
            client.asyncCall(QStringLiteral("Stop"));
    }
    if (ok)
        Q_EMIT located(lat, lon, text);
    else
        Q_EMIT failed(text);
    deleteLater();
}

void GeoLocator::start()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        QMetaObject::invokeMethod(this, [this] { finish(false, 0, 0, QStringLiteral("no system bus")); }, Qt::QueuedConnection);
        return;
    }
    m_timeout.start();
    QDBusInterface manager(kGeoService, QStringLiteral("/org/freedesktop/GeoClue2/Manager"),
                           QStringLiteral("org.freedesktop.GeoClue2.Manager"), bus);
    if (!manager.isValid()) {
        QMetaObject::invokeMethod(this, [this] { finish(false, 0, 0, QStringLiteral("GeoClue is not available")); }, Qt::QueuedConnection);
        return;
    }
    auto *w = new QDBusPendingCallWatcher(manager.asyncCall(QStringLiteral("GetClient")), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        QDBusPendingReply<QDBusObjectPath> reply = *watcher;
        if (reply.isError()) {
            finish(false, 0, 0, reply.error().message());
            return;
        }
        m_client = reply.value().path();
        QDBusConnection bus = QDBusConnection::systemBus();
        bus.connect(kGeoService, m_client, QStringLiteral("org.freedesktop.GeoClue2.Client"), QStringLiteral("LocationUpdated"), this,
                    SLOT(onLocationUpdated(QDBusObjectPath, QDBusObjectPath)));
        QDBusInterface props(kGeoService, m_client, QStringLiteral("org.freedesktop.DBus.Properties"), bus);
        const QString iface = QStringLiteral("org.freedesktop.GeoClue2.Client");
        props.call(QStringLiteral("Set"), iface, QStringLiteral("DesktopId"), QVariant::fromValue(QDBusVariant(QStringLiteral("tessera"))));
        // 4 = city level: all a weather forecast needs
        props.call(QStringLiteral("Set"), iface, QStringLiteral("RequestedAccuracyLevel"), QVariant::fromValue(QDBusVariant(uint(4))));
        QDBusInterface client(kGeoService, m_client, iface, bus);
        auto *sw = new QDBusPendingCallWatcher(client.asyncCall(QStringLiteral("Start")), this);
        connect(sw, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *s) {
            s->deleteLater();
            QDBusPendingReply<> r = *s;
            if (r.isError())
                finish(false, 0, 0, r.error().message());
        });
    });
}

void GeoLocator::onLocationUpdated(const QDBusObjectPath &, const QDBusObjectPath &location)
{
    readLocation(location.path());
}

void GeoLocator::readLocation(const QString &path)
{
    QDBusInterface loc(kGeoService, path, QStringLiteral("org.freedesktop.DBus.Properties"), QDBusConnection::systemBus());
    const QString iface = QStringLiteral("org.freedesktop.GeoClue2.Location");
    const QDBusReply<QDBusVariant> lat = loc.call(QStringLiteral("Get"), iface, QStringLiteral("Latitude"));
    const QDBusReply<QDBusVariant> lon = loc.call(QStringLiteral("Get"), iface, QStringLiteral("Longitude"));
    const QDBusReply<QDBusVariant> desc = loc.call(QStringLiteral("Get"), iface, QStringLiteral("Description"));
    if (!lat.isValid() || !lon.isValid()) {
        finish(false, 0, 0, QStringLiteral("no position"));
        return;
    }
    finish(true, lat.value().variant().toDouble(), lon.value().variant().toDouble(),
           desc.isValid() ? desc.value().variant().toString() : QString());
}

} // namespace Widgets

WeatherData *WeatherData::instance()
{
    static WeatherData *s = new WeatherData;
    return s;
}

WeatherData *WeatherData::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

QString WeatherData::conditionForCode(int c)
{
    if (c == 0 || c == 1)
        return QStringLiteral("clear");
    if (c == 2)
        return QStringLiteral("partlyCloudy");
    if (c == 3)
        return QStringLiteral("cloudy");
    if (c == 45 || c == 48)
        return QStringLiteral("fog");
    if (c >= 51 && c <= 57)
        return QStringLiteral("drizzle");
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82))
        return QStringLiteral("rain");
    if ((c >= 71 && c <= 77) || c == 85 || c == 86)
        return QStringLiteral("snow");
    if (c >= 95)
        return QStringLiteral("thunder");
    return QStringLiteral("cloudy");
}

WeatherData::WeatherData(QObject *parent)
    : QObject(parent)
{
    Registry::instance()->registerObject(QStringLiteral("WeatherData"), this);
    m_mock = Session::instance()->mock();
    m_fahrenheit = QLocale().measurementSystem() == QLocale::ImperialUSSystem;
    if (!Session::instance()->ephemeral())
        m_cachePath = Session::instance()->dataDir() + QStringLiteral("/widgets/weather.json");
    loadSettings();
    m_timer.setInterval(30 * 60 * 1000);
    connect(&m_timer, &QTimer::timeout, this, [this] { refresh(); });
    if (m_mock) {
        resetMock();
        return;
    }
    loadCache();
    if (m_online) {
        m_timer.start();
        QMetaObject::invokeMethod(this, [this] { refresh(); }, Qt::QueuedConnection);
    }
}

QDateTime WeatherData::now() const
{
    const QString fake = Session::instance()->fakeTime();
    return fake.isEmpty() ? QDateTime::currentDateTime() : QDateTime::fromString(fake, Qt::ISODate);
}

void WeatherData::loadSettings()
{
    if (!Session::instance()->ephemeral()) {
        QSettings s(Session::instance()->configDir() + QStringLiteral("/widgets.conf"), QSettings::IniFormat);
        m_online = s.value(QStringLiteral("weather/online"), false).toBool();
        m_useLocation = s.value(QStringLiteral("weather/useLocation"), true).toBool();
        if (s.contains(QStringLiteral("weather/latitude"))) {
            m_lat = s.value(QStringLiteral("weather/latitude")).toDouble();
            m_lon = s.value(QStringLiteral("weather/longitude")).toDouble();
        }
        if (s.contains(QStringLiteral("weather/fahrenheit")))
            m_fahrenheit = s.value(QStringLiteral("weather/fahrenheit")).toBool();
    }
    if (qEnvironmentVariable("TESSERA_WEATHER") == QLatin1String("open-meteo"))
        m_online = true;
}

void WeatherData::saveSettings() const
{
    if (Session::instance()->ephemeral())
        return;
    QSettings s(Session::instance()->configDir() + QStringLiteral("/widgets.conf"), QSettings::IniFormat);
    s.setValue(QStringLiteral("weather/online"), m_online);
    s.setValue(QStringLiteral("weather/useLocation"), m_useLocation);
    s.setValue(QStringLiteral("weather/fahrenheit"), m_fahrenheit);
    if (!std::isnan(m_lat)) {
        s.setValue(QStringLiteral("weather/latitude"), m_lat);
        s.setValue(QStringLiteral("weather/longitude"), m_lon);
    }
}

void WeatherData::setOnline(bool on)
{
    if (on == m_online)
        return;
    m_online = on;
    saveSettings();
    Q_EMIT onlineChanged();
    if (m_mock)
        return;
    if (on) {
        m_timer.start();
        refresh(true);
    } else {
        m_timer.stop();
    }
}

void WeatherData::setUseLocation(bool on)
{
    if (on == m_useLocation)
        return;
    m_useLocation = on;
    saveSettings();
    Q_EMIT settingsChanged();
}

void WeatherData::setLatitude(double v)
{
    if (qFuzzyCompare(v, m_lat))
        return;
    m_lat = v;
    saveSettings();
    Q_EMIT settingsChanged();
}

void WeatherData::setLongitude(double v)
{
    if (qFuzzyCompare(v, m_lon))
        return;
    m_lon = v;
    saveSettings();
    Q_EMIT settingsChanged();
}

void WeatherData::setFahrenheit(bool on)
{
    if (on == m_fahrenheit)
        return;
    m_fahrenheit = on;
    saveSettings();
    Q_EMIT changed();
}

void WeatherData::setCachePath(const QString &p)
{
    if (p == m_cachePath)
        return;
    m_cachePath = p;
    Q_EMIT settingsChanged();
}

int WeatherData::display(double c) const
{
    return int(std::lround(m_fahrenheit ? c * 9.0 / 5.0 + 32.0 : c));
}

void WeatherData::setRefreshing(bool on)
{
    if (m_refreshing == on)
        return;
    m_refreshing = on;
    Q_EMIT refreshingChanged();
}

void WeatherData::resetMock()
{
    const QDateTime n = now();
    const QDateTime hour(n.date(), QTime(n.time().hour(), 0));
    static const double temps[] = {21, 22, 22, 21, 20, 18, 17, 16, 15, 14, 14, 13, 13, 13, 14, 15, 17, 19, 21, 23, 24, 24, 23, 22};
    static const char *conds[] = {"partlyCloudy", "partlyCloudy", "cloudy", "cloudy", "rain", "rain", "cloudy", "cloudy",
                                  "clear", "clear", "clear", "clear", "clear", "clear", "partlyCloudy", "partlyCloudy",
                                  "clear", "clear", "clear", "clear", "clear", "clear", "clear", "clear"};
    m_hourly.clear();
    for (int i = 0; i < 24; ++i) {
        const QDateTime t = hour.addSecs(i * 3600);
        m_hourly.append(QVariantMap{{QStringLiteral("time"), t}, {QStringLiteral("temp"), temps[i]},
                                    {QStringLiteral("condition"), QString::fromLatin1(conds[i])},
                                    {QStringLiteral("isDay"), t.time().hour() >= 6 && t.time().hour() < 20}});
    }
    static const struct { double hi, lo; const char *c; } days[] = {
        {24, 13, "partlyCloudy"}, {22, 12, "clear"}, {19, 11, "rain"}, {17, 10, "rain"}, {20, 10, "cloudy"}, {23, 12, "clear"}};
    m_daily.clear();
    for (int i = 0; i < 6; ++i)
        m_daily.append(QVariantMap{{QStringLiteral("date"), n.addDays(i)}, {QStringLiteral("high"), days[i].hi},
                                   {QStringLiteral("low"), days[i].lo}, {QStringLiteral("condition"), QString::fromLatin1(days[i].c)}});
    m_temp = temps[0];
    m_high = days[0].hi;
    m_low = days[0].lo;
    m_condition = QString::fromLatin1(conds[0]);
    m_isDay = n.time().hour() >= 6 && n.time().hour() < 20;
    m_locationName = QStringLiteral("Lakeside");
    m_updated = n;
    m_source = QStringLiteral("mock");
    m_available = true;
    m_error.clear();
    Q_EMIT changed();
}

bool WeatherData::applyOpenMeteo(const QByteArray &json, const QString &source)
{
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(json, &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject())
        return false;
    const QJsonObject root = doc.object();
    const QJsonObject cur = root.value(QStringLiteral("current")).toObject();
    const QJsonObject hourly = root.value(QStringLiteral("hourly")).toObject();
    const QJsonObject daily = root.value(QStringLiteral("daily")).toObject();
    if (!cur.contains(QStringLiteral("temperature_2m")))
        return false;

    const QDateTime curTime = QDateTime::fromString(cur.value(QStringLiteral("time")).toString(), Qt::ISODate);
    QVariantList hl, dl;
    const QJsonArray ht = hourly.value(QStringLiteral("time")).toArray();
    const QJsonArray hv = hourly.value(QStringLiteral("temperature_2m")).toArray();
    const QJsonArray hc = hourly.value(QStringLiteral("weather_code")).toArray();
    for (int i = 0; i < ht.size() && hl.size() < 24; ++i) {
        const QDateTime t = QDateTime::fromString(ht[i].toString(), Qt::ISODate);
        if (!t.isValid() || (curTime.isValid() && t < QDateTime(curTime.date(), QTime(curTime.time().hour(), 0))))
            continue;
        hl.append(QVariantMap{{QStringLiteral("time"), t}, {QStringLiteral("temp"), hv.at(i).toDouble()},
                              {QStringLiteral("condition"), conditionForCode(hc.at(i).toInt())},
                              {QStringLiteral("isDay"), t.time().hour() >= 6 && t.time().hour() < 20}});
    }
    const QJsonArray dt = daily.value(QStringLiteral("time")).toArray();
    const QJsonArray dh = daily.value(QStringLiteral("temperature_2m_max")).toArray();
    const QJsonArray dlw = daily.value(QStringLiteral("temperature_2m_min")).toArray();
    const QJsonArray dc = daily.value(QStringLiteral("weather_code")).toArray();
    for (int i = 0; i < dt.size() && i < 7; ++i)
        dl.append(QVariantMap{{QStringLiteral("date"), QDateTime(QDate::fromString(dt[i].toString(), Qt::ISODate), QTime(12, 0))},
                              {QStringLiteral("high"), dh.at(i).toDouble()}, {QStringLiteral("low"), dlw.at(i).toDouble()},
                              {QStringLiteral("condition"), conditionForCode(dc.at(i).toInt())}});

    m_temp = cur.value(QStringLiteral("temperature_2m")).toDouble();
    m_condition = conditionForCode(cur.value(QStringLiteral("weather_code")).toInt());
    m_isDay = cur.value(QStringLiteral("is_day")).toInt(1) != 0;
    m_hourly = hl;
    m_daily = dl;
    if (!dl.isEmpty()) {
        m_high = dl.first().toMap().value(QStringLiteral("high")).toDouble();
        m_low = dl.first().toMap().value(QStringLiteral("low")).toDouble();
    } else {
        m_high = m_low = m_temp;
    }
    m_updated = curTime.isValid() ? curTime : now();
    m_source = source;
    m_available = true;
    m_error.clear();
    Q_EMIT changed();
    return true;
}

bool WeatherData::loadCache()
{
    if (m_cachePath.isEmpty())
        return false;
    QFile f(m_cachePath);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    const QByteArray payload = QJsonDocument(o.value(QStringLiteral("payload")).toObject()).toJson(QJsonDocument::Compact);
    if (o.value(QStringLiteral("payload")).toObject().isEmpty() || !applyOpenMeteo(payload, QStringLiteral("cache")))
        return false;
    m_fetched = QDateTime::fromString(o.value(QStringLiteral("fetched")).toString(), Qt::ISODate);
    if (m_locationName.isEmpty())
        m_locationName = o.value(QStringLiteral("name")).toString();
    if (std::isnan(m_lat) && o.contains(QStringLiteral("lat"))) {
        // remember the last position as the fallback when GeoClue is not around
        m_lat = o.value(QStringLiteral("lat")).toDouble();
        m_lon = o.value(QStringLiteral("lon")).toDouble();
    }
    Q_EMIT changed();
    return true;
}

void WeatherData::saveCache(const QByteArray &json)
{
    if (m_cachePath.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_cachePath).absolutePath());
    QSaveFile f(m_cachePath);
    if (!f.open(QIODevice::WriteOnly))
        return;
    const QJsonObject o{{QStringLiteral("fetched"), QDateTime::currentDateTime().toString(Qt::ISODate)},
                        {QStringLiteral("name"), m_locationName},
                        {QStringLiteral("lat"), m_lat},
                        {QStringLiteral("lon"), m_lon},
                        {QStringLiteral("payload"), QJsonDocument::fromJson(json).object()}};
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}

void WeatherData::fail(const QString &why)
{
    m_error = why;
    setRefreshing(false);
    Q_EMIT changed();
}

void WeatherData::refresh(bool force)
{
    if (m_mock || !m_online || m_refreshing)
        return;
    if (!force && m_fetched.isValid() && m_fetched.secsTo(QDateTime::currentDateTime()) < 30 * 60)
        return;
    setRefreshing(true);
    if (!m_useLocation && !std::isnan(m_lat)) {
        fetch(m_lat, m_lon, m_locationName);
        return;
    }
    m_locator = new Widgets::GeoLocator(this);
    connect(m_locator, &Widgets::GeoLocator::located, this, [this](double lat, double lon, const QString &desc) {
        m_lat = lat;
        m_lon = lon;
        fetch(lat, lon, desc);
    });
    connect(m_locator, &Widgets::GeoLocator::failed, this, [this](const QString &why) {
        if (!std::isnan(m_lat))
            fetch(m_lat, m_lon, m_locationName); // manual / last known position
        else
            fail(QStringLiteral("no location: ") + why);
    });
    m_locator->start();
}

void WeatherData::fetch(double lat, double lon, const QString &name)
{
    if (!m_nam)
        m_nam = new QNetworkAccessManager(this);
    QUrl url(QStringLiteral("https://api.open-meteo.com/v1/forecast"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("latitude"), QString::number(lat, 'f', 2));
    q.addQueryItem(QStringLiteral("longitude"), QString::number(lon, 'f', 2));
    q.addQueryItem(QStringLiteral("current"), QStringLiteral("temperature_2m,weather_code,is_day"));
    q.addQueryItem(QStringLiteral("hourly"), QStringLiteral("temperature_2m,weather_code"));
    q.addQueryItem(QStringLiteral("daily"), QStringLiteral("weather_code,temperature_2m_max,temperature_2m_min"));
    q.addQueryItem(QStringLiteral("timezone"), QStringLiteral("auto"));
    q.addQueryItem(QStringLiteral("forecast_days"), QStringLiteral("6"));
    url.setQuery(q);
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("tessera-shell"));
    req.setTransferTimeout(15000);
    QNetworkReply *reply = m_nam->get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, name] {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            fail(reply->errorString());
            return;
        }
        const QByteArray body = reply->readAll();
        if (!name.isEmpty())
            m_locationName = name;
        else if (m_locationName.isEmpty())
            m_locationName = tr("Local");
        if (!applyOpenMeteo(body)) {
            fail(QStringLiteral("unexpected answer"));
            return;
        }
        m_fetched = QDateTime::currentDateTime();
        saveCache(body);
        setRefreshing(false);
    });
}
