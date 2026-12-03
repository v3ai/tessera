# Tessera.Keyboard — owned by the `keyboard` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(keyboard
    URI Tessera.Keyboard
    DEPENDS Tessera.Core QtQuick.VirtualKeyboard QtQuick.Shapes QtQuick.Effects QtMultimedia
    # The engine looks at the focused client's text-input protocol and writes to its
    # qt_text_input_method_v1 object (src/keyboardengine.cpp).
    QT WaylandCompositor
    LIBS Qt6::WaylandCompositor wayland-server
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
    # A client that takes 300 ms to handle every key (a slow app) must not hold the shell up:
    # Qt's compositor waits for the client after every input method event on the Qt protocol.
    add_test(NAME keyboard.e2e_slowclient
             COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" slow)
    # Emoji reach a Qt client (not through a key event, and not through Qt's own input
    # method event path, which loses them once a text-input-v3 object exists).
    add_test(NAME keyboard.e2e_emoji
             COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" emoji)
    set(_kb_e2e keyboard.e2e_selftype keyboard.e2e_late keyboard.e2e_caret keyboard.e2e_slowclient
        keyboard.e2e_emoji)

    # tessera-keyboard-rawclient (tests/rawclient/main.c): a raw text-input-v3 client that
    # takes text like a terminal emulator (no surrounding text, edits from real keys), or
    # like a plain text field with --surrounding. Built when wayland-scanner,
    # libwayland-client, xkbcommon and the protocol XML are available.
    find_program(TESSERA_KB_WAYLAND_SCANNER wayland-scanner)
    find_package(PkgConfig QUIET)
    set(_kb_wlp "")
    foreach(_d /usr/share/wayland-protocols /usr/local/share/wayland-protocols)
        if(EXISTS "${_d}/unstable/text-input/text-input-unstable-v3.xml"
           AND EXISTS "${_d}/stable/xdg-shell/xdg-shell.xml")
            set(_kb_wlp "${_d}")
        endif()
    endforeach()
    if(PkgConfig_FOUND AND TESSERA_KB_WAYLAND_SCANNER AND _kb_wlp)
        pkg_check_modules(TESSERA_KB_RAWCLIENT QUIET IMPORTED_TARGET wayland-client xkbcommon)
    endif()
    if(TESSERA_KB_RAWCLIENT_FOUND)
        enable_language(C)
        set(_gen "${CMAKE_CURRENT_BINARY_DIR}/rawclient")
        file(MAKE_DIRECTORY "${_gen}")
        set(_srcs "")
        foreach(_p "unstable/text-input/text-input-unstable-v3" "stable/xdg-shell/xdg-shell")
            get_filename_component(_n "${_p}" NAME)
            add_custom_command(OUTPUT "${_gen}/${_n}-client-protocol.h" "${_gen}/${_n}-protocol.c"
                COMMAND "${TESSERA_KB_WAYLAND_SCANNER}" client-header "${_kb_wlp}/${_p}.xml" "${_gen}/${_n}-client-protocol.h"
                COMMAND "${TESSERA_KB_WAYLAND_SCANNER}" private-code "${_kb_wlp}/${_p}.xml" "${_gen}/${_n}-protocol.c"
                DEPENDS "${_kb_wlp}/${_p}.xml")
            list(APPEND _srcs "${_gen}/${_n}-protocol.c" "${_gen}/${_n}-client-protocol.h")
        endforeach()
        add_executable(tessera-keyboard-rawclient tests/rawclient/main.c ${_srcs})
        target_include_directories(tessera-keyboard-rawclient PRIVATE "${_gen}")
        target_link_libraries(tessera-keyboard-rawclient PRIVATE PkgConfig::TESSERA_KB_RAWCLIENT)
        set_target_properties(tessera-keyboard-rawclient PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
        # Backspace and Return must reach a terminal as real keys: it ignores "delete
        # surrounding text" and never reports its text.
        add_test(NAME keyboard.e2e_terminal
                 COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" terminal)
        # The same keys in a text-input-v3 text field that does report its text.
        add_test(NAME keyboard.e2e_field_v3
                 COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e-selftype.sh" "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" field)
        list(APPEND _kb_e2e keyboard.e2e_terminal keyboard.e2e_field_v3)
    endif()
    set_tests_properties(${_kb_e2e} PROPERTIES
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
