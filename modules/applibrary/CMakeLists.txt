# Tessera.AppLibrary — owned by the `applibrary` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
# Shaders live in shaders/ and are compiled to .qsb at build time.
tessera_module(applibrary
    URI Tessera.AppLibrary
    DEPENDS Tessera.Core
    SINGLETONS AppCategories.qml
    QT ShaderTools
)

qt_add_shaders(tessera_applibrary "applibrary_shaders"
    PREFIX "/qt/qml/Tessera/AppLibrary"
    FILES
        shaders/backdroppatch.frag
)
