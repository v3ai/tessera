# Tessera.Power — owned by the `power` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(power
    URI Tessera.Power
    DEPENDS Tessera.Core Tessera.Services
    QT DBus
    LIBS Qt6::DBus
)
