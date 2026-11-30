# Tessera.LockScreen — owned by the `lockscreen` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(lockscreen
    URI Tessera.LockScreen
    DEPENDS Tessera.Core Tessera.Wallpaper Tessera.Notifications
)
