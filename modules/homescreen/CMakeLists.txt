# Tessera.HomeScreen — owned by the `homescreen` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(homescreen
    URI Tessera.HomeScreen
    DEPENDS Tessera.Core Tessera.AppLibrary Tessera.Widgets
    SINGLETONS JiggleClock.qml HomeInk.qml
)
