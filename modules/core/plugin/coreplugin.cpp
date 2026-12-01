// SPDX-License-Identifier: GPL-3.0-or-later
// Custom plugin for Tessera.Core so every engine that imports it gets the
// "image://tessera" provider (tests, tessera-shot and the compositor alike).
#include <QQmlEngine>
#include <QQmlEngineExtensionPlugin>

#include "imageprovider.h"
#include "livesettings.h"

extern void qml_register_types_Tessera_Core();
Q_GHS_KEEP_REFERENCE(qml_register_types_Tessera_Core)

class TesseraCorePlugin : public QQmlEngineExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)

public:
    explicit TesseraCorePlugin(QObject *parent = nullptr)
        : QQmlEngineExtensionPlugin(parent)
    {
        volatile auto registration = &qml_register_types_Tessera_Core;
        Q_UNUSED(registration)
    }

    void initializeEngine(QQmlEngine *engine, const char *uri) override
    {
        Q_UNUSED(uri)
        // Start following settings.json for every engine that imports Tessera.Core (shell, tests, shots).
        LiveSettings::instance();
        if (!engine->imageProvider(QStringLiteral("tessera")))
            engine->addImageProvider(QStringLiteral("tessera"), new TesseraImageProvider);
    }
};

#include "coreplugin.moc"
