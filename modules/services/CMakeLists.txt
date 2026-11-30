# Tessera.Services — owned by the `services` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(services
    URI Tessera.Services
    DEPENDS Tessera.Core
    SINGLETONS CallStyle.qml
    QT DBus
    LIBS Qt6::DBus
)
