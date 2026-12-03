// SPDX-License-Identifier: GPL-3.0-or-later
#include "timeservice.h"
#include "kitcollation.h"

#include "common.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QFile>
#include <QTimeZone>

#include <algorithm>

using namespace settingsapp;

namespace {

// ---------------------------------------------------------------- mock

class MockTime : public TimeBackend
{
public:
    MockTime()
    {
        const QString fake = qEnvironmentVariable("TESSERA_FAKE_TIME");
        QDateTime t = fake.isEmpty() ? QDateTime() : QDateTime::fromString(fake, Qt::ISODate);
        if (!t.isValid())
            t = QDateTime(QDate(2026, 6, 1), QTime(10, 30));
        // A time without an offset is the wall clock of the mock zone (what the screen shows).
        if (t.timeSpec() == Qt::LocalTime)
            t = QDateTime(t.date(), t.time(), QTimeZone(m_tz.toUtf8()));
        m_utc = t.toUTC();
    }
    bool available() const override { return true; }
    QString timezone() const override { return m_tz; }
    bool ntp() const override { return m_ntp; }
    QDateTime now() const override { return m_utc.toTimeZone(QTimeZone(m_tz.toUtf8())); }
    void setTime(const QDateTime &t) override
    {
        if (m_ntp) {                      // timedated refuses too: the network owns the clock
            Q_EMIT failed(QStringLiteral("time"));
            return;
        }
        m_utc = t.toUTC();
        Q_EMIT changed();
    }
    void setTimezone(const QString &id) override
    {
        if (!QTimeZone::isTimeZoneIdAvailable(id.toUtf8())) {
            Q_EMIT failed(QStringLiteral("timezone"));
            return;
        }
        m_tz = id;
        Q_EMIT changed();
    }
    void setNtp(bool on) override
    {
        m_ntp = on;
        Q_EMIT changed();
    }

private:
    QString m_tz = QStringLiteral("Europe/Amsterdam");
    bool m_ntp = true;
    QDateTime m_utc;
};

// ---------------------------------------------------------------- systemd-timedated

const QString kService = QStringLiteral("org.freedesktop.timedate1");
const QString kPath = QStringLiteral("/org/freedesktop/timedate1");
const QString kIface = QStringLiteral("org.freedesktop.timedate1");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");

class TimedatedBackend : public TimeBackend
{
    Q_OBJECT
public:
    TimedatedBackend()
    {
        m_tz = QString::fromUtf8(QTimeZone::systemTimeZoneId());
        QDBusConnection bus = QDBusConnection::systemBus();
        if (!bus.isConnected())
            return;
        bus.connect(kService, kPath, kProps, QStringLiteral("PropertiesChanged"), this, SLOT(refresh()));
        refresh();
    }
    bool available() const override { return m_available; }
    QString timezone() const override { return m_tz; }
    bool ntp() const override { return m_ntp; }
    QDateTime now() const override { return QDateTime::currentDateTimeUtc().toTimeZone(QTimeZone(m_tz.toUtf8())); }
    void setTime(const QDateTime &t) override
    {
        // SetTime(x usec_utc, b relative, b interactive): interactive lets polkit ask when needed.
        call(QStringLiteral("SetTime"), {QVariant::fromValue(qint64(t.toMSecsSinceEpoch()) * 1000), false, true}, QStringLiteral("time"));
    }
    void setTimezone(const QString &id) override { call(QStringLiteral("SetTimezone"), {id, true}, QStringLiteral("timezone")); }
    void setNtp(bool on) override { call(QStringLiteral("SetNTP"), {on, true}, QStringLiteral("ntp")); }

public Q_SLOTS:
    void refresh()
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kProps, QStringLiteral("GetAll"));
        m << kIface;
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<QVariantMap> r = *w;
            if (r.isError())
                return;
            const QVariantMap p = r.value();
            m_available = true;
            m_tz = p.value(QStringLiteral("Timezone"), m_tz).toString();
            m_ntp = p.value(QStringLiteral("NTP")).toBool();
            Q_EMIT changed();
        });
    }

private:
    void call(const QString &method, const QVariantList &args, const QString &what)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
        m.setArguments(args);
        m.setInteractiveAuthorizationAllowed(true);
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m, 30000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, what] {
            w->deleteLater();
            if (w->isError())
                Q_EMIT failed(what);
            refresh();
        });
    }

    bool m_available = false;
    QString m_tz;
    bool m_ntp = false;
};

} // namespace

namespace settingsapp {

std::unique_ptr<TimeBackend> makeMockTimeBackend() { return std::make_unique<MockTime>(); }
std::unique_ptr<TimeBackend> makeTimedatedBackend() { return std::make_unique<TimedatedBackend>(); }

QString zoneCity(const QString &ianaId)
{
    QString city = ianaId.section(QLatin1Char('/'), -1);
    return city.replace(QLatin1Char('_'), QLatin1Char(' '));
}

QString zoneRegion(const QString &ianaId)
{
    const QStringList parts = ianaId.split(QLatin1Char('/'));
    if (parts.size() < 2)
        return QString();
    QStringList region = parts.mid(0, parts.size() - 1);
    for (QString &p : region)
        p.replace(QLatin1Char('_'), QLatin1Char(' '));
    return region.join(QStringLiteral(", "));
}

QString zoneOffsetText(const QString &ianaId, const QDateTime &at)
{
    const QTimeZone tz(ianaId.toUtf8());
    if (!tz.isValid())
        return QString();
    const int secs = tz.offsetFromUtc(at);
    if (secs == 0)
        return QStringLiteral("GMT");
    const int abs = qAbs(secs);
    QString out = QStringLiteral("GMT") + (secs < 0 ? QLatin1Char('-') : QLatin1Char('+')) + QString::number(abs / 3600);
    if (abs % 3600)
        out += QLatin1Char(':') + QString::number((abs % 3600) / 60).rightJustified(2, QLatin1Char('0'));
    return out;
}

} // namespace settingsapp

TimeService::TimeService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockTimeBackend() : makeTimedatedBackend())
{
    init();
}

TimeService::TimeService(std::unique_ptr<TimeBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void TimeService::init()
{
    m_b->setParent(this);
    m_syncPath = qEnvironmentVariable("TESSERA_TIME_STATE", QStringLiteral("/run/tessera-time/state"));
    reloadSync();
    connect(m_b.get(), &TimeBackend::changed, this, [this] {
        Q_EMIT changed();
        Q_EMIT nowChanged();
    });
    connect(m_b.get(), &TimeBackend::failed, this, &TimeService::failed);
    // The displayed clock ticks with the minute (mock: the clock stands still, screenshots stay stable).
    if (!mockMode()) {
        m_tick.setInterval(1000);
        connect(&m_tick, &QTimer::timeout, this, &TimeService::nowChanged);
        connect(&m_tick, &QTimer::timeout, this, &TimeService::reloadSync);
        m_tick.start();
    }
}

void TimeService::setSyncStatePath(const QString &path)
{
    m_syncPath = path;
    reloadSync();
}

void TimeService::reloadSync()
{
    QString source, zone;
    QDateTime last;
    QFile f(m_syncPath);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!f.atEnd()) {
            const QString line = QString::fromUtf8(f.readLine()).trimmed();
            const qsizetype eq = line.indexOf(QLatin1Char('='));
            if (eq < 0)
                continue;
            const QString k = line.left(eq), v = line.mid(eq + 1);
            if (k == QLatin1String("source") && (v == QLatin1String("ntp") || v == QLatin1String("https")))
                source = v;
            else if (k == QLatin1String("epoch") && v.toLongLong() > 0)
                last = QDateTime::fromSecsSinceEpoch(v.toLongLong());
            else if (k == QLatin1String("zone") && QTimeZone(v.toUtf8()).isValid())
                zone = v;
        }
    }
    if (source == m_syncSource && last == m_lastSync && zone == m_networkZone)
        return;
    m_syncSource = source;
    m_lastSync = last;
    m_networkZone = zone;
    Q_EMIT syncChanged();
}

QDateTime TimeService::now() const { return m_b->now(); }

QVariantMap TimeService::clock() const
{
    const QDateTime n = m_b->now();
    return {{QStringLiteral("year"), n.date().year()},  {QStringLiteral("month"), n.date().month()},
            {QStringLiteral("day"), n.date().day()},    {QStringLiteral("hour"), n.time().hour()},
            {QStringLiteral("minute"), n.time().minute()}, {QStringLiteral("second"), n.time().second()}};
}

void TimeService::setTime(const QDateTime &t)
{
    if (!t.isValid())
        return;
    m_calls << QStringLiteral("SetTime ") + t.toUTC().toString(Qt::ISODate);
    m_b->setTime(t);
}

void TimeService::setDate(int year, int month, int day)
{
    const QDateTime cur = now();
    const QDate d(year, month, day);
    if (!d.isValid())
        return;
    setTime(QDateTime(d, cur.time(), cur.timeZone()));
}

void TimeService::setTimeOfDay(int hour, int minute)
{
    const QDateTime cur = now();
    const QTime t(hour, minute);
    if (!t.isValid())
        return;
    setTime(QDateTime(cur.date(), t, cur.timeZone()));
}

void TimeService::setTimezone(const QString &ianaId)
{
    m_calls << QStringLiteral("SetTimezone ") + ianaId;
    m_b->setTimezone(ianaId);
}

void TimeService::setNtp(bool on)
{
    m_calls << QStringLiteral("SetNTP ") + (on ? QStringLiteral("true") : QStringLiteral("false"));
    m_b->setNtp(on);
}

QVariantList TimeService::zones(const QString &query) const
{
    struct Z {
        QString id, city, region;
    };
    static QList<Z> all;
    if (all.isEmpty()) {
        for (const QByteArray &raw : QTimeZone::availableTimeZoneIds()) {
            const QString id = QString::fromUtf8(raw);
            // Only Area/City ids: skip legacy aliases ("CET", "US/Eastern", "Etc/GMT+3").
            if (!id.contains(QLatin1Char('/')) || id.startsWith(QLatin1String("Etc/")) || id.startsWith(QLatin1String("US/"))
                || id.startsWith(QLatin1String("SystemV/")))
                continue;
            if (!id.at(0).isUpper())
                continue;
            all.append({id, zoneCity(id), zoneRegion(id)});
        }
        // KitCollation, not QCollator(English): a Qt without ICU supports only the C and default
        // locales there and warns on every call.
        std::sort(all.begin(), all.end(), [](const Z &a, const Z &b) { return KitCollation::naturalLess(a.city, b.city); });
    }
    const QString q = query.trimmed();
    const QDateTime at = now();
    QVariantList out;
    for (const Z &z : all) {
        if (!q.isEmpty() && !z.city.contains(q, Qt::CaseInsensitive) && !z.region.contains(q, Qt::CaseInsensitive)
            && !z.id.contains(q, Qt::CaseInsensitive))
            continue;
        out << QVariantMap{{QStringLiteral("id"), z.id},
                           {QStringLiteral("city"), z.city},
                           {QStringLiteral("region"), z.region},
                           {QStringLiteral("offset"), zoneOffsetText(z.id, at)}};
    }
    // City matches that start with the query first ("Lis" -> Lisbon before Melbourne/...).
    if (!q.isEmpty())
        std::stable_sort(out.begin(), out.end(), [&q](const QVariant &a, const QVariant &b) {
            const bool pa = a.toMap().value(QStringLiteral("city")).toString().startsWith(q, Qt::CaseInsensitive);
            const bool pb = b.toMap().value(QStringLiteral("city")).toString().startsWith(q, Qt::CaseInsensitive);
            return pa && !pb;
        });
    return out;
}

#include "timeservice.moc"
