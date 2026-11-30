# Tessera.StatusBar — owned by the `statusbar` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(statusbar
    URI Tessera.StatusBar
    DEPENDS Tessera.Core Tessera.Services
)
