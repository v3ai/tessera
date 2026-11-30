# Tessera.Setup — owned by the `setup` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(setup
    URI Tessera.Setup
    DEPENDS Tessera.Core Tessera.Services
    QT Network
    LIBS Qt6::Network
)
