# Tessera.AppSwitcher — owned by the `appswitcher` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(appswitcher
    URI Tessera.AppSwitcher
    DEPENDS Tessera.Core
)
