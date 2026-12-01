# Tessera.Notifications - owned by the `notifications` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
# Shaders live in shaders/ and are compiled to .qsb at build time.
tessera_module(notifications
    URI Tessera.Notifications
    SINGLETONS NotificationActions.qml
    DEPENDS Tessera.Core
    QT DBus ShaderTools
    LIBS Qt6::DBus
)

qt_add_shaders(tessera_notifications "notifications_shaders"
    PREFIX "/qt/qml/Tessera/Notifications"
    FILES
        shaders/backdroppatch.frag
)
