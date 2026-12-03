// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QSize>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Process-wide facts about the running session: mock mode, the Wayland socket
// we serve, the device profile (logical size, scale, cutout, corner radius).
// Written only by core (main.cpp / tessera-shot / test runner). Read-only for modules.
class Session : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(bool ephemeral READ ephemeral CONSTANT)
    Q_PROPERTY(bool compositor READ compositor NOTIFY compositorChanged)
    Q_PROPERTY(QString socketName READ socketName NOTIFY socketNameChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY deviceChanged)
    Q_PROPERTY(QVariantMap device READ device NOTIFY deviceChanged)
    Q_PROPERTY(QStringList disabledSlots READ disabledSlots WRITE setDisabledSlots NOTIFY disabledSlotsChanged)
    Q_PROPERTY(bool showTouches READ showTouches WRITE setShowTouches NOTIFY showTouchesChanged)
    // ISO date-time the Clock singleton freezes at (TESSERA_FAKE_TIME), "" = real time.
    Q_PROPERTY(QString fakeTime READ fakeTime WRITE setFakeTime NOTIFY fakeTimeChanged)
    // TESSERA_TEST_TIMEOUT_SCALE (default 1): multiplies the timeouts of the tests on slow runners.
    Q_PROPERTY(int timeoutScale READ timeoutScale CONSTANT)
    // Test speed-up, separate from the Reduce Motion preference: springs (SpringValue, SpringBehavior)
    // jump to their target and Motion durations become 0. TESSERA_INSTANT_ANIMATIONS=1, or set it from
    // a test (restore it afterwards).
    Q_PROPERTY(bool instantAnimations READ instantAnimations WRITE setInstantAnimations NOTIFY instantAnimationsChanged)
    // Display name of the product ("Vera"): the one place user-visible texts take it from.
    Q_PROPERTY(QString productName READ productName CONSTANT)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString configDir READ configDir CONSTANT)
    Q_PROPERTY(QString dataDir READ dataDir CONSTANT)
    // BCP-47 tag of the UI locale ("de-DE"). Writable (setup, settings): applies QLocale::setDefault so
    // Qt.locale(), date/number formats and Clock.use24h follow, and persists it in SettingsStore ("locale").
    Q_PROPERTY(QString locale READ locale WRITE setLocale NOTIFY localeChanged)

public:
    static Session *instance();
    static Session *create(QQmlEngine *, QJSEngine *);

    bool mock() const { return m_mock; }
    bool ephemeral() const { return m_ephemeral; }
    bool compositor() const { return m_compositor; }
    QString socketName() const { return m_socketName; }
    QString deviceName() const { return m_deviceName; }
    QVariantMap device() const { return m_device; }
    QStringList disabledSlots() const { return m_disabledSlots; }
    bool showTouches() const { return m_showTouches; }
    void setShowTouches(bool on);
    QString fakeTime() const { return m_fakeTime; }
    int timeoutScale() const { return m_timeoutScale; }
    bool instantAnimations() const { return m_instantAnimations; }

    // Keyboard spec K1: when QT_IM_MODULE asks for the virtual keyboard but no input-context plugin
    // of that name is in any of `pluginDirs` (platforminputcontexts/), the reason as text; else "".
    static QString inputMethodProblem(const QString &imModule, const QStringList &pluginDirs);
    // The same for this process (QT_IM_MODULE, QCoreApplication::libraryPaths()).
    Q_INVOKABLE QString inputMethodProblem() const;
    // Logs inputMethodProblem() once, on a platform that can show a keyboard (not offscreen/minimal):
    // a warning in a real session, an info line in mock mode. Runs automatically on the first event
    // loop turn after Session is created with an application object.
    void warnAboutInputMethod();
    void setInstantAnimations(bool on);
    void setFakeTime(const QString &t);
    static QString productName() { return QStringLiteral("Vera"); }
    QString version() const;
    QString configDir() const;
    QString dataDir() const;

    QString locale() const { return m_locale; }
    void setLocale(const QString &tag);
    // Apply the saved locale (SettingsStore "locale", else setup.language + setup.region). Called by main().
    void restoreLocale();

    void setCompositor(bool on);
    void setSocketName(const QString &name);
    void setDisabledSlots(const QStringList &slotNames);
    // Loads assets/devices/<name>.json. "auto" (also "generic-phone") and any unknown name derive the
    // profile from the panel instead (loadAutoDevice); there is no silent fallback to FP4 geometry.
    bool loadDevice(const QString &name);
    // Derives the profile from the primary QScreen when there is one, else from the DRM panel in
    // /sys/class/drm (usable before QGuiApplication exists), else assumes a 1080x2340 phone.
    void loadAutoDevice();
    bool autoDevice() const { return m_auto; }
    // Pure derivation, see docs/DEVICE.md "Auto profile": physical pixel size (any orientation;
    // forced to portrait) and physical DPI (<= 0 = unknown) -> device profile map.
    static QVariantMap deriveAutoProfile(int pxWidth, int pxHeight, double dpi);
    // Physical size in mm of the first detailed timing of an EDID block (0x0 when absent/invalid).
    static QSize edidSizeMm(const QByteArray &edid);
    // The internal/connected DRM panel: pixel size and DPI (dpi 0 when the EDID has no size).
    struct Panel { int width = 0; int height = 0; double dpi = 0; };
    static Panel probeDrmPanel(const QString &drmDir = QStringLiteral("/sys/class/drm"));

    Q_INVOKABLE bool slotEnabled(const QString &name) const { return !m_disabledSlots.contains(name); }
    // A free socket name in $XDG_RUNTIME_DIR of the form "<prefix>-N" (stale
    // sockets of dead compositors count as free, like libwayland's own check).
    static QString findFreeSocketName(const QString &prefix = QStringLiteral("tessera"));

Q_SIGNALS:
    void compositorChanged();
    void socketNameChanged();
    void deviceChanged();
    void disabledSlotsChanged();
    void showTouchesChanged();
    void fakeTimeChanged();
    void instantAnimationsChanged();
    void localeChanged();

private:
    explicit Session(QObject *parent = nullptr);
    bool m_mock = false;
    bool m_ephemeral = false;
    bool m_compositor = false;
    QString m_socketName;
    QString m_deviceName;
    bool m_auto = false;
    QVariantMap m_device;
    QStringList m_disabledSlots;
    bool m_showTouches = false;
    QString m_fakeTime;
    int m_timeoutScale = 1;
    bool m_instantAnimations = false;
    bool m_imWarned = false;
    QString m_locale;
};
