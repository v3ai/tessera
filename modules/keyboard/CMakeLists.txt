# Tessera.Keyboard — owned by the `keyboard` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(keyboard
    URI Tessera.Keyboard
    DEPENDS Tessera.Core QtQuick.VirtualKeyboard
)

if(TESSERA_BUILD_TESTS)
    add_executable(tessera-keyboard-client tests/client/main.cpp)
    target_link_libraries(tessera-keyboard-client PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml)
endif()
