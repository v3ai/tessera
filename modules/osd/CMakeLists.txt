# Tessera.Osd — owned by the `osd` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(osd
    URI Tessera.Osd
    DEPENDS Tessera.Core Tessera.Services
    QT WaylandCompositor
    LIBS Qt6::WaylandCompositor
)
