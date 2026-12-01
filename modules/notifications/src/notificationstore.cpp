// SPDX-License-Identifier: GPL-3.0-or-later
#include "notificationstore.h"

#include "livesettings.h"
#include "notificationsadaptor.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusArgument>
#include <QDBusReply>
#include <QCoreApplication>
#include <QStandardPaths>
#include <QUrl>
#include <QDir>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSaveFile>
#include <QUuid>

Q_LOGGING_CATEGORY(lcNotif, "tessera.notifications")

namespace {
// file:// URIs are allowed for app_icon and image-path; the rest of the shell wants plain paths.
QString localPath(const QString &s)
{
    if (s.startsWith(QLatin1String("file://")))
        return QUrl(s).toLocalFile();
    return s;
}

// The image-data hint: (iiibiiay) width, height, rowstride, has_alpha, bits, channels, data.
QImage decodeImageData(const QVariant &v)
{
    if (!v.canConvert<QDBusArgument>())
        return {};
    const QDBusArgument arg = qvariant_cast<QDBusArgument>(v);
    // QtDBus does not type-check streaming: a wrong struct makes libdbus abort() the process.
    if (arg.currentType() != QDBusArgument::StructureType
        || arg.currentSignature() != QLatin1String("(iiibiiay)"))
        return {};
    int w = 0, h = 0, stride = 0, bits = 0, channels = 0;
    bool alpha = false;
    QByteArray data;
    arg.beginStructure();
    arg >> w >> h >> stride >> alpha >> bits >> channels >> data;
    arg.endStructure();
    if (w <= 0 || h <= 0 || w > 4096 || h > 4096 || bits != 8 || (channels != 3 && channels != 4)
        || stride < w * channels || qint64(data.size()) < qint64(stride) * (h - 1) + qint64(w) * channels)
        return {};
    const QImage view(reinterpret_cast<const uchar *>(data.constData()), w, h, stride,
                      channels == 4 ? QImage::Format_RGBA8888 : QImage::Format_RGB888);
    QImage img = view.copy(); // detach from `data`
    if (qMax(w, h) > 192)
        img = img.scaled(192, 192, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return img;
}

constexpr int kMaxNotifications = 200;
constexpr int kMaxActions = 8;
constexpr int kMaxKeyLen = 64;
constexpr int kMaxLabelLen = 64;
constexpr int kMaxAppLen = 64;
constexpr int kMaxSummaryLen = 256;
constexpr int kMaxBodyLen = 4096;

QString clip(const QString &s, int max)
{
    return s.size() > max ? s.left(max) : s;
}

QVariantList clampActions(const QVariantList &in)
{
    QVariantList out;
    for (const QVariant &v : in) {
        if (out.size() >= kMaxActions)
            break;
        QVariantMap m = v.toMap();
        m[QStringLiteral("key")] = clip(m.value(QStringLiteral("key")).toString(), kMaxKeyLen);
        m[QStringLiteral("label")] = clip(m.value(QStringLiteral("label")).toString(), kMaxLabelLen);
        out.append(m);
    }
    return out;
}
constexpr int kTransientLifetimeMs = 8000;
const char kBusName[] = "org.freedesktop.Notifications";
const char kBusPath[] = "/org/freedesktop/Notifications";
} // namespace

NotificationStore::NotificationStore(QObject *parent)
    : QObject(parent)
    , m_model(new NotificationModel(this))
    , m_groups(new NotificationGroupModel(m_model, this))
{
    m_expiry.setSingleShot(true);
    connect(&m_expiry, &QTimer::timeout, this, [this] {
        const qint64 t = QDateTime::currentMSecsSinceEpoch();
        QList<uint> due;
        for (const Notification &n : m_model->items())
            if (n.expiresAt > 0 && n.expiresAt <= t)
                due.append(n.id);
        for (uint id : due)
            close(id, Expired);
        rescheduleExpiry();
    });
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(300);
    connect(&m_saveTimer, &QTimer::timeout, this, &NotificationStore::saveNow);

    connect(m_model, &NotificationModel::countChanged, this, &NotificationStore::countChanged);
    // The singleton is never destroyed: flush the debounced save on the way out.
    if (QCoreApplication::instance())
        connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, &NotificationStore::saveNow);

    auto *state = ShellState::instance();
    m_dnd = state->property("doNotDisturb").toBool();
    connect(state, &ShellState::doNotDisturbChanged, this, [this, state] {
        setDoNotDisturb(state->property("doNotDisturb").toBool());
    });
}

NotificationStore::~NotificationStore()
{
    saveNow();
}

NotificationStore *NotificationStore::instance()
{
    static NotificationStore *s = [] {
        auto *store = new NotificationStore(nullptr);
        Registry::instance()->registerObject(QStringLiteral("NotificationStore"), store);
        auto *session = Session::instance();
        if (session->mock()) {
            store->seedMock();
        } else {
            if (!session->ephemeral())
                store->setStoragePath(defaultStoragePath());
            store->registerOnBus(QDBusConnection::sessionBus());
        }
        return store;
    }();
    return s;
}

NotificationStore *NotificationStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

// ------------------------------------------------------------------ helpers

QDateTime NotificationStore::now() const
{
    const QString fake = Session::instance()->fakeTime();
    if (!fake.isEmpty()) {
        const QDateTime d = QDateTime::fromString(fake, Qt::ISODate);
        if (d.isValid())
            return d;
    }
    return QDateTime::currentDateTime();
}

uint NotificationStore::nextId()
{
    if (m_nextId == 0)
        m_nextId = 1;
    return m_nextId++;
}

QString NotificationStore::sanitize(const QString &text) const
{
    // We advertise no "body-markup", so bodies are plain text ("<3" and "&amp;" stay as typed).
    // Senders that use the markup subset anyway get exactly those tags removed; only then
    // are the entities of that subset decoded.
    static const QRegularExpression tags(QStringLiteral("</?(?:b|i|u|a|img)\\b[^>]*>"),
                                         QRegularExpression::CaseInsensitiveOption);
    QString t = text;
    if (t.contains(tags)) {
        t.remove(tags);
        t.replace(QStringLiteral("&lt;"), QStringLiteral("<"));
        t.replace(QStringLiteral("&gt;"), QStringLiteral(">"));
        t.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
        t.replace(QStringLiteral("&apos;"), QStringLiteral("'"));
        t.replace(QStringLiteral("&#39;"), QStringLiteral("'"));
        t.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
    }
    return t.trimmed();
}

QStringList NotificationStore::capabilities() const
{
    return {QStringLiteral("actions"), QStringLiteral("body"), QStringLiteral("icon-static"),
            QStringLiteral("persistence")};
}

int NotificationStore::totalBadge() const
{
    int total = 0;
    for (auto it = m_badges.cbegin(); it != m_badges.cend(); ++it)
        total += it.value().toInt();
    return total;
}

int NotificationStore::badgeCount(const QString &appId) const
{
    return m_badges.value(appId).toInt();
}

void NotificationStore::refreshBadges()
{
    QVariantMap badges;
    for (const Notification &n : m_model->items()) {
        if (n.transient || n.appId.isEmpty())
            continue;
        badges[n.appId] = badges.value(n.appId).toInt() + 1;
    }
    if (badges != m_badges) {
        m_badges = badges;
        Q_EMIT badgesChanged();
    }
}

void NotificationStore::setDoNotDisturb(bool on)
{
    if (m_dnd == on)
        return;
    m_dnd = on;
    Q_EMIT doNotDisturbChanged();
}

void NotificationStore::setMuted(const QString &appId, bool muted)
{
    if (appId.isEmpty() || m_muted.contains(appId) == muted)
        return;
    if (muted)
        m_muted.insert(appId);
    else
        m_muted.remove(appId);
    Q_EMIT mutedChanged();
    scheduleSave();
}

// --------------------------------------------------------------------- post

int NotificationStore::notify(const QString &appName, const QString &summary, const QString &body,
                              const QString &iconName, const QString &appId)
{
    return post({{QStringLiteral("appName"), appName},
                 {QStringLiteral("summary"), summary},
                 {QStringLiteral("body"), body},
                 {QStringLiteral("iconName"), iconName},
                 {QStringLiteral("appId"), appId}});
}

int NotificationStore::post(const QVariantMap &f)
{
    const uint replaces = f.value(QStringLiteral("replacesId")).toUInt();
    const int row = replaces ? m_model->indexOfId(replaces) : -1;

    Notification n;
    n.id = row >= 0 ? replaces : nextId();
    n.appName = clip(f.value(QStringLiteral("appName")).toString(), kMaxAppLen);
    n.appId = clip(f.value(QStringLiteral("appId")).toString(), kMaxAppLen * 2);
    n.summary = clip(f.value(QStringLiteral("summary")).toString(), kMaxSummaryLen * 2).trimmed(); // never markup
    n.summary = clip(n.summary, kMaxSummaryLen);
    n.body = sanitize(clip(f.value(QStringLiteral("body")).toString(), kMaxBodyLen * 2));
    n.body = clip(n.body, kMaxBodyLen);
    n.iconName = localPath(f.value(QStringLiteral("iconName")).toString());
    n.imagePath = localPath(f.value(QStringLiteral("imagePath")).toString());
    const QImage raw = f.value(QStringLiteral("rawImage")).value<QImage>();
    n.category = clip(f.value(QStringLiteral("category")).toString(), kMaxAppLen);
    n.urgency = qBound(0, f.value(QStringLiteral("urgency"), 1).toInt(), 2);
    n.actions = clampActions(f.value(QStringLiteral("actions")).toList());
    n.transient = f.value(QStringLiteral("transient")).toBool();
    n.resident = f.value(QStringLiteral("resident")).toBool();
    n.silent = f.value(QStringLiteral("silent")).toBool();
    n.expireTimeout = f.value(QStringLiteral("expireTimeout"), -1).toInt();
    if (n.appName.isEmpty())
        n.appName = n.appId.isEmpty() ? tr("Notification") : n.appId;
    n.group = n.appId.isEmpty() ? n.appName : n.appId;
    n.time = now();
    // Settings > Notifications > <app>: Allow (drop), Banners (list only), Sounds (marked silent).
    // Live: read from the shared store at post time. Critical notifications always get through.
    const QVariantMap prefs = n.appId.isEmpty() ? QVariantMap() : LiveSettings::instance()->notificationPrefs(n.appId);
    const bool appAllows = prefs.value(QStringLiteral("allow"), true).toBool();
    const bool appBanners = prefs.value(QStringLiteral("banners"), true).toBool();
    if (n.urgency < 2 && !prefs.value(QStringLiteral("sounds"), true).toBool())
        n.silent = true;
    if (!appAllows && n.urgency < 2)
        return int(n.id); // dropped: a replaced card stays as it was, so keep its stored picture too
    dropImage(n.id);      // a replaced notification may carry a new picture
    if (!raw.isNull())
        n.imagePath = storeImage(n.id, raw);

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (n.urgency == 2) {
        n.expiresAt = 0; // critical notifications stay until the user deals with them
    } else if (n.expireTimeout > 0) {
        n.expiresAt = nowMs + n.expireTimeout;
    } else if (n.transient) {
        n.expiresAt = nowMs + kTransientLifetimeMs;
    }

    bool changed = true;
    if (row >= 0) {
        const Notification &old = m_model->items().at(row);
        changed = old.summary != n.summary || old.body != n.body;
        m_model->replace(row, n);
    } else {
        m_model->prepend(n);
        while (m_model->count() > kMaxNotifications)
            close(m_model->items().last().id, Undefined);
    }
    refreshBadges();
    rescheduleExpiry();
    scheduleSave();

    const int id = int(n.id);
    if (row >= 0)
        Q_EMIT updated(id);
    else
        Q_EMIT posted(id);

    const bool quiet = f.value(QStringLiteral("quiet")).toBool();
    const bool allowed = n.urgency == 2 || (n.urgency > 0 && !m_dnd && !m_muted.contains(n.group) && appBanners);
    if (!quiet && changed && allowed)
        Q_EMIT banner(id);
    return id;
}

uint NotificationStore::dbusNotify(const QString &appName, uint replacesId, const QString &appIcon,
                                   const QString &summary, const QString &body, const QStringList &actions,
                                   const QVariantMap &hints, int expireTimeout)
{
    QVariantMap f;
    f[QStringLiteral("appName")] = appName;
    f[QStringLiteral("replacesId")] = replacesId;
    f[QStringLiteral("summary")] = summary;
    f[QStringLiteral("body")] = body;
    f[QStringLiteral("expireTimeout")] = expireTimeout;

    QString appId = hints.value(QStringLiteral("desktop-entry")).toString();
    if (appId.endsWith(QLatin1String(".desktop")))
        appId.chop(8);
    f[QStringLiteral("appId")] = appId;

    f[QStringLiteral("iconName")] = appIcon;
    // image-data (raw pixels) > image-path > deprecated icon_data; the picture is never the app icon.
    f[QStringLiteral("imagePath")] = localPath(hints.value(QStringLiteral("image-path"),
                                                           hints.value(QStringLiteral("image_path"))).toString());
    for (const char *key : {"image-data", "image_data", "icon_data"}) {
        if (!hints.contains(QLatin1String(key)))
            continue;
        const QImage raw = decodeImageData(hints.value(QLatin1String(key)));
        if (!raw.isNull()) {
            f[QStringLiteral("rawImage")] = raw;
            break;
        }
    }
    f[QStringLiteral("category")] = hints.value(QStringLiteral("category")).toString();
    f[QStringLiteral("urgency")] = hints.value(QStringLiteral("urgency"), 1).toInt();
    f[QStringLiteral("transient")] = hints.value(QStringLiteral("transient")).toBool();
    f[QStringLiteral("resident")] = hints.value(QStringLiteral("resident")).toBool();
    f[QStringLiteral("silent")] = hints.value(QStringLiteral("suppress-sound")).toBool();

    QVariantList acts;
    for (qsizetype i = 0; i + 1 < actions.size() && acts.size() < kMaxActions; i += 2)
        acts.append(QVariantMap{{QStringLiteral("key"), actions.at(i)}, {QStringLiteral("label"), actions.at(i + 1)}});
    f[QStringLiteral("actions")] = acts;
    return uint(post(f));
}

// ------------------------------------------------------------------ images

QString NotificationStore::storeImage(uint id, const QImage &img)
{
    QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (dir.isEmpty())
        dir = QDir::tempPath();
    dir += QStringLiteral("/tessera");
    QDir().mkpath(dir);
    // A fresh name per picture: the QML image cache keys on the URL.
    const QString path = QStringLiteral("%1/notif-%2-%3.png").arg(dir).arg(id).arg(++m_imageSerial);
    if (!img.save(path, "PNG")) {
        qCWarning(lcNotif) << "cannot write" << path;
        return {};
    }
    m_imageFiles.insert(id, path);
    return path;
}

void NotificationStore::dropImage(uint id)
{
    const QString path = m_imageFiles.take(id);
    if (!path.isEmpty())
        QFile::remove(path);
}

// ----------------------------------------------------------- close / actions

void NotificationStore::close(uint id, int reason)
{
    const int row = m_model->indexOfId(id);
    if (row < 0)
        return;
    m_model->removeAt(row);
    dropImage(id);
    refreshBadges();
    rescheduleExpiry();
    scheduleSave();
    Q_EMIT closed(id, uint(qBound(1, reason, 4)));
}

void NotificationStore::clear()
{
    QList<uint> ids;
    for (const Notification &n : m_model->items())
        ids.append(n.id);
    m_model->clearAll();
    for (uint id : std::as_const(ids))
        dropImage(id);
    refreshBadges();
    rescheduleExpiry();
    scheduleSave();
    for (uint id : std::as_const(ids))
        Q_EMIT closed(id, Dismissed);
}

void NotificationStore::clearGroup(const QString &key)
{
    QList<uint> ids;
    for (const Notification &n : m_model->items())
        if (n.group == key)
            ids.append(n.id);
    for (uint id : ids)
        close(id, Dismissed);
}

void NotificationStore::invokeAction(int id, const QString &key)
{
    const int row = m_model->indexOfId(uint(id));
    if (row < 0)
        return;
    const bool resident = m_model->items().at(row).resident;
    Q_EMIT activationToken(uint(id), QUuid::createUuid().toString(QUuid::WithoutBraces));
    Q_EMIT actionInvoked(uint(id), key);
    if (!resident)
        close(uint(id), Dismissed);
}

void NotificationStore::activate(int id)
{
    const int row = m_model->indexOfId(uint(id));
    if (row < 0)
        return;
    bool hasDefault = false;
    for (const QVariant &a : m_model->items().at(row).actions)
        if (a.toMap().value(QStringLiteral("key")).toString() == QLatin1String("default"))
            hasDefault = true;
    if (hasDefault)
        invokeAction(id, QStringLiteral("default"));
    else
        close(uint(id), Dismissed);
}

void NotificationStore::requestUnlock(int id, const QString &key)
{
    if (m_model->indexOfId(uint(id)) < 0)
        return;
    m_pendingId = uint(id);
    m_pendingKey = key;
    Q_EMIT pendingChanged();
    Q_EMIT unlockRequested(id);
}

void NotificationStore::runPending()
{
    const uint id = m_pendingId;
    const QString key = m_pendingKey;
    dropPending();
    if (id == 0)
        return;
    if (key.isEmpty())
        activate(int(id));
    else
        invokeAction(int(id), key);
}

void NotificationStore::dropPending()
{
    if (m_pendingId == 0 && m_pendingKey.isEmpty())
        return;
    m_pendingId = 0;
    m_pendingKey.clear();
    Q_EMIT pendingChanged();
}

QVariantMap NotificationStore::get(int id) const
{
    const int row = m_model->indexOfId(uint(id));
    return row < 0 ? QVariantMap() : m_model->get(row);
}

void NotificationStore::rescheduleExpiry()
{
    qint64 next = 0;
    for (const Notification &n : m_model->items())
        if (n.expiresAt > 0 && (next == 0 || n.expiresAt < next))
            next = n.expiresAt;
    if (next == 0) {
        m_expiry.stop();
        return;
    }
    const qint64 wait = qBound<qint64>(1, next - QDateTime::currentMSecsSinceEpoch(), qint64(24) * 3600 * 1000);
    m_expiry.start(int(wait));
}

// -------------------------------------------------------------------- D-Bus

bool NotificationStore::registerOnBus(const QDBusConnection &bus)
{
    if (m_onBus)
        return true;
    if (!bus.isConnected()) {
        qCWarning(lcNotif) << "no D-Bus session bus; notifications stay in-process";
        return false;
    }
    if (m_adaptor)
        return false; // already waiting in the queue
    QDBusConnection conn = bus;
    auto *adaptor = new NotificationsAdaptor(this);
    if (!conn.registerObject(QString::fromLatin1(kBusPath), this)) {
        qCWarning(lcNotif) << "cannot register" << kBusPath << conn.lastError().message();
        delete adaptor;
        return false;
    }
    m_adaptor = adaptor;
    m_bus = conn;
    // Know when the name becomes ours (or stops being ours) so `backend` follows.
    conn.connect(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                 QStringLiteral("org.freedesktop.DBus"), QStringLiteral("NameOwnerChanged"), this,
                 SLOT(onOwnerChanged(QString, QString, QString)));
    // Take the name over from an activatable daemon that got there first (REPLACE_EXISTING),
    // and queue behind one that refuses to leave (no DO_NOT_QUEUE; Qt's own call cannot do both).
    QDBusMessage req = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"),
                                                      QStringLiteral("/org/freedesktop/DBus"),
                                                      QStringLiteral("org.freedesktop.DBus"),
                                                      QStringLiteral("RequestName"));
    req << QString::fromLatin1(kBusName) << 2u; // DBUS_NAME_FLAG_REPLACE_EXISTING
    const QDBusMessage reply = conn.call(req);
    const uint code = reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()
        ? reply.arguments().first().toUInt() : 0;
    if (code == 1 || code == 4) { // primary owner / already owner
        applyOwnership(true);
    } else if (code == 2) { // in queue
        qCWarning(lcNotif) << kBusName << "is owned by another daemon; waiting for it (notifications stay in-process meanwhile)";
    } else {
        qCWarning(lcNotif) << "cannot ask for" << kBusName << reply.errorMessage();
    }
    return m_onBus;
}

void NotificationStore::onOwnerChanged(const QString &name, const QString &, const QString &newOwner)
{
    if (name == QLatin1String(kBusName))
        applyOwnership(!newOwner.isEmpty() && newOwner == m_bus.baseService());
}

void NotificationStore::applyOwnership(bool owned)
{
    if (m_onBus == owned)
        return;
    m_onBus = owned;
    Q_EMIT backendChanged();
}

// -------------------------------------------------------------- persistence

QString NotificationStore::defaultStoragePath()
{
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/state");
    return base + QStringLiteral("/tessera/notifications.json");
}

void NotificationStore::setStoragePath(const QString &path)
{
    m_path = path;
    if (!m_path.isEmpty())
        load();
}

void NotificationStore::scheduleSave()
{
    if (!m_path.isEmpty())
        m_saveTimer.start();
}

void NotificationStore::saveNow()
{
    m_saveTimer.stop();
    if (m_path.isEmpty())
        return;
    QJsonArray items;
    const auto &list = m_model->items();
    for (const Notification &n : list)
        if (!n.transient)
            items.append(QJsonObject::fromVariantMap(n.toMap()));
    QJsonArray muted;
    for (const QString &m : std::as_const(m_muted))
        muted.append(m);
    const QJsonObject root{{QStringLiteral("version"), 1},
                           {QStringLiteral("nextId"), qint64(m_nextId)},
                           {QStringLiteral("muted"), muted},
                           {QStringLiteral("items"), items}};
    const QString dirPath = QFileInfo(m_path).absolutePath();
    if (!QFileInfo::exists(dirPath)) {
        QDir().mkpath(dirPath);
        QFile::setPermissions(dirPath, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    }
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly)) {
        qCWarning(lcNotif) << "cannot write" << m_path << f.errorString();
        return;
    }
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    f.commit();
}

void NotificationStore::load()
{
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly))
        return;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        qCWarning(lcNotif) << "ignoring unreadable" << m_path << err.errorString();
        return;
    }
    const QJsonObject root = doc.object();
    m_muted.clear();
    for (const QJsonValue &v : root.value(QStringLiteral("muted")).toArray())
        m_muted.insert(v.toString());
    Q_EMIT mutedChanged();

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    uint maxId = 0;
    const QJsonArray items = root.value(QStringLiteral("items")).toArray();
    // Stored newest first; prepend from the oldest so the order is kept.
    for (qsizetype i = items.size() - 1; i >= 0; --i) {
        QVariantMap m = items.at(i).toObject().toVariantMap();
        m[QStringLiteral("time")] = QDateTime::fromString(m.value(QStringLiteral("time")).toString(), Qt::ISODateWithMs);
        Notification n = Notification::fromMap(m);
        n.appName = clip(n.appName, kMaxAppLen);
        n.summary = clip(n.summary, kMaxSummaryLen);
        n.body = clip(n.body, kMaxBodyLen);
        n.category = clip(n.category, kMaxAppLen);
        n.actions = clampActions(n.actions);
        if (n.id == 0 || m_model->indexOfId(n.id) >= 0)
            continue;
        if (n.expiresAt > 0 && n.expiresAt <= nowMs)
            continue;
        maxId = qMax(maxId, n.id);
        m_model->prepend(n);
    }
    m_nextId = qMax<uint>(uint(root.value(QStringLiteral("nextId")).toInteger(1)), maxId + 1);
    refreshBadges();
    rescheduleExpiry();
}

void NotificationStore::seedMock()
{
    post({{QStringLiteral("appName"), QStringLiteral("Messages")},
          {QStringLiteral("summary"), QStringLiteral("Alex")},
          {QStringLiteral("body"), QStringLiteral("Running 5 min late, save me a seat!")},
          {QStringLiteral("iconName"), QStringLiteral("mail-send-symbolic")},
          {QStringLiteral("appId"), QStringLiteral("org.tessera.mock.messages")},
          {QStringLiteral("quiet"), true}});
    post({{QStringLiteral("appName"), QStringLiteral("Calendar")},
          {QStringLiteral("summary"), QStringLiteral("Team sync")},
          {QStringLiteral("body"), QStringLiteral("In 15 minutes - Room 2")},
          {QStringLiteral("iconName"), QStringLiteral("x-office-calendar-symbolic")},
          {QStringLiteral("appId"), QStringLiteral("org.tessera.mock.calendar")},
          {QStringLiteral("quiet"), true}});
}
