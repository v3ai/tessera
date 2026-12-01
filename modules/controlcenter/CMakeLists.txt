# Tessera.ControlCenter — owned by the `controlcenter` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(controlcenter
    URI Tessera.ControlCenter
    DEPENDS Tessera.Core Tessera.Services
    QT Svg
    LIBS Qt6::Svg
)
