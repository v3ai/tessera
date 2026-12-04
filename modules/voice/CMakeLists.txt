# Tessera.Voice — Vera, the voice assistant (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(voice
    URI Tessera.Voice
    DEPENDS Tessera.Core Tessera.Services
    QT Multimedia
    LIBS Qt6::Multimedia
)
