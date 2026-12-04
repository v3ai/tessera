# Tessera.Voice — Vera, the voice assistant (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(voice
    URI Tessera.Voice
    SINGLETONS VeraTokens.qml
    DEPENDS Tessera.Core Tessera.Services
    QT DBus Multimedia
    LIBS Qt6::DBus Qt6::Multimedia
)
