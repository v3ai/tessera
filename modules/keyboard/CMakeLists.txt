# Tessera.Keyboard — owned by the `keyboard` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(keyboard
    URI Tessera.Keyboard
    DEPENDS Tessera.Core QtQuick.VirtualKeyboard QtQuick.Shapes QtQuick.Effects QtMultimedia
    SINGLETONS KbStyle.qml KbMotion.qml KbSettings.qml
)

if(TESSERA_BUILD_TESTS)
    add_executable(tessera-keyboard-client tests/client/main.cpp)
    target_link_libraries(tessera-keyboard-client PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml)

    # End to end: tessera serves the keyboard to a real Wayland client and types into it
    # (TESSERA_KEYBOARD_SELFTYPE). Skipped (77) when the platform input context plugin
    # is not installed (docs/core-requests/keyboard.md).
    add_test(NAME keyboard.e2e_selftype
             COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}")
    # The same with the keyboard slot held back 3 s: the client asks for the keyboard before
    # it exists (a client or the setup assistant focusing a field during a slow boot).
    add_test(NAME keyboard.e2e_late
             COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" late)
    # Trackpad arrow keys into a typed word in a real client must not corrupt the text.
    add_test(NAME keyboard.e2e_caret
             COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" caret)
    set_tests_properties(keyboard.e2e_selftype keyboard.e2e_late keyboard.e2e_caret PROPERTIES
        LABELS "keyboard"
        SKIP_RETURN_CODE 77
        TIMEOUT 120)
    # The keyboard's own tests always run with the virtual keyboard input method, also where
    # the other tests use TESSERA_TEST_IM_MODULE=none (cmake/Tessera.cmake).
    get_directory_property(_kb_tests TESTS)
    foreach(t IN LISTS _kb_tests)
        if(t MATCHES "^keyboard\\.tst_")
            set_property(TEST "${t}" APPEND PROPERTY ENVIRONMENT "QT_IM_MODULE=qtvirtualkeyboard")
        endif()
    endforeach()
endif()
