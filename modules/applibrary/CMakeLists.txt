# Tessera.AppLibrary — owned by the `applibrary` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(applibrary
    URI Tessera.AppLibrary
    DEPENDS Tessera.Core
    SINGLETONS AppCategories.qml
)
