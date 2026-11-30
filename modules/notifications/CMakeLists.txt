# Tessera.Notifications — owned by the `notifications` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(notifications
    URI Tessera.Notifications
    SINGLETONS NotificationStore.qml
    DEPENDS Tessera.Core
)
