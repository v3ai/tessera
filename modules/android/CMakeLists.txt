# Tessera.Android — owned by the `android` module agent (see README.md).
# Android apps through Waydroid: AndroidService (QML singleton `Android`, D-Bus
# org.tessera.Android1), the launch splash and the setup/status card.
tessera_module(android
    URI Tessera.Android
    DEPENDS Tessera.Core Tessera.Services
    QT DBus
    LIBS Qt6::DBus
)
