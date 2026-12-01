// SPDX-License-Identifier: GPL-3.0-or-later
#include "searchengine.h"

#include <cmath>
#include <QDateTime>
#include <QSet>

#include "appmodel.h"
#include "calculator.h"
#include "registry.h"
#include "settingslinks.h"
#include "session.h"

#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QGuiApplication>
#include <QJSEngine>
#include <QSettings>
#include <QUrl>
#include <QtMath>
#include <algorithm>

namespace {
using namespace Qt::StringLiterals;

struct SettingEntry {
    const char *id;
    const char *title;
    const char *keywords; // space separated
    const char *icon;
};

const SettingEntry kSettings[] = {
    {"wifi", "Wi-Fi", "wireless network internet wlan", "network-wireless-symbolic"},
    {"bluetooth", "Bluetooth", "devices pair headphones", "bluetooth-symbolic"},
    {"mobile", "Mobile Network", "cellular data sim roaming apn", "network-cellular-symbolic"},
    {"display", "Display & Brightness", "screen dark mode light appearance text size night", "display-brightness-symbolic"},
    {"wallpaper", "Wallpaper", "background lock screen home image", "preferences-desktop-wallpaper-symbolic"},
    {"sound", "Sounds & Haptics", "volume ringtone vibration silent ring", "audio-volume-high-symbolic"},
    {"notifications", "Notifications", "alerts banners badges do not disturb", "preferences-system-notifications-symbolic"},
    {"battery", "Battery", "power saving charge percentage", "battery-symbolic"},
    {"privacy", "Privacy & Security", "permissions location camera microphone passcode", "security-high-symbolic"},
    {"storage", "Storage", "space disk files", "drive-harddisk-symbolic"},
    {"language", "Language & Region", "locale keyboard format", "preferences-desktop-locale-symbolic"},
    {"datetime", "Date & Time", "clock timezone 24 hour", "preferences-system-time-symbolic"},
    {"about", "About", "version device name software update", "help-about-symbolic"},
};

bool containsCI(const QString &hay, const QString &needle)
{
    return hay.contains(needle, Qt::CaseInsensitive);
}

// 0 = no match; higher is better
int matchScore(const QString &title, const QString &keywords, const QString &q)
{
    if (title.startsWith(q, Qt::CaseInsensitive)) return 90;
    if (containsCI(title, QLatin1Char(' ') + q)) return 75;
    if (containsCI(title, q)) return 55;
    const auto kws = keywords.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (const QString &k : kws)
        if (k.startsWith(q, Qt::CaseInsensitive)) return 35;
    return 0;
}

QVariantMap row(const QString &kind, const QString &id, const QString &title, const QString &subtitle,
                const QString &icon, int score)
{
    return {{QStringLiteral("kind"), kind}, {QStringLiteral("id"), id}, {QStringLiteral("title"), title},
            {QStringLiteral("subtitle"), subtitle}, {QStringLiteral("icon"), icon},
            {QStringLiteral("score"), score}};
}

void sortRows(QVariantList &rows)
{
    std::stable_sort(rows.begin(), rows.end(), [](const QVariant &a, const QVariant &b) {
        const auto am = a.toMap(), bm = b.toMap();
        const int as = am.value(QStringLiteral("score")).toInt(), bs = bm.value(QStringLiteral("score")).toInt();
        if (as != bs) return as > bs;
        return QString::localeAwareCompare(am.value(QStringLiteral("title")).toString(),
                                           bm.value(QStringLiteral("title")).toString()) < 0;
    });
}

} // namespace

SearchEngine *SearchEngine::instance()
{
    static SearchEngine *s = new SearchEngine;
    return s;
}

SearchEngine *SearchEngine::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

SearchEngine::SearchEngine(QObject *parent)
    : QObject(parent)
{
    Registry::instance()->registerObject(QStringLiteral("SearchEngine"), this);
    load();
    loadContacts();
    m_settingsAvailable = detectSettingsHandler();
}

bool SearchEngine::detectSettingsHandler() const
{
    if (Session::instance()->mock())
        return true;
    // Hide settings rows when nothing handles tessera-settings: (every tap would fail). Tapping
    // goes through SettingsLinks, which asks AppModel (the installed .desktop files) for the
    // handler: ask the same thing first. xdg-mime only knows it after update-desktop-database
    // and a default association, so on its own it hides the rows on installs that work fine.
    if (SettingsLinks::instance()->available())
        return true;
    QProcess p;
    p.start(QStringLiteral("xdg-mime"), {QStringLiteral("query"), QStringLiteral("default"),
                                         QStringLiteral("x-scheme-handler/tessera-settings")});
    if (!p.waitForFinished(400)) {
        p.kill();
        return false;
    }
    return p.exitStatus() == QProcess::NormalExit && !p.readAllStandardOutput().trimmed().isEmpty();
}

void SearchEngine::setSettingsAvailable(bool available)
{
    if (m_settingsAvailable == available) return;
    m_settingsAvailable = available;
    Q_EMIT settingsAvailableChanged();
}

qint64 SearchEngine::contactsStamp() const
{
    qint64 stamp = 0;
    const QStringList dirs = {Session::instance()->dataDir() + QStringLiteral("/contacts"),
                              QDir::homePath() + QStringLiteral("/.local/share/contacts")};
    for (const QString &d : dirs) {
        const QDir dir(d);
        if (!dir.exists()) continue;
        stamp += QFileInfo(d).lastModified().toMSecsSinceEpoch();
        for (const QFileInfo &fi : dir.entryInfoList({QStringLiteral("*.vcf")}, QDir::Files))
            stamp += fi.lastModified().toMSecsSinceEpoch() + fi.size();
    }
    return stamp;
}

void SearchEngine::refresh()
{
    if (!Session::instance()->mock() && !m_contactsOverridden) {
        const qint64 stamp = contactsStamp();
        if (stamp != m_contactsStamp)
            loadContacts();
    }
    setSettingsAvailable(detectSettingsHandler());
}

void SearchEngine::noteQuery(const QString &query)
{
    const QString q = query.simplified();
    if (q.isEmpty()) return;
    m_recents.removeIf([&](const QString &r) { return r.compare(q, Qt::CaseInsensitive) == 0; });
    m_recents.prepend(q);
    while (m_recents.size() > 5)
        m_recents.removeLast();
    save();
    Q_EMIT recentsChanged();
}

void SearchEngine::clearRecents()
{
    if (m_recents.isEmpty()) return;
    m_recents.clear();
    save();
    Q_EMIT recentsChanged();
}

QVariantList SearchEngine::quickSettings(int limit)
{
    QVariantList out;
    if (!m_settingsAvailable) return out;
    for (const auto &s : kSettings) {
        auto r = row(QStringLiteral("setting"), QString::fromLatin1(s.id), QString::fromUtf8(s.title),
                     QStringLiteral("Settings"), QString::fromLatin1(s.icon), 0);
        r.insert(QStringLiteral("uri"), QStringLiteral("tessera-settings:") + QString::fromLatin1(s.id));
        out << r;
        if (out.size() >= limit) break;
    }
    return out;
}

void SearchEngine::setLastAction(const QString &a)
{
    m_lastAction = a;
    Q_EMIT lastActionChanged();
}

void SearchEngine::load()
{
    if (Session::instance()->ephemeral())
        return;
    QSettings s(Session::instance()->configDir() + QStringLiteral("/search.ini"), QSettings::IniFormat);
    s.beginGroup(QStringLiteral("launches"));
    for (const QString &k : s.childKeys())
        m_launches.insert(k, s.value(k).toInt());
    s.endGroup();
    s.beginGroup(QStringLiteral("launchTimes"));
    for (const QString &k : s.childKeys()) {
        QList<qint64> times;
        for (const QString &t : s.value(k).toString().split(u',', Qt::SkipEmptyParts))
            times << t.toLongLong();
        m_launchTimes.insert(k, times);
    }
    s.endGroup();
    m_recents = s.value(QStringLiteral("recents/list")).toStringList();
}

void SearchEngine::save() const
{
    if (Session::instance()->ephemeral())
        return;
    QDir().mkpath(Session::instance()->configDir());
    QSettings s(Session::instance()->configDir() + QStringLiteral("/search.ini"), QSettings::IniFormat);
    s.beginGroup(QStringLiteral("launches"));
    for (auto it = m_launches.cbegin(); it != m_launches.cend(); ++it)
        s.setValue(it.key(), it.value());
    s.endGroup();
    s.remove(QStringLiteral("launchTimes"));
    s.beginGroup(QStringLiteral("launchTimes"));
    for (auto it = m_launchTimes.cbegin(); it != m_launchTimes.cend(); ++it) {
        QStringList parts;
        for (qint64 t : it.value())
            parts << QString::number(t);
        s.setValue(it.key(), parts.join(u','));
    }
    s.endGroup();
    s.setValue(QStringLiteral("recents/list"), m_recents);
}

void SearchEngine::resetLaunchCounts()
{
    m_launches.clear();
    m_launchTimes.clear();
    save();
}

void SearchEngine::noteLaunchAt(const QString &appId, qint64 msSinceEpoch)
{
    if (appId.isEmpty())
        return;
    constexpr qint64 window = 14LL * 24 * 3600 * 1000;
    QList<qint64> &times = m_launchTimes[appId];
    times << msSinceEpoch;
    const qint64 newest = *std::max_element(times.cbegin(), times.cend());
    times.removeIf([&](qint64 t) { return newest - t > window; });
}

double SearchEngine::suggestionScore(const QString &appId, qint64 nowMs) const
{
    if (nowMs <= 0)
        nowMs = QDateTime::currentMSecsSinceEpoch();
    constexpr double day = 24.0 * 3600 * 1000;
    QList<qint64> times = m_launchTimes.value(appId);
    // launches from other surfaces (home screen, app library) that core records
    const qint64 last = AppModel::instance()->lastLaunched(appId);
    if (last > 0 && !times.contains(last))
        times << last;
    double score = 0;
    QSet<qint64> sameHourDays;
    const qint64 nowTod = qint64(QDateTime::fromMSecsSinceEpoch(nowMs).time().msecsSinceStartOfDay());
    const qint64 today = QDateTime::fromMSecsSinceEpoch(nowMs).date().toJulianDay();
    for (qint64 t : times) {
        const double age = (nowMs - t) / day;
        if (age < 0 || age > 14)
            continue;
        score += std::pow(0.5, age / 3.0);
        const QDateTime dt = QDateTime::fromMSecsSinceEpoch(t);
        const qint64 d = dt.date().toJulianDay();
        qint64 diff = qAbs(qint64(dt.time().msecsSinceStartOfDay()) - nowTod);
        diff = qMin(diff, qint64(day) - diff);
        if (d < today && diff <= 3600 * 1000)
            sameHourDays.insert(d);
    }
    if (sameHourDays.size() >= 3)
        score += 1;
    return score;
}

int SearchEngine::sectionLimit(const QString &sectionId)
{
    if (sectionId == u"apps") return 4;
    if (sectionId == u"settings" || sectionId == u"contacts" || sectionId == u"files") return 3;
    return 1;   // top hit, calculation, web
}

void SearchEngine::loadContacts()
{
    m_contacts.clear();
    m_contactsOverridden = false;
    m_contactsStamp = contactsStamp();
    if (Session::instance()->mock()) {
        m_contactsBackend = QStringLiteral("mock");
        m_contacts = {{QStringLiteral("Alice Johnson"), QStringLiteral("+1 555 0101")},
                      {QStringLiteral("Bob Martin"), QStringLiteral("+1 555 0102")},
                      {QStringLiteral("Carla Nguyen"), QStringLiteral("+1 555 0103")},
                      {QStringLiteral("Dmitri Volkov"), QStringLiteral("+1 555 0104")}};
        return;
    }
    // Real backend: vCard files in <dataDir>/contacts and ~/.local/share/contacts.
    // A missing directory simply means no contacts (graceful).
    const QStringList dirs = {Session::instance()->dataDir() + QStringLiteral("/contacts"),
                              QDir::homePath() + QStringLiteral("/.local/share/contacts")};
    for (const QString &d : dirs) {
        const QDir dir(d);
        if (!dir.exists())
            continue;
        const auto files = dir.entryList({QStringLiteral("*.vcf")}, QDir::Files);
        for (const QString &f : files) {
            QFile file(dir.filePath(f));
            if (!file.open(QIODevice::ReadOnly))
                continue;
            Contact c;
            const auto lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'));
            for (const QString &raw : lines) {
                const QString line = raw.trimmed();
                if (line.startsWith(u"FN", Qt::CaseInsensitive) && line.contains(u':') && c.name.isEmpty())
                    c.name = line.mid(line.indexOf(u':') + 1);
                else if (line.startsWith(u"TEL", Qt::CaseInsensitive) && line.contains(u':') && c.number.isEmpty())
                    c.number = line.mid(line.indexOf(u':') + 1);
                else if (line.startsWith(u"END:VCARD", Qt::CaseInsensitive) && !c.name.isEmpty()) {
                    m_contacts.append(c);
                    c = Contact();
                }
            }
        }
    }
    m_contactsBackend = m_contacts.isEmpty() ? QStringLiteral("none") : QStringLiteral("vcard");
}

void SearchEngine::setContacts(const QVariantList &contacts)
{
    m_contactsOverridden = true;
    m_contacts.clear();
    for (const QVariant &v : contacts) {
        const auto m = v.toMap();
        m_contacts.append({m.value(QStringLiteral("name")).toString(), m.value(QStringLiteral("number")).toString()});
    }
}

QVariantList SearchEngine::appRows(const QString &q, int limit) const
{
    QVariantList out;
    const QVariantList apps = AppModel::instance()->search(q, 0);
    for (const QVariant &v : apps) {
        const auto a = v.toMap();
        const QString id = a.value(QStringLiteral("appId")).toString();
        const int base = a.value(QStringLiteral("score")).toInt();
        // Launch counts break ties and nudge: a match always outranks a non-match.
        const int bonus = qMin(m_launches.value(id), 20);
        const QString name = a.value(QStringLiteral("name")).toString();
        QString generic = a.value(QStringLiteral("genericName")).toString();
        if (generic.compare(name, Qt::CaseInsensitive) == 0)
            generic.clear();
        auto r = row(QStringLiteral("app"), id, name, generic, QString(), base + bonus * 2);
        r.insert(QStringLiteral("appId"), id);
        r.insert(QStringLiteral("launches"), m_launches.value(id));
        out << r;
    }
    sortRows(out);
    if (limit > 0 && out.size() > limit)
        out = out.mid(0, limit);
    return out;
}

QVariantList SearchEngine::settingRows(const QString &q) const
{
    QVariantList out;
    if (!m_settingsAvailable) return out;
    for (const auto &s : kSettings) {
        const int sc = matchScore(QString::fromUtf8(s.title), QString::fromUtf8(s.keywords), q);
        if (sc <= 0) continue;
        auto r = row(QStringLiteral("setting"), QString::fromLatin1(s.id), QString::fromUtf8(s.title),
                     QStringLiteral("Settings"), QString::fromLatin1(s.icon), sc - 5);
        r.insert(QStringLiteral("uri"), QStringLiteral("tessera-settings:") + QString::fromLatin1(s.id));
        out << r;
    }
    sortRows(out);
    return out;
}

QVariantList SearchEngine::contactRows(const QString &q) const
{
    QVariantList out;
    for (const Contact &c : m_contacts) {
        int sc = matchScore(c.name, QString(), q);
        if (sc <= 0 && q.size() >= 3 && QString(c.number).remove(u' ').remove(u'-').contains(QString(q).remove(u' ')))
            sc = 40;
        if (sc <= 0) continue;
        auto r = row(QStringLiteral("contact"), c.number, c.name, c.number, QStringLiteral("avatar-default-symbolic"),
                     sc - 3);
        r.insert(QStringLiteral("number"), c.number);
        out << r;
    }
    sortRows(out);
    return out;
}

QVariantMap SearchEngine::search(const QString &query)
{
    const QString q = query.simplified();
    QVariantMap result{{QStringLiteral("query"), q}, {QStringLiteral("topHit"), QVariant()},
                       {QStringLiteral("sections"), QVariantList()}};
    if (q.isEmpty())
        return result;

    QVariantList sections;
    QVariantList all; // candidates for the top hit

    // Calculator / converter come first and win the top hit.
    QVariantList calc;
    Calculator::Result cr = Calculator::convert(q);
    if (!cr.ok)
        cr = Calculator::evaluate(q);
    if (cr.ok) {
        auto r = row(QStringLiteral("calc"), q, cr.text, q, QStringLiteral("accessories-calculator-symbolic"), 200);
        r.insert(QStringLiteral("result"), cr.text);
        calc << r;
    }

    QVariantList apps = appRows(q, 12);
    QVariantList settings = settingRows(q);
    QVariantList contacts = contactRows(q);

    for (const auto &l : {calc, apps, settings, contacts})
        all += l;
    sortRows(all);
    // `all` is score-sorted; the first element is the top hit when it is a strong match.
    QVariantMap top;
    if (!all.isEmpty() && all.first().toMap().value(QStringLiteral("score")).toInt() >= 55)
        top = all.first().toMap();
    if (!top.isEmpty())
        result[QStringLiteral("topHit")] = top;

    auto addSection = [&](const QString &id, const QString &title, const QVariantList &items) {
        QVariantList rest;
        for (const QVariant &v : items)
            if (top.isEmpty() || v.toMap().value(QStringLiteral("kind")) != top.value(QStringLiteral("kind"))
                || v.toMap().value(QStringLiteral("id")) != top.value(QStringLiteral("id")))
                rest << v;
        if (!rest.isEmpty())
            sections << QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("title"), title},
                                    {QStringLiteral("items"), rest}, {QStringLiteral("limit"), sectionLimit(id)}};
    };
    addSection(QStringLiteral("calc"), QStringLiteral("Calculation"), calc);
    addSection(QStringLiteral("apps"), QStringLiteral("Applications"), apps);
    addSection(QStringLiteral("settings"), QStringLiteral("Settings"), settings);
    addSection(QStringLiteral("contacts"), QStringLiteral("Contacts"), contacts);

    auto web = row(QStringLiteral("web"), q, QStringLiteral("Search the web for “%1”").arg(q),
                   QString(), QStringLiteral("web-browser-symbolic"), 1);
    web.insert(QStringLiteral("url"), m_webUrlTemplate.arg(QString::fromLatin1(QUrl::toPercentEncoding(q))));
    sections << QVariantMap{{QStringLiteral("id"), QStringLiteral("web")}, {QStringLiteral("title"), QString()},
                            {QStringLiteral("items"), QVariantList{web}}, {QStringLiteral("limit"), 1}};

    result[QStringLiteral("sections")] = sections;
    return result;
}

QVariantList SearchEngine::suggestions(int limit)
{
    // Recency score first (ties alphabetical); apps without history are ordered like
    // a typical dock (phone, messages, browser, camera, ...), then alphabetically.
    static const QStringList dockOrder = {u"phone"_s, u"call"_s, u"message"_s, u"sms"_s, u"browser"_s,
                                          u"web"_s, u"camera"_s, u"music"_s, u"photo"_s, u"mail"_s};
    auto dockRank = [&](const QVariantMap &m) {
        const QString hay = (m.value(QStringLiteral("title")).toString() + u' ' + m.value(QStringLiteral("id")).toString())
                                .toLower();
        for (int i = 0; i < dockOrder.size(); ++i)
            if (hay.contains(dockOrder.at(i))) return i;
        return int(dockOrder.size());
    };
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    QVariantList apps = appRows(QString(), 0);
    QHash<QString, double> scores;
    for (const QVariant &v : apps) {
        const QString id = v.toMap().value(QStringLiteral("appId")).toString();
        scores.insert(id, suggestionScore(id, now));
    }
    std::stable_sort(apps.begin(), apps.end(), [&](const QVariant &a, const QVariant &b) {
        const auto am = a.toMap(), bm = b.toMap();
        const double as = scores.value(am.value(QStringLiteral("appId")).toString());
        const double bs = scores.value(bm.value(QStringLiteral("appId")).toString());
        if (std::abs(as - bs) > 1e-9) return as > bs;
        if (as <= 0) {
            const int ad = dockRank(am), bd = dockRank(bm);
            if (ad != bd) return ad < bd;
        }
        return am.value(QStringLiteral("title")).toString().compare(bm.value(QStringLiteral("title")).toString(),
                                                                     Qt::CaseInsensitive) < 0;
    });
    if (limit > 0 && apps.size() > limit)
        apps = apps.mid(0, limit);
    return apps;
}

// Never QDesktopServices: on eglfs it runs xdg-open with the compositor's own
// environment (eglfs QPA, scale factor, in-process OSK, no WAYLAND_DISPLAY), so the
// handler would start as a KMS client. Use the same sanitised environment as app launches.
bool SearchEngine::openExternal(const QUrl &url)
{
    if (!url.isValid() || url.isEmpty())
        return false;
    QProcess p;
    p.setProgram(qEnvironmentVariable("TESSERA_XDG_OPEN", QStringLiteral("xdg-open")));
    p.setArguments({url.toString(QUrl::FullyEncoded)});
    p.setEnvironment(AppModel::childEnvironment());
    p.setWorkingDirectory(QDir::homePath());
    p.setStandardInputFile(QProcess::nullDevice());
    return p.startDetached();
}

bool SearchEngine::activate(const QVariantMap &r)
{
    const QString kind = r.value(QStringLiteral("kind")).toString();
    const bool mock = Session::instance()->mock();
    if (kind == u"app") {
        const QString id = r.value(QStringLiteral("appId")).toString();
        if (id.isEmpty()) return false;
        setLastAction(QStringLiteral("app:") + id);
        const bool ok = AppModel::instance()->launch(id);
        if (ok) {
            m_launches[id] += 1;
            noteLaunchAt(id, QDateTime::currentMSecsSinceEpoch());
            save();
        }
        return ok;
    }
    if (kind == u"setting") {
        const QString uri = r.value(QStringLiteral("uri")).toString();
        setLastAction(QStringLiteral("setting:") + uri);
        return SettingsLinks::instance()->open(uri); // false when no handler is installed
    }
    if (kind == u"contact") {
        const QString number = r.value(QStringLiteral("number")).toString();
        setLastAction(QStringLiteral("contact:") + number);
        return mock || openExternal(QUrl(QStringLiteral("tel:") + QString(number).remove(u' ')));
    }
    if (kind == u"calc") {
        const QString text = r.value(QStringLiteral("result")).toString();
        setLastAction(QStringLiteral("calc:") + text);
        if (auto *cb = QGuiApplication::clipboard())
            cb->setText(text);
        return true;
    }
    if (kind == u"web") {
        const QString url = r.value(QStringLiteral("url")).toString();
        setLastAction(QStringLiteral("web:") + url);
        return mock || openExternal(QUrl(url));
    }
    return false;
}
