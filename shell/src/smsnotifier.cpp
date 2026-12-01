// SPDX-License-Identifier: GPL-3.0-or-later
#include "smsnotifier.h"

#include "appmodel.h"
#include "appwindowmodel.h"
#include "notificationstore.h"
#include "session.h"
#include "telephony.h"

#include <QDir>
#include <QFile>
#include <QRegularExpression>

namespace {
// Address books are small; a hostile file must not stall the shell.
constexpr qint64 kMaxVcfBytes = 4 * 1024 * 1024;
constexpr int kMaxVcfFiles = 64;

bool isAlphaSender(const QString &s)
{
    for (const QChar c : s)
        if (c.isLetter())
            return true;
    return false;
}

QString digitsOf(const QString &s)
{
    QString d;
    for (const QChar c : s)
        if (c.isDigit())
            d += c;
    return d;
}

// vCard value unescaping (\, \; \n \\).
QString unescape(QString v)
{
    v.replace(QStringLiteral("\\n"), QStringLiteral(" "));
    v.replace(QStringLiteral("\\N"), QStringLiteral(" "));
    v.replace(QStringLiteral("\\,"), QStringLiteral(","));
    v.replace(QStringLiteral("\\;"), QStringLiteral(";"));
    v.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
    return v.trimmed();
}
} // namespace

SmsNotifier::SmsNotifier(QObject *parent)
    : QObject(parent)
{
    if (!Session::instance()->mock()) {
        m_contactDirs = {Session::instance()->dataDir() + QStringLiteral("/contacts"),
                         QDir::homePath() + QStringLiteral("/.local/share/contacts")};
    }
    connect(Telephony::instance(), &Telephony::messageReceived, this,
            [this](const QString &number, const QString &text) {
                if (m_enabled)
                    handleMessage(number, text);
            });
    NotificationStore *store = NotificationStore::instance();
    connect(store, &NotificationStore::actionInvoked, this, &SmsNotifier::onActionInvoked);
    connect(store, &NotificationStore::closed, this, [this](uint id, uint) { onClosed(id); });
}

void SmsNotifier::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    Q_EMIT enabledChanged();
}

void SmsNotifier::setAppId(const QString &id)
{
    if (m_appId == id)
        return;
    m_appId = id;
    Q_EMIT appIdChanged();
}

void SmsNotifier::setAppName(const QString &name)
{
    if (m_appName == name)
        return;
    m_appName = name;
    Q_EMIT appIdChanged();
}

void SmsNotifier::setContactDirs(const QStringList &dirs)
{
    if (m_contactDirs == dirs)
        return;
    m_contactDirs = dirs;
    Q_EMIT contactDirsChanged();
}

bool SmsNotifier::appRunning() const
{
    return AppWindowModel::instance()->findByAppId(m_appId) >= 0;
}

QString SmsNotifier::normalize(const QString &number)
{
    const QString t = number.trimmed();
    if (isAlphaSender(t))
        return t;
    QString out;
    for (const QChar c : t) {
        if (c.isDigit() || (c == QLatin1Char('+') && out.isEmpty()))
            out += c;
    }
    return out;
}

bool SmsNotifier::sameNumber(const QString &a, const QString &b)
{
    const QString na = normalize(a), nb = normalize(b);
    if (na == nb)
        return !na.isEmpty();
    if (isAlphaSender(na) || isAlphaSender(nb))
        return false;
    const QString da = digitsOf(na), db = digitsOf(nb);
    if (da.size() < 7 || db.size() < 7)
        return false;
    const int n = int(std::min<qsizetype>({9, da.size(), db.size()}));
    return da.right(n) == db.right(n);
}

QString SmsNotifier::nameInVcf(const QByteArray &vcf, const QString &number)
{
    // Unfold continuation lines, then walk the cards.
    QString text = QString::fromUtf8(vcf);
    text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    text.replace(QRegularExpression(QStringLiteral("\n[ \t]")), QString());
    QString fn, n;
    bool match = false;
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        const int colon = line.indexOf(QLatin1Char(':'));
        if (colon <= 0)
            continue;
        const QString key = line.left(colon).section(QLatin1Char(';'), 0, 0).toUpper();
        const QString value = line.mid(colon + 1);
        if (key == QLatin1String("BEGIN")) {
            fn.clear();
            n.clear();
            match = false;
        } else if (key == QLatin1String("FN")) {
            fn = unescape(value);
        } else if (key == QLatin1String("N")) {
            // Family;Given;... -> "Given Family"
            const QStringList parts = value.split(QLatin1Char(';'));
            n = (unescape(parts.value(1)) + QLatin1Char(' ') + unescape(parts.value(0))).trimmed();
        } else if (key == QLatin1String("TEL")) {
            QString v = value;
            if (v.startsWith(QLatin1String("tel:"), Qt::CaseInsensitive))
                v = v.mid(4);
            if (sameNumber(v, number))
                match = true;
        } else if (key == QLatin1String("END")) {
            if (match) {
                const QString name = fn.isEmpty() ? n : fn;
                if (!name.isEmpty())
                    return name;
            }
            match = false;
        }
    }
    return {};
}

QString SmsNotifier::displayName(const QString &number) const
{
    int files = 0;
    for (const QString &dirPath : m_contactDirs) {
        const QDir dir(dirPath);
        if (dirPath.isEmpty() || !dir.exists())
            continue;
        const QStringList names = dir.entryList({QStringLiteral("*.vcf")}, QDir::Files | QDir::Readable, QDir::Name);
        for (const QString &name : names) {
            if (++files > kMaxVcfFiles)
                break;
            QFile f(dir.filePath(name));
            if (f.size() > kMaxVcfBytes || !f.open(QIODevice::ReadOnly))
                continue;
            const QString hit = nameInVcf(f.readAll(), number);
            if (!hit.isEmpty())
                return hit;
        }
    }
    return number.trimmed();
}

int SmsNotifier::handleMessage(const QString &number, const QString &text)
{
    if (appRunning())
        return 0; // Messages is up: it stores the text and notifies itself (or shows it)
    const QString key = normalize(number);
    if (key.isEmpty())
        return 0;
    NotificationStore *store = NotificationStore::instance();
    const QVariantMap fields{
        {QStringLiteral("appName"), m_appName},
        {QStringLiteral("appId"), m_appId},
        {QStringLiteral("summary"), displayName(number)},
        {QStringLiteral("body"), text.isEmpty() ? tr("Image") : text},
        {QStringLiteral("category"), QStringLiteral("im.received")},
        {QStringLiteral("actions"), QVariantList{QVariantMap{{QStringLiteral("key"), QStringLiteral("default")},
                                                             {QStringLiteral("label"), tr("Open")}}}},
        {QStringLiteral("replacesId"), m_idByKey.value(key, 0)},
    };
    const int id = store->post(fields);
    if (id <= 0 || store->get(id).isEmpty())
        return 0; // dropped by the per-app notification settings
    m_idByKey.insert(key, id);
    m_keyById.insert(id, key);
    ++m_postedCount;
    Q_EMIT posted(id, key);
    return id;
}

QString SmsNotifier::conversationFor(int notificationId) const
{
    return m_keyById.value(notificationId);
}

QVariantMap SmsNotifier::hintsFor(int notificationId) const
{
    const QString key = m_keyById.value(notificationId);
    if (key.isEmpty())
        return {};
    return {{QStringLiteral("desktop-entry"), m_appId},
            {QStringLiteral("category"), QStringLiteral("im.received")},
            {QStringLiteral("x-tessera-conversation"), key}};
}

bool SmsNotifier::openConversation(int notificationId)
{
    const QString key = m_keyById.value(notificationId);
    if (key.isEmpty())
        return false;
    Q_EMIT openRequested(m_appId, key);
    AppModel *apps = AppModel::instance();
    if (apps->indexOf(m_appId) < 0)
        return false;
    return apps->launchWithUrl(m_appId, QStringLiteral("--conversation=") + key);
}

void SmsNotifier::onActionInvoked(uint id, const QString &key)
{
    if (key == QLatin1String("default") && m_keyById.contains(int(id)))
        openConversation(int(id));
}

void SmsNotifier::onClosed(uint id)
{
    const QString key = m_keyById.take(int(id));
    if (!key.isEmpty() && m_idByKey.value(key) == int(id))
        m_idByKey.remove(key);
}
