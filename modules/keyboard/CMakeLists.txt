# Tessera.Keyboard — owned by the `keyboard` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(keyboard
    URI Tessera.Keyboard
    DEPENDS Tessera.Core QtQuick.VirtualKeyboard
)
