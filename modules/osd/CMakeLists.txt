# Tessera.Osd — owned by the `osd` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
# Shaders live in shaders/ and are compiled to .qsb at build time.
tessera_module(osd
    URI Tessera.Osd
    DEPENDS Tessera.Core Tessera.Services
    QT ShaderTools
)

qt_add_shaders(tessera_osd "osd_shaders"
    PREFIX "/qt/qml/Tessera/Osd"
    FILES
        shaders/backdroppatch.frag
)
